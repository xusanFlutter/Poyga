import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:vector_math/vector_math.dart' show Vector3;

import '../../core/car.dart';
import 'mesh_builder.dart';

const _dark = Color(0xFF15171C);
const _soft = Color(0xFF24272E);
const _cream = Color(0xFFF4F1EA);
const _steel = Color(0xFFC9CED6);
const _glassTint = Color(0xFF1B2A36);
const _turquoise = Color(0xFF2EC4B6);
const _headlight = Color(0xFFFFF6D0);
const _tail = Color(0xFFFF3B2F);

/// Mashina qismlari material bo'yicha ajratilgan. Burni +X, birlik — metr.
class CarModel {
  final paint = MeshBuilder();
  final glass = MeshBuilder();
  final trim = MeshBuilder();
  final metal = MeshBuilder();
  final lights = MeshBuilder();
  final tire = MeshBuilder();
  final rim = MeshBuilder();

  /// G'ildiraklar: oldingi va orqa o'q, yon masofa, radiuslar.
  late final double frontX, rearX, wheelZ, frontR, rearR, halfWidth;
}

/// Kuzov kesimi kalitlari: x, yarim kenglik, pasti, yelkasi, tepasining
/// qavariqligi.
typedef _Key = (double, double, double, double, double);

/// Silliq kuzov qobig'i: kesimlar egri chiziq bilan ulanadi, g'ildirak
/// ustidan yoy qirqib olinadi.
class _Shell {
  _Shell(this.keys, {this.arches = const [], this.round = 0.22});

  final List<_Key> keys;

  /// (x, y, radius).
  final List<(double, double, double)> arches;
  final double round;

  double get back => keys.first.$1;
  double get front => keys.last.$1;

  static const _profile = [
    (0.0, 0.87), (0.10, 0.93), (0.25, 0.975), (0.45, 1.0), (0.62, 0.995), //
    (0.78, 0.97), (0.89, 0.93), (0.96, 0.885), (1.0, 0.83),
  ];

  static double _width(double f) {
    f = f.clamp(0.0, 1.0);
    for (var i = 1; i < _profile.length; i++) {
      final (b, wb) = _profile[i];
      if (f > b) continue;
      final (a, wa) = _profile[i - 1];
      return wa + (wb - wa) * (f - a) / (b - a);
    }
    return _profile.last.$2;
  }

  /// Kalitlar orasida silliq (Hermite) o'tish.
  double _curve(double x, double Function(_Key) of) {
    var i = 0;
    while (i + 2 < keys.length && x > keys[i + 1].$1) {
      i++;
    }
    final a = keys[i], b = keys[i + 1], h = b.$1 - a.$1;
    double slope(int k) {
      final p = keys[math.max(0, k - 1)];
      final q = keys[math.min(keys.length - 1, k + 1)];
      return (of(q) - of(p)) / (q.$1 - p.$1);
    }

    final t = ((x - a.$1) / h).clamp(0.0, 1.0), t2 = t * t, t3 = t2 * t;
    return of(a) * (2 * t3 - 3 * t2 + 1) +
        slope(i) * h * (t3 - 2 * t2 + t) +
        of(b) * (3 * t2 - 2 * t3) +
        slope(i + 1) * h * (t3 - t2);
  }

  /// (yarim kenglik, pasti, yelkasi, qavariqlik); burni va orqasi yumaloq.
  (double, double, double, double) at(double x) {
    var w = _curve(x, (k) => k.$2), y0 = _curve(x, (k) => k.$3);
    var y1 = _curve(x, (k) => k.$4), crown = _curve(x, (k) => k.$5);
    final edge = math.min(x - back, front - x);
    if (edge < round) {
      final t = 1 - math.max(0, edge) / round, t2 = t * t;
      final mid = (y0 + y1) / 2;
      w *= 1 - 0.24 * t2;
      y0 = mid - (mid - y0) * (1 - 0.32 * t2);
      y1 = mid + (y1 - mid) * (1 - 0.34 * t2);
      crown *= 1 - 0.6 * t2;
    }
    return (w, y0, y1, crown);
  }

  double _arch(double x) {
    var y = -1.0;
    for (final (ax, ay, r) in arches) {
      final d = x - ax;
      if (d.abs() < r) y = math.max(y, ay + math.sqrt(r * r - d * d));
    }
    return y;
  }

  /// Yon sirtdagi nuqta: [f] 0 — pasti, 1 — yelkasi.
  Vector3 side(double x, double f, double s, [double lift = 0]) {
    final (w, y0, y1, _) = at(x);
    return v3(x, y0 + (y1 - y0) * f, s * (w * _width(f) + lift));
  }

  /// Ustki sirtdagi nuqta: [k] -1..1 — chapdan o'ngga.
  Vector3 top(double x, double k, [double lift = 0]) {
    final (w, _, y1, crown) = at(x);
    return v3(x, y1 + crown * (1 - k * k) + lift, k * w * _width(1));
  }

  void build(MeshBuilder m, Color Function(double x, double f) color,
      {int stations = 60}) {
    final xs = [
      for (var i = 0; i <= stations; i++)
        back + (front - back) * i / stations,
      // Yoy chetlari aniq chiqishi uchun qo'shimcha kesimlar.
      for (final (ax, _, r) in arches) ...[
        ax - r, ax - r * 0.985, ax - r * 0.93, //
        ax + r * 0.93, ax + r * 0.985, ax + r,
      ],
    ].where((x) => x >= back && x <= front).toList()
      ..sort();
    const sides = 9, tops = 6;
    const half = sides + tops;
    Vector3 point(int i, int j) {
      final s = j < half ? -1.0 : 1.0;
      final k = j < half ? j : 2 * half - 2 - j;
      final x = xs[i];
      if (k >= sides) {
        final u = (k - sides + 1) / tops;
        return top(x, s * (1 - u));
      }
      final (w, y0, y1, _) = at(x);
      final y = math.min(
          y1 - 0.05 * (1 - _profile[k].$1) - 0.001,
          math.max(y0 + (y1 - y0) * _profile[k].$1, _arch(x)));
      return v3(x, y, s * w * _width((y - y0) / (y1 - y0)));
    }

    const m2 = 2 * half - 1;
    m.grid(xs.length, m2, point, (i, j) {
      final k = j < half ? j : m2 - 1 - j;
      return color(xs[i], k >= sides ? 1 : _profile[k].$1);
    }, (p) {
      final (_, y0, y1, _) = at(p.x);
      return v3(0, p.y - (y0 + y1) / 2 + 0.1, p.z * 1.4);
    });
    // Old va orqa yuzlar.
    for (final (i, dir) in [(0, -1.0), (xs.length - 1, 1.0)]) {
      final (_, y0, y1, _) = at(xs[i]);
      final c = v3(xs[i] + dir * 0.02, (y0 + y1) / 2, 0);
      for (var j = 0; j + 1 < m2; j++) {
        m.tri(c, point(i, j), point(i, j + 1), color(xs[i], 0.5),
            v3(dir, 0, 0));
      }
      m.tri(c, point(i, m2 - 1), point(i, 0), color(xs[i], 0.5), v3(dir, 0, 0));
    }
  }

