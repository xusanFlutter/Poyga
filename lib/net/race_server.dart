import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../core/arena.dart';
import '../core/car.dart';
import '../core/damage.dart';
import '../core/track.dart';

/// Poyga serveri. Ilova ichida (Wi-Fi host yoki yakka o'yin) ham, alohida
/// `dart run bin/server.dart` sifatida ham ishlaydi.
///
/// Har bir o'yinchi o'z mashinasini o'zi hisoblaydi (boshqaruv kechikmasin
/// uchun), server esa xonalar, start, aylanalar, natijalar va botlarni
/// boshqaradi hamda "teleport" holatlarini rad etadi.
class RaceServer {
  RaceServer._(this._http);

  static const defaultPort = 4040;
  /// Xabarlar tuzilishi yoki fizika o'zgarsa oshiriladi: har xil versiyali
  /// o'yinchilar bir xonaga tushmaydi.
  static const protocol = 6;
  static const maxPlayers = 8;
  static const maxRooms = 200;
  static const colorCount = 8;

  final HttpServer _http;
  final Map<String, Room> _rooms = {};
  final _random = math.Random();

  int get port => _http.port;

  /// [port] band bo'lsa, keyingi bir nechta portni ham sinab ko'radi.
  static Future<RaceServer> start({
    InternetAddress? address,
    int port = defaultPort,
    int attempts = 1,
  }) async {
    for (var i = 0; ; i++) {
      try {
        final http = await HttpServer.bind(
            address ?? InternetAddress.anyIPv4, port == 0 ? 0 : port + i);
        final server = RaceServer._(http);
        http.listen(server._handle, onError: (_) {});
        return server;
      } on SocketException {
        if (i + 1 >= attempts) rethrow;
      }
    }
  }

  Future<void> close() async {
    for (final room in _rooms.values.toList()) {
      room.dispose();
    }
    _rooms.clear();
    await _http.close(force: true);
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      if (req.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req,
            compression: CompressionOptions.compressionOff);
        ws.pingInterval = const Duration(seconds: 4);
        _Connection(this, ws);
        return;
      }
      if (req.uri.path == '/info') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'app': 'poyga',
          'rooms': [
            for (final r in _rooms.values)
              if (r.humans.isNotEmpty)
                {
                  'code': r.code,
                  'host': r.host?.name ?? '',
                  'track': r.track.id,
                  'players': r.humans.length,
                  'open': r.canJoin,
                },
          ],
        }));
      } else {
        req.response.statusCode = HttpStatus.notFound;
      }
      await req.response.close();
    } catch (_) {
      // Uzilgan ulanish: serverni to'xtatmaymiz.
    }
  }

  Room? _createRoom() {
    if (_rooms.length >= maxRooms) return null;
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    String code;
    do {
      code = List.generate(4, (_) => letters[_random.nextInt(letters.length)])
          .join();
    } while (_rooms.containsKey(code));
    return _rooms[code] = Room(code, () => _rooms.remove(code));
  }
}

class _Connection {
  _Connection(this.server, this.ws) {
    ws.listen(_onData, onDone: _leave, onError: (_) => _leave());
  }

  final RaceServer server;
  final WebSocket ws;
  Room? room;
  Racer? racer;

  void send(Map<String, dynamic> msg) {
    if (ws.readyState == WebSocket.open) ws.add(jsonEncode(msg));
  }

  void _leave() {
    final r = racer;
    racer = null;
    if (r != null) room?.remove(r);
    room = null;
  }

  void _onData(dynamic data) {
    if (data is! String || data.length > 2000) return;
    try {
      _onMessage(jsonDecode(data) as Map<String, dynamic>);
    } catch (_) {
      // Noto'g'ri xabar — e'tiborsiz qoldiramiz.
    }
  }

