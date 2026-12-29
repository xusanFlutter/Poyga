import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' show Vector3;

import 'mesh_builder.dart';

/// Kuzovdagi bitta ezilgan joy; [depth] — chuqurligi, metr.
class Dent {
  Dent(this.angle, this.depth);

  /// Burunga nisbatan burchak: 0 — old, pi — orqa, musbat — o'ng.
  final double angle;
  double depth;

  static const _halfLength = 2.05, _halfWidth = 0.95;

  /// Zarba nuqtasi kuzov chetida.
  Vector3 get point {
    final c = math.cos(angle), s = math.sin(angle);
    final t = math.min(_halfLength / math.max(c.abs(), 1e-6),
        _halfWidth / math.max(s.abs(), 1e-6));
    return v3(c * t, 0.62, s * t);
  }

  Vector3 get inward => v3(-math.cos(angle), -0.12, -math.sin(angle));
}

/// Bitta mashinaning shikastlari: yaqin zarbalar bitta chuqurlikka qo'shiladi.
class DentMap {
  static const maxDents = 14, maxDepth = 0.34;

  final List<Dent> dents = [];

  /// Butun kuzov qorayishi: 0 — toza, 1 — kuygan.
  double burnt = 0;

  /// O'zgarganini bildiradi: geometriya shunda qayta quriladi.
  int stamp = 0;

  void hit(double damage, double angle) {
    stamp++;
    // Kichik zarba ko'proq qiradi, kattasi chuqur ezadi.
    final depth = 0.012 + damage * 0.0105;
    for (final d in dents) {
      final gap = math.atan2(
          math.sin(d.angle - angle), math.cos(d.angle - angle));
      if (gap.abs() < 0.28) {
        d.depth = math.min(maxDepth, d.depth + depth);
        return;
      }
    }
    dents.add(Dent(angle, math.min(maxDepth, depth)));
    if (dents.length > maxDents) dents.removeAt(0);
  }

  /// Portlash: hamma tomoni eziladi va qorayadi.
  void wreck(double angle) {
    for (var i = 0; i < 7; i++) {
      hit(16, angle + i * 2 * math.pi / 7);
    }
    burnt = 0.82;
  }

  void repair() {
    if (dents.isEmpty && burnt == 0) return;
    dents.clear();
    burnt = 0;
    stamp++;
  }

  /// [source] ning shikastlangan nusxasi. [paint] — bo'yalgan sirt: unda
  /// qirilgan joylarda metall ochiladi.
  MeshBuilder apply(MeshBuilder source, {bool paint = false}) {
    if (dents.isEmpty && burnt == 0) return source;
    final list = [for (final d in dents) (d.point, d.inward, d.depth)];
    return source.reshape((p, color) {
      final move = v3(0, 0, 0);
      var worn = 0.0;
      // Joyga bog'liq, lekin o'zgarmas notekislik: kuzov g'ijimlanadi.
      final crease = math.sin(p.x * 23 + p.y * 31) *
          math.cos(p.z * 27 - p.y * 17 + p.x * 9);
      for (final (at, inward, depth) in list) {
        final dx = p.x - at.x, dy = (p.y - at.y) * 0.75, dz = p.z - at.z;
        final r = 0.42 + depth * 1.9;
        final d2 = (dx * dx + dy * dy + dz * dz) / (r * r);
        if (d2 >= 1) continue;
        final f = (1 - d2) * (1 - d2);
        move.add(inward * (depth * f * (1 + 0.45 * crease)));
        worn += f * (0.35 + depth * 4) * (0.55 + 0.45 * crease);
      }
      final (r, g, b) = color;
      final k = paint ? worn.clamp(0.0, 0.88) : (worn * 0.5).clamp(0.0, 0.5);
      // Avval metall, eng chuqur joyda qoraygan chiziq.
      final bare = crease > 0.45 ? 0.03 : 0.24;
      final dark = 1 - burnt;
      return (
        p + move,
        (
          (r + (bare - r) * k) * dark + 0.012 * burnt,
          (g + (bare - g) * k) * dark + 0.011 * burnt,
          (b + (bare * 1.04 - b) * k) * dark + 0.010 * burnt,
        )
      );
    });
  }
}
