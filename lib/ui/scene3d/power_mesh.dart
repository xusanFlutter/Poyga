import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:vector_math/vector_math.dart' show Vector3;

import '../../core/arena.dart';
import '../power_art.dart';
import '../theme.dart';
import 'mesh_builder.dart';

const _sand = Palette.sand;

/// Yo'l ustida aylanib turadigan koshin yulduzi va uning ustidagi belgi.
/// Yulduz ZY tekisligida, old tomoni ±X.
MeshBuilder buildPickup(Power p) {
  final color = powerColor(p);
  final dark = Color.lerp(color, const Color(0xFF0D1B3E), 0.45)!;
  final m = MeshBuilder();
  Vector3 at(int i, double x, double k) {
    final a = i * math.pi / 8, r = (i.isEven ? 0.95 : 0.74) * k;
    return v3(x, math.cos(a) * r, math.sin(a) * r);
  }

  for (final s in const [-1.0, 1.0]) {
    final out = v3(s, 0, 0);
    for (var i = 0; i < 16; i++) {
      m
        ..tri(v3(s * 0.10, 0, 0), at(i, s * 0.10, 0.84), at(i + 1, s * 0.10, 0.84),
            color, out)
        ..quad(at(i, s * 0.10, 0.84), at(i + 1, s * 0.10, 0.84),
            at(i + 1, s * 0.06, 1), at(i, s * 0.06, 1), _sand, out);
    }
    void bar(double z0, double y0, double z1, double y1, double w) {
      final d = v3(0, y1 - y0, z1 - z0).normalized();
      final n = out.cross(d) * w;
      final a = v3(s * 0.13, y0, z0), b = v3(s * 0.13, y1, z1);
      m.quad(a - n, b - n, b + n, a + n, _sand, out);
    }

    void shape(List<(double, double)> v) {
      for (var i = 1; i + 1 < v.length; i++) {
        m.tri(v3(s * 0.13, v[0].$2, v[0].$1), v3(s * 0.13, v[i].$2, v[i].$1),
            v3(s * 0.13, v[i + 1].$2, v[i + 1].$1), _sand, out);
      }
    }

    switch (p) {
      case Power.burgut:
        for (final k in const [-1.0, 1.0]) {
          shape([(0, 0.05), (k * 0.3, 0.34), (k * 0.6, 0.16), (k * 0.1, -0.2)]);
        }
        shape(const [(0, 0.36), (0.13, 0.1), (0.13, -0.42), (-0.13, -0.42),
            (-0.13, 0.1)]);
      case Power.gumbaz:
        shape(const [(0, 0.55), (0.2, 0.28), (0.42, 0.06), (0.34, -0.2),
            (-0.34, -0.2), (-0.42, 0.06), (-0.2, 0.28)]);
        bar(-0.42, -0.34, 0.42, -0.34, 0.07);
      case Power.shamol:
        bar(-0.45, 0.28, 0.35, 0.34, 0.06);
        bar(-0.5, 0, 0.5, 0.06, 0.06);
        bar(-0.45, -0.28, 0.2, -0.22, 0.06);
      case Power.boron:
        for (final (y, w) in const [
          (0.4, 0.5), (0.14, 0.36), (-0.12, 0.23), (-0.36, 0.1), //
        ]) {
          bar(-w, y, w, y, 0.07);
        }
      case Power.arqon:
        for (var i = 0; i < 10; i++) {
          final a = i * math.pi / 5, b = (i + 1) * math.pi / 5;
          bar(math.cos(a) * 0.34, 0.12 + math.sin(a) * 0.26,
              math.cos(b) * 0.34, 0.12 + math.sin(b) * 0.26, 0.05);
        }
        bar(-0.2, -0.1, -0.36, -0.48, 0.05);
      case Power.usta:
        bar(-0.24, -0.42, 0.14, 0.2, 0.07);
        bar(-0.1, 0.36, 0.38, 0.06, 0.14);
    }
  }
  for (var i = 0; i < 16; i++) {
    m.quad(at(i, -0.06, 1), at(i + 1, -0.06, 1), at(i + 1, 0.06, 1),
        at(i, 0.06, 1), dark, at(i, 0, 1) + at(i + 1, 0, 1));
  }
  return m;
}

/// Burgut tanasi: burni +X.
MeshBuilder buildEagleBody() {
  const brown = Color(0xFF6B4226), tail = Color(0xFFF1E4C8);
  return MeshBuilder()
    ..loft([
      (-0.85, 0.10, 0.08, -0.05, 0.08),
      (-0.30, 0.24, 0.18, -0.18, 0.20),
      (0.35, 0.24, 0.18, -0.16, 0.24),
      (0.75, 0.14, 0.10, 0.00, 0.26),
    ], brown)
    ..loft([(0.70, 0.13, 0.11, 0.02, 0.30), (1.00, 0.10, 0.07, 0.06, 0.26)],
        tail)
    ..loft([(1.00, 0.05, 0.04, 0.08, 0.20), (1.22, 0.01, 0.01, 0.02, 0.06)],
        Palette.saffron)
    ..loft([(-1.35, 0.34, 0.34, 0.0, 0.03), (-0.80, 0.10, 0.10, 0.0, 0.05)],
        tail);
}