  void _onMessage(Map<String, dynamic> m) {
    final type = m['t'];
    final me = racer, r = room;
    if (type == 'create' || type == 'join') {
      if (me != null) return;
      if (m['v'] != RaceServer.protocol) {
        return send({'t': 'error', 'code': 'version'});
      }
      final name = _cleanName(m['name'] as String);
      final color = m['color'] as int;
      final Room? target;
      if (type == 'create') {
        target = server._createRoom();
        if (target == null) return send({'t': 'error', 'code': 'full'});
      } else {
        target = server._rooms[(m['room'] as String).toUpperCase()];
        if (target == null) return send({'t': 'error', 'code': 'noroom'});
        if (target.phase != RoomPhase.lobby) {
          return send({'t': 'error', 'code': 'racing'});
        }
        if (!target.canJoin) return send({'t': 'error', 'code': 'full'});
      }
      room = target;
      racer = target.add(name, color, CarKind.byName(m['k']), send);
      return;
    }
    if (me == null || r == null) return;
    switch (type) {
      case 'state':
        r.onState(me, m);
      case 'car':
        r.setCar(me, CarKind.byName(m['k']));
      case 'config' when r.host == me:
        r.configure(m);
      case 'crash':
        r.onCrash(me, m);
      case 'use':
        r.usePower(me, m['i'] as int, m['k']);
      case 'start' when r.host == me:
        r.start();
      case 'lobby' when r.host == me:
        r.backToLobby();
    }
  }

  static String _cleanName(String raw) {
    final s = raw.replaceAll(RegExp(r'[\x00-\x1f]'), '').trim();
    if (s.isEmpty) return "O'yinchi";
    return String.fromCharCodes(s.runes.take(14));
  }
}

enum RoomPhase { lobby, countdown, racing, results }

class Racer extends Fighter {
  Racer(int id, this.name, this.color, CarKind kind, {this.send, this.bot})
      : super(id, Car(kind), simulated: bot != null);

  final String name;
  int color;
  final void Function(Map<String, dynamic>)? send;
  final BotDriver? bot;

  int lastStateMs = 0;

  /// Yo'ldagi (jarga tushmagan) oxirgi tasdiqlangan holat: ruxsat etilgan
  /// siljish shundan o'lchanadi.
  int moveMs = 0;
  double fromX = 0, fromY = 0;
  int? finishMs;
  int lapStartMs = 0;
  int lapsDone = 0;
  int? bestLapMs;

  bool get isBot => bot != null;

  void reset(Track track, int slot) {
    car.placeOnGrid(track, slot);
    lastStateMs = moveMs = 0;
    fromX = car.x;
    fromY = car.y;
    resetFight();
    finishMs = bestLapMs = null;
    lapStartMs = lapsDone = 0;
  }
}

class Room {
  Room(this.code, this._onEmpty);

  static const countdownMs = 4000;
  static const finishTimeoutMs = 45000;

  /// Eng uzoq poyga: uzun trassada aylanalar soniga qarab cho'ziladi.
  int get raceLimitMs =>
      math.max(10 * 60 * 1000, (laps * track.length / 250 * 1000).round());

  final String code;
  final void Function() _onEmpty;

  RoomPhase phase = RoomPhase.lobby;
  Track track = Track.all.first;
  int laps = 3;
  int botCount = 3;

  /// Kuchlar yoqilganmi: host o'chirib, toza poyga o'tkazishi mumkin.
  bool powers = true;
  Arena? _arena;

  final List<Racer> humans = [];
  final List<Racer> _bots = [];
  List<Racer> _grid = [];
  int _nextId = 1;
  Timer? _timer;
  final _clock = Stopwatch();
  int _simMs = 0;
  int? _endAtMs;
  final _random = math.Random();

  Racer? get host => humans.isEmpty ? null : humans.first;
  bool get canJoin =>
      phase == RoomPhase.lobby && humans.length < RaceServer.maxPlayers;

  /// Start chirog'idan beri o'tgan vaqt (manfiy — hali start berilmagan).
  int get _raceMs => _clock.elapsedMilliseconds - countdownMs;

  Racer add(String name, int color, CarKind kind,
      void Function(Map<String, dynamic>) send) {
    final racer = Racer(_nextId++, name, _freeColor(color), kind, send: send);
    humans.add(racer);
    _syncBots();
    _sendRoom();
    return racer;
  }

