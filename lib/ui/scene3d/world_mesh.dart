import 'dart:math' as math;
import 'dart:ui' show Color, Offset;

import 'package:vector_math/vector_math.dart' show Vector3;

import '../../core/track.dart';
import '../theme.dart';
import '../track_art.dart';
import 'mesh_builder.dart';

/// O'yin birligi -> metr. Mashina (52 birlik) taxminan 4 metr bo'ladi.
const worldScale = 0.08;

/// O'yin tekisligi (x o'ngga, y pastga) -> 3D (y yuqoriga, z kuzatuvchiga).
/// O'ng qo'l tizimida o'ngga burilish 3D'da ham o'ngga burilish bo'lib qoladi.
Vector3 toWorld(double x, double y, [double h = 0]) =>
    v3(x * worldScale, h, y * worldScale);

/// 3D manzara ranglari.
class SkyColors {
  const SkyColors(this.zenith, this.mid, this.horizon, this.hills, this.hillsFar);

  final Color zenith, mid, horizon, hills, hillsFar;

  static SkyColors of(TrackTheme t) => switch (t) {
        TrackTheme.steppe => const SkyColors(Color(0xFF2F7FCB), Color(0xFF8FC6EA),
            Color(0xFFF7DDB0), Color(0xFFB98B5E), Color(0xFFD3AE82)),
        TrackTheme.mountain => const SkyColors(Color(0xFF2B78D0), Color(0xFF86C0F0),
            Color(0xFFD5ECF7), Color(0xFF4B7A5C), Color(0xFF7C9DB5)),
        TrackTheme.night => const SkyColors(Color(0xFF060A1E), Color(0xFF18153F),
            Color(0xFF3A2A66), Color(0xFF141B3A), Color(0xFF221F4C)),
      };
}

/// Trassaning o'zgarmas geometriyasi: [lit] yoritiladi, [glow] o'zi porlaydi.
class WorldMesh {
  WorldMesh(this.track)
      : colors = TrackColors.of(track.theme),
        _art = TrackArt.of(track) {
    _ground();
    _road();
    _walls();
    _gantry();
    _decor();
  }

  final Track track;
  final TrackColors colors;
  final TrackArt _art;
  final lit = MeshBuilder();
  final glow = MeshBuilder();

  static const _white = Color(0xFFF1EEE6);
  static const _black = Color(0xFF17191F);
  static final _up = v3(0, 1, 0);

  Vector3 _at(int i, double lateral, [double h = 0]) {
    final k = i % track.count;
    final a = track.angles[k];
    return toWorld(track.xs[k] - math.sin(a) * lateral,
        track.ys[k] + math.cos(a) * lateral, h);
  }

  void _strip(int i, double l0, double l1, double h, Color c) => lit.flat(
      _at(i, l0, h), _at(i, l1, h), _at(i + 1, l1, h), _at(i + 1, l0, h), c);

  void _ground() {
    final b = _art.bounds.inflate(18000);
    lit.flat(toWorld(b.left, b.top, -0.06), toWorld(b.right, b.top, -0.06),
        toWorld(b.right, b.bottom, -0.06), toWorld(b.left, b.bottom, -0.06),
        colors.ground);
    for (final s in _art.spots) {
      // Yer dog'lari: yo'l ostida qoladigan yassi oltiburchaklar.
      final c = toWorld(s.pos.dx, s.pos.dy, -0.03);
      final r = s.r * worldScale * 1.2;
      for (var i = 0; i < 6; i++) {
        final a = i * math.pi / 3, b = (i + 1) * math.pi / 3;
        lit.tri(
            c,
            c + v3(math.cos(a) * r, 0, math.sin(a) * r * 0.6),
            c + v3(math.cos(b) * r, 0, math.sin(b) * r * 0.6),
            colors.groundDetail,
            _up);
      }
    }
  }