/// Bitta qanot; [side] tomonga yoyilgan, bo'g'imi markazda.
MeshBuilder buildEagleWing(double side) {
  const brown = Color(0xFF7D4E2D), tip = Color(0xFF3B2416);
  final m = MeshBuilder();
  final a = v3(0.35, 0.1, side * 0.15), b = v3(-0.4, 0.1, side * 0.15);
  final c = v3(-0.35, 0.12, side * 1.2), d = v3(0.42, 0.12, side * 1.1);
  final e = v3(-0.55, 0.06, side * 2.1);
  for (final up in const [1.0, -1.0]) {
    m
      ..quad(a, b, c, d, brown, v3(0, up, 0))
      ..tri(d, c, e, tip, v3(0, up, 0));
  }
  return m;
}

/// Mashina ustidagi himoya: qovurg'ali gumbaz, tepasida qubba.
MeshBuilder buildShield() {
  const n = 16;
  const glass = Color(0x1C2EC4B6), rib = Color(0x58BFF6F0);
  const rings = [(2.6, 0.0), (2.65, 0.6), (2.15, 1.25), (1.15, 1.8), (0.0, 2.25)];
  final m = MeshBuilder();
  Vector3 p((double, double) r, double i) {
    final a = i * 2 * math.pi / n;
    return v3(math.cos(a) * r.$1, r.$2, math.sin(a) * r.$1 * 0.72);
  }

  for (var k = 0; k + 1 < rings.length; k++) {
    for (var i = 0; i < n; i++) {
      final out = p(rings[k], i + 0.5);
      m
        ..quad(p(rings[k], i * 1.0), p(rings[k], i + 0.86),
            p(rings[k + 1], i + 0.86), p(rings[k + 1], i * 1.0), glass, out)
        ..quad(p(rings[k], i + 0.86), p(rings[k], i + 1.0),
            p(rings[k + 1], i + 1.0), p(rings[k + 1], i + 0.86), rib, out);
    }
  }
  return m;
}

/// Qum bo'roni: yo'lni to'sgan aylanuvchi qatlamlar.
MeshBuilder buildStorm() {
  final m = MeshBuilder();
  final rnd = math.Random(4);
  for (var k = 0; k < 34; k++) {
    final a = rnd.nextDouble() * 2 * math.pi, d = 2 + rnd.nextDouble() * 9;
    final y = 0.2 + rnd.nextDouble() * 4.5, w = 2 + rnd.nextDouble() * 3;
    final c = v3(math.cos(a) * d, y, math.sin(a) * d);
    final t = v3(-math.sin(a), 0.12, math.cos(a)) * w;
    final h = v3(0, 0.7 + rnd.nextDouble() * 1.1, 0);
    final color = Color.lerp(const Color(0x60D9A441), const Color(0x70B98B5E),
        rnd.nextDouble())!;
    m.quad(c - t, c - h, c + t, c + h, color, v3(math.cos(a), 0, math.sin(a)));
  }
  return m;
}

/// Bir birlik uzunlikdagi arqon (+X bo'ylab): kerakli uzunlikka cho'ziladi.
MeshBuilder buildRope() {
  final m = MeshBuilder();
  for (var i = 0; i < 8; i++) {
    final c = i.isEven ? const Color(0xFFE9D3A0) : const Color(0xFF9B5DA8);
    m.loft([(i / 8, 0.07, 0.07, -0.07, 0.07),
        ((i + 1) / 8, 0.07, 0.07, -0.07, 0.07)], c);
  }
  return m;
}

/// Shamol: mashina ortidan cho'zilgan oqish yo'llar.
MeshBuilder buildWind() {
  final m = MeshBuilder();
  const near = Color(0xA0DCEBFF), far = Color(0x00DCEBFF);
  for (final (y, z, len) in const [
    (0.5, -1.25, 5.0), (1.1, -1.05, 3.6), (0.5, 1.25, 4.4), (1.2, 1.0, 5.4), //
    (1.6, 0.3, 3.8), (0.8, -0.2, 4.6),
  ]) {
    m.quad(v3(-1.4, y - 0.05, z), v3(-1.4, y + 0.05, z),
        v3(-1.4 - len, y + 0.02, z * 1.15), v3(-1.4 - len, y - 0.02, z * 1.15),
        near, v3(0, 0, z >= 0 ? 1 : -1),
        far: far);
  }
  return m;
}