  /// Yoy chizig'idagi nuqta: [t] 0..1 — oldingi pastidan orqa pastigacha.
  /// O'qdan pastda yoy tik chiziqqa o'tadi va kuzov ostida tugaydi.
  (double, double) _archPoint((double, double, double) arch, double t,
      double r) {
    final (ax, ay, _) = arch;
    double floor(double x) => at(x.clamp(back, front)).$2 + 0.015;
    if (t < 0.12 || t > 0.88) {
      final s = t < 0.12 ? 1.0 : -1.0;
      final k = t < 0.12 ? t / 0.12 : (1 - t) / 0.12;
      final x = ax + s * r, y0 = math.min(ay, floor(x));
      return (x, y0 + (ay - y0) * k);
    }
    final a = math.pi * (t - 0.12) / 0.76;
    return (ax + math.cos(a) * r, ay + math.sin(a) * r);
  }

  /// Kuzov osti va g'ildirak uyalari.
  void underside(MeshBuilder m, double wheelZ, double halfWidth) {
    const n = 20;
    for (var i = 0; i < n; i++) {
      final a = back + (front - back) * i / n;
      final b = back + (front - back) * (i + 1) / n;
      final (wa, ya, _, _) = at(a);
      final (wb, yb, _, _) = at(b);
      m.quad(v3(a, ya + 0.03, -wa * 0.86), v3(b, yb + 0.03, -wb * 0.86),
          v3(b, yb + 0.03, wb * 0.86), v3(a, ya + 0.03, wa * 0.86), _dark,
          v3(0, -1, 0));
    }
    for (final arch in arches) {
      final (x, y, r) = arch;
      for (final s in const [-1.0, 1.0]) {
        final z0 = s * (wheelZ - halfWidth - 0.10);
        final z1 = s * (at(x).$1 * 0.97);
        const k = 16;
        for (var i = 0; i < k; i++) {
          final a = i / k, b = (i + 1) / k;
          Vector3 p(double t, double z) {
            final (px, py) = _archPoint(arch, t, r);
            return v3(px, py, z);
          }

          final c = v3(x, y, (z0 + z1) / 2);
          m
            ..quad(p(a, z0), p(b, z0), p(b, z1), p(a, z1), _dark,
                c - (p(a, z0) + p(b, z1)) * 0.5)
            ..tri(v3(x, y, z0), p(a, z0), p(b, z0), _dark, v3(0, 0, s));
        }
      }
    }
  }

  /// G'ildirak yoyi bo'ylab bo'rtgan hoshiya.
  void flares(MeshBuilder m, Color color, double width, double lift) {
    for (final arch in arches) {
      final r = arch.$3;
      for (final s in const [-1.0, 1.0]) {
        const k = 30;
        m.grid(k + 1, 4, (i, j) {
          final rr = r - 0.015 + (j == 0 ? 0 : (j - 1) / 2) * width;
          final (px, py) = _archPoint(arch, i / k, rr);
          final (w, y0, y1, _) = at(px.clamp(back, front));
          final f = ((py - y0) / (y1 - y0)).clamp(0.0, 1.0);
          final h = const [-0.04, 1.0, 1.0, 0.0][j];
          return v3(px, py, s * (w * _width(f) + h * lift + 0.004));
        }, (_, _) => color, (p) => v3(0, 0.05, s));
      }
    }
  }

  /// Yon sirtdagi ingichka chok (eshik, qopqoq).
  void sideLine(MeshBuilder m, double x0, double f0, double x1, double f1,
      double width) {
    const n = 8;
    for (final s in const [-1.0, 1.0]) {
      for (var i = 0; i < n; i++) {
        Vector3 p(int k, double o) {
          final t = k / n, x = x0 + (x1 - x0) * t, f = f0 + (f1 - f0) * t;
          return (x1 - x0).abs() > 0.3
              ? side(x, f + o * 1.8, s, 0.006)
              : side(x + o, f, s, 0.006);
        }

        m.quad(p(i, -width), p(i + 1, -width), p(i + 1, width), p(i, width),
            _dark, v3(0, 0.02, s));
      }
    }
  }

  /// Ustki sirt bo'ylab tasma; [k0], [k1] — chapdan o'ngga chegaralar.
  void topBand(MeshBuilder m, double x0, double x1, double k0, double k1,
      Color c, [double lift = 0.008]) {
    m.grid(13, 4, (i, j) => top(x0 + (x1 - x0) * i / 12,
        k0 + (k1 - k0) * j / 3, lift), (_, _) => c, (_) => v3(0, 1, 0));
  }

  /// Eshikdagi sakkiz qirrali koshin yulduzi — o'yinimiz belgisi.
  void star(MeshBuilder m, double x, double f, double r, Color a, Color b) {
    for (final s in const [-1.0, 1.0]) {
      final (_, y0, y1, _) = at(x);
      Vector3 p(double dx, double dy, double lift) =>
          side(x + dx, f + dy / (y1 - y0), s, lift);
      for (final (k, c, lift) in [(1.0, a, 0.008), (0.62, b, 0.012)]) {
        for (var i = 0; i < 16; i++) {
          Vector3 q(int n) {
            final t = n * math.pi / 8, rr = r * k * (n.isEven ? 1 : 0.76);
            return p(math.cos(t) * rr, math.sin(t) * rr, lift);
          }

          m.tri(p(0, 0, lift), q(i), q(i + 1), c, v3(0, 0, s));
        }
      }
    }
  }
}

