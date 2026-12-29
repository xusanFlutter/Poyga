import 'dart:math' as math;

import '../core/arena.dart';
import '../core/car.dart';
import '../core/damage.dart';
import '../core/track.dart';

class PlayerInfo {
  const PlayerInfo(this.id, this.name, this.color, this.bot,
      [this.kind = CarKind.karvon]);

  final int id;
  final String name;
  final int color;
  final bool bot;
  final CarKind kind;
}

/// Boshqa o'yinchining mashinasi. Tarmoqdan kelgan oxirgi holat tezlik bo'yicha
/// oldinga davom ettiriladi, ekrandagi joy esa unga silliq yaqinlashadi.
class RemoteCar {
  RemoteCar(this.info);

  final PlayerInfo info;
  double x = 0, y = 0, angle = 0, vx = 0, vy = 0;
  double progress = 0;
  bool nitroOn = false, sliding = false, airborne = false, fallen = false;
  int? finishMs;

  /// Balandlik, burun qiyaligi va yo'ldan ko'tarilganlik.
  double z = 0, slope = 0, clearance = 0;

  /// Jang holati: serverdan keladi.
  double health = Arena.fullHealth;
  bool shield = false, wind = false, stunned = false, out = false;

  double _tx = 0, _ty = 0, _ta = 0, _tz = 0, _vz = 0, _age = 0;

  void placeOnGrid(Track track, int slot) {
    final (s, lat) = Track.gridSlot(slot);
    final (px, py) = track.pointAt(s, lat);
    progress = s;
    z = _tz = track.heightAt(s);
    slope = track.slopeAt(s);
    _place(px, py, track.angleAt(s));
  }

  void _place(double px, double py, double a) {
    x = _tx = px;
    y = _ty = py;
    angle = _ta = a;
  }

  void onSnapshot(List<dynamic> c) {
    double d(int i) => (c[i] as num).toDouble();
    _tx = d(1);
    _ty = d(2);
    _ta = d(3) / 1000;
    vx = d(4);
    vy = d(5);
    final flags = c[6] as int;
    nitroOn = flags & 1 != 0;
    sliding = flags & 2 != 0;
    airborne = flags & 4 != 0;
    fallen = flags & 8 != 0;
    shield = flags & 16 != 0;
    wind = flags & 32 != 0;
    stunned = flags & 64 != 0;
    out = flags & 128 != 0;
    health = d(12);
    progress = d(7);
    final f = c[8] as int;
    finishMs = f < 0 ? null : f;
    _age = d(9) / 1000;
    _tz = d(10);
    _vz = d(11);
  }

  void tick(double dt, Track track) {
    _age += dt;
    // Aloqa uzilsa mashina cheksiz uchib ketmasin.
    final ahead = math.min(_age, 0.3);
    final px = _tx + vx * ahead, py = _ty + vy * ahead;
    if (_age < 0.3) {
      x += vx * dt;
      y += vy * dt;
    }
    final ex = px - x, ey = py - y;
    if (ex * ex + ey * ey > 250 * 250) {
      x = px;
      y = py;
    } else {
      final k = 1 - math.exp(-12 * dt);
      x += ex * k;
      y += ey * k;
    }
    angle = wrapAngle(angle + wrapAngle(_ta - angle) * (1 - math.exp(-14 * dt)));
    if (track.hilly) _tickHeight(dt, track, ahead);
  }

  void _tickHeight(double dt, Track track, double ahead) {
    final pos = track.locate(x, y, progress);
    final ground = track.heightAt(pos.s);
    if (!airborne && !fallen) {
      // Yerda: balandlik yo'lning o'zidan olinadi, g'ildirak cho'kmaydi.
      final k = clearance > 0 ? 1 - math.exp(-20 * dt) : 1.0;
      z += (ground - z) * k;
      clearance = z - ground > 1 ? z - ground : 0;
      final want = track.slopeAt(pos.s) * math.cos(angle - pos.angle);
      slope += (want - slope) * (1 - math.exp(-14 * dt));
      return;
    }
    final fly = _tz + _vz * ahead - Car.gravity * ahead * ahead / 2;
    z += (fly - z) * (1 - math.exp(-25 * dt));
    if (!fallen) z = math.max(z, track.isVoid(pos.s) ? z : ground);
    clearance = fallen ? 0 : math.max(0, z - ground);
    final want =
        (_vz / math.max(200, math.sqrt(vx * vx + vy * vy))).clamp(-1.2, 1.2);
    slope += (want - slope) * (1 - math.exp(-10 * dt));
  }
}