  /// Mashina faqat lobbyda almashtiriladi.
  void setCar(Racer r, CarKind kind) {
    if (phase != RoomPhase.lobby) return;
    r.car.kind = kind;
    _sendRoom();
  }

  /// O'yinchi qurilmasi sezgan zarba. Shikastni server hisoblaydi.
  void onCrash(Racer r, Map<String, dynamic> m) {
    if (phase != RoomPhase.racing || !_grid.contains(r)) return;
    final damage = (m['d'] as num).toDouble(), angle = (m['a'] as num).toDouble();
    if (!damage.isFinite || !angle.isFinite || damage <= 0) return;
    _arena?.crash(r, Crash(damage, wrapAngle(angle)), _raceMs);
  }

  /// [kind] — o'yinchi ekranda ko'rib bosgan kuch. Xabar yetib kelguncha
  /// joylar surilgan bo'lsa, o'sha kuch topiladi; almashib ketgan bo'lsa,
  /// boshqasi bexosdan ishlatilmaydi.
  void usePower(Racer r, int slot, Object? kind) {
    if (phase != RoomPhase.racing) return;
    if (slot < 0 || slot >= r.slots.length || r.slots[slot].name != kind) {
      slot = r.slots.indexWhere((p) => p.name == kind);
    }
    _arena?.use(r, slot, _raceMs);
  }