  void _road() {
    const edge = Track.roadHalf, inner = Track.roadHalf - 5;
    final road2 = Color.lerp(colors.road, _black, 0.08)!;
    for (var i = 0; i < track.count; i++) {
      // Navbatma-navbat och-to'q bo'laklar tezlik hissini beradi.
      final road = (i ~/ 4).isEven ? colors.road : road2;
      for (final s in const [-1.0, 1.0]) {
        _strip(i, s * edge, s * Track.wallHalf, 0, colors.shoulder);
        _strip(i, s * inner, s * edge, 0, _white);
      }
      _strip(i, -inner, inner, 0, road);
      if (i % 5 < 2) {
        _strip(i, -2.5, 2.5, 0.015, const Color(0xFFB9B8B4));
      }
      final k = track.curvature[i];
      if (k.abs() > 1 / 620) {
        final c = i.isEven ? const Color(0xFFD7352C) : _white;
        final s = k.sign;
        final a0 = _at(i, s * (edge - 14)), a1 = _at(i + 1, s * (edge - 14));
        final b0 = _at(i, s * (edge + 4), 0.09);
        final b1 = _at(i + 1, s * (edge + 4), 0.09);
        lit
          ..flat(a0..y = 0.02, b0, b1, a1..y = 0.02, c)
          ..quad(b0, b1, _at(i + 1, s * (edge + 4)), _at(i, s * (edge + 4)), c,
              b0 - a0);
      }
    }
    // Start chizig'i.
    const n = 12;
    const w = inner * 2 / n;
    final a = track.angles[0];
    Vector3 p(double along, double lat) => toWorld(
        track.xs[0] + math.cos(a) * along - math.sin(a) * lat,
        track.ys[0] + math.sin(a) * along + math.cos(a) * lat,
        0.02);
    for (var c = 0; c < 2; c++) {
      for (var i = 0; i < n; i++) {
        final x = (c - 1) * w, l = -inner + i * w;
        lit.flat(p(x, l), p(x, l + w), p(x + w, l + w), p(x + w, l),
            (i + c).isEven ? _white : _black);
      }
    }
  }

  void _walls() {
    const h = 0.75, t = 6.0;
    final night = track.theme == TrackTheme.night;
    for (var i = 0; i < track.count; i++) {
      final c = (i ~/ 4).isEven ? colors.wall : _white;
      for (final s in const [-1.0, 1.0]) {
        final l0 = s * Track.wallHalf, l1 = s * (Track.wallHalf + t);
        final a = _at(i, l0), b = _at(i + 1, l0);
        final a1 = _at(i, l0, h), b1 = _at(i + 1, l0, h);
        final c1 = _at(i + 1, l1, h), d1 = _at(i, l1, h);
        final inward = a - _at(i, l1);
        lit
          ..quad(a, b, b1, a1, night ? colors.shoulder : c, inward)
          ..quad(_at(i, l1), _at(i + 1, l1), c1, d1, night ? colors.shoulder : c,
              -inward);
        // Tunda devor tepasi neon chiziq bo'lib yonadi.
        (night ? glow : lit).flat(a1, b1, c1, d1, night ? colors.wall : c);
      }
    }
  }

  void _gantry() {
    final a = track.angles[0];
    const lat = Track.wallHalf + 14, h0 = 5.2, h1 = 6.6;
    for (final s in const [-1.0, 1.0]) {
      final p = _at(0, s * lat);
      lit.box(p, 0.28, 0.28, 0, h1 + 0.3, Palette.cobaltLight, angle: -a);
    }
    const n = 24;
    Vector3 p(double l, double along, double h) => toWorld(
        track.xs[0] + math.cos(a) * along - math.sin(a) * l,
        track.ys[0] + math.sin(a) * along + math.cos(a) * l,
        h);
    final fwd = p(0, 1, 0) - p(0, 0, 0);
    for (var i = 0; i < n; i++) {
      final l0 = -lat + i * 2 * lat / n, l1 = -lat + (i + 1) * 2 * lat / n;
      for (var r = 0; r < 2; r++) {
        final y0 = h0 + r * (h1 - h0) / 2, y1 = h0 + (r + 1) * (h1 - h0) / 2;
        final c = (i + r).isEven ? _white : _black;
        for (final s in const [-1.0, 1.0]) {
          lit.quad(p(l0, s * 3, y0), p(l1, s * 3, y0), p(l1, s * 3, y1),
              p(l0, s * 3, y1), c, fwd * s);
        }
      }
    }
  }

