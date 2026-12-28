import 'dart:math' as math;

/// Yo'l geometriyasi. Bu fayl sof Dart: server ham, ilova ham ishlatadi.
enum TrackTheme { steppe, mountain, night }

class TrackPos {
  const TrackPos(this.s, this.lateral, this.angle);

  /// Markaziy chiziq bo'ylab masofa, `[0, length)`.
  final double s;

  /// Markazdan chetlanish (musbat — harakat yo'nalishiga nisbatan o'ngda).
  final double lateral;

  /// Shu nuqtadagi yo'l yo'nalishi, radian.
  final double angle;
}

class Track {
  Track._(this.id, this.name, this.theme, List<(double, double)> control) {
    _build(control);
  }

  /// Asfaltning yarim kengligi.
  static const roadHalf = 78.0;

  /// Markazdan devorgacha masofa.
  static const wallHalf = 122.0;

  final String id;
  final String name;
  final TrackTheme theme;

  late final List<double> xs, ys, angles, curvature;
  late final double length, spacing;

  int get count => xs.length;

  static final List<Track> all = [
    Track._('samarqand', 'Samarqand halqasi', TrackTheme.steppe, const [
      (1700, 420), (2500, 520), (3150, 900), (3250, 1550),
      (2750, 2000), (2150, 1750), (1600, 1650), (1150, 2050), (550, 1850),
      (330, 1150), (900, 500),
    ]),
    Track._('chimyon', 'Chimyon serpantini', TrackTheme.mountain, const [
      (1450, 380), (2050, 700), (2650, 420), (3400, 520),
      (3750, 1100), (3350, 1600), (2650, 1420), (2050, 1650), (2250, 2250),
      (1850, 2750), (1150, 2600), (1050, 1950), (620, 1500), (330, 950),
      (700, 450),
    ]),
    Track._('toshkent', 'Toshkent tuni', TrackTheme.night, const [
      (1700, 400), (2600, 400), (3500, 450), (3850, 950),
      (3500, 1420), (2800, 1350), (2250, 1550), (2350, 2100), (3000, 2250),
      (3250, 2750), (2800, 3150), (1900, 3100), (1050, 3100), (480, 2750),
      (450, 2000), (820, 1480), (420, 920), (800, 400),
    ]),
  ];

  static Track byId(String id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);

  void _build(List<(double, double)> c) {
    // Yopiq Catmull-Rom egri chizig'i, keyin teng masofali nuqtalarga bo'lamiz.
    final dx = <double>[], dy = <double>[];
    const steps = 60;
    for (var i = 0; i < c.length; i++) {
      final p0 = c[(i - 1 + c.length) % c.length];
      final p1 = c[i];
      final p2 = c[(i + 1) % c.length];
      final p3 = c[(i + 2) % c.length];
      for (var k = 0; k < steps; k++) {
        final t = k / steps;
        double f(double a, double b, double c, double d) =>
            0.5 *
            (2 * b +
                (c - a) * t +
                (2 * a - 5 * b + 4 * c - d) * t * t +
                (3 * b - a - 3 * c + d) * t * t * t);
        dx.add(f(p0.$1, p1.$1, p2.$1, p3.$1));
        dy.add(f(p0.$2, p1.$2, p2.$2, p3.$2));
      }
    }
    final cum = <double>[0];
    for (var i = 0; i < dx.length; i++) {
      final j = (i + 1) % dx.length;
      cum.add(cum.last + _hypot(dx[j] - dx[i], dy[j] - dy[i]));
    }
    length = cum.last;
    final n = (length / 20).round();
    spacing = length / n;
    xs = List.filled(n, 0);
    ys = List.filled(n, 0);
    var seg = 0;
    for (var i = 0; i < n; i++) {
      final target = i * spacing;
      while (cum[seg + 1] < target) {
        seg++;
      }
      final t = (target - cum[seg]) / (cum[seg + 1] - cum[seg]);
      final j = (seg + 1) % dx.length;
      xs[i] = dx[seg] + (dx[j] - dx[seg]) * t;
      ys[i] = dy[seg] + (dy[j] - dy[seg]) * t;
    }
    angles = List.generate(n, (i) {
      final a = (i - 1 + n) % n, b = (i + 1) % n;
      return math.atan2(ys[b] - ys[a], xs[b] - xs[a]);
    });
    curvature = List.generate(n, (i) {
      const w = 3;
      return wrapAngle(angles[(i + w) % n] - angles[(i - w + n) % n]) /
          (2 * w * spacing);
    });
  }

  /// [hintS] atrofidagi [window] masofada eng yaqin nuqtani topadi. Mahalliy
  /// qidiruv yo'lning yonma-yon qismlariga "sakrab" o'tishni oldini oladi.
  TrackPos locate(double x, double y, double hintS, {double window = 200}) {
    final n = count;
    final center = (hintS / spacing).round();
    final w = math.min((window / spacing).ceil(), n ~/ 2);
    var best = 0;
    var bestD = double.infinity;
    for (var k = -w; k <= w; k++) {
      final i = (center + k) % n;
      final ex = x - xs[i], ey = y - ys[i];
      final d = ex * ex + ey * ey;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    final a = angles[best];
    final ex = x - xs[best], ey = y - ys[best];
    final along = (ex * math.cos(a) + ey * math.sin(a))
        .clamp(-spacing / 2, spacing / 2);
    return TrackPos(
      (best * spacing + along) % length,
      -ex * math.sin(a) + ey * math.cos(a),
      a,
    );
  }

  /// Yo'ldagi (s, lateral) nuqtaning dunyo koordinatalari.
  (double, double) pointAt(double s, [double lateral = 0]) {
    final f = (s % length) / spacing;
    final i = f.floor() % count, j = (i + 1) % count;
    final t = f - f.floor();
    final a = angles[i] + wrapAngle(angles[j] - angles[i]) * t;
    return (
      xs[i] + (xs[j] - xs[i]) * t - math.sin(a) * lateral,
      ys[i] + (ys[j] - ys[i]) * t + math.cos(a) * lateral,
    );
  }

  double angleAt(double s) => angles[((s % length) / spacing).floor() % count];

  /// [from]..[to] oralig'idagi eng katta egrilik (mutlaq qiymatda).
  double maxCurvature(double from, double to) {
    var m = 0.0;
    for (var s = from; s <= to; s += spacing) {
      final c = curvature[((s % length) / spacing).floor() % count].abs();
      if (c > m) m = c;
    }
    return m;
  }

  /// Start panjarasidagi joy: (s, lateral). s manfiy — marradan orqada.
  static (double, double) gridSlot(int slot) =>
      (-50.0 - slot * 40, slot.isEven ? -34 : 34);
}

double wrapAngle(double a) {
  a = (a + math.pi) % (2 * math.pi);
  return a - math.pi;
}

double _hypot(double a, double b) => math.sqrt(a * a + b * b);