/// Kabina: oldi oyna, tom, orqa oyna va yon derazalar.
class _Cabin {
  const _Cabin(this.ax, this.ay, this.bx, this.by, this.cx, this.cy, this.dx,
      this.dy, this.base, this.roof);

  /// A — old oyna pasti, B — tom oldi, C — tom orqasi, D — orqa oyna pasti.
  final double ax, ay, bx, by, cx, cy, dx, dy;

  /// Pastki va ustki yarim kenglik.
  final double base, roof;

  void build(CarModel m, Color color, {List<double> pillars = const [0.5]}) {
    const bow = 0.10;
    // Old va orqa oynalar biroz qavariq.
    for (final (x0, y0, x1, y1, dir) in [
      (ax, ay, bx, by, 1.0),
      (dx, dy, cx, cy, -1.0),
    ]) {
      Vector3 p(double t, double k, [double lift = 0]) {
        final w = base + (roof - base) * t;
        final b = bow * (1 - k * k) * (1 - 0.35 * t);
        return v3(x0 + (x1 - x0) * t + dir * (b + lift),
            y0 + (y1 - y0) * t + lift, k * w);
      }

      final out = v3(dir, 0.6, 0);
      m.glass.grid(5, 11, (i, j) => p(i / 4, (j - 5) / 5),
          (_, _) => _glassTint, (_) => out);
      for (final s in const [-1.0, 1.0]) {
        m.paint.grid(5, 2, (i, j) => p(i / 4, s * (j == 0 ? 0.91 : 1.0), 0.012),
            (_, _) => color, (_) => out);
      }
      m.paint.grid(2, 11, (i, j) => p(i == 0 ? 0.92 : 1, (j - 5) / 5, 0.012),
          (_, _) => color, (_) => out);
      m.trim.grid(2, 11, (i, j) => p(i == 0 ? 0.0 : 0.05, (j - 5) / 5, 0.008),
          (_, _) => _dark, (_) => out);
    }
    // Yon derazalar va ustunlar.
    for (final s in const [-1.0, 1.0]) {
      Vector3 p(double u, double t, [double lift = 0]) {
        final lo = v3(ax + (dx - ax) * u, ay + (dy - ay) * u, s * base);
        final hi = v3(bx + (cx - bx) * u, by + (cy - by) * u, s * roof);
        final q = lo + (hi - lo) * t;
        // O'rtasi sal bo'rtgan.
        q.z += s * (0.035 * math.sin(math.pi * t) + lift);
        return q;
      }

      final out = v3(0, 0.25, s);
      m.glass.grid(13, 6, (i, j) => p(i / 12, j / 5), (_, _) => _glassTint,
          (_) => out);
      void post(double a, double b, double t0, double t1, MeshBuilder to,
          Color c) {
        to.grid(9, 6, (i, j) => p(a + (b - a) * i / 8, t0 + (t1 - t0) * j / 5,
            0.012), (_, _) => c, (_) => out);
      }

      post(0, 0.045, 0, 1, m.paint, color);
      post(0.955, 1, 0, 1, m.paint, color);
      post(0, 1, 0.90, 1, m.paint, color);
      post(0, 1, 0, 0.05, m.trim, _dark);
      for (final u in pillars) {
        post(u - 0.028, u + 0.028, 0, 1, m.trim, _dark);
      }
    }
    // Tom va uning ichki tomoni.
    m.paint.grid(9, 11, (i, j) {
      final t = i / 8, k = (j - 5) / 5;
      final edge = i == 0 || i == 8 ? 0.0 : 1.0;
      final b = i == 0 ? bow * 0.65 : i == 8 ? -bow * 0.65 : 0.0;
      return v3(
          bx + (cx - bx) * t + b * (1 - k * k),
          by + (cy - by) * t + 0.012 + 0.045 * (1 - k * k) * (0.6 + 0.4 * edge),
          k * (roof + 0.012));
    }, (_, _) => color, (_) => v3(0, 1, 0));
    m.trim.quad(v3(bx, by - 0.03, -roof), v3(cx, cy - 0.03, -roof),
        v3(cx, cy - 0.03, roof), v3(bx, by - 0.03, roof), _soft, v3(0, -1, 0));
    _interior(m);
  }

  void _interior(CarModel m) {
    final y = math.min(ay, dy) + 0.02;
    m.trim
      ..quad(v3(ax - 0.05, y, -base * 0.95), v3(dx + 0.05, y, -base * 0.95),
          v3(dx + 0.05, y, base * 0.95), v3(ax - 0.05, y, base * 0.95), _dark,
          v3(0, 1, 0))
      // Asboblar paneli.
      ..box(v3(ax - 0.32, y, 0), 0.16, base * 0.88, 0, 0.09, _soft);
    final sx = (bx * 0.55 + cx * 0.45), h = by - y;
    for (final z in [-base * 0.45, base * 0.45]) {
      _roundBox(m.trim, v3(sx - 0.28, y + h * 0.36, z), 0.07, h * 0.36, 0.2,
          const Color(0xFF7A3B2E));
      _roundBox(m.trim, v3(sx - 0.30, y + h * 0.78, z), 0.05, h * 0.10, 0.11,
          const Color(0xFF7A3B2E));
    }
    _driver(m, v3(sx - 0.10, y, -base * 0.45), h * 0.92);
    // Rul.
    final c = v3(sx + 0.30, y + h * 0.34, -base * 0.45);
    m.trim.tube([
      for (var i = 0; i <= 12; i++)
        c +
            v3(math.sin(i * math.pi / 6) * 0.05,
                math.cos(i * math.pi / 6) * 0.13,
                math.sin(i * math.pi / 6) * 0.13),
    ], (_) => 0.014, _dark, sides: 5);
  }
}

