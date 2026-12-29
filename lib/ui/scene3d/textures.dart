import 'dart:math' as math;
import 'dart:typed_data';

import 'mesh_builder.dart';

/// Kod bilan yaratilgan tekstura: rang ko'paytuvchisi, bo'rtma (normal) va
/// ixtiyoriy g'adir-budurlik. Hammasi choksiz takrorlanadi.
class TextureData {
  const TextureData(this.size, this.color, this.normal, [this.roughness]);
  final int size;
  final Uint8List color, normal;
  final Uint8List? roughness;
}

/// Davri [period] bo'lgan choksiz shovqin.
class _Noise {
  _Noise(int seed) {
    final r = math.Random(seed);
    for (var i = 0; i < _v.length; i++) {
      _v[i] = r.nextDouble();
    }
  }

  final _v = Float32List(4096);

  double _at(int x, int y, int period) =>
      _v[((x % period) * 73 + (y % period) * 1009) & 4095];

  double value(double x, double y, int period) {
    final xi = x.floor(), yi = y.floor();
    var fx = x - xi, fy = y - yi;
    fx = fx * fx * (3 - 2 * fx);
    fy = fy * fy * (3 - 2 * fy);
    final a = _at(xi, yi, period), b = _at(xi + 1, yi, period);
    final c = _at(xi, yi + 1, period), d = _at(xi + 1, yi + 1, period);
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy;
  }

  /// [u], [v] 0..1 oralig'ida; [base] — birinchi qatlam davri.
  double fbm(double u, double v, int base, int octaves) {
    var sum = 0.0, amp = 0.5, total = 0.0, p = base;
    for (var o = 0; o < octaves; o++) {
      sum += amp * value(u * p, v * p, p);
      total += amp;
      amp *= 0.5;
      p *= 2;
    }
    return sum / total;
  }
}

double _step(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Sof hisob-kitob: alohida isolate'da ishlaydi, ekran qotmaydi.
Map<Finish, TextureData> generateTextures(int size) => {
      for (final f in Finish.values)
        if (f != Finish.plain && f != Finish.tuft) f: _generate(f, size),
    };

TextureData _generate(Finish finish, int n) {
  final noise = _Noise(finish.index * 31 + 5), grain = math.Random(finish.index);
  final height = Float32List(n * n);
  final color = Uint8List(n * n * 4), normal = Uint8List(n * n * 4);
  final rough = finish == Finish.asphalt ? Uint8List(n * n * 4) : null;
  var bump = 1.0;
  void put(Uint8List out, int i, double r, double g, double b) {
    out[i * 4] = (r.clamp(0.0, 1.0) * 255).round();
    out[i * 4 + 1] = (g.clamp(0.0, 1.0) * 255).round();
    out[i * 4 + 2] = (b.clamp(0.0, 1.0) * 255).round();
    out[i * 4 + 3] = 255;
  }

  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final i = y * n + x, u = x / n, v = y / n;
      switch (finish) {
        case Finish.asphalt:
          // Mayda tosh donalari, eski dog'lar va nam joylar.
          final stone = noise.fbm(u, v, 48, 2), speck = grain.nextDouble();
          final stain = noise.fbm(u + 0.37, v, 3, 4);
          height[i] = stone * 0.6 + speck * 0.4;
          bump = 1.5;
          final wet = _step(0.56, 0.68, stain);
          final k = (0.72 + stone * 0.22 + (speck > 0.93 ? 0.16 : 0)) *
              (1 - wet * 0.32);
          put(color, i, k, k, k * 1.02);
          // R — bo'sh, G — g'adir-budurlik, B — metall.
          put(rough!, i, 1, 0.9 - wet * 0.62 + (speck - 0.5) * 0.06, 0);
        case Finish.grass:
          final blade = noise.fbm(u, v, 64, 2), patch = noise.fbm(u, v, 4, 4);
          height[i] = blade * 0.8 + grain.nextDouble() * 0.2;
          bump = 2.2;
          final k = 0.55 + blade * 0.45, dry = _step(0.45, 0.75, patch);
          put(color, i, k * (0.86 + dry * 0.22), k, k * (0.78 - dry * 0.2));
        case Finish.rock:
          final ridge = 1 - (noise.fbm(u, v, 5, 5) * 2 - 1).abs();
          // Yoriq faqat ayrim joylarda va uzuq-uzuq chiqadi.
          final crack = _step(0.965, 0.998, ridge) *
              _step(0.5, 0.68, noise.fbm(u + 0.2, v + 0.6, 6, 3));
          final fine = noise.fbm(u, v, 40, 3);
          height[i] = ridge * 0.5 + fine * 0.5 - crack * 0.6;
          bump = 5;
          final layer = noise.fbm(u * 0.999, v, 9, 2);
          final k = (0.60 + fine * 0.28 + layer * 0.16) * (1 - crack * 0.3);
          put(color, i, k, k * 0.98, k * 0.94);
        case Finish.water:
          height[i] = noise.fbm(u, v, 7, 3);
          bump = 1.6;
          put(color, i, 1, 1, 1);
        case Finish.foliage:
          final leaf = noise.fbm(u, v, 24, 3);
          height[i] = leaf;
          bump = 4;
          final k = 0.5 + leaf * 0.55;
          put(color, i, k * 0.96, k, k * 0.86);
        case Finish.plain || Finish.tuft:
      }
    }
  }
  final scale = bump * n / 256;
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      double h(int dx, int dy) =>
          height[((y + dy) % n) * n + (x + dx) % n];
      final dx = (h(-1, 0) - h(1, 0)) * scale;
      final dy = (h(0, -1) - h(0, 1)) * scale;
      final l = 1 / math.sqrt(dx * dx + dy * dy + 1);
      put(normal, y * n + x, dx * l * 0.5 + 0.5, dy * l * 0.5 + 0.5,
          l * 0.5 + 0.5);
    }
  }
  return TextureData(n, color, normal, rough);
}

/// Chetlari so'nadigan yumshoq bulutcha: tutun, chang va uchqun uchun.
Uint8List generatePuff(int n) {
  final noise = _Noise(77), out = Uint8List(n * n * 4);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final u = (x + 0.5) / n * 2 - 1, v = (y + 0.5) / n * 2 - 1;
      final r = math.sqrt(u * u + v * v);
      final cloud = 0.55 + 0.6 * noise.fbm(x / n, y / n, 4, 4);
      final a = (1 - _step(0.1, 1, r)) * cloud, i = (y * n + x) * 4;
      out[i] = out[i + 1] = out[i + 2] = 255;
      out[i + 3] = (a.clamp(0.0, 1.0) * 255).round();
    }
  }
  return out;
}
