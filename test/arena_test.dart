import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/arena.dart';
import 'package:poyga/core/car.dart';
import 'package:poyga/core/damage.dart';
import 'package:poyga/core/track.dart';

void main() {
  final track = Track.all.first;
  late List<Fighter> f;
  late List<ArenaEvent> events;
  late Arena arena;
  late int now;

  /// Uch mashina to'g'ri yo'lda, orasi 300 birlikdan; 0 — eng orqadagi.
  setUp(() {
    f = [
      for (var i = 0; i < 3; i++)
        Fighter(i, Car()..placeAt(track, 400 + i * 300, 0), simulated: true),
    ];
    events = [];
    arena = Arena(track, f, events.add, random: math.Random(1));
    now = 1000;
  });

  void run(int ms, [void Function()? each]) {
    for (var t = 0; t < ms; t += 16) {
      now += 16;
      arena.tick(now, 0.016);
      each?.call();
    }
  }

  List<String> types() => [for (final e in events) e.type];

  bool use(int who, Power p) {
    f[who].slots
      ..clear()
      ..add(p);
    return arena.use(f[who], 0, now);
  }

  test('burgut eng yaqin oldindagi raqibga tegadi', () {
    expect(use(0, Power.burgut), isTrue);
    run(1500);
    expect(types(), ['hit']);
    expect(events.single.id, 1);
    expect(events.single.by, 0);
    expect(f[1].health, lessThan(100));
    expect(f[1].car.stun, greaterThan(0));
    expect(f[2].health, 100);
  });

  test('oldinda hech kim yo\'q bo\'lsa, kuch sarflanmaydi', () {
    for (final p in [Power.burgut, Power.arqon]) {
      expect(use(2, p), isFalse);
      expect(f[2].slots, [p]);
    }
    expect(use(2, Power.usta), isFalse, reason: 'mashina butun');
  });

  test('drift burgutni adashtiradi', () {
    use(0, Power.burgut);
    f[1].car
      ..sliding = true
      ..vx = 400;
    run(1500);
    expect(types(), ['dodge']);
    expect(f[1].health, 100);
  });

  test('gumbaz saqlaydi, vaqtida ochilsa egasiga qaytaradi', () {
    use(1, Power.gumbaz);
    now += 1000;
    use(0, Power.burgut);
    run(1500);
    expect(types(), ['block']);
    expect(f[1].health, 100);

    events.clear();
    now += 5000;
    use(0, Power.burgut);
    final eagle = arena.hazards.single;
    run(1500, () {
      if (!arena.shielded(f[1], now) &&
          eagle.target == 1 &&
          f[1].car.progress - eagle.s < 120) {
        use(1, Power.gumbaz);
      }
    });
    expect(types(), ['reflect', 'hit']);
    expect(events.last.id, 0);
    expect(events.last.by, 1);
  });

  test('jon tugasa, Usta bo\'lmasa poyga shu mashina uchun tugaydi', () {
    for (var i = 0; i < 3; i++) {
      use(0, Power.burgut);
      run(2500);
    }
    expect(types(), ['hit', 'hit', 'out']);
    expect(f[1].out, isTrue);
    expect(f[1].health, 0);
    expect(f[1].car.dead, isTrue);
    // Ishdan chiqqan mashina endi nishon ham, qatnashchi ham emas.
    expect(arena.ahead(f[0], 5000)!.id, 2);
    expect(use(1, Power.shamol), isFalse);
    f[1].car.vx = 500;
    for (var i = 0; i < 600; i++) {
      f[1].car.step(track, const CarInput(throttle: 1), 1 / 120);
    }
    expect(f[1].car.speed, lessThan(20));
  });

  test('jon tugaganda Usta o\'zi ishlab, mashinani qutqaradi', () {
    f[1].health = 5;
    f[1].slots.addAll([Power.gumbaz, Power.usta]);
    arena.crash(f[1], const Crash(20, 0.5), now);
    expect(types(), ['saved']);
    expect(f[1].out, isFalse);
    expect(f[1].health, 60);
    expect(f[1].slots, [Power.gumbaz]);
  });

  test('devor va to\'qnashuv shikast beradi, tomoni to\'g\'ri', () {
    // O'ng devorga qiya urilish.
    final car = Car()..placeAt(track, 400, 60);
    car.angle += 0.7;
    car
      ..vx = math.cos(car.angle) * 550
      ..vy = math.sin(car.angle) * 550;
    final meter = CrashMeter();
    final got = <Crash>[];
    for (var i = 0; i < 60; i++) {
      car.step(track, const CarInput(throttle: 1), 1 / 120);
      meter.afterStep(car, 1 / 120);
      got.addAll(meter.take());
    }
    expect(got, isNotEmpty);
    expect(got.first.damage, greaterThan(5));
    expect(got.first.angle, inInclusiveRange(0.1, math.pi / 2 + 0.2));

    // Chap tomondan urilgan mashina.
    final a = Car(CarKind.lochin)..vy = -400;
    final hit = a.collide(0, -30, 0, 0, 0, CarKind.qorgon.mass);
    final m = CrashMeter()..afterCollision(a, hit, CarKind.qorgon.mass);
    final c = m.take().single;
    expect(c.angle, closeTo(-math.pi / 2, 0.01));
    final b = Car(CarKind.qorgon)..vy = -400;
    final hit2 = b.collide(0, -30, 0, 0, 0, CarKind.lochin.mass);
    final m2 = CrashMeter()..afterCollision(b, hit2, CarKind.lochin.mass);
    expect(m2.take().single.damage, lessThan(c.damage * 0.6),
        reason: 'og\'ir mashina kamroq shikastlanadi');
  });

  test('gumbaz urilishdan ham saqlaydi, toza haydash shikast bermaydi', () {
    use(1, Power.gumbaz);
    arena.crash(f[1], const Crash(25, 0), now);
    expect(f[1].health, 100);

    for (final t in Track.all) {
      final car = Car()..placeOnGrid(t, 0);
      final bot = BotDriver(skill: 0.9, lane: 0);
      final meter = CrashMeter();
      while (car.progress < t.length) {
        car.step(t, bot.drive(car, t), 1 / 60);
        meter.afterStep(car, 1 / 60);
      }
      expect(meter.take(), isEmpty, reason: t.name);
    }
  });

  test('arqon raqibni sekinlatadi, egasini tortadi', () {
    use(0, Power.arqon);
    expect(types(), ['drag', 'pull']);
    expect(f[1].car.drag, greaterThan(0));
    expect(f[0].car.pull, greaterThan(0));
  });

  test('bo\'ron faqat boshqalarga ta\'sir qiladi', () {
    use(1, Power.boron);
    f[0].car.placeAt(track, 500, 0);
    f[1].car.placeAt(track, 500, 0);
    run(100);
    expect(f[0].car.dust, greaterThan(0));
    expect(f[1].car.dust, 0);
    run(7000);
    expect(arena.hazards, isEmpty);
  });

  test('shamol tezlashtiradi, usta tuzatadi', () {
    double top(bool wind) {
      final car = Car()..placeAt(track, 0, 0);
      if (wind) car.applyEffect('wind', 2.2);
      for (var i = 0; i < 180; i++) {
        car.step(track, const CarInput(throttle: 1), 1 / 120);
      }
      return car.speed;
    }

    expect(top(true), greaterThan(top(false) + 80));
    f[0].health = 20;
    expect(use(0, Power.usta), isTrue);
    expect(f[0].health, 80);
  });

  test('jar oldidagi mashinaga tegilmaydi', () {
    final big = Track.byId('qamchiq');
    final gap = big.voids.indexOf(true) * big.spacing;
    final a = Fighter(0, Car()..placeAt(big, gap - 700, 0), simulated: true);
    final b = Fighter(1, Car()..placeAt(big, gap - 400, 0), simulated: true);
    final got = <String>[];
    final ar = Arena(big, [a, b], (e) => got.add(e.type));
    a.slots.add(Power.burgut);
    expect(ar.use(a, 0, 0), isTrue);
    for (var t = 0; t < 2000; t += 16) {
      ar.tick(t, 0.016);
    }
    expect(got, isEmpty);
    b.car.placeAt(big, gap + 900, 0);
    for (var t = 2000; t < 4500; t += 16) {
      ar.tick(t, 0.016);
    }
    expect(got, ['hit']);
  });

  test('kuchlar yo\'l ustida, jar va tramplindan uzoqda', () {
    for (final t in Track.all) {
      final spots = Arena.spotsOf(t);
      expect(spots.length, greaterThan(8));
      for (final (s, lateral) in spots) {
        expect(lateral.abs(), lessThan(t.halfAt(s) - 20));
        expect(t.gapAhead(s - 600, 900), isFalse);
      }
    }
  });

  test('joy to\'la bo\'lsa, eng eski kuch yangisiga almashadi', () {
    final (s, lateral) = arena.spots.first;
    final human = Fighter(9, Car()..placeAt(track, s, lateral),
        simulated: false);
    final solo = Arena(track, [human], events.add);
    human.slots.addAll([Power.burgut, Power.gumbaz]);
    solo.kinds[0] = Power.usta;
    solo.tick(0, 0.016);
    expect(human.slots, [Power.gumbaz, Power.usta]);
    expect(solo.kinds[0], isNull);
    // Bitta yulduz faqat bir marta olinadi.
    solo.tick(16, 0.016);
    expect(human.slots, [Power.gumbaz, Power.usta]);
  });

  test('olingan kuch keyinroq qaytadi, joy ikkitadan oshmaydi', () {
    final (s, lateral) = arena.spots.first;
    f[0].car.placeAt(track, s, lateral);
    // Botlar kuchni o'zi ishlatib qo'ymasin.
    final human = Fighter(9, Car()..placeAt(track, s, lateral),
        simulated: false);
    final solo = Arena(track, [human], events.add);
    var t = 0;
    for (; t < 100; t += 16) {
      solo.tick(t, 0.016);
    }
    expect(human.slots.length, 1);
    expect(solo.kinds.first, isNull);
    for (; t < 30000; t += 16) {
      solo.tick(t, 0.016);
    }
    expect(human.slots.length, Arena.slotCount);
    human.car.placeAt(track, s + 300, lateral);
    for (final end = t + 8000; t < end; t += 16) {
      solo.tick(t, 0.016);
    }
    expect(solo.kinds.first, isNotNull);
  });
}