/// Burchaklari yumaloqlangan quti (superellipsoid).
void _roundBox(MeshBuilder m, Vector3 c, double hx, double hy, double hz,
    Color color, {double sharp = 0.45}) {
  double f(double v) => v.sign * math.pow(v.abs(), sharp).toDouble();
  m.grid(9, 17, (i, j) {
    final a = math.pi * (i / 8 - 0.5), b = j * math.pi / 8;
    return c +
        v3(hx * f(math.cos(a)) * f(math.cos(b)), hy * f(math.sin(a)),
            hz * f(math.cos(a)) * f(math.sin(b)));
  }, (_, _) => color, (p) => p - c);
}

void _driver(CarModel m, Vector3 at, double h) {
  _roundBox(m.trim, at + v3(0, h * 0.30, 0), 0.13, h * 0.30, 0.19,
      const Color(0xFF2B4C8C), sharp: 0.7);
  final head = at + v3(0.03, h * 0.78, 0);
  _roundBox(m.paint, head, 0.135, 0.145, 0.125, _cream, sharp: 1);
  _roundBox(m.glass, head + v3(0.055, 0.01, 0), 0.095, 0.05, 0.105,
      const Color(0xFF10161E), sharp: 0.8);
}

/// Chiroq: qora uyacha ichida porlovchi linza.
void _lamp(CarModel m, double x, double y, double z, double hz, double hy,
    Color color, double dir) {
  for (final s in const [-1.0, 1.0]) {
    _roundBox(m.trim, v3(x - dir * 0.02, y, s * z), 0.08, hy + 0.025,
        hz + 0.03, _dark, sharp: 0.35);
    _roundBox(m.lights, v3(x + dir * 0.012, y, s * z), 0.07, hy, hz, color,
        sharp: 0.35);
  }
}

void _exhaust(CarModel m, double x, double y, double z, [double r = 0.055]) {
  for (final s in const [-1.0, 1.0]) {
    m.metal.tube([v3(x + 0.22, y, s * z), v3(x, y, s * z)], (_) => r, _steel,
        sides: 12);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6, b = (i + 1) * math.pi / 6;
      Vector3 p(double t) =>
          v3(x + 0.01, y + math.cos(t) * r * 0.86, s * z + math.sin(t) * r * 0.86);
      m.trim.tri(v3(x + 0.01, y, s * z), p(a), p(b), _dark, v3(-1, 0, 0));
    }
  }
}

void _mirrors(CarModel m, double x, double y, double z, Color color) {
  for (final s in const [-1.0, 1.0]) {
    _roundBox(m.paint, v3(x, y, s * (z + 0.13)), 0.06, 0.055, 0.10, color,
        sharp: 0.6);
    m.trim.box(v3(x, y - 0.05, s * (z + 0.03)), 0.025, 0.07, 0, 0.03, _dark);
    m.metal.quad(
        v3(x - 0.062, y - 0.035, s * (z + 0.06)),
        v3(x - 0.062, y - 0.035, s * (z + 0.20)),
        v3(x - 0.062, y + 0.035, s * (z + 0.20)),
        v3(x - 0.062, y + 0.035, s * (z + 0.06)),
        _steel,
        v3(-1, 0, 0));
  }
}

/// G'ildirak markazi (0,0,0), o'qi Z. [style] — har sinfning o'z diski.
void _wheel(CarModel m, double r, double w, CarKind style) {
  const n = 28;
  final profile = [
    (r * 0.66, -w), (r * 0.90, -w), (r * 0.97, -w * 0.86), (r, -w * 0.55), //
    (r, w * 0.55), (r * 0.97, w * 0.86), (r * 0.90, w), (r * 0.66, w),
  ];
  m.tire.grid(n + 1, profile.length, (i, j) {
    final a = i * 2 * math.pi / n;
    final (rr, z) = profile[j];
    return v3(math.cos(a) * rr, math.sin(a) * rr, z);
  }, (_, _) => const Color(0xFF1B1C1F), (p) {
    final d = math.sqrt(p.x * p.x + p.y * p.y);
    return v3(p.x / d * (d - r * 0.62), p.y / d * (d - r * 0.62), p.z * 0.9);
  });
  // Protektor kertiklari.
  final blocks = style == CarKind.arxar ? 22 : 0;
  for (var i = 0; i < blocks; i++) {
    final a = i * 2 * math.pi / blocks, s = i.isEven ? 1.0 : -1.0;
    final u = v3(math.cos(a), math.sin(a), 0), t = v3(-u.y, u.x, 0) * 0.045;
    final z0 = v3(0, 0, s * w * 0.05), z1 = v3(0, 0, s * w * 0.95);
    final o = u * (r * 1.012);
    m.tire
      ..quad(o - t + z0, o + t + z0, o + t + z1, o - t + z1,
          const Color(0xFF26272B), u)
      ..quad(u * r - t + z1, u * r + t + z1, o + t + z1, o - t + z1,
          const Color(0xFF26272B), v3(0, 0, s));
  }
  final (spokes, wide, tone) = switch (style) {
    CarKind.karvon => (8, 0.17, const Color(0xFFD5DAE2)),
    CarKind.lochin => (10, 0.09, const Color(0xFFD9A441)),
    CarKind.arxar => (6, 0.26, const Color(0xFF8B9099)),
    CarKind.qorgon => (5, 0.32, const Color(0xFFB9BEC8)),
  };
  for (final s in const [-1.0, 1.0]) {
    final out = v3(0, 0, s), z = s * w * 0.92, deep = s * w * 0.30;
    Vector3 p(double a, double rr, double zz) =>
        v3(math.cos(a) * rr, math.sin(a) * rr, zz);
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n, b = (i + 1) * 2 * math.pi / n;
      m.rim
        ..quad(p(a, r * 0.60, z), p(b, r * 0.60, z), p(b, r * 0.68, z),
            p(a, r * 0.68, z), tone, out)
        ..quad(p(a, r * 0.60, z), p(b, r * 0.60, z), p(b, r * 0.58, deep),
            p(a, r * 0.58, deep), Color.lerp(tone, _dark, 0.35)!,
            -p((a + b) / 2, 1, 0));
      m.tire.tri(v3(0, 0, deep), p(a, r * 0.60, deep), p(b, r * 0.60, deep),
          _dark, out);
      // Tormoz diski.
      m.rim.quad(p(a, r * 0.20, deep + s * 0.01), p(b, r * 0.20, deep + s * 0.01),
          p(b, r * 0.46, deep + s * 0.01), p(a, r * 0.46, deep + s * 0.01),
          const Color(0xFF7C828B), out);
      m.rim.tri(v3(0, 0, z + s * 0.012), p(a, r * 0.13, z), p(b, r * 0.13, z),
          i.isEven ? _turquoise : tone, out);
    }
    for (var i = 0; i < spokes; i++) {
      final a = i * 2 * math.pi / spokes;
      final u = v3(math.cos(a), math.sin(a), 0), t = v3(-u.y, u.x, 0);
      final z0 = v3(0, 0, z * 0.90), z1 = v3(0, 0, z);
      final h0 = t * (r * wide * 0.5), h1 = t * (r * wide * 0.34);
      final i0 = u * (r * 0.10), i1 = u * (r * 0.62);
      m.rim.quad(i0 - h0 + z0, i0 + h0 + z0, i1 + h1 + z1, i1 - h1 + z1, tone,
          out);
      for (final k in const [-1.0, 1.0]) {
        m.rim.quad(
            i0 + h0 * k + z0,
            i1 + h1 * k + z1,
            i1 + h1 * k + v3(0, 0, deep),
            i0 + h0 * k + v3(0, 0, deep),
            Color.lerp(tone, _dark, 0.3)!,
            t * k);
      }
    }
  }
}

