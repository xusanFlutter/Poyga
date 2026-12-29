import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/arena.dart';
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

  test('kuch: trassadan olinadi, ishlatiladi va hammaga ko\'rinadi', () async {
    await bothInLobby();
    a.startRace();
    await until(() => a.session != null && b.session != null);
    final s = a.session!;
    final driver = BotDriver(skill: 1, lane: 0);
    final sw = Stopwatch()..start();
    var last = 0;
    void drive() {
      final now = sw.elapsedMilliseconds;
      s.tick((now - last) / 1000, driver.drive(s.car, s.track));
      last = now;
      if (s.started) a.send(s.stateMessage());
    }

    await until(() {
      drive();
      return s.slots.isNotEmpty;
    }, seconds: 15);
    expect(s.pickups.contains(null), isTrue, reason: 'olingan joy bo\'shaydi');
    expect(b.session!.pickups.contains(null), isTrue);
    // Raqib orqada: burgut va arqon nishonsiz sarflanmaydi.
    final power = s.slots.first;
    final needsTarget = power == Power.burgut || power == Power.arqon;
    a.usePower(0);
    a.usePower(9);
    final till = sw.elapsedMilliseconds + 400;
    await until(() {
      drive();
      return sw.elapsedMilliseconds > till;
    });
    expect(s.slots.contains(power), needsTarget || power == Power.usta);
  });

  test('host kuchlarni o\'chirsa, trassa bo\'sh bo\'ladi', () async {
    await bothInLobby();
    b.configure(powers: false);
    a.configure(powers: false);
    await until(() => !b.powers);
    a.startRace();
    await until(() => b.session != null);
    await until(() {
      b.session!.tick(0.01, const CarInput());
      return b.session!.raceTime > 0.5;
    });
    expect(b.session!.pickups, isEmpty);
  });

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

  test('urilish hammaga ko\'rinadi, jon tugasa poyga shu odam uchun tugaydi',
      () async {
    await bothInLobby();
    a.startRace();
    await until(() => a.session != null && b.session != null);
    void tick() {
      for (final c in [a, b]) {
        c.session?.tick(0.01, const CarInput());
      }
    }

    await until(() {
      tick();
      return a.session!.raceTime > 0.3;
    });
    a.send({'t': 'crash', 'd': 12.0, 'a': 0.5});
    a.send({'t': 'crash', 'd': -50, 'a': 0});
    a.send({'t': 'crash', 'd': 'x'});
    await until(() => b.session!.dents.isNotEmpty);
    final (id, damage, angle) = b.session!.dents.single;
    expect(id, a.myId);
    expect(damage, closeTo(12, 0.2));
    expect(angle, 0.5);
    await until(() => a.session!.health < 95);
    expect(a.session!.health, closeTo(88, 1));

    for (var i = 0; i < 4; i++) {
      a.send({'t': 'crash', 'd': 999, 'a': 0});
    }
    await until(() => a.session!.out && b.session!.remotes[a.myId]!.out);
    expect(a.session!.position, 2);
    expect(b.session!.position, 1);
    // Ikkinchi o'yinchi davom etadi, birinchisi uni kuzatadi.
    a.session!.raceTime += 5;
    expect(a.session!.watched!.info.id, b.myId);
    expect(a.stage, Stage.race);

    for (var i = 0; i < 5; i++) {
      b.send({'t': 'crash', 'd': 30, 'a': 0});
    }
    await until(() => a.stage == Stage.results && b.stage == Stage.results);
    expect(a.results.every((r) => r.out && r.ms == null), isTrue);
  });

  test('mashina tanlovi hammaga ko\'rinadi va poygaga o\'tadi', () async {
    await bothInLobby();
    CarKind seen(GameClient c, int id) =>
        c.players.firstWhere((p) => p.id == id).kind;
    b.chooseCar(CarKind.arxar);
    await until(() => seen(a, b.myId) == CarKind.arxar);
    a.send({'t': 'car', 'k': 'yoq-mashina'});
    a.chooseCar(CarKind.qorgon);
    await until(() => seen(b, a.myId) == CarKind.qorgon);
    a.startRace();
    await until(() => a.session != null && b.session != null);
    expect(b.session!.car.kind, CarKind.arxar);
    expect(b.session!.remotes[a.myId]!.info.kind, CarKind.qorgon);
    // Poyga ketayotganda almashtirib bo'lmaydi.
    b.chooseCar(CarKind.lochin);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(seen(a, b.myId), CarKind.arxar);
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

  test('jarga tushgan o\'yinchi yo\'lga qaytadi va server uni qabul qiladi',
      () async {
    await bothInLobby();
    a.configure(track: 'qamchiq');
    await until(() => b.track.id == 'qamchiq');
    a.startRace();
    await until(() => a.session != null && b.session != null);
    final s = a.session!;
    await until(() {
      s.tick(0.01, const CarInput());
      return s.raceTime > 0.1;
    });
    // Panjaradan ko'priksiz joygacha qonuniy tezlikda yetib bo'lmaydi, shuning
    // uchun jar chekkasi o'rniga joyida tushish holati yuboriladi.
    s.car.fall = Car.fallSeconds;
    var sawFall = false;
    final sw = Stopwatch()..start();
    var last = 0;
    await until(() {
      final now = sw.elapsedMilliseconds;
      s.tick((now - last) / 1000, const CarInput(throttle: 1));
      last = now;
      a.send(s.stateMessage());
      final seen = b.session!.remotes[a.myId]!;
      sawFall |= seen.fallen;
      return sawFall && !seen.fallen && seen.progress > 100;
    });
    final seen = b.session!.remotes[a.myId]!;
    expect((seen.progress - s.car.progress).abs(), lessThan(80));
  });

  test('boshqa versiyadagi ilova xonaga kirmaydi', () async {
    final ws = await WebSocket.connect(addr.ws.toString());
    ws.add('{"t":"create","name":"Eski","color":0}');
    expect(await ws.first, contains('version'));
    await ws.close();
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