/// Bitta poyganing mijoz tomoni: o'z mashinamiz va boshqalar.
class RaceSession {
  RaceSession({
    required this.track,
    required this.laps,
    required this.me,
    required List<PlayerInfo> grid,
    required int startInMs,
  })  : raceTime = -startInMs / 1000,
        car = Car(me.kind) {
    for (var i = 0; i < grid.length; i++) {
      if (grid[i].id == me.id) {
        car.placeOnGrid(track, i);
        continue;
      }
      remotes[grid[i].id] = RemoteCar(grid[i])..placeOnGrid(track, i);
    }
  }

  static const _dt = 1 / 120;

  final Track track;
  final int laps;
  final PlayerInfo me;
  final Car car;
  final Map<int, RemoteCar> remotes = {};

  /// Startdan beri o'tgan vaqt, sekund (manfiy — sanoq ketmoqda).
  double raceTime;

  /// Server tasdiqlagan marra vaqti.
  int? finishMs;

  double lapStart = 0;
  double? lastLap, bestLap;
  int lapsDone = 0;

  /// To'qnashuv zarbasi — ekran silkinishi uchun, vaqt bilan so'nadi.
  double shake = 0;

  /// Mening jang holatim.
  double health = Arena.fullHealth;
  bool shield = false;
  List<Power> slots = const [];

  /// Mashinam ishdan chiqdi: poyga men uchun tugadi. [outAt] — qachon.
  bool out = false;
  double outAt = 0;

  final _meter = CrashMeter();

  /// Ko'rinish uchun navbat: kimning kuzovi qayerdan pachoqlandi. Kuchi
  /// `null` bo'lsa, mashina tuzatilgan.
  final List<(int id, double? damage, double angle)> dents = [];

  /// Serverga yuborilishi kerak bo'lgan zarbalar.
  List<Map<String, dynamic>> takeCrashes() => [
        for (final c in _meter.take())
          {
            't': 'crash',
            'd': (c.damage * 100).round() / 100,
            'a': (c.angle * 100).round() / 100,
          },
      ];

  /// Ishdan chiqqach kuzatiladigan mashina: eng oldinda ketayotgani.
  RemoteCar? get watched {
    if (!out || raceTime - outAt < 3.5) return null;
    RemoteCar? best;
    for (final r in remotes.values) {
      if (r.out || r.finishMs != null) continue;
      if (best == null || r.progress > best.progress) best = r;
    }
    return best;
  }

  /// Trassadagi kuchlar (`null` — olingan) va uchayotgan narsalar.
  List<Power?> pickups = const [];
  List<Hazard> hazards = const [];

  /// Ekrandagi oxirgi jang xabari.
  String notice = '';
  bool noticeGood = true;
  double noticeAt = -100;

  /// Menga qarab uchayotgan burgutgacha masofa.
  double? get eagleGap {
    double? best;
    for (final h in hazards) {
      if (h.power != Power.burgut || h.target != me.id) continue;
      final d = wrapDistance(car.progress - h.s, track.length);
      if (best == null || d < best) best = d;
    }
    return best;
  }

  void _say(String text, {required bool good}) {
    notice = text;
    noticeGood = good;
    noticeAt = raceTime;
  }

  String _name(Object? id) => remotes[id]?.info.name ?? 'Raqib';

  void onEvent(Map<String, dynamic> m) {
    final type = m['k'] as String, by = m['by'], id = m['id'] as int;
    final damage = (m['d'] as num? ?? 0).toDouble();
    if (type == 'repair' || type == 'saved') {
      dents.add((id, null, 0));
    } else if (damage > 0) {
      dents.add((id, type == 'out' ? 60 : damage, (m['a'] as num).toDouble()));
    }
    if (dents.length > 200) dents.removeRange(0, 100);
    if (m['id'] == me.id) {
      if (!finished) car.applyEffect(type, (m['s'] as num).toDouble());
      switch (type) {
        case 'hit':
          shake = 1;
          _say('${_name(by)} sizga tekkizdi', good: false);
        case 'saved':
          shake = 1;
          _say('Usta mashinani qutqardi!', good: true);
        case 'out':
          shake = 1;
          out = true;
          outAt = raceTime;
        case 'drag':
          _say('${_name(by)} arqon tashladi', good: false);
        case 'block':
          _say('Gumbaz saqlab qoldi', good: true);
        case 'reflect':
          _say('Zarba qaytarildi!', good: true);
        case 'dodge':
          _say('Burgut adashdi!', good: true);
      }
    } else if (type == 'out') {
      _say('${_name(id)} ishdan chiqdi', good: by == me.id);
    } else if (by == me.id) {
      final who = _name(m['id']);
      switch (type) {
        case 'hit':
          _say('$who: tegdi', good: true);
        case 'saved':
          _say('$who: Usta qutqardi', good: false);
        case 'drag':
          _say('$who arqonga ilindi', good: true);
        case 'block':
          _say('$who himoyalandi', good: false);
        case 'reflect':
          _say('Burgut sizga qaytdi!', good: false);
        case 'dodge':
          _say('$who qochib qoldi', good: false);
      }
    }
  }