CarModel buildCarModel(Color color, [CarKind kind = CarKind.karvon]) {
  final m = CarModel();
  switch (kind) {
    case CarKind.karvon:
      _karvon(m, color);
    case CarKind.lochin:
      _lochin(m, color);
    case CarKind.arxar:
      _arxar(m, color);
    case CarKind.qorgon:
      _qorgon(m, color);
  }
  _wheel(m, m.rearR, m.halfWidth, kind);
  return m;
}

/// Karvon: yumaloq belli kupe, orqasi qiya, dumida yaxlit qanot.
void _karvon(CarModel m, Color color) {
  final deep = Color.lerp(color, _dark, 0.35)!;
  m
    ..frontX = 1.30
    ..rearX = -1.26
    ..wheelZ = 0.84
    ..frontR = 0.35
    ..rearR = 0.35
    ..halfWidth = 0.13;
  final shell = _Shell(const [
    (-2.10, 0.88, 0.36, 0.86, 0.05), (-1.60, 0.97, 0.26, 0.93, 0.06), //
    (-1.05, 0.99, 0.20, 0.90, 0.06), (-0.10, 0.93, 0.18, 0.84, 0.06),
    (0.75, 0.94, 0.19, 0.82, 0.07), (1.35, 0.97, 0.22, 0.75, 0.08),
    (1.80, 0.90, 0.25, 0.63, 0.07), (2.12, 0.78, 0.28, 0.52, 0.04),
  ], arches: const [(1.30, 0.35, 0.42), (-1.26, 0.35, 0.42)]);
  shell
    ..build(m.paint, (x, f) => f < 0.12 ? deep : color)
    ..underside(m.trim, m.wheelZ, m.halfWidth)
    ..flares(m.paint, color, 0.07, 0.022)
    ..sideLine(m.trim, 0.62, 0.18, 0.62, 0.95, 0.007)
    ..sideLine(m.trim, -0.62, 0.18, -0.62, 0.95, 0.007)
    ..sideLine(m.trim, -0.62, 0.18, 0.62, 0.18, 0.007)
    ..topBand(m.paint, 0.98, 1.98, -0.30, -0.12, _cream)
    ..topBand(m.paint, 0.98, 1.98, 0.12, 0.30, _cream)
    ..star(m.paint, 0.02, 0.56, 0.21, _cream, _turquoise);
  const _Cabin(0.98, 0.86, 0.28, 1.25, -0.62, 1.23, -1.52, 0.95, 0.74, 0.55)
      .build(m, color, pillars: const [0.56]);
  _mirrors(m, 0.68, 0.94, 0.80, color);
  _lamp(m, 1.93, 0.55, 0.56, 0.17, 0.045, _headlight, 1);
  _lamp(m, -2.07, 0.70, 0.52, 0.24, 0.045, _tail, -1);
  // Old havo tirqishi va pastki lab.
  _roundBox(m.trim, v3(2.05, 0.37, 0), 0.09, 0.055, 0.46, _dark);
  _roundBox(m.trim, v3(1.96, 0.24, 0), 0.20, 0.022, 0.80, _dark);
  _roundBox(m.trim, v3(-2.02, 0.34, 0), 0.12, 0.09, 0.62, _dark);
  for (final z in const [-0.24, 0.0, 0.24]) {
    m.trim.box(v3(-2.08, 0, z), 0.12, 0.012, 0.22, 0.42, _soft);
  }
  _exhaust(m, -2.17, 0.42, 0.38);
  _wing(m, -1.98, 1.20, 0.86, 0.17, color, legs: 0.52, foot: 0.90);
}

/// Orqa qanot: pastga egilgan profil, uchlarida plastina.
void _wing(CarModel m, double x, double y, double half, double chord,
    Color color, {required double legs, required double foot}) {
  m.paint.grid(9, 21, (i, j) {
    final a = i * math.pi / 4, k = (j - 10) / 10;
    return v3(x + math.cos(a) * chord,
        y + math.sin(a) * 0.028 - math.cos(a) * 0.035 - 0.05 * k * k, k * half);
  }, (_, _) => color, (p) => v3(0, p.y - y + 0.05 * (p.z / half) * (p.z / half) +
      (p.x - x) / chord * 0.035, 0) + v3((p.x - x) * 0.1, 0, 0));
  for (final s in const [-1.0, 1.0]) {
    _roundBox(m.paint, v3(x, y - 0.04, s * half), chord * 1.15, 0.085, 0.014,
        Color.lerp(color, _dark, 0.35)!, sharp: 0.5);
    m.trim.tube([
      v3(x + 0.10, foot - 0.05, s * legs),
      v3(x + 0.03, (foot + y) / 2, s * legs),
      v3(x, y - 0.03, s * legs),
    ], (_) => 0.024, _dark, sides: 6);
  }
}

