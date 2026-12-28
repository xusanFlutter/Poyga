import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/car.dart';
import 'package:poyga/core/track.dart';
import 'package:poyga/net/discovery.dart';
import 'package:poyga/net/game_client.dart';
import 'package:poyga/net/race_server.dart';
import 'package:poyga/net/race_session.dart';

Future<void> until(bool Function() ok, {int seconds = 10}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed.inSeconds >= seconds) fail('kutish vaqti tugadi');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late RaceServer server;
  late ServerAddress addr;
  late GameClient a, b;

  setUp(() async {
    server = await RaceServer.start(
        address: InternetAddress.loopbackIPv4, port: 0);
    addr = ServerAddress('127.0.0.1', server.port);
    a = GameClient();
    b = GameClient();
  });
  tearDown(() async {
    await a.leave();
    await b.leave();
    await server.close();
  });

  Future<void> bothInLobby() async {
    await a.joinServer(addr, null, 'Ali', 2);
    await until(() => a.stage == Stage.lobby);
    await b.joinServer(addr, a.code, 'Vali', 2);
    await until(() => b.stage == Stage.lobby);
    a.configure(bots: 0, laps: 1);
    await until(() => b.laps == 1 && b.players.length == 2);
  }

  test('xona: qo\'shilish, turli ranglar, faqat host sozlaydi', () async {
    await bothInLobby();
    expect(a.isHost, isTrue);
    expect(b.isHost, isFalse);
    expect(b.players.map((p) => p.color).toSet().length, 2);

    b.configure(laps: 9);
    b.startRace();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(a.laps, 1);
    expect(a.stage, Stage.lobby);

    final rooms = await fetchRooms(addr);
    expect(rooms!.single.code, a.code);
    expect(rooms.single.players, 2);

    // Host chiqsa, boshqaruv ikkinchi o'yinchiga o'tadi.
    await a.leave();
    await until(() => b.isHost);
  });

  test('yo\'q xona xato qaytaradi', () async {
    await a.joinServer(addr, 'ZZZZ', 'Ali', 0);
    await until(() => a.stage == Stage.home);
    expect(a.error, 'Xona topilmadi');
  });

  test('buzuq xabarlar serverni to\'xtatmaydi', () async {
    final ws = await WebSocket.connect(addr.ws.toString());
    ws
      ..add('salom')
      ..add('[]')
      ..add('{"t":"join"}')
      ..add('{"t":"create","name":5}')
      ..add([1, 2, 3]);
    await bothInLobby();
    await ws.close();
  });

  test('teleport qabul qilinmaydi', () async {
    await bothInLobby();
    a.startRace();
    await until(() => a.session != null);
    await until(() {
      a.session!.tick(0.01, const CarInput());
      return b.session != null && b.session!.finishMs == null &&
          a.session!.raceTime > 0.5;
    });
    final s = a.session!;
    final before = b.session!.remotes[a.myId]!.progress;
    s.car.placeAt(s.track, s.track.length / 2, 0);
    a.send(s.stateMessage());
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect((b.session!.remotes[a.myId]!.progress - before).abs(), lessThan(5));
  });

  test('kadr cho\'zilsa ham poyga soati orqada qolmaydi', () {
    const me = PlayerInfo(1, 'Ali', 0, false);
    final s = RaceSession(track: Track.all.first, laps: 1, me: me,
        grid: const [me], startInMs: 4000);
    s.tick(5, const CarInput(throttle: 1));
    expect(s.raceTime, closeTo(1, 1e-9));
    expect(s.car.speed, lessThan(200));
  });

  test('manzilni o\'qish', () {
    expect(ServerAddress.tryParse('192.168.1.5')!.port, 4040);
    expect(ServerAddress.tryParse(' host.uz:9000 ')!.port, 9000);
    expect(ServerAddress.tryParse('wss://poyga.uz')!.ws.toString(),
        'wss://poyga.uz:443/ws');
    expect(ServerAddress.tryParse(''), isNull);
    expect(ServerAddress.tryParse('ftp://x'), isNull);
  });
}
