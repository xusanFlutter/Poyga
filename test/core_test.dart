import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/car.dart';
import 'package:poyga/core/track.dart';

void main() {
  for (final track in Track.all) {
    group(track.name, () {
      test('geometriya: burilishlar keng, qismlar bir-biriga tegmaydi', () {
        final maxK = track.maxCurvature(0, track.length);
        expect(1 / maxK, greaterThan(Track.wallHalf + 10),
            reason: 'burilish radiusi devordan katta bo\'lishi kerak');
        final arc = 3.5 * Track.wallHalf;
        for (var i = 0; i < track.count; i++) {
          for (var j = i + 1; j < track.count; j++) {
            final along =
                wrapDistance((j - i) * track.spacing, track.length).abs();
            if (along < arc) continue;
            final d = math.sqrt(math.pow(track.xs[i] - track.xs[j], 2) +
                math.pow(track.ys[i] - track.ys[j], 2));
            expect(d, greaterThan(2 * Track.wallHalf + 14),
                reason: 'nuqtalar $i va $j juda yaqin');
          }
        }
      });

      test('bot uch aylanani bosib o\'tadi', () {
        final car = Car()..placeOnGrid(track, 0);
        final bot = BotDriver(skill: 0.95, lane: 0);
        var t = 0.0, grass = 0;
        while (car.progress < track.length * 3 && t < 240) {
          car.step(track, bot.drive(car, track), 1 / 60);
          if (car.lateral.abs() > Track.roadHalf) grass++;
          t += 1 / 60;
        }
        printOnFailure('vaqt $t');
        expect(car.progress, greaterThanOrEqualTo(track.length * 3));
        expect(t / 3, inInclusiveRange(10, 45));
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

  test('to\'qnashuv mashinalarni ajratadi', () {
    final a = Car()..vx = 100;
    final hit = a.collide(30, 0, 0, 0);
    expect(hit, greaterThan(0));
    expect(a.x, lessThan(0));
    expect(a.vx, lessThan(100));
  });
}
