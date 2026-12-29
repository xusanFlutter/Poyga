import 'dart:math' as math;

import 'car.dart';

/// Bitta zarba: shikast foizi va kuzovning qaysi tomoniga tekkani
/// (mashina burniga nisbatan burchak, radian; musbat — o'ng tomon).
class Crash {
  const Crash(this.damage, this.angle);
  final double damage, angle;
}

/// Mashina zarbalarini shikastga aylantiradi. O'yinchining qurilmasida ham,
/// serverdagi botlar uchun ham bir xil ishlaydi.
class CrashMeter {
  static const _wallFrom = 90.0, _carFrom = 70.0;

  double _wait = 0, _scrape = 0, _scrapeAngle = 0;
  final _out = <Crash>[];

  /// Har fizika qadamidan keyin: devorga urilish va qirilish.
  void afterStep(Car car, double dt) {
    _wait = math.max(0, _wait - dt);
    if (car.wallHit > _wallFrom && _wait == 0) {
      _wait = 0.35;
      _out.add(Crash((car.wallHit - _wallFrom) * 0.045 + 1.5, car.hitAngle));
    }
    if (car.wallTouch && car.speed > 120) {
      _scrape += 3.2 * dt * (car.speed / Car.maxSpeed);
      _scrapeAngle = car.hitAngle;
    }
    if (_scrape > 0.8) {
      _out.add(Crash(_scrape, _scrapeAngle));
      _scrape = 0;
    }
  }

  /// Boshqa mashina bilan to'qnashuv; [hit] — [Car.collide] natijasi.
  void afterCollision(Car car, double hit, double otherMass) {
    if (hit < _carFrom || _wait > 0) return;
    _wait = 0.35;
    final share = 2 * otherMass / (otherMass + car.kind.mass);
    _out.add(Crash((hit - _carFrom) * 0.04 * share + 1.5, car.hitAngle));
  }

  /// To'plangan zarbalarni olib, ro'yxatni bo'shatadi.
  List<Crash> take() {
    if (_out.isEmpty) return const [];
    final r = [..._out];
    _out.clear();
    return r;
  }
}
