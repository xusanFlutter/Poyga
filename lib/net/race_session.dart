import 'dart:math' as math;

import '../core/car.dart';
import '../core/track.dart';

class PlayerInfo {
  const PlayerInfo(this.id, this.name, this.color, this.bot);

  final int id;
  final String name;
  final int color;
  final bool bot;
}

/// Boshqa o'yinchining mashinasi. Tarmoqdan kelgan oxirgi holat tezlik bo'yicha
/// oldinga davom ettiriladi, ekrandagi joy esa unga silliq yaqinlashadi.
class RemoteCar {
  RemoteCar(this.info);

  final PlayerInfo info;
  double x = 0, y = 0, angle = 0, vx = 0, vy = 0;
  double progress = 0;
  bool nitroOn = false, sliding = false;
  int? finishMs;

  double _tx = 0, _ty = 0, _ta = 0, _age = 0;

  void place(double px, double py, double a) {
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
    progress = d(7);
    final f = c[8] as int;
    finishMs = f < 0 ? null : f;
    _age = d(9) / 1000;
  }

  void tick(double dt) {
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
  }) : raceTime = -startInMs / 1000 {
    for (var i = 0; i < grid.length; i++) {
      if (grid[i].id == me.id) {
        car.placeOnGrid(track, i);
        continue;
      }
      final (s, lat) = Track.gridSlot(i);
      final (px, py) = track.pointAt(s, lat);
      remotes[grid[i].id] = RemoteCar(grid[i])
        ..place(px, py, track.angleAt(s))
        ..progress = s;
    }
  }

  static const _dt = 1 / 120;

  final Track track;
  final int laps;
  final PlayerInfo me;
  final Car car = Car();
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

  double _acc = 0;
  final _autopilot = BotDriver(skill: 0.9, lane: 0);

  bool get started => raceTime >= 0;
  bool get finished => finishMs != null || lapsDone >= laps;
  int get lap => (lapsDone + 1).clamp(1, laps);
  bool get wrongWay =>
      started &&
      !finished &&
      car.speed > 80 &&
      math.cos(math.atan2(car.vy, car.vx) - track.angleAt(car.progress)) < -0.3;

  int get position {
    var p = 1;
    for (final r in remotes.values) {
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
      } else {
        remotes[id]?.onSnapshot(c as List);
      }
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
      r.tick(dt);
    }
    _acc += dt;
    while (_acc >= _dt) {
      _acc -= _dt;
      car.step(
          track,
          finished ? _autopilot.drive(car, track, maxSpeed: 320) : input,
          _dt);
      if (car.wallHit > 60) shake = math.max(shake, car.wallHit / 400);
      for (final r in remotes.values) {
        final hit = car.collide(r.x, r.y, r.vx, r.vy);
        if (hit > 40) shake = math.max(shake, hit / 350);
      }
    }
    shake = math.min(shake, 1);
    if (!finished && car.progress >= track.length * (lapsDone + 1)) {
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
      'n': car.nitroOn,
      'd': car.sliding,
    };
  }
}