  double _acc = 0;
  final _autopilot = BotDriver(skill: 0.9, lane: 0);

  bool get started => raceTime >= 0;
  bool get finished => finishMs != null || lapsDone >= laps;
  int get lap => (lapsDone + 1).clamp(1, laps);
  bool get wrongWay =>
      started &&
      !finished &&
      !car.airborne &&
      !car.fallen &&
      car.speed > 80 &&
      math.cos(math.atan2(car.vy, car.vx) - track.angleAt(car.progress)) < -0.3;

  int get position {
    var p = 1;
    for (final r in remotes.values) {
      if (r.out != out) {
        if (out) p++;
        continue;
      }
      final mine = finishMs, other = r.finishMs;
      if (other != null) {
        if (mine == null || other < mine) p++;
      } else if (mine == null && r.progress > car.progress) {
        p++;
      }
    }
    return p;
  }

  void onSnapshot(Map<String, dynamic> m) {
    for (final c in m['cars'] as List) {
      final id = c[0] as int;
      if (id == me.id) {
        final f = c[8] as int;
        finishMs = f < 0 ? null : f;
        shield = (c[6] as int) & 16 != 0;
        final next = (c[12] as num).toDouble();
        if (next < 50 && health >= 50) {
          _say('Mashina tutayapti: Usta oling!', good: false);
        }
        health = next;
        slots = [for (final p in c[13] as List) Power.values[p as int]];
      } else {
        remotes[id]?.onSnapshot(c as List);
      }
    }
    if (m['p'] case final List<dynamic> p) {
      pickups = [
        for (final k in p) (k as int) < 0 ? null : Power.values[k],
      ];
    }
    if (m['h'] case final List<dynamic> list) {
      hazards = [
        for (final h in list)
          Hazard(h[0] as int, Power.values[h[1] as int], h[2] as int, 0,
              target: h[3] as int,
              s: (h[4] as num).toDouble(),
              lateral: (h[5] as num).toDouble()),
      ];
    }
  }

  void tick(double dt, CarInput input) {
    // Soat haqiqiy vaqt bilan yuradi: kadr uzoq cho'zilsa ham start serverdagi
    // bilan bir paytda bo'ladi. Fizika esa katta sakrashdan himoyalangan.
    raceTime += dt;
    dt = math.min(dt, 0.25);
    shake *= math.exp(-7 * dt);
    if (!started) return;
    for (final r in remotes.values) {
      r.tick(dt, track);
    }
    for (final h in hazards) {
      // Snapshotlar orasida burgut silliq uchadi.
      if (h.power == Power.burgut) {
        final to = h.target == me.id ? car.progress : remotes[h.target]?.progress;
        final gap = to == null ? 0.0 : wrapDistance(to - h.s, track.length);
        h.s += math.min(Arena.eagleSpeed * dt, math.max(0, gap));
      } else if (Arena.inStorm(track, h, me.id, car.progress) &&
          !finished) {
        car.dust = 0.25;
      }
    }
    _acc += dt;
    while (_acc >= _dt) {
      _acc -= _dt;
      car.step(
          track,
          finished && !out
              ? _autopilot.drive(car, track, maxSpeed: 320)
              : input,
          _dt);
      if (!finished && !out) _meter.afterStep(car, _dt);
      if (car.wallHit > 60) shake = math.max(shake, car.wallHit / 400);
      if (car.landHit > 90) shake = math.max(shake, car.landHit / 420);
      for (final r in remotes.values) {
        if (r.fallen || r.out || out) continue;
        final hit = car.collide(
            r.x, r.y, r.vx, r.vy, r.z, r.info.kind.mass);
        if (!finished) _meter.afterCollision(car, hit, r.info.kind.mass);
        if (hit > 40) shake = math.max(shake, hit / 350);
      }
    }
    shake = math.min(shake, 1);
    if (!finished && !out && car.progress >= track.length * (lapsDone + 1)) {
      lapsDone++;
      final t = raceTime - lapStart;
      lapStart = raceTime;
      lastLap = t;
      bestLap = math.min(bestLap ?? t, t);
    }
  }

  Map<String, dynamic> stateMessage() {
    double r(double v) => (v * 10).round() / 10;
    return {
      't': 'state',
      'x': r(car.x),
      'y': r(car.y),
      'a': (car.angle * 1000).round() / 1000,
      'vx': r(car.vx),
      'vy': r(car.vy),
      'z': r(car.z),
      'vz': r(car.vz),
      'j': car.airborne,
      'f': car.fallen,
      'n': car.nitroOn,
      'd': car.sliding,
    };
  }
}
