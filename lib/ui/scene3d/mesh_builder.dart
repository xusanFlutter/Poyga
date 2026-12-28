import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:vector_math/vector_math.dart' show Vector3;

Vector3 v3(double x, double y, double z) => Vector3(x, y, z);

/// Tekis qirrali (low-poly) mesh yig'uvchi. GPU'ga bog'liq emas, shuning uchun
/// testlarda ham ishlaydi.
class MeshBuilder {
  final _positions = <double>[];
  final _normals = <double>[];
  final _colors = <double>[];
  final _indices = <int>[];

  int get vertexCount => _positions.length ~/ 3;
  bool get isEmpty => _positions.isEmpty;

  Float32List get positions => Float32List.fromList(_positions);
  Float32List get normals => Float32List.fromList(_normals);
  Float32List get colors => Float32List.fromList(_colors);
  List<int> get indices => _indices;

  /// Quyosh va osmon yorug'ligi ranglarga singdirilgan nusxa. Kuchsizroq
  /// qurilmalarda og'ir PBR shader o'rniga oddiy rang chiziladi.
  Float32List bakedColors(Vector3 lightDirection, Vector3 sun, Vector3 sky) {
    final out = colors;
    final l = -lightDirection.normalized();
    for (var i = 0; i < vertexCount; i++) {
      final nx = _normals[i * 3], ny = _normals[i * 3 + 1];
      final nz = _normals[i * 3 + 2];
      final direct = math.max(0.0, nx * l.x + ny * l.y + nz * l.z);
      final ambient = 0.75 + 0.25 * ny;
      for (var k = 0; k < 3; k++) {
        out[i * 4 + k] = math.min(
            1, out[i * 4 + k] * (sun[k] * direct + sky[k] * ambient));
      }
    }
    return out;
  }

  /// Dvigatel vertex ranglarini chiziqli (linear) fazoda kutadi.
  static double _linear(double c) => math.pow(c, 2.2).toDouble();

  int _vertex(Vector3 p, Vector3 n, Color c) {
    _positions
      ..add(p.x)
      ..add(p.y)
      ..add(p.z);
    _normals
      ..add(n.x)
      ..add(n.y)
      ..add(n.z);
    _colors
      ..add(_linear(c.r))
      ..add(_linear(c.g))
      ..add(_linear(c.b))
      ..add(c.a);
    return vertexCount - 1;
  }

  /// [out] — uchburchak qaysi tomonga qarashi kerakligi (taxminan).
  void tri(Vector3 a, Vector3 b, Vector3 c, Color color, Vector3 out,
      {Color? colorB, Color? colorC}) {
    final n = (b - a).cross(c - a);
    if (n.length2 < 1e-12) return;
    n.normalize();
    final facing = n.dot(out) >= 0;
    if (!facing) n.negate();
    final ia = _vertex(a, n, color);
    final ib = _vertex(b, n, colorB ?? color);
    final ic = _vertex(c, n, colorC ?? color);
    // Old tomon soat strelkasiga qarshi: (b-a)x(c-a) normal bilan bir tomonda.
    _indices.addAll(facing ? [ia, ib, ic] : [ia, ic, ib]);
  }

  /// To'rtburchak; [far] berilsa, c va d uchlari shu rangga o'tib boradi.
  void quad(Vector3 a, Vector3 b, Vector3 c, Vector3 d, Color color,
      Vector3 out, {Color? far}) {
    tri(a, b, c, color, out, colorC: far);
    tri(a, c, d, color, out, colorB: far, colorC: far);
  }

  /// Yotiq (yuqoriga qaragan) to'rtburchak.
  void flat(Vector3 a, Vector3 b, Vector3 c, Vector3 d, Color color) =>
      quad(a, b, c, d, color, v3(0, 1, 0));