/// Lochin: ochiq g'ildirakli, tumshug'i egik, dumida V shaklidagi pat.
void _lochin(CarModel m, Color color) {
  final deep = Color.lerp(color, _dark, 0.45)!;
  m
    ..frontX = 1.42
    ..rearX = -1.30
    ..wheelZ = 0.86
    ..frontR = 0.33
    ..rearR = 0.36
    ..halfWidth = 0.15;
  final hull = _Shell(const [
    (-2.00, 0.26, 0.34, 0.66, 0.06), (-1.40, 0.38, 0.24, 0.78, 0.12), //
    (-0.70, 0.46, 0.18, 0.76, 0.10), (0.05, 0.46, 0.17, 0.66, 0.06),
    (0.80, 0.36, 0.19, 0.56, 0.08), (1.50, 0.24, 0.22, 0.44, 0.07),
    (2.12, 0.13, 0.20, 0.31, 0.04),
  ], round: 0.16);
  hull
    ..build(m.paint, (x, f) => x > 1.72 ? _cream : color)
    ..underside(m.trim, 0, 0)
    ..topBand(m.paint, 0.55, 1.68, -0.16, 0.16, _cream)
    ..star(m.paint, -0.42, 0.80, 0.115, _cream, _turquoise);
  // Yon "qanotlar": havo kirish joyi bilan.
  for (final s in const [-1.0, 1.0]) {
    m.paint.grid(15, 13, (i, j) {
      final t = i / 14, a = j * math.pi / 6;
      final w = 0.21 * math.sin(math.pi * (0.16 + 0.74 * t));
      final h = 0.17 * math.sin(math.pi * (0.20 + 0.66 * t));
      return v3(-1.05 + 1.55 * t, 0.37 + math.sin(a) * h,
          s * (0.56 + 0.06 * (1 - t)) + math.cos(a) * w);
    }, (_, j) => j > 6 ? deep : color,
        (p) => v3(0, p.y - 0.37, p.z - s * 0.58));
    _roundBox(m.trim, v3(0.46, 0.38, s * 0.57), 0.05, 0.075, 0.10, _dark);
    // Osma richaglari.
    for (final (x, r) in [(m.frontX, m.frontR), (m.rearX, m.rearR)]) {
      for (final (dx, y) in const [(-0.20, 0.06), (0.20, 0.06), (0.0, -0.10)]) {
        m.metal.tube([
          v3(x + dx, r + y, s * 0.20),
          v3(x, r + y * 0.8, s * 0.76),
        ], (_) => 0.018, _steel, sides: 6);
      }
    }
    // V shaklidagi dum patlari.
    m.paint.grid(7, 9, (i, j) {
      final t = i / 6, a = j * math.pi / 4;
      final chord = 0.30 - 0.13 * t;
      return v3(-1.72 - 0.34 * t + math.cos(a) * chord,
          0.62 + 0.62 * t + math.sin(a) * 0.008,
          s * (0.16 + 0.52 * t) + math.sin(a) * 0.022);
    }, (i, _) => i > 4 ? _cream : color, (p) {
      final t = (p.y - 0.62) / 0.62;
      return v3(0, (p.z * s - 0.16 - 0.52 * t) * -0.8,
          (p.z - s * (0.16 + 0.52 * t)));
    });
    // Old qanot uchlari.
    _roundBox(m.paint, v3(1.95, 0.26, s * 0.80), 0.20, 0.10, 0.014, deep,
        sharp: 0.5);
    _roundBox(m.paint, v3(1.98, 0.185, s * 0.45), 0.15, 0.018, 0.36, color,
        sharp: 0.5);
    _roundBox(m.paint, v3(1.84, 0.26, s * 0.54), 0.09, 0.014, 0.26, _cream,
        sharp: 0.5);
  }
  // Ochiq kabina: chet hoshiyasi, haydovchi, old oynacha.
  m.trim.tube([
    for (var i = 0; i <= 20; i++)
      v3(-0.22 + math.cos(i * math.pi / 10) * 0.44,
          0.775 - 0.05 * math.cos(i * math.pi / 10),
          math.sin(i * math.pi / 10) * 0.27),
  ], (_) => 0.032, _dark, sides: 7);
  m.trim.grid(2, 13, (i, j) {
    final a = j * math.pi / 6;
    return v3(-0.22 + math.cos(a) * 0.43 * i, 0.775 - 0.045 * math.cos(a) * i,
        math.sin(a) * 0.26 * i);
  }, (_, _) => _dark, (_) => v3(0, 1, 0));
  _driver(m, v3(-0.28, 0.60, 0), 0.50);
  m.glass.grid(4, 9, (i, j) {
    final k = (j - 4) / 4, t = i / 3;
    return v3(0.30 - 0.18 * t - 0.12 * k * k, 0.72 + 0.17 * t,
        k * (0.29 - 0.05 * t));
  }, (_, _) => _glassTint, (_) => v3(1, 0.5, 0));
  // Haydovchi ortidagi havo olish bo'rtmasi.
  _roundBox(m.paint, v3(-0.98, 0.88, 0), 0.36, 0.13, 0.13, color, sharp: 0.8);
  _roundBox(m.trim, v3(-0.68, 0.90, 0), 0.07, 0.075, 0.085, _dark);
  _lamp(m, 1.10, 0.50, 0.30, 0.05, 0.03, _headlight, 1);
  _lamp(m, -1.98, 0.52, 0.12, 0.08, 0.04, _tail, -1);
  _exhaust(m, -2.14, 0.42, 0.24, 0.045);
}

