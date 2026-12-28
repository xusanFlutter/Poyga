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

/// Tramplin: [at] boshqaruv nuqtasida tugaydi, ortida [gap] uzunlikdagi jar
/// (0 bo'lsa, shunchaki sakrash).
class Jump {
  const Jump(this.at, {this.gap = 0, this.run = 260, this.lift = 30});

  final int at;
  final double gap, run, lift;
}

/// Devorsiz chekka: [from]..[to] boshqaruv nuqtalari orasida, [side] tomonda
/// (1 — harakat yo'nalishiga nisbatan o'ngda, -1 — chapda).
class Cliff {
  const Cliff(this.from, this.to, this.side);

  final int from, to;
  final double side;
}

class Track {
  Track._(this.id, this.name, this.theme, List<(double, double)> control,
      {List<double>? heights,
      List<double>? halves,
      List<Jump> jumps = const [],
      List<Cliff> cliffs = const [],
      (int, int)? tunnel,
      (int, int)? bridge,
      this.lake})
      : hilly = heights != null {
    _build(control, heights, halves);
    _buildRelief(jumps, cliffs);
    tunnels = _range(tunnel);
    bridges = _range(bridge);
  }

  /// Asfaltning odatdagi yarim kengligi.
  static const roadHalf = 78.0;

  /// Markazdan devorgacha odatdagi masofa.
  static const wallHalf = roadHalf + shoulder;

  /// Asfalt chetidan devorgacha.
  static const shoulder = 44.0;

  final String id;
  final String name;
  final TrackTheme theme;

  /// Balandlik o'zgaradigan trassa.
  final bool hilly;

  late final List<double> xs, ys, angles, curvature;

  /// Har nuqtadagi asfalt yarim kengligi.
  late final List<double> halves;

  /// Yo'l sathi: [heights] nuqtaga yetib kelganda, [bases] undan keyin.
  /// Ular faqat tramplin labida farq qiladi.
  late final List<double> heights, bases;
  late final List<double> _slopes;

  /// i-bo'lak (i -> i+1): yo'l yo'q (jar) / tramplin / chapda, o'ngda devor yo'q.
  late final List<bool> voids, ramps, cliffLeft, cliffRight;
  late final List<int> _controlIndex;

  /// Tunnel va ko'prik bo'laklari (faqat ko'rinish uchun).
  late final List<bool> tunnels, bridges;

