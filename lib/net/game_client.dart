import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/car.dart';
import '../core/track.dart';
import 'discovery.dart';
import 'race_server.dart';
import 'race_session.dart';

enum Stage { home, connecting, lobby, race, results }

enum GameMode { solo, host, guest }

class RaceResult {
  const RaceResult(this.id, this.name, this.color, this.ms, this.best,
      [this.kind = CarKind.karvon, this.out = false]);

  final int id;
  final String name;
  final int color;
  final int? ms, best;
  final CarKind kind;

  /// Mashinasi ishdan chiqib, poygani tugata olmagan.
  final bool out;
}

/// Ilovaning butun tarmoq holati. UI shu obyektni tinglaydi.
class GameClient extends ChangeNotifier {
  Stage stage = Stage.home;
  GameMode mode = GameMode.solo;
  String? error;

  ServerAddress? address;
  List<String> lanAddresses = const [];

  String code = '';
  int myId = 0, hostId = 0, laps = 3, bots = 3;
  Track track = Track.all.first;
  bool powers = true;
  List<PlayerInfo> players = const [];
  List<RaceResult> results = const [];
  RaceSession? session;

  RaceServer? _server;
  WebSocket? _ws;
  int _attempt = 0;
  bool _disposed = false;

  bool get isHost => myId == hostId;

  Future<void> playSolo(String name, int color,
          [CarKind kind = CarKind.karvon]) =>
      _hostGame(GameMode.solo, name, color, kind);

  Future<void> hostLan(String name, int color,
          [CarKind kind = CarKind.karvon]) =>
      _hostGame(GameMode.host, name, color, kind);

  Future<void> _hostGame(
      GameMode m, String name, int color, CarKind kind) async {
    final attempt = await _begin(m);
    try {
      final server = m == GameMode.solo
          ? await RaceServer.start(
              address: InternetAddress.loopbackIPv4, port: 0)
          : await RaceServer.start(attempts: 5);
      if (attempt != _attempt) return unawaited(server.close());
      _server = server;
      lanAddresses = m == GameMode.host ? await localAddresses() : const [];
      if (attempt != _attempt) return;
      address = ServerAddress('127.0.0.1', server.port);
    } catch (_) {
      if (attempt == _attempt) await leave("Serverni ishga tushirib bo'lmadi");
      return;
    }
    await _connect(attempt,
        {'t': 'create', 'name': name, 'color': color, 'k': kind.name});
  }

  /// [room] `null` bo'lsa, serverda yangi xona ochiladi.
  Future<void> joinServer(
      ServerAddress server, String? room, String name, int color,
      [CarKind kind = CarKind.karvon]) async {
    final attempt = await _begin(GameMode.guest);
    address = server;
    await _connect(attempt, {
      't': room == null ? 'create' : 'join',
      'room': ?room,
      'name': name,
      'color': color,
      'k': kind.name,
    });
  }

  Future<int> _begin(GameMode m) async {
    await leave();
    mode = m;
    stage = Stage.connecting;
    notifyListeners();
    return _attempt;
  }

  Future<void> _connect(int attempt, Map<String, dynamic> hello) async {
    final WebSocket ws;
    try {
      ws = await WebSocket.connect(address!.ws.toString(),
              compression: CompressionOptions.compressionOff)
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      if (attempt == _attempt) {
        await leave("Serverga ulanib bo'lmadi. Manzil va Wi-Fi'ni tekshiring.");
      }
      return;
    }
    if (attempt != _attempt) return unawaited(ws.close());
    ws.pingInterval = const Duration(seconds: 4);
    _ws = ws;
    ws.listen(
      (data) {
        if (attempt == _attempt) {
          _onMessage(jsonDecode(data as String) as Map<String, dynamic>);
        }
      },
      onDone: () {
        if (attempt == _attempt) unawaited(leave("Server bilan aloqa uzildi"));
      },
      onError: (_) {},
    );
    send({...hello, 'v': RaceServer.protocol});
  }

  void send(Map<String, dynamic> msg) {
    final ws = _ws;
    if (ws != null && ws.readyState == WebSocket.open) ws.add(jsonEncode(msg));
  }

  /// Hamma narsani yopib, bosh sahifaga qaytaradi.
  Future<void> leave([String? reason]) async {
    _attempt++;
    final ws = _ws, server = _server;
    _ws = null;
    _server = null;
    session = null;
    players = const [];
    stage = Stage.home;
    error = reason;
    if (!_disposed) notifyListeners();
    unawaited(ws?.close().catchError((_) {}));
    await server?.close();
  }

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  void configure({String? track, int? laps, int? bots, bool? powers}) => send({
        'powers': ?powers,
        't': 'config',
        'track': ?track,
        'laps': ?laps,
        'bots': ?bots,
      });

  void chooseCar(CarKind kind) => send({'t': 'car', 'k': kind.name});
  void usePower(int slot) {
    final slots = session?.slots ?? const [];
    if (slot < 0 || slot >= slots.length) return;
    send({'t': 'use', 'i': slot, 'k': slots[slot].name});
  }

  void startRace() => send({'t': 'start'});
  void backToLobby() => send({'t': 'lobby'});

  void _onMessage(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'error':
        unawaited(leave(switch (m['code']) {
          'racing' => 'Bu xonada poyga ketmoqda. Tugashini kuting.',
          'full' => "Joy qolmagan",
          'version' => "O'yin versiyalari har xil. Hammada yangisini o'rnating.",
          _ => 'Xona topilmadi',
        }));
      case 'room':
        code = m['code'] as String;
        myId = m['you'] as int;
        hostId = m['host'] as int;
        track = Track.byId(m['track'] as String);
        laps = m['laps'] as int;
        bots = m['bots'] as int;
        powers = m['powers'] as bool;
        players = [
          for (final p in m['players'] as List)
            PlayerInfo(p['id'] as int, p['name'] as String, p['color'] as int,
                p['bot'] as bool, CarKind.byName(p['k'])),
        ];
        // Poyga paytida chiqib ketgan mashinalarni olib tashlaymiz.
        final ids = {for (final p in players) p.id};
        session?.remotes.removeWhere((id, _) => !ids.contains(id));
        if (m['phase'] == 'lobby') {
          session = null;
          stage = Stage.lobby;
        }
        notifyListeners();
      case 'start':
        final byId = {for (final p in players) p.id: p};
        session = RaceSession(
          track: track,
          laps: laps,
          me: byId[myId]!,
          grid: [for (final id in m['grid'] as List) byId[id]!],
          startInMs: m['in'] as int,
        );
        stage = Stage.race;
        notifyListeners();
      case 'snap':
        // Har kadrda UI o'zi yangilanadi, bu yerda notify shart emas.
        session?.onSnapshot(m);
      case 'fx':
        session?.onEvent(m);
      case 'results':
        results = [
          for (final r in m['list'] as List)
            RaceResult(r['id'] as int, r['name'] as String, r['color'] as int,
                r['ms'] as int?, r['best'] as int?, CarKind.byName(r['k']), r['out'] == true),
        ];
        stage = Stage.results;
        notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(leave());
    super.dispose();
  }
}
