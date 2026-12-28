import 'dart:math' as math;
import 'dart:ui' show Color;

import 'mesh_builder.dart';

const _dark = Color(0xFF15171C);
const _glass = Color(0xFF26384A);

/// Kuzov: burni +X tomonda, g'ildiraklar alohida ([buildWheels]) — shunda
/// burilishda faqat kuzov og'adi.
MeshBuilder buildCarBody(Color color) {
  final dark = Color.lerp(color, _dark, 0.35)!;
  final m = MeshBuilder()
    // Asosiy korpus.
    ..loft([
      (-2.08, 0.86, 0.80, 0.42, 0.86),
      (-1.75, 0.98, 0.88, 0.28, 0.98),
      (-0.70, 1.00, 0.90, 0.24, 0.95),
      (0.55, 1.00, 0.88, 0.24, 0.88),
      (1.55, 0.98, 0.80, 0.26, 0.70),
      (2.10, 0.84, 0.64, 0.34, 0.52),
    ], color, sides: color, front: dark, back: dark)
    // Oynalar va tom.
    ..loft([
      (-1.45, 0.80, 0.60, 0.94, 1.02),
      (-0.80, 0.82, 0.58, 0.94, 1.32),
      (0.05, 0.82, 0.58, 0.90, 1.32),
      (0.85, 0.80, 0.66, 0.82, 0.90),
    ], _glass)
    ..loft([
      (-0.86, 0.60, 0.56, 1.31, 1.37),
      (0.08, 0.60, 0.56, 1.31, 1.37),
    ], color)
    // Kapotdagi oq chiziqlar.
    ..flat(v3(0.95, 0.875, -0.30), v3(0.95, 0.875, -0.12),
        v3(1.52, 0.73, -0.12), v3(1.52, 0.73, -0.30), const Color(0xFFF4F1EA))
    ..flat(v3(0.95, 0.875, 0.12), v3(0.95, 0.875, 0.30), v3(1.52, 0.73, 0.30),
        v3(1.52, 0.73, 0.12), const Color(0xFFF4F1EA))
    // Bo'sag'a va orqa qanot.
    ..loft([(-1.0, 1.06, 1.04, 0.20, 0.32), (1.0, 1.06, 1.04, 0.20, 0.32)],
        _dark)
    ..loft([(-2.18, 0.94, 0.94, 1.26, 1.32), (-1.80, 0.94, 0.94, 1.22, 1.27)],
        dark);
  for (final z in const [-0.6, 0.6]) {
    m.box(v3(-1.95, 0, z), 0.05, 0.04, 0.85, 1.25, _dark);
  }
  return m;
}

/// Faralar va orqa chiroqlar: yorug'likka bog'liq bo'lmagan rang.
MeshBuilder buildCarLights() {
  final m = MeshBuilder();
  for (final s in const [-1.0, 1.0]) {
    final a = s * 0.42, b = s * 0.72;
    m
      ..quad(v3(2.115, 0.40, a), v3(2.115, 0.40, b), v3(2.115, 0.50, b * 0.88),
          v3(2.115, 0.50, a), const Color(0xFFFFF6D0), v3(1, 0, 0))
      ..quad(v3(-2.095, 0.62, a), v3(-2.095, 0.62, b), v3(-2.095, 0.76, b),
          v3(-2.095, 0.76, a), const Color(0xFFFF3B2F), v3(-1, 0, 0));
  }
  return m;
}

MeshBuilder buildWheels() {
  final m = MeshBuilder();
  for (final x in const [-1.28, 1.30]) {
    for (final z in const [-0.93, 0.93]) {
      m.wheel(v3(x, 0.36, z), 0.36, 0.14, _dark, const Color(0xFFB8BDC4));
    }
  }
  return m;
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