  /// Markazi [c] da, [hx], [hz] yarim o'lchamli, Y o'qi atrofida burilgan quti.
  void box(Vector3 c, double hx, double hz, double y0, double y1, Color color,
      {double angle = 0, Color? top}) {
    final ux = v3(math.cos(angle), 0, -math.sin(angle));
    final uz = v3(math.sin(angle), 0, math.cos(angle));
    Vector3 p(double sx, double sz, double y) =>
        v3(c.x, c.y + y, c.z) + ux * (sx * hx) + uz * (sz * hz);
    final f = [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)];
    for (var i = 0; i < 4; i++) {
      final a = f[i], b = f[(i + 1) % 4];
      quad(p(a.$1, a.$2, y0), p(b.$1, b.$2, y0), p(b.$1, b.$2, y1),
          p(a.$1, a.$2, y1), color,
          ux * (a.$1 + b.$1) + uz * (a.$2 + b.$2));
    }
    quad(p(-1, -1, y1), p(1, -1, y1), p(1, 1, y1), p(-1, 1, y1), top ?? color,
        v3(0, 1, 0));
  }

  /// Vertikal o'q atrofidagi aylanma jism: [rings] — (radius, balandlik).
  void lathe(Vector3 c, List<(double, double)> rings, int sides, Color color,
      {Color? topColor, double phase = 0}) {
    Vector3 p((double, double) r, int i) {
      final a = phase + i * 2 * math.pi / sides;
      return v3(c.x + math.cos(a) * r.$1, c.y + r.$2, c.z + math.sin(a) * r.$1);
    }

    for (var k = 0; k + 1 < rings.length; k++) {
      final t = rings.length < 3 ? 0.0 : k / (rings.length - 2);
      final col = Color.lerp(color, topColor ?? color, t)!;
      final lo = rings[k], hi = rings[k + 1];
      for (var i = 0; i < sides; i++) {
        final a = phase + (i + 0.5) * 2 * math.pi / sides;
        final out = v3(math.cos(a) * (hi.$2 - lo.$2), lo.$1 - hi.$1,
            math.sin(a) * (hi.$2 - lo.$2));
        quad(p(lo, i), p(lo, i + 1), p(hi, i + 1), p(hi, i), col, out);
      }
    }
  }

  /// X o'qi bo'ylab trapetsiya kesimlardan tuzilgan jism (mashina kuzovi).
  /// Kesim: (x, pastki yarim kenglik, ustki yarim kenglik, y0, y1).
  void loft(List<(double, double, double, double, double)> s, Color color,
      {Color? top, Color? sides, Color? front, Color? back}) {
    List<Vector3> ring((double, double, double, double, double) c) => [
          v3(c.$1, c.$4, -c.$2),
          v3(c.$1, c.$5, -c.$3),
          v3(c.$1, c.$5, c.$3),
          v3(c.$1, c.$4, c.$2),
        ];
    for (var i = 0; i + 1 < s.length; i++) {
      final a = ring(s[i]), b = ring(s[i + 1]);
      quad(a[0], b[0], b[1], a[1], sides ?? color, v3(0, 0.2, -1));
      quad(a[1], b[1], b[2], a[2], top ?? color, v3(0, 1, 0));
      quad(a[2], b[2], b[3], a[3], sides ?? color, v3(0, 0.2, 1));
      quad(a[3], b[3], b[0], a[0], color, v3(0, -1, 0));
    }
    final f = ring(s.first), l = ring(s.last);
    quad(f[0], f[1], f[2], f[3], back ?? color, v3(-1, 0, 0));
    quad(l[0], l[1], l[2], l[3], front ?? color, v3(1, 0, 0));
  }

  /// Z o'qi bo'ylab yotgan g'ildirak.
  void wheel(Vector3 c, double r, double halfWidth, Color tire, Color hub) {
    const n = 12;
    Vector3 p(int i, double radius, double z) {
      final a = i * 2 * math.pi / n;
      return v3(c.x + math.cos(a) * radius, c.y + math.sin(a) * radius, c.z + z);
    }

    for (var i = 0; i < n; i++) {
      final a = (i + 0.5) * 2 * math.pi / n;
      quad(p(i, r, -halfWidth), p(i + 1, r, -halfWidth), p(i + 1, r, halfWidth),
          p(i, r, halfWidth), tire, v3(math.cos(a), math.sin(a), 0));
      for (final s in const [-1.0, 1.0]) {
        final z = s * halfWidth, out = v3(0, 0, s);
        quad(p(i, r, z), p(i + 1, r, z), p(i + 1, r * 0.6, z), p(i, r * 0.6, z),
            tire, out);
        tri(p(i, r * 0.6, z), p(i + 1, r * 0.6, z), v3(c.x, c.y, c.z + z), hub,
            out);
      }
    }
  }
}