  void _decor() {
    final rnd = math.Random(11);
    final near = _art.bounds.inflate(1500);
    var n = 0;
    for (final d in _art.decor) {
      if (!near.contains(d.pos)) continue;
      n++;
      final p = _groundPoint(d.pos);
      final r = d.r * worldScale;
      switch (track.theme) {
        case TrackTheme.steppe:
          n % 14 == 0 ? _dome(p, r + 0.8, rnd) : _bush(p, r, rnd);
        case TrackTheme.mountain:
          n % 9 == 0 ? _rock(p, r, rnd) : _spruce(p, r, rnd);
        case TrackTheme.night:
          _tower(p, r, rnd);
      }
    }
  }

  Vector3 _groundPoint(Offset o) => toWorld(o.dx, o.dy, -0.06);

  Color _vary(Color c, math.Random rnd) =>
      Color.lerp(c, rnd.nextBool() ? _white : _black, rnd.nextDouble() * 0.14)!;

  void _bush(Vector3 p, double r, math.Random rnd) {
    final h = r * (1.3 + rnd.nextDouble() * 0.5), ph = rnd.nextDouble() * 3;
    lit
      ..lathe(p, [(r * 0.13, 0), (r * 0.1, h * 0.45)], 5,
          const Color(0xFF7A5636))
      ..lathe(
          p,
          [
            (r * 0.45, h * 0.3), (r * 0.95, h * 0.55), (r * 0.85, h * 0.85),
            (r * 0.4, h * 1.1), (0, h * 1.18), //
          ],
          7,
          _vary(colors.decor, rnd),
          topColor: _vary(colors.decorTop, rnd),
          phase: ph);
  }

  void _spruce(Vector3 p, double r, math.Random rnd) {
    final h = r * (2.6 + rnd.nextDouble() * 1.2);
    final c = _vary(colors.decor, rnd), t = _vary(colors.decorTop, rnd);
    lit.lathe(p, [(r * 0.14, 0), (r * 0.12, h * 0.2)], 5,
        const Color(0xFF5B4030));
    for (var k = 0; k < 3; k++) {
      final y = h * (0.16 + k * 0.25), w = r * (0.9 - k * 0.22);
      lit.lathe(p, [(w, y), (0, y + h * 0.38)], 7, Color.lerp(c, t, k / 2)!,
          phase: k * 0.4);
    }
  }

  void _rock(Vector3 p, double r, math.Random rnd) => lit.lathe(
      p,
      [(r * 0.9, 0), (r * 0.7, r * 0.5), (r * 0.25, r * 0.95), (0, r)],
      5,
      const Color(0xFF7C8086),
      topColor: const Color(0xFFB4B8BC),
      phase: rnd.nextDouble() * 3);

  /// Feruza gumbazli maqbara — Samarqand manzarasi uchun.
  void _dome(Vector3 p, double r, math.Random rnd) {
    const brick = Color(0xFFD9A866), tile = Color(0xFF1C9FA6);
    final w = r * 0.62, h = r * 1.15, a = rnd.nextDouble() * 3;
    lit
      ..box(p, w, w, 0, h, brick, angle: a)
      ..box(p, w * 1.05, w * 1.05, h, h * 1.08, const Color(0xFF2456A6),
          angle: a)
      ..lathe(p, [(w * 0.72, h * 1.08), (w * 0.72, h * 1.4)], 10, brick)
      ..lathe(
          p,
          [
            (w * 0.74, h * 1.4), (w * 0.82, h * 1.6), (w * 0.7, h * 1.88),
            (w * 0.36, h * 2.12), (0, h * 2.3), //
          ],
          10,
          tile,
          topColor: const Color(0xFF45CFCB));
  }

