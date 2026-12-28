import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/car.dart';
import 'package:poyga/net/discovery.dart';
import 'package:poyga/net/game_client.dart';
import 'package:poyga/net/race_server.dart';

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

  test('ikki o\'yinchi bir-birini ko\'radi va marraga yetadi', () async {
    await bothInLobby();
    a.startRace();
    await until(() => a.session != null && b.session != null);

    // Ikkala mijozni ham bot haydaydi, real vaqtda.
    final driver = BotDriver(skill: 1, lane: 0);
    final sw = Stopwatch()..start();
    var last = 0;
    double maxError = 0;
    final timer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final now = sw.elapsedMilliseconds;
      for (final c in [a, b]) {
        final s = c.session;
        if (s == null) continue;
        s.tick((now - last) / 1000, driver.drive(s.car, s.track));
        if (s.started) c.send(s.stateMessage());
      }
      last = now;
      final sa = a.session, sb = b.session;
      if (sa != null && sb != null && sa.raceTime > 2) {
        final seen = sb.remotes[a.myId]!;
        final e = (seen.x - sa.car.x).abs() + (seen.y - sa.car.y).abs();
        if (e > maxError) maxError = e;
      }
    });
    await until(() => a.stage == Stage.results && b.stage == Stage.results,
        seconds: 50);
    timer.cancel();
    expect(a.results.length, 2);
    expect(a.results.every((r) => r.ms != null), isTrue);
    expect(a.results.first.ms!, lessThanOrEqualTo(a.results.last.ms!));
    expect(a.results.map((r) => r.id), b.results.map((r) => r.id));
    expect(maxError, lessThan(60), reason: 'sinxronlash xatosi');

    a.backToLobby();
    await until(() => b.stage == Stage.lobby);
  }, timeout: const Timeout(Duration(seconds: 80)));
}
