import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/car.dart';
import 'package:poyga/core/track.dart';

void main() {
  for (final track in Track.all) {
    group(track.name, () {
      test('geometriya: burilishlar keng, qismlar bir-biriga tegmaydi', () {
        for (var i = 0; i < track.count; i++) {
          expect(1 / track.curvature[i].abs(),
              greaterThan(track.halves[i] + Track.shoulder + 10),
              reason: 'burilish radiusi devordan katta bo\'lishi kerak');
        }
        final arc = 3.5 * Track.wallHalf;
        for (var i = 0; i < track.count; i++) {
          for (var j = i + 1; j < track.count; j++) {
            final along =
                wrapDistance((j - i) * track.spacing, track.length).abs();
            if (along < arc) continue;
            final d = math.sqrt(math.pow(track.xs[i] - track.xs[j], 2) +
                math.pow(track.ys[i] - track.ys[j], 2));
            final need = track.halves[i] + track.halves[j] +
                2 * Track.shoulder + 14;
            expect(d, greaterThan(need),
                reason: 'nuqtalar $i va $j juda yaqin');
          }
        }
      });

      test('bot uch aylanani bosib o\'tadi', () {
        final car = Car()..placeOnGrid(track, 0);
        final bot = BotDriver(skill: 0.95, lane: 0);
        var t = 0.0, grass = 0;
        while (car.progress < track.length * 3 && t < 300) {
          car.step(track, bot.drive(car, track), 1 / 60);
          if (car.lateral.abs() > Track.roadHalf) grass++;
          t += 1 / 60;
        }
        printOnFailure('vaqt $t');
        expect(car.progress, greaterThanOrEqualTo(track.length * 3));
        expect(t / 3, inInclusiveRange(10, 90));
        expect(grass / 60, lessThan(t * 0.05));
        // ignore: avoid_print
        print('${track.name}: ${track.length.round()} birlik, '
            'aylana ${(t / 3).toStringAsFixed(1)} s');
      });
    });
  }

  test('doim gaz bosgan mashina devorda tiqilib qolmaydi', () {
    final track = Track.all.first;
    final car = Car()..placeOnGrid(track, 0);
    for (var i = 0; i < 60 * 60; i++) {
      car.step(track, const CarInput(throttle: 1), 1 / 60);
      expect(car.lateral.abs(), lessThanOrEqualTo(Track.wallHalf));
    }
    expect(car.progress, greaterThan(track.length));
  });

  test('orqaga yurish aylana qo\'shmaydi', () {
    final track = Track.all.first;
    final car = Car()..placeOnGrid(track, 0);
    for (var i = 0; i < 600; i++) {
      car.step(track, const CarInput(brake: 1), 1 / 60);
    }
    expect(car.progress, lessThan(-500));
  });

  group('Qamchiq: balandlik', () {
    final track = Track.byId('qamchiq');
    final gap = track.voids.indexOf(true) * track.spacing;

    /// Jardan [run] masofa oldin [speed] tezlikda qo'yilgan mashina.
    Car before(double run, double speed) {
      final car = Car()..placeAt(track, gap - run, 0);
      return car
        ..vx = math.cos(car.angle) * speed
        ..vy = math.sin(car.angle) * speed;
    }

    test('tez mashina jardan sakrab o\'tadi', () {
      final car = before(300, 560);
      var flew = false;
      for (var i = 0; i < 240; i++) {
        car.step(track, const CarInput(throttle: 1), 1 / 120);
        flew |= car.airborne && track.isVoid(car.progress);
        expect(car.fallen, isFalse);
      }
      expect(flew, isTrue);
      expect(car.airborne, isFalse);
      expect(car.z, closeTo(track.heightAt(car.progress), 0.01));
      expect(track.gapAhead(car.progress - 60, 60), isFalse);
    });

    test('botlar uch aylanada biror marta ham jarga tushmaydi', () {
      for (final (skill, lane) in [(0.74, 40.0), (0.85, -40.0), (0.95, 30.0)]) {
        final car = Car()..placeOnGrid(track, 1);
        final bot = BotDriver(skill: skill, lane: lane);
        while (car.progress < track.length * 3) {
          car.step(track, bot.drive(car, track), 1 / 60);
          expect(car.fallen, isFalse, reason: '$skill, s=${car.progress}');
        }
      }
    });

    test('jarga tushgan bot ham har safar yo\'lida davom etadi', () {
      for (var i = 0; i < track.count; i += 25) {
        final car = Car()..placeAt(track, i * track.spacing, 0);
        final from = car.progress;
        final bot = BotDriver(skill: 0.74, lane: 0);
        for (var t = 0; t < 60 * 12; t++) {
          car.step(track, bot.drive(car, track), 1 / 60);
        }
        expect(car.progress - from, greaterThan(1500), reason: 'nuqta $i');
      }
    });

    test('sekin mashina jarga tushadi va narigi tomonda davom etadi', () {
      final car = before(60, 220);
      var t = 0.0, fell = 0.0;
      while (t < 5) {
        car.step(track, const CarInput(), 1 / 120);
        t += 1 / 120;
        if (car.fallen) fell += 1 / 120;
        if (fell > 0 && !car.fallen) break;
      }
      expect(fell, closeTo(Car.fallSeconds, 0.05));
      expect(track.isVoid(car.progress), isFalse);
      expect(car.progress, greaterThan(gap));
      expect(car.speed, greaterThan(100));
    });

    test('devorsiz chekkadan chiqqan mashina jarga tushadi', () {
      final s = (track.cliffRight.indexOf(true) + 10) * track.spacing;
      final car = Car()..placeAt(track, s, 0);
      car.angle += math.pi / 2;
      car
        ..vx = math.cos(car.angle) * 300
        ..vy = math.sin(car.angle) * 300;
      for (var i = 0; i < 120 && !car.fallen; i++) {
        car.step(track, const CarInput(), 1 / 120);
      }
      expect(car.fallen, isTrue);
    });

    test('silliq yo\'lda g\'ildirak yerdan uzilmaydi', () {
      final car = Car()..placeOnGrid(track, 0);
      final bot = BotDriver(skill: 1, lane: 0);
      final lips = [
        for (var i = 0; i < track.count; i++)
          if (track.heights[i] != track.bases[i]) i * track.spacing,
      ];
      expect(lips.length, 3);
      while (car.progress < track.length) {
        car.step(track, bot.drive(car, track), 1 / 120);
        if (!car.airborne) continue;
        final near = lips.any((l) =>
            car.progress > l - 25 && car.progress < l + 1300);
        expect(near, isTrue, reason: 's=${car.progress}');
      }
    });

    test('tepadagi mashina pastdagisiga urilmaydi', () {
      final a = Car()..z = 50;
      expect(a.collide(10, 0, 0, 0, 0), 0);
      expect(a.collide(10, 0, 0, 0, 45), greaterThan(0));
    });
  });

  test('sinflar muvozanatda: aylana vaqti farqi 4% dan oshmaydi', () {
    double total(CarKind k) {
      var sum = 0.0;
      for (final track in Track.all) {
        final car = Car(k)..placeOnGrid(track, 0);
        final bot = BotDriver(skill: 0.95, lane: 0);
        var t = 0.0;
        while (car.progress < track.length * 2) {
          car.step(track, bot.drive(car, track), 1 / 60);
          expect(car.fallen, isFalse, reason: '${k.name} jarga tushdi');
          t += 1 / 60;
        }
        sum += t / track.length;
      }
      return sum;
    }

    final all = CarKind.values.map(total).toList()..sort();
    expect(all.last / all.first, lessThan(1.04));
  });

  test('har sinfning ustunligi haqiqiy', () {
    final track = Track.all.first;
    double after(CarKind k, double seconds, double lateral) {
      final car = Car(k)..placeAt(track, 0, lateral);
      for (var t = 0.0; t < seconds; t += 1 / 120) {
        car.step(track, const CarInput(throttle: 1), 1 / 120);
      }
      return car.speed;
    }

    final others = CarKind.values.toSet();
    expect(
        others
            .difference({CarKind.lochin})
            .every((k) => after(CarKind.lochin, 0.6, 0) > after(k, 0.6, 0)),
        isTrue,
        reason: 'Lochin joyidan eng tez qo\'zg\'aladi');
    expect(
        others
            .difference({CarKind.arxar})
            .every((k) => after(CarKind.arxar, 1, 100) > after(k, 1, 100)),
        isTrue,
        reason: 'Arxar chekkada eng tez');
    // Og'ir mashina yengilini ko'proq suradi.
    final light = Car(CarKind.lochin)..vx = 100;
    final heavy = Car(CarKind.qorgon)..vx = 100;
    light.collide(30, 0, 0, 0, 0, CarKind.qorgon.mass);
    heavy.collide(30, 0, 0, 0, 0, CarKind.lochin.mass);
    expect(heavy.vx, greaterThan(light.vx + 40));
  });

  test('nitro tugagach o\'chadi, tugma qo\'yib yuborilgandagina yig\'iladi', () {
    final track = Track.all.first;
    final car = Car()..placeOnGrid(track, 0);
    final bot = BotDriver(skill: 1, lane: 0);
    void drive(double seconds, bool held, [void Function()? each]) {
      for (var t = 0.0; t < seconds; t += 1 / 120) {
        final d = bot.drive(car, track);
        car.step(track,
            CarInput(throttle: 1, steer: d.steer, nitro: held), 1 / 120);
        each?.call();
      }
    }

    // 0.5 zaxira 0.45/s tezlikda taxminan 1.1 soniyada tugaydi.
    drive(1.5, true);
    expect(car.nitro, 0);
    drive(3, true, () {
      expect(car.nitroOn, isFalse, reason: 'bosiq tursa ham qayta yonmaydi');
      expect(car.nitro, 0, reason: 'bosiq tursa yig\'ilmaydi');
    });
    // Zarba paytida ham bosiq tugma "qo'yib yuborilgan" hisoblanmaydi.
    car.applyEffect('hit', 0.3);
    drive(0.5, true, () => expect(car.nitro, 0));

    drive(1, false);
    expect(car.nitro, greaterThan(0.04));
    drive(1 / 60, true);
    expect(car.nitroOn, isTrue, reason: 'qayta bosilganda ishlaydi');
  });

  test('to\'qnashuv mashinalarni ajratadi', () {
    final a = Car()..vx = 100;
    final hit = a.collide(30, 0, 0, 0);
    expect(hit, greaterThan(0));
    expect(a.x, lessThan(0));
    expect(a.vx, lessThan(100));
  });
}
