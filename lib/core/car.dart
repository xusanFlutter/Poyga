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

/// Mashina sinflari. Har birining kuchli va zaif tomoni bor: aylana vaqti
/// yaqin, lekin haydash uslubi har xil.
enum CarKind {
  karvon('Karvon', "Muvozanatli: hamma joyda ishonchli"),
  lochin('Lochin', "Chaqqon: burilishda kuchli, zarbaga nozik",
      maxSpeed: 602, nitroSpeed: 780, accel: 1.08, turn: 1.05, grip: 8.4,
      offroad: 0.42, mass: 0.65),
  arxar('Arxar', "Yo'ltanlamas: chekkada va sakrashda kuchli",
      maxSpeed: 610, nitroSpeed: 780, accel: 1.04, grip: 6.8,
      offroad: 0.82, offroadGrip: 5.6, mass: 1.15, airSteer: 1.5,
      landing: 1),
  qorgon("Qo'rg'on", "Og'ir: tezligi baland, raqibni surib yuboradi",
      maxSpeed: 645, nitroSpeed: 810, accel: 0.82, turn: 0.98, grip: 6.4,
      mass: 1.8);

  const CarKind(this.title, this.about,
      {this.maxSpeed = 620,
      this.nitroSpeed = 800,
      this.accel = 1,
      this.turn = 1,
      this.grip = 7,
      this.offroad = 0.5,
      this.offroadGrip = 3,
      this.mass = 1,
      this.airSteer = 0.7,
      this.landing = 0.92});

  final String title, about;
  final double maxSpeed, nitroSpeed, accel, turn, grip, mass;

  /// Asfaltdan tashqaridagi tezlik ulushi va g'ildirak tishlashi.
  final double offroad, offroadGrip;

  /// Havoda burilish va qattiq qo'nishda saqlanadigan tezlik ulushi.
  final double airSteer, landing;

  static CarKind byName(Object? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => karvon);
}

/// Mashina fizikasi: tezlik oldinga va yon tomonga ajratiladi, yon qismi
/// g'ildirak tishlashi (grip) bilan so'nadi — drift shundan hosil bo'ladi.
class Car {
  Car([this.kind = CarKind.karvon]);

  CarKind kind;

  static const maxSpeed = 620.0;

  /// Hamma sinflar ichida eng katta tezlik.
  static const nitroSpeed = 810.0;
  static const radius = 20.0;

  /// Arkada tortishishi: haqiqiysidan kuchliroq, sakrash cho'zilib ketmaydi.
  static const gravity = 270.0;

  /// Jarga tushgandan keyin yo'lga qaytguncha o'tadigan vaqt.
  static const fallSeconds = 2.0;

  double x = 0, y = 0, angle = 0, vx = 0, vy = 0;

  /// Bosib o'tilgan umumiy masofa (aylanalar qo'shilib boradi).
  double progress = 0;
  double lateral = 0;
  double nitro = 0.5;
  bool nitroOn = false, sliding = false;

  /// Nitro oxirigacha sarflandi: tugma qo'yib yuborilmaguncha qayta yonmaydi.
  bool _nitroSpent = false;

  /// Balandlik va vertikal tezlik; [slope] — mashina burni bo'ylab qiyalik.
  double z = 0, vz = 0, slope = 0;

  /// Ostidagi yo'ldan balandligi.
  double clearance = 0;
  bool airborne = false;

  /// Jarga tushmoqda: yo'lga qaytishgacha qolgan vaqt.
  double fall = 0;
  bool get fallen => fall > 0;

  /// Kuchlar ta'siri: qolgan vaqt, sekund.
  double wind = 0, stun = 0, drag = 0, pull = 0, dust = 0;

  void clearEffects() => wind = stun = drag = pull = dust = 0;

  /// Serverdan kelgan hodisa ([type]) ta'sirini boshlaydi.
  void applyEffect(String type, double seconds) {
    switch (type) {
      case 'wind':
        wind = seconds;
      case 'out':
        dead = true;
        clearEffects();
      case 'hit' || 'saved':
        stun = seconds;
        wind = pull = 0;
        final keep = type == 'hit' ? 0.5 : 0.35;
        vx *= keep;
        vy *= keep;
      case 'drag' || 'repair':
        drag = seconds;
      case 'pull':
        pull = seconds;
      case 'release':
        drag = pull = 0;
    }
  }

  void _tickEffects(double dt) {
    wind = math.max(0, wind - dt);
    stun = math.max(0, stun - dt);
    drag = math.max(0, drag - dt);
    pull = math.max(0, pull - dt);
    dust = math.max(0, dust - dt);
  }

  /// Oxirgi qadamda yerga urilish kuchi.
  double landHit = 0;

  /// Oxirgi qadamdagi devor zarbasi kuchi (effektlar uchun).
  double wallHit = 0;