/// Arxar: baland, qora himoyali, oldida qayrilgan shox quvurlar.
void _arxar(CarModel m, Color color) {
  final deep = Color.lerp(color, _dark, 0.3)!;
  m
    ..frontX = 1.24
    ..rearX = -1.20
    ..wheelZ = 0.86
    ..frontR = 0.47
    ..rearR = 0.47
    ..halfWidth = 0.16;
  final shell = _Shell(const [
    (-1.98, 0.88, 0.58, 1.16, 0.03), (-1.55, 0.94, 0.52, 1.20, 0.03), //
    (-0.60, 0.95, 0.46, 1.19, 0.03), (0.50, 0.95, 0.46, 1.17, 0.04),
    (1.10, 0.95, 0.50, 1.13, 0.06), (1.65, 0.91, 0.54, 1.05, 0.06),
    (1.98, 0.83, 0.58, 0.96, 0.04),
  ], arches: const [(1.24, 0.47, 0.56), (-1.20, 0.47, 0.56)], round: 0.16);
  shell
    ..build(m.paint, (x, f) => f < 0.2 ? _soft : color)
    ..underside(m.trim, m.wheelZ, m.halfWidth)
    ..flares(m.trim, _soft, 0.10, 0.055)
    ..sideLine(m.trim, 0.58, 0.22, 0.58, 0.95, 0.008)
    ..sideLine(m.trim, -0.12, 0.22, -0.12, 0.95, 0.008)
    ..sideLine(m.trim, -0.62, 0.42, -0.62, 0.95, 0.008)
    ..topBand(m.paint, 1.02, 1.72, -0.42, 0.42, deep)
    ..star(m.paint, 0.24, 0.62, 0.19, _cream, _turquoise);
  const _Cabin(0.94, 1.19, 0.52, 1.70, -1.48, 1.72, -1.78, 1.20, 0.83, 0.71)
      .build(m, color, pillars: const [0.36, 0.68]);
  _mirrors(m, 0.70, 1.30, 0.86, color);
  _lamp(m, 1.94, 0.84, 0.56, 0.13, 0.085, _headlight, 1);
  _lamp(m, -1.96, 0.98, 0.70, 0.07, 0.13, _tail, -1);
  // Panjara va himoya bamperlari.
  _roundBox(m.trim, v3(1.95, 0.84, 0), 0.07, 0.09, 0.36, _dark);
  for (var i = 0; i < 7; i++) {
    m.metal.box(v3(2.02, 0, (i - 3) * 0.10), 0.012, 0.018, 0.77, 0.91, _steel);
  }
  _roundBox(m.trim, v3(1.98, 0.60, 0), 0.13, 0.085, 0.80, _soft);
  _roundBox(m.trim, v3(-1.98, 0.62, 0), 0.12, 0.085, 0.80, _soft);
  for (final s in const [-1.0, 1.0]) {
    // Shox: bamperdan chiqib, chiroq atrofida spiral bo'lib qayriladi.
    m.metal.tube([
      for (var i = 0; i <= 22; i++)
        () {
          final t = i / 22, a = -1.1 + t * 4.6, r = 0.27 - 0.13 * t;
          return v3(2.10 + 0.05 * math.sin(t * math.pi),
              0.86 + math.sin(a) * r, s * (0.55 + math.cos(a) * r));
        }(),
    ], (t) => 0.040 - 0.022 * t, const Color(0xFFD8C39A), sides: 9);
    // Zinapoya va loydan himoya.
    m.trim.tube([v3(-0.62, 0.42, s * 0.99), v3(0.66, 0.42, s * 0.99)],
        (_) => 0.045, _soft);
    m.trim.box(v3(-1.80, 0, s * 0.86), 0.015, 0.14, 0.26, 0.56, _dark);
    // Tom yuk panjarasi.
    m.trim.tube([v3(0.36, 1.86, s * 0.66), v3(-1.42, 1.88, s * 0.66)],
        (_) => 0.022, _dark, sides: 6);
    for (final x in const [0.30, -0.52, -1.36]) {
      m.trim.box(v3(x, 0, s * 0.66), 0.02, 0.02, 1.70, 1.87, _dark);
    }
  }
  for (final x in const [0.20, -0.30, -0.80, -1.30]) {
    m.trim.tube([v3(x, 1.86, -0.66), v3(x, 1.86, 0.66)], (_) => 0.018, _dark,
        sides: 6);
  }
  _roundBox(m.trim, v3(-0.98, 1.99, 0.08), 0.36, 0.12, 0.42,
      const Color(0xFF8C6B45), sharp: 0.35);
  _roundBox(m.trim, v3(-0.32, 1.96, -0.18), 0.22, 0.09, 0.26,
      const Color(0xFF4F6B55), sharp: 0.45);
  // Tomdagi chiroqlar qatori.
  for (final z in const [-0.42, -0.14, 0.14, 0.42]) {
    _roundBox(m.trim, v3(0.40, 1.87, z), 0.06, 0.065, 0.11, _dark);
    _roundBox(m.lights, v3(0.43, 1.87, z), 0.045, 0.045, 0.085, _headlight);
  }
  // Orqadagi zaxira g'ildirak.
  final c = v3(-2.12, 0.98, 0);
  m.trim.tube([
    for (var i = 0; i <= 24; i++)
      c + v3(0, math.cos(i * math.pi / 12) * 0.27, math.sin(i * math.pi / 12) * 0.27),
  ], (_) => 0.095, _dark, sides: 10);
  _roundBox(m.metal, c, 0.05, 0.17, 0.17, const Color(0xFF8B9099), sharp: 1);
  _exhaust(m, -2.12, 0.45, 0.38, 0.045);
}