  void remove(Racer r) {
    humans.remove(r);
    _grid.remove(r);
    _arena?.fighters.remove(r);
    if (humans.isEmpty) {
      dispose();
      _onEmpty();
      return;
    }
    if (phase == RoomPhase.lobby) _syncBots();
    _sendRoom();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  int _freeColor(int wanted) {
    final used = {for (final h in humans) h.color};
    for (var i = 0; i < RaceServer.colorCount; i++) {
      final c = (wanted + i) % RaceServer.colorCount;
      if (!used.contains(c)) return c;
    }
    return wanted % RaceServer.colorCount;
  }

  static const _botNames = [
    'Alpomish', 'Barchin', 'Temur', 'Zebo', 'Jasur', 'Lola', 'Botir', //
  ];

  /// Botlar soni sozlamaga va bo'sh joylarga mos bo'lsin.
  void _syncBots() {
    final want = math.min(botCount, RaceServer.maxPlayers - humans.length);
    while (_bots.length > want) {
      _bots.removeLast();
    }
    while (_bots.length < want) {
      final i = _bots.length;
      _bots.add(Racer(_nextId++, _botNames[i], 0,
          CarKind.values[(i + 1) % CarKind.values.length],
          bot: BotDriver(
            skill: 0.74 + 0.03 * i + _random.nextDouble() * 0.02,
            lane: const [0.0, -30.0, 30.0, -15.0, 15.0, -40.0, 40.0][i],
          )));
    }
    final used = {for (final h in humans) h.color};
    var c = 0;
    for (final b in _bots) {
      while (used.contains(c)) {
        c++;
      }
      b.color = c % RaceServer.colorCount;
      used.add(c);
    }
  }

  void configure(Map<String, dynamic> m) {
    if (phase != RoomPhase.lobby) return;
    if (m['track'] case final String id) track = Track.byId(id);
    if (m['laps'] case final int n) laps = n.clamp(1, 10);
    if (m['bots'] case final int n) {
      botCount = n.clamp(0, RaceServer.maxPlayers - 1);
    }
    if (m['powers'] case final bool on) powers = on;
    _syncBots();
    _sendRoom();
  }

  void start() {
    if (phase != RoomPhase.lobby) return;
    // Botlar oldinda turadi — o'yinchilar quvib o'tadi.
    _grid = [..._bots, ...humans];
    for (var i = 0; i < _grid.length; i++) {
      _grid[i].reset(track, i);
    }
    _arena = Arena(
        track,
        [..._grid],
        (e) => _broadcast({
              't': 'fx',
              'k': e.type,
              'id': e.id,
              'by': ?e.by,
              's': e.seconds,
              'a': (e.angle * 100).round() / 100,
              'd': _r1(e.damage),
            }),
        powers: powers);
    phase = RoomPhase.countdown;
    _simMs = 0;
    _endAtMs = null;
    _clock
      ..reset()
      ..start();
    _sendRoom();
    _broadcast({
      't': 'start',
      'in': countdownMs,
      'grid': [for (final r in _grid) r.id],
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 33), (_) => _tick());
  }

  void backToLobby() {
    if (phase != RoomPhase.results) return;
    phase = RoomPhase.lobby;
    _syncBots();
    _sendRoom();
  }

  void onState(Racer r, Map<String, dynamic> m) {
    if (phase != RoomPhase.racing || !_grid.contains(r)) return;
    double num_(String k) {
      final v = (m[k] as num).toDouble();
      if (!v.isFinite) throw const FormatException();
      return v;
    }

    final x = num_('x'), y = num_('y');
    final now = _raceMs;
    final car = r.car;

    // Fizik jihatdan mumkin bo'lgan masofadan uzoqqa sakrash qabul qilinmaydi.
    // Zaxira vaqt bilan o'sadi, lekin ko'pi bilan bir soniyalik yo'lgacha.
    final idle = math.min(now - r.moveMs, 1000) / 1000;
    final budget = 60 + idle * Car.nitroSpeed * 1.15;
    final dx = x - r.fromX, dy = y - r.fromY;
    if (dx * dx + dy * dy > budget * budget) return;
    final pos = track.locate(x, y, car.progress, window: budget + 60);
    final fallen = m['f'] == true;
    if (!fallen &&
        pos.lateral.abs() > track.halfAt(pos.s) + Track.shoulder + 20) {
      return;
    }

    final vx = num_('vx'), vy = num_('vy');
    const vmax = Car.nitroSpeed * 1.2;
    if (vx * vx + vy * vy > vmax * vmax) return;
    final z = num_('z'), vz = num_('vz');
    if (z.abs() > 5000 || vz.abs() > 5000) return;
    car
      ..x = x
      ..y = y
      ..angle = wrapAngle(num_('a'))
      ..vx = vx
      ..vy = vy
      ..z = z
      ..vz = vz
      ..airborne = m['j'] == true
      ..nitroOn = m['n'] == true
      ..sliding = m['d'] == true;
    r
      ..fallen = fallen
      ..lastStateMs = now;
    // Jarga tushayotganda masofa hisoblanmaydi.
    if (fallen) return;
    r
      ..moveMs = now
      ..fromX = x
      ..fromY = y;
    car
      ..lateral = pos.lateral
      ..progress += wrapDistance(pos.s - car.progress, track.length);
    _checkLap(r, now);
  }

  void _checkLap(Racer r, int now) {
    while (r.finishMs == null &&
        !r.out &&
        r.car.progress >= track.length * (r.lapsDone + 1)) {
      r.lapsDone++;
      final lap = now - r.lapStartMs;
      r.lapStartMs = now;
      if (r.bestLapMs == null || lap < r.bestLapMs!) r.bestLapMs = lap;
      if (r.lapsDone >= laps) {
        r.finishMs = now;
        r.done = true;
      }
    }
  }

  void _tick() {
    final now = _raceMs;
    if (now < 0) return;
    phase = RoomPhase.racing;

    const step = 16;
    // Qurilma "uxlab" qolgan bo'lsa, o'tkazib yuborilgan vaqtni quvmaymiz.
    if (now - _simMs > 500) _simMs = now - 500;
    while (_simMs + step <= now) {
      _simMs += step;
      for (final b in _grid) {
        if (!b.isBot) continue;
        final cruise = b.finishMs == null ? 10000.0 : 300.0;
        b.car.step(
            track, b.bot!.drive(b.car, track, maxSpeed: cruise), step / 1000);
        if (b.finishMs == null) b.meter.afterStep(b.car, step / 1000);
        if (b.out) continue;
        for (final o in _grid) {
          if (identical(o, b)) continue;
          if (o.car.fallen || o.fallen || o.out) continue;
          final hit = b.car.collide(
              o.car.x, o.car.y, o.car.vx, o.car.vy, o.car.z,
              o.car.kind.mass);
          if (b.finishMs == null) {
            b.meter.afterCollision(b.car, hit, o.car.kind.mass);
          }
        }
        _checkLap(b, _simMs);
      }
      _arena?.tick(_simMs, step / 1000);
    }

    _broadcast({
      't': 'snap',
      'ms': now,
      'cars': [
        for (final r in _grid)
          [
            r.id,
            _r1(r.car.x),
            _r1(r.car.y),
            (r.car.angle * 1000).round(),
            _r1(r.car.vx),
            _r1(r.car.vy),
            (r.car.nitroOn ? 1 : 0) |
                (r.car.sliding ? 2 : 0) |
                (r.car.airborne ? 4 : 0) |
                (r.fallen || r.car.fallen ? 8 : 0) |
                (now < r.shieldUntil ? 16 : 0) |
                (now < r.windUntil ? 32 : 0) |
                (now < r.stunUntil ? 64 : 0) |
                (r.out ? 128 : 0),
            _r1(r.car.progress),
            r.finishMs ?? -1,
            r.isBot ? now - _simMs : now - r.lastStateMs,
            _r1(r.car.z),
            _r1(r.car.vz),
            r.health.round(),
            [for (final p in r.slots) p.index],
          ],
      ],
      if (_arena case final a?) ...{
        'p': [for (final k in a.kinds) k?.index ?? -1],
        'h': [
          for (final h in a.hazards)
            [h.id, h.power.index, h.owner, h.target ?? -1, _r1(h.s), _r1(h.lateral)],
        ],
      },
    });

    final finished = _grid.any((r) => r.finishMs != null);
    if (finished) _endAtMs ??= now + finishTimeoutMs;
    final active = humans.where(_grid.contains);
    if (active.every((r) => r.finishMs != null || r.out)) {
      // Portlash va xabar ko'rinishi uchun biroz ko'proq kutiladi.
      final wait = active.any((r) => r.out) ? 4500 : 2500;
      _endAtMs = math.min(_endAtMs ?? now + wait, now + wait);
    }
    if (now >= (_endAtMs ?? raceLimitMs)) _finish();
  }

  void _finish() {
    _timer?.cancel();
    _timer = null;
    _clock.stop();
    phase = RoomPhase.results;
    final order = [..._grid]..sort(compareRacers);
    _sendRoom();
    _broadcast({
      't': 'results',
      'list': [
        for (final r in order)
          {
            'id': r.id,
            'name': r.name,
            'color': r.color,
            'k': r.car.kind.name,
            'bot': r.isBot,
            'ms': r.finishMs,
            'best': r.bestLapMs,
            'out': r.out,
          },
      ],
    });
  }

  static int compareRacers(Racer a, Racer b) {
    final fa = a.finishMs, fb = b.finishMs;
    if (fa != null && fb != null) return fa.compareTo(fb);
    if (fa != null) return -1;
    if (fb != null) return 1;
    // Ishdan chiqqanlar yo'lda qolganlardan keyin turadi.
    if (a.out != b.out) return a.out ? 1 : -1;
    return b.car.progress.compareTo(a.car.progress);
  }

  static double _r1(double v) => (v * 10).round() / 10;

  void _sendRoom() {
    for (final h in humans.toList()) {
      h.send?.call({
        't': 'room',
        'code': code,
        'you': h.id,
        'host': host!.id,
        'phase': phase.name,
        'track': track.id,
        'laps': laps,
        'bots': botCount,
        'powers': powers,
        'players': [
          for (final r in phase == RoomPhase.lobby
              ? [...humans, ..._bots]
              : _grid)
            {
              'id': r.id,
              'name': r.name,
              'color': r.color,
              'k': r.car.kind.name,
              'bot': r.isBot,
            },
        ],
      });
    }
  }

  void _broadcast(Map<String, dynamic> msg) {
    for (final h in humans.toList()) {
      h.send?.call(msg);
    }
  }
}
