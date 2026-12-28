import 'dart:math' as math;

import 'track.dart';

class CarInput {
  const CarInput({
    this.throttle = 0,
    this.brake = 0,
    this.steer = 0,
    this.drift = false,
    this.nitro = false,
  });

  final double throttle, brake, steer;
  final bool drift, nitro;
}

/// Mashina fizikasi: tezlik oldinga va yon tomonga ajratiladi, yon qismi
/// g'ildirak tishlashi (grip) bilan so'nadi — drift shundan hosil bo'ladi.
class Car {
  static const maxSpeed = 620.0;
  static const nitroSpeed = 800.0;
  static const radius = 20.0;

  double x = 0, y = 0, angle = 0, vx = 0, vy = 0;

  /// Bosib o'tilgan umumiy masofa (aylanalar qo'shilib boradi).
  double progress = 0;
  double lateral = 0;
  double nitro = 0.5;
  bool nitroOn = false, sliding = false;

  /// Oxirgi qadamdagi devor zarbasi kuchi (effektlar uchun).
  double wallHit = 0;

  double get speed => math.sqrt(vx * vx + vy * vy);

  void placeOnGrid(Track track, int slot) {
    final (s, lat) = Track.gridSlot(slot);
    placeAt(track, s, lat);
    nitro = 0.5;
  }

  void placeAt(Track track, double s, double lat) {
    final p = track.pointAt(s, lat);
    x = p.$1;
    y = p.$2;
    angle = track.angleAt(s);
    vx = vy = 0;
    progress = s;
    lateral = lat;
    nitroOn = sliding = false;
  }

  void step(Track track, CarInput input, double dt) {
    final c = math.cos(angle), s = math.sin(angle);
    var vf = vx * c + vy * s;
    var vr = -vx * s + vy * c;

    final grass = lateral.abs() > Track.roadHalf;

    nitroOn = input.nitro && nitro > 0 && input.throttle > 0;
    if (nitroOn) {
      nitro = math.max(0, nitro - 0.45 * dt);
    } else {
      final driftBonus = sliding && vf > 200 ? 0.22 : 0.0;
      nitro = math.min(1, nitro + (0.05 + driftBonus) * dt);
    }

    var top = nitroOn ? nitroSpeed : maxSpeed;
    if (grass) top *= 0.5;

    final accel = nitroOn ? 720.0 : 430.0;
    if (vf < top) {
      vf += input.throttle * accel * (1 - math.max(0, vf) / top) * dt * 1.6;
    } else {
      vf += (top - vf) * (1 - math.exp(-(grass ? 3.0 : 1.2) * dt));
    }
    if (input.brake > 0) {
      if (vf > 0) {
        vf = math.max(0, vf - 900 * input.brake * dt);
      } else {
        vf = math.max(-180, vf - 300 * input.brake * dt);
      }
    }
    // Dumalash qarshiligi.
    vf *= math.exp(-(input.throttle > 0 ? 0.05 : 0.55) * dt);

    final ratio = (vf.abs() / maxSpeed).clamp(0.0, 1.0);
    final turn = (vf / 130).clamp(-1.0, 1.0) *
        (1 - 0.35 * ratio) *
        (input.drift ? 3.6 : 2.7);
    angle = wrapAngle(angle + input.steer.clamp(-1.0, 1.0) * turn * dt);

    final grip = input.drift ? 1.9 : (grass ? 3.0 : 7.0);
    // Burilishdan keyin tezlikni yangi yo'nalishga nisbatan qayta ajratamiz.
    final wx = vf * c - vr * s, wy = vf * s + vr * c;
    final c2 = math.cos(angle), s2 = math.sin(angle);
    vf = wx * c2 + wy * s2;
    vr = (-wx * s2 + wy * c2) * math.exp(-grip * dt);
    sliding = vr.abs() > 70;

    vx = vf * c2 - vr * s2;
    vy = vf * s2 + vr * c2;
    x += vx * dt;
    y += vy * dt;

    _followTrack(track, dt);
  }

  void _followTrack(Track track, double dt) {
    final pos = track.locate(x, y, progress);
    progress += wrapDistance(pos.s - progress, track.length);
    lateral = pos.lateral;
    wallHit = 0;

    const limit = Track.wallHalf - 16;
    if (lateral.abs() <= limit) return;

    // Devor: ichkariga qaytaramiz va tashqariga yo'nalgan tezlikni so'ndiramiz.
    final side = lateral.sign;
    final nx = -math.sin(pos.angle) * side, ny = math.cos(pos.angle) * side;
    final over = lateral.abs() - limit;
    x -= nx * over;
    y -= ny * over;
    lateral = limit * side;
    final out = vx * nx + vy * ny;
    if (out > 0) {
      vx -= nx * out * 1.3;
      vy -= ny * out * 1.3;
      wallHit = out;
    }
    final scrub = math.exp(-0.8 * dt);
    vx *= scrub;
    vy *= scrub;
    // Burnini yo'l bo'ylab burib, devorga tiqilib qolishdan saqlaymiz.
    final diff = wrapAngle(pos.angle - angle);
    if (diff.abs() < 2.4) angle = wrapAngle(angle + diff * 3 * dt);
  }

  /// Boshqa mashina bilan to'qnashuv. Har bir tomon faqat o'z yarmini
  /// hisoblaydi. Zarba kuchini qaytaradi (0 — tegish yo'q).
  double collide(double ox, double oy, double ovx, double ovy) {
    var dx = x - ox, dy = y - oy;
    var d = math.sqrt(dx * dx + dy * dy);
    if (d >= radius * 2) return 0;
    if (d < 0.01) {
      dx = 1;
      dy = 0;
      d = 1;
    }
    final nx = dx / d, ny = dy / d;
    final push = (radius * 2 - d) / 2;
    x += nx * push;
    y += ny * push;
    final rel = (vx - ovx) * nx + (vy - ovy) * ny;
    if (rel >= 0) return 0.01;
    vx -= nx * rel * 0.65;
    vy -= ny * rel * 0.65;
    return -rel;
  }
}

/// Farqni eng qisqa yo'l bo'yicha [-length/2, length/2) oralig'iga keltiradi.
double wrapDistance(double d, double length) =>
    (d + length / 2) % length - length / 2;

/// Kompyuter haydovchisi. Marradan o'tgan o'yinchi uchun avtopilot ham shu.
class BotDriver {
  BotDriver({required this.skill, required this.lane});

  /// 0.8 (sust) .. 1.0 (kuchli).
  final double skill;
  final double lane;

  CarInput drive(Car car, Track track, {double maxSpeed = 10000}) {
    final v = car.speed;
    final wander = math.sin(car.progress / 700 + lane) * 14;
    final (tx, ty) =
        track.pointAt(car.progress + 90 + v * 0.26, lane + wander);
    final diff =
        wrapAngle(math.atan2(ty - car.y, tx - car.x) - car.angle);
    final k = track.maxCurvature(
        car.progress + 20, car.progress + 120 + v * 0.75);
    final safe =
        math.min(maxSpeed, math.max(210.0, 1.75 * skill / math.max(k, 1e-4)));
    return CarInput(
      throttle: v < safe ? skill : 0,
      brake: v > safe + 50 ? 0.8 : 0,
      steer: (diff * 3).clamp(-1.0, 1.0),
      nitro: car.nitro > 0.35 && safe > 1200 && v > 300,
    );
  }
}