  void _tower(Vector3 p, double r, math.Random rnd) {
    final w = r * 0.72, h = 6 + rnd.nextDouble() * rnd.nextDouble() * 34;
    final a = (rnd.nextInt(6)) * math.pi / 12;
    lit.box(p, w, w, 0, h, _vary(colors.decorTop, rnd),
        angle: a, top: colors.decor);
    final ux = v3(math.cos(a), 0, -math.sin(a));
    final uz = v3(math.sin(a), 0, math.cos(a));
    const lights = [Color(0xFFFFD166), Color(0xFFFFE9B0), Color(0xFF7FE3FF)];
    for (final (n, t) in [(ux, uz), (-ux, uz), (uz, ux), (-uz, ux)]) {
      for (var y = 1.6; y + 1.4 < h; y += 2.6) {
        for (final s in const [-0.5, 0.0, 0.5]) {
          if (rnd.nextDouble() > 0.42) continue;
          final c = p + n * (w + 0.03) + t * (s * w * 1.1) + v3(0, y, 0);
          final hx = t * (w * 0.17), hy = v3(0, 0.55, 0);
          glow.quad(c - hx - hy, c + hx - hy, c + hx + hy, c - hx + hy,
              lights[rnd.nextInt(3)], n);
        }
      }
    }
  }
}

/// Kamera bilan birga yuradigan osmon: gradient, quyosh/yulduz va tog'lar.
MeshBuilder buildSky(TrackTheme theme) {
  final sky = SkyColors.of(theme), m = MeshBuilder();
  const radius = 900.0, sides = 40;
  Vector3 p(double az, double el, [double r = radius]) => v3(
      math.cos(az) * math.cos(el) * r,
      math.sin(el) * r,
      math.sin(az) * math.cos(el) * r);
  Color at(double el) => el < 0.18
      ? Color.lerp(sky.horizon, sky.mid, (el / 0.18).clamp(0.0, 1.0))!
      : Color.lerp(sky.mid, sky.zenith, ((el - 0.18) / 0.8).clamp(0.0, 1.0))!;
  const rings = [-0.12, 0.0, 0.08, 0.18, 0.32, 0.55, 0.9, math.pi / 2];
  for (var k = 0; k + 1 < rings.length; k++) {
    for (var i = 0; i < sides; i++) {
      final a = i * 2 * math.pi / sides, b = (i + 1) * 2 * math.pi / sides;
      final c = p((a + b) / 2, (rings[k] + rings[k + 1]) / 2);
      m.quad(p(a, rings[k]), p(b, rings[k]), p(b, rings[k + 1]),
          p(a, rings[k + 1]), at(rings[k]), -c,
          far: at(rings[k + 1]));
    }
  }
  final rnd = math.Random(5);
  if (theme == TrackTheme.night) {
    for (var i = 0; i < 260; i++) {
      final a = rnd.nextDouble() * 2 * math.pi;
      final e = 0.14 + rnd.nextDouble() * 1.2;
      final s = 0.0008 + rnd.nextDouble() * 0.0014;
      m.quad(p(a - s, e - s, 890), p(a + s, e - s, 890), p(a + s, e + s, 890),
          p(a - s, e + s, 890), const Color(0xFFE8ECFF), -p(a, e));
    }
  }
  // Quyosh yoki oy.
  const sunAz = -2.2, sunEl = 0.42;
  final sun = p(sunAz, sunEl, 880);
  final right = sun.cross(v3(0, 1, 0)).normalized();
  final up = right.cross(sun).normalized();
  final sunColor = theme == TrackTheme.night
      ? const Color(0xFFE9ECF5)
      : const Color(0xFFFFF6D8);
  for (var i = 0; i < 20; i++) {
    final a = i * math.pi / 10, b = (i + 1) * math.pi / 10;
    m.tri(
        sun,
        sun + right * (math.cos(a) * 34) + up * (math.sin(a) * 34),
        sun + right * (math.cos(b) * 34) + up * (math.sin(b) * 34),
        sunColor,
        -sun);
  }
  // Ufqdagi tog'lar, ikki qator.
  final high = theme == TrackTheme.mountain ? 2.4 : 1.0;
  for (final (r, color, amp) in [
    (870.0, sky.hillsFar, 0.075 * high),
    (840.0, sky.hills, 0.042 * high),
  ]) {
    const n = 72;
    final h = [for (var i = 0; i < n; i++) amp * (0.35 + rnd.nextDouble() * .65)];
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n, b = (i + 1) * 2 * math.pi / n;
      final snow = theme == TrackTheme.mountain && amp > 0.12;
      m.quad(p(a, -0.1, r), p(b, -0.1, r), p(b, h[(i + 1) % n], r),
          p(a, h[i], r), color, -p(a, 0),
          far: snow ? const Color(0xFFE6EEF4) : null);
    }
  }
  return m;
}