  /// Ko'l: markaz (x, y) va yarim o'qlar.
  final (double, double, double, double)? lake;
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
    Track._('qamchiq', 'Qamchiq dovoni', TrackTheme.mountain, const [
      (2200, 6000), (3300, 6000), (4500, 6000), (5700, 5900), //
      (6800, 5450), (7150, 4750), (6500, 4300), (5300, 4180), // ko'tarilish
      (4280, 3985), (3960, 3830), (3960, 3570), (4280, 3425), // 1-ilonizi
      (5300, 3300), (6300, 3220), (6950, 2990), (7180, 2690), (6900, 2380), //
      (6000, 2050), (5000, 1950), (3900, 1930), (2700, 1960), // tizma, jar
      (1500, 1980), (200, 2020), (-1400, 2080), (-2900, 2200), // tunnel
      (-4100, 2520), (-4680, 3180), (-4350, 3900), (-3300, 4220), //
      (-2100, 4200), (-1100, 4170), (-480, 4340), (-300, 4680), // ko'l usti
      (-620, 5000), (-1500, 5090), (-2350, 5140), (-3500, 5230), // ko'prik
      (-4200, 5420), (-4620, 5850), (-4450, 6320), (-3800, 6560), //
      (-2600, 6560), (-1300, 6420), (0, 6220), (1100, 6060), // qishloq
    ], heights: const [
      0, 0, 0, 60, 150, 230, 310, 390, 440, 455, 465, 480, 540, 610, 650, 670, //
      690, 740, 750, 740, 720, 700, 670, 610, 560, 500, 440, 395, 360, 325, //
      295, 275, 260, 245, 225, 205, 160, 120, 80, 45, 15, 0, 0, 0, 0, //
    ], halves: const [
      130, 130, 130, 110, 95, 90, 85, 80, 78, 78, 78, 78, 80, 85, 78, 78, 78, //
      100, 120, 130, 110, 95, 85, 85, 95, 85, 80, 80, 78, 78, 80, 78, 78, 78, //
      90, 100, 100, 85, 80, 80, 90, 110, 120, 125, 130, //
    ], jumps: const [
      Jump(2, run: 240, lift: 24),
      Jump(18, gap: 340),
      Jump(35, gap: 260, lift: 26),
    ], cliffs: const [
      Cliff(5, 7, -1), Cliff(14, 16, 1), Cliff(24, 27, 1), Cliff(28, 30, 1), //
    ], tunnel: (22, 23), bridge: (34, 36), lake: (-2650, 5150, 820, 420)),
  ];

  static Track byId(String id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);

  void _build(
      List<(double, double)> c, List<double>? hs, List<double>? ws) {
    // Yopiq Catmull-Rom egri chizig'i, keyin teng masofali nuqtalarga bo'lamiz.
    final dx = <double>[], dy = <double>[], dh = <double>[], dw = <double>[];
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
        double along(List<double> v) => f(v[(i - 1 + c.length) % c.length],
            v[i], v[(i + 1) % c.length], v[(i + 2) % c.length]);
        dh.add(hs == null ? 0 : math.max(0, along(hs)));
        dw.add(ws == null ? roadHalf : along(ws));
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
    heights = List.filled(n, 0);
    halves = List.filled(n, 0);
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
      heights[i] = dh[seg] + (dh[j] - dh[seg]) * t;
      halves[i] = dw[seg] + (dw[j] - dw[seg]) * t;
    }
    _controlIndex = [
      for (var i = 0; i < c.length; i++) (cum[i * steps] / spacing).round() % n,
    ];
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

  void _buildRelief(List<Jump> jumps, List<Cliff> cliffs) {
    final n = count;
    voids = List.filled(n, false);
    ramps = List.filled(n, false);
    cliffLeft = List.filled(n, false);
    cliffRight = List.filled(n, false);
    bases = [...heights];
    final lips = <int>{};
    for (final j in jumps) {
      final lip = _controlIndex[j.at];
      final run = (j.run / spacing).round();
      for (var k = 0; k <= run; k++) {
        final i = (lip - run + k) % n;
        // Kvadratik egri: boshida silliq, labida eng tik.
        final up = j.lift * k * k / (run * run);
        heights[i] += up;
        if (k < run) {
          bases[i] += up;
          ramps[i] = true;
        }
      }
      for (var k = 0; k < (j.gap / spacing).round(); k++) {
        voids[(lip + k) % n] = true;
      }
      lips.add(lip);
    }
    for (final c in cliffs) {
      final side = c.side > 0 ? cliffRight : cliffLeft;
      for (var i = _controlIndex[c.from]; i != _controlIndex[c.to];
          i = (i + 1) % n) {
        side[i] = true;
      }
    }
    _slopes = List.generate(n, (i) {
      final next = (heights[(i + 1) % n] - bases[i]) / spacing;
      if (lips.contains((i - 1 + n) % n)) return next;
      final prev = (heights[i] - bases[(i - 1 + n) % n]) / spacing;
      return lips.contains(i) ? prev : (prev + next) / 2;
    });
  }

  List<bool> _range((int, int)? control) {
    final out = List.filled(count, false);
    if (control == null) return out;
    for (var i = _controlIndex[control.$1]; i != _controlIndex[control.$2];
        i = (i + 1) % count) {
      out[i] = true;
    }
    return out;
  }

  int _segment(double s) => ((s % length) / spacing).floor() % count;

  /// Bu joyda yo'l yo'q (jar ustida).
  bool isVoid(double s) => voids[_segment(s)];

  bool isCliff(double s, double side) =>
      (side > 0 ? cliffRight : cliffLeft)[_segment(s)];

  double halfAt(double s) {
    final f = (s % length) / spacing;
    final i = f.floor() % count;
    return halves[i] + (halves[(i + 1) % count] - halves[i]) * (f - f.floor());
  }

  /// Yo'l sathi balandligi; jar ustida — ikki cheti orasidagi sath.
  double heightAt(double s) {
    final f = (s % length) / spacing;
    final i = f.floor() % count;
    return bases[i] + (heights[(i + 1) % count] - bases[i]) * (f - f.floor());
  }

  /// Harakat yo'nalishidagi qiyalik (balandlik / masofa).
  double slopeAt(double s) {
    final f = (s % length) / spacing;
    final i = f.floor() % count, j = (i + 1) % count;
    // Tramplin labidan keyin qiyalik darhol o'zgaradi.
    if (heights[i] != bases[i]) return _slopes[j];
    return _slopes[i] + (_slopes[j] - _slopes[i]) * (f - f.floor());
  }

  /// [from] dan boshlab [within] masofada jar bormi.
  bool gapAhead(double from, double within) {
    if (!hilly) return false;
    for (var s = from; s <= from + within; s += spacing) {
      if (isVoid(s)) return true;
    }
    return false;
  }

  /// Jar ustidagi [s] dan keyingi birinchi butun yo'l.
  double afterGap(double s) {
    while (isVoid(s)) {
      s += spacing;
    }
    return s;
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