/// Qo'rg'on: keng yelkali, uzun kapotli, panjarasi qal'a tishlaridek.
void _qorgon(CarModel m, Color color) {
  final deep = Color.lerp(color, _dark, 0.4)!;
  m
    ..frontX = 1.34
    ..rearX = -1.30
    ..wheelZ = 0.95
    ..frontR = 0.43
    ..rearR = 0.43
    ..halfWidth = 0.18;
  final shell = _Shell(const [
    (-2.12, 1.00, 0.42, 1.00, 0.04), (-1.70, 1.09, 0.32, 1.06, 0.05), //
    (-1.10, 1.12, 0.26, 1.05, 0.05), (-0.20, 1.04, 0.24, 1.00, 0.05),
    (0.60, 1.05, 0.25, 1.03, 0.07), (1.35, 1.12, 0.28, 1.05, 0.09),
    (1.80, 1.06, 0.32, 1.00, 0.07), (2.06, 0.98, 0.36, 0.93, 0.04),
  ], arches: const [(1.34, 0.43, 0.51), (-1.30, 0.43, 0.51)], round: 0.14);
  shell
    ..build(m.paint, (x, f) => f < 0.14 ? _soft : color)
    ..underside(m.trim, m.wheelZ, m.halfWidth)
    ..flares(m.paint, deep, 0.10, 0.05)
    ..sideLine(m.trim, 0.42, 0.18, 0.42, 0.95, 0.009)
    ..sideLine(m.trim, -0.66, 0.18, -0.66, 0.95, 0.009)
    ..sideLine(m.trim, -0.66, 0.18, 0.42, 0.18, 0.009)
    ..topBand(m.paint, 0.70, 1.98, -0.62, -0.50, _cream)
    ..topBand(m.paint, 0.70, 1.98, 0.50, 0.62, _cream)
    ..star(m.paint, -0.12, 0.56, 0.24, _cream, _turquoise);
  const _Cabin(0.44, 1.05, -0.06, 1.42, -0.98, 1.42, -1.44, 1.10, 0.86, 0.68)
      .build(m, color, pillars: const [0.60]);
  _mirrors(m, 0.20, 1.14, 0.90, color);
  _lamp(m, 2.00, 0.76, 0.80, 0.09, 0.09, _headlight, 1);
  _lamp(m, -2.08, 0.80, 0.66, 0.26, 0.05, _tail, -1);
  // Qal'a tishlari: metall panjara.
  _roundBox(m.trim, v3(2.02, 0.68, 0), 0.08, 0.17, 0.64, _dark, sharp: 0.3);
  for (var i = 0; i < 7; i++) {
    final z = (i - 3) * 0.17;
    _roundBox(m.metal, v3(2.10, i.isEven ? 0.69 : 0.63, z), 0.035,
        i.isEven ? 0.16 : 0.10, 0.052, _steel, sharp: 0.3);
  }
  _roundBox(m.metal, v3(2.10, 0.44, 0), 0.11, 0.075, 1.00,
      const Color(0xFF8F959F), sharp: 0.35);
  _roundBox(m.metal, v3(-2.14, 0.48, 0), 0.09, 0.075, 0.98,
      const Color(0xFF8F959F), sharp: 0.35);
  // Kapotdagi havo olish qutisi.
  _roundBox(m.paint, v3(1.12, 1.17, 0), 0.40, 0.11, 0.31, deep, sharp: 0.4);
  _roundBox(m.trim, v3(1.49, 1.19, 0), 0.05, 0.065, 0.25, _dark, sharp: 0.3);
  for (final s in const [-1.0, 1.0]) {
    // Yon tutun quvurlari.
    m.metal.tube([
      v3(0.55, 0.32, s * 1.10),
      v3(-0.55, 0.32, s * 1.10),
      v3(-0.72, 0.36, s * 1.13),
    ], (_) => 0.055, _steel, sides: 10);
    m.trim.tube([v3(-0.72, 0.36, s * 1.13), v3(-0.735, 0.364, s * 1.133)],
        (_) => 0.045, _dark, sides: 10);
    // Orqa kabina ustunlari.
    m.trim.tube([
      v3(-0.98, 1.44, s * 0.62),
      v3(-1.30, 1.36, s * 0.66),
      v3(-1.72, 1.08, s * 0.70),
    ], (_) => 0.045, _dark, sides: 8);
  }
  _exhaust(m, -2.20, 0.42, 0.38, 0.06);
}

/// Nitro alangasi (ochiq ko'k konus, ichida oq).
MeshBuilder buildFlame() {
  final m = MeshBuilder();
  const n = 8;
  for (final (r, len, c) in const [
    (0.17, 1.7, Color(0xB338D9F5)),
    (0.09, 1.0, Color(0xFFFFFFFF)),
  ]) {
    for (final z in const [-0.38, 0.38]) {
      final tip = v3(-2.1 - len, 0.45, z);
      for (var i = 0; i < n; i++) {
        final a = _ring(i, n), b = _ring(i + 1, n);
        m.tri(
            v3(-2.1, 0.45 + a.$2 * r, z + a.$1 * r),
            v3(-2.1, 0.45 + b.$2 * r, z + b.$1 * r),
            tip,
            c,
            v3(0, a.$2 + b.$2, a.$1 + b.$1),
            colorC: c.withValues(alpha: 0));
      }
    }
  }
  return m;
}

/// Fara nuri: yo'lga tushgan, uzoqda so'nadigan yorug'lik.
MeshBuilder buildBeams() {
  const near = Color(0x70FFF0C0), far = Color(0x00FFF0C0);
  return MeshBuilder()
    ..quad(v3(2.2, 0.05, -0.7), v3(2.2, 0.05, 0.7), v3(17, 0.05, 5),
        v3(17, 0.05, -5), near, v3(0, 1, 0),
        far: far);
}

/// Real soya o'chirilgan qurilmalar uchun yumaloq soya.
MeshBuilder buildBlobShadow() {
  final m = MeshBuilder();
  const n = 14;
  for (var i = 0; i < n; i++) {
    final a = _ring(i, n), b = _ring(i + 1, n);
    m.tri(v3(0, 0.03, 0), v3(a.$1 * 2.6, 0.03, a.$2 * 1.5),
        v3(b.$1 * 2.6, 0.03, b.$2 * 1.5), const Color(0x99000000), v3(0, 1, 0),
        colorB: const Color(0x00000000), colorC: const Color(0x00000000));
  }
  return m;
}

(double, double) _ring(int i, int n) {
  final a = i * 2 * math.pi / n;
  return (math.cos(a), math.sin(a));
}