  /// Hozir devorga tegib turibdimi va zarba kuzovning qaysi tomoniga tekkani
  /// (burunga nisbatan burchak).
  bool wallTouch = false;
  double hitAngle = 0;

  /// Ishdan chiqqan: boshqarib bo'lmaydi, sekin to'xtaydi.
  bool dead = false;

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
    nitroOn = sliding = airborne = false;
    z = track.heightAt(s);
    slope = track.slopeAt(s);
    vz = fall = clearance = 0;
  }

  void step(Track track, CarInput input, double dt) {
    landHit = wallHit = 0;
    wallTouch = false;
    _tickEffects(dt);
    // Tugma holati zarba yoki sakrash paytida ham kuzatiladi.
    final nitroHeld = input.nitro;
    if (!nitroHeld) _nitroSpent = false;
    if (stun > 0 || dead) input = const CarInput();
    if (fallen) return _fallStep(track, dt);
    if (airborne) return _airStep(track, input, dt);
    final c = math.cos(angle), s = math.sin(angle);
    var vf = vx * c + vy * s;
    var vr = -vx * s + vy * c;

    final grass = lateral.abs() > track.halfAt(progress);

    nitroOn =
        input.nitro && !_nitroSpent && nitro > 0 && input.throttle > 0;
    if (nitroOn) {
      nitro = math.max(0, nitro - 0.45 * dt);
      if (nitro == 0) _nitroSpent = true;
    } else if (!nitroHeld) {
      // Faqat tugma bosilmagan paytda yig'iladi.
      final driftBonus = sliding && vf > 200 ? 0.22 : 0.0;
      nitro = math.min(1, nitro + (0.05 + driftBonus) * dt);
    }

    final boosted = nitroOn || wind > 0 || pull > 0;
    var top = boosted ? kind.nitroSpeed : kind.maxSpeed;
    if (wind > 0) top *= 1.04;
    if (drag > 0) top *= 0.62;
    if (grass) top *= kind.offroad;

    final accel = (boosted ? 720.0 : 430.0) * kind.accel;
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
    // Tepalikka sekinroq, pastga tezroq.
    vf -= gravity * 0.5 * slope * dt;
    if (stun > 0) vf *= math.exp(-0.9 * dt);
    if (dead) vf *= math.exp(-1.6 * dt);
    // Dumalash qarshiligi.
    vf *= math.exp(-(input.throttle > 0 ? 0.05 : 0.55) * dt);

    final ratio = (vf.abs() / maxSpeed).clamp(0.0, 1.0);
    final turn = (vf / 130).clamp(-1.0, 1.0) *
        (1 - 0.35 * ratio) *
        (input.drift ? 3.6 : 2.7) *
        kind.turn;
    angle = wrapAngle(angle + input.steer.clamp(-1.0, 1.0) * turn * dt);

    var grip = input.drift
        ? 1.9
        : (grass ? kind.offroadGrip : kind.grip);
    if (dust > 0) grip *= 0.42;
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
    if (!fallen) _followGround(track, dt);
  }

  /// Havoda: tezlik saqlanadi, burunni ozgina burish mumkin.
  void _airStep(Track track, CarInput input, double dt) {
    nitroOn = sliding = false;
    angle = wrapAngle(angle + input.steer.clamp(-1.0, 1.0) * kind.airSteer * dt);
    x += vx * dt;
    y += vy * dt;
    // Shamol mashinani havoda ushlab turadi.
    vz -= gravity * (wind > 0 ? 0.62 : 1) * dt;
    z += vz * dt;
    _followTrack(track, dt);
    if (fallen) return;

    final ground = track.heightAt(progress);
    clearance = math.max(0, z - ground);
    slope = vz / math.max(speed, 200);
    if (track.isVoid(progress)) {
      if (z < ground - 12) _startFall();
      return;
    }
    if (z > ground) return;
    // Narigi qirg'oqqa yetmay, uning devoriga urildi.
    if (ground - z > 14 + vz.abs() * dt) return _startFall();
    final rate = _groundRate(track);
    landHit = rate - vz;
    if (landHit > 260) {
      vx *= kind.landing;
      vy *= kind.landing;
    }
    airborne = false;
    z = ground;
    vz = rate;
    clearance = 0;
    _tilt(track);
  }

  void _startFall() {
    fall = fallSeconds;
    airborne = nitroOn = sliding = false;
    clearance = 0;
  }

  void _fallStep(Track track, double dt) {
    fall -= dt;
    final drag = math.exp(-1.6 * dt);
    vx *= drag;
    vy *= drag;
    x += vx * dt;
    y += vy * dt;
    vz -= gravity * dt;
    z += vz * dt;
    slope = math.max(-1.2, slope - 0.8 * dt);
    if (fall > 0) return;
    // Jarning narigi tomoniga qaytadi, aks holda o'yinchi tiqilib qolardi.
    final from = progress;
    final s = track.isVoid(from) ? track.afterGap(from) + 60 : from;
    placeAt(track, s, 0);
    clearEffects();
    final speed = dead ? 0.0 : 200.0;
    vx = math.cos(angle) * speed;
    vy = math.sin(angle) * speed;
  }

  /// Yerda turgan mashina uchun balandlikning o'zgarish tezligi.
  double _groundRate(Track track) {
    final a = track.angleAt(progress);
    return track.slopeAt(progress) * (vx * math.cos(a) + vy * math.sin(a));
  }

  void _tilt(Track track) => slope =
      track.slopeAt(progress) * math.cos(angle - track.angleAt(progress));

  void _followGround(Track track, double dt) {
    if (!track.hilly) return;
    if (track.isVoid(progress)) {
      airborne = true;
      return;
    }
    final ground = track.heightAt(progress), rate = _groundRate(track);
    // Yo'l mashina tushib ulgurganidan tezroq pastlasa, g'ildirak uziladi.
    if (z + vz * dt - ground > 3 || vz - rate > gravity * 2 * dt) {
      airborne = true;
      return;
    }
    z = ground;
    vz = rate;
    _tilt(track);
  }

  void _followTrack(Track track, double dt) {
    final pos = track.locate(x, y, progress);
    progress += wrapDistance(pos.s - progress, track.length);
    lateral = pos.lateral;

    final wall = track.halfAt(progress) + Track.shoulder;
    final limit = wall - 16;
    if (lateral.abs() <= limit) return;
    if (track.isCliff(progress, lateral)) {
      if (lateral.abs() > wall + 6) _startFall();
      return;
    }

    // Devor: ichkariga qaytaramiz va tashqariga yo'nalgan tezlikni so'ndiramiz.
    final side = lateral.sign;
    final nx = -math.sin(pos.angle) * side, ny = math.cos(pos.angle) * side;
    final over = lateral.abs() - limit;
    x -= nx * over;
    y -= ny * over;
    lateral = limit * side;
    wallTouch = true;
    hitAngle = wrapAngle(math.atan2(ny, nx) - angle);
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
  /// hisoblaydi: og'irroq mashina kamroq suriladi. Zarba kuchini qaytaradi (0 — tegish yo'q).
  double collide(double ox, double oy, double ovx, double ovy,
      [double oz = 0, double otherMass = 1]) {
    if (fallen || (z - oz).abs() > 16) return 0;
    var dx = x - ox, dy = y - oy;
    var d = math.sqrt(dx * dx + dy * dy);
    if (d >= radius * 2) return 0;
    if (d < 0.01) {
      dx = 1;
      dy = 0;
      d = 1;
    }
    final nx = dx / d, ny = dy / d;
    final share = otherMass / (otherMass + kind.mass);
    final push = (radius * 2 - d) * share;
    x += nx * push;
    y += ny * push;
    final rel = (vx - ovx) * nx + (vy - ovy) * ny;
    if (rel >= 0) return 0.01;
    hitAngle = wrapAngle(math.atan2(-ny, -nx) - angle);
    vx -= nx * rel * 1.3 * share;
    vy -= ny * rel * 1.3 * share;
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

  /// Jardan zaxira bilan o'tish uchun yetarli tezlik.
  static const jumpSpeed = 480.0;

  CarInput drive(Car car, Track track, {double maxSpeed = 10000}) {
    final v = car.speed;
    // Jar oldida o'rtaga intiladi va tik chiqadi: chetdan uchish xavfli.
    final jump = track.gapAhead(car.progress, 900);
    final wander = jump ? 0.0 : math.sin(car.progress / 700 + lane) * 14;
    final (tx, ty) = track.pointAt(
        car.progress + 90 + v * 0.26, jump ? lane * 0.5 : lane + wander);
    final diff =
        wrapAngle(math.atan2(ty - car.y, tx - car.x) - car.angle);
    final k = track.maxCurvature(
        car.progress + 20, car.progress + 120 + v * 0.75);
    // Jar oldida sekinlash mumkin emas: tezlik yetmasa, sakrab o'tolmaydi.
    final safe = jump
        ? 10000.0
        : math.min(
            maxSpeed, math.max(
                210.0, 1.75 * skill * car.kind.turn / math.max(k, 1e-4)));
    return CarInput(
      throttle: v < safe ? skill : 0,
      brake: v > safe + 50 ? 0.8 : 0,
      steer: (diff * 3).clamp(-1.0, 1.0),
      nitro: jump
          ? v < jumpSpeed && car.nitro > 0.05
          : car.nitro > 0.35 && safe > 1200 && v > 300,
    );
  }
}
