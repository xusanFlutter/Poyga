import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:vector_math/vector_math.dart' show Vector3;

Vector3 v3(double x, double y, double z) => Vector3(x, y, z);

/// Sirt turi: har biriga alohida tekstura va material beriladi.
enum Finish {
  plain(4),
  asphalt(5),
  grass(4.5),
  rock(11),
  water(16),
  foliage(2.4),

  /// Yo'l bo'yidagi o't tutamlari: teksturasiz va soya tashlamaydi.
  tuft(4);

  const Finish(this.tile);

  /// Bitta tekstura necha metrni qoplaydi.
  final double tile;
}

/// Tekis qirrali (low-poly) mesh yig'uvchi. GPU'ga bog'liq emas, shuning uchun
/// testlarda ham ishlaydi.
class MeshBuilder {
  final _positions = <double>[];
  final _normals = <double>[];
  final _colors = <double>[];
  final _indices = <int>[];

  /// Keyingi uchburchaklarning sirti.
  Finish finish = Finish.plain;
  final _finishes = <Finish>[];

  int get vertexCount => _positions.length ~/ 3;
  bool get isEmpty => _positions.isEmpty;

  Float32List get positions => Float32List.fromList(_positions);
  Float32List get normals => Float32List.fromList(_normals);
  Float32List get colors => Float32List.fromList(_colors);
  List<int> get indices => _indices;

  /// Teksturalar sirtga eng mos tekislikdan tushiriladi (metr hisobida),
  /// tangens esa bo'rtma xaritasi uchun.
  (Float32List, Float32List) get uvAndTangents {
    final uv = Float32List(vertexCount * 2), tan = Float32List(vertexCount * 4);
    final k = 1 / finish.tile;
    for (var i = 0; i < vertexCount; i++) {
      final x = _positions[i * 3], y = _positions[i * 3 + 1];
      final z = _positions[i * 3 + 2];
      final nx = _normals[i * 3], ny = _normals[i * 3 + 1];
      final nz = _normals[i * 3 + 2];
      final ax = nx.abs(), ay = ny.abs(), az = nz.abs();
      if (ay >= ax && ay >= az) {
        uv[i * 2] = x * k;
        uv[i * 2 + 1] = z * k;
        tan[i * 4] = 1;
        tan[i * 4 + 3] = ny > 0 ? -1 : 1;
      } else if (ax >= az) {
        uv[i * 2] = z * k;
        uv[i * 2 + 1] = y * k;
        tan[i * 4 + 2] = 1;
        tan[i * 4 + 3] = nx > 0 ? -1 : 1;
      } else {
        uv[i * 2] = x * k;
        uv[i * 2 + 1] = y * k;
        tan[i * 4] = 1;
        tan[i * 4 + 3] = nz > 0 ? 1 : -1;
      }
    }
    return (uv, tan);
  }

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

  /// Har uchini [f] bilan siljitib, ranglab chiqqan nusxa. Siljigan joyda
  /// normallar qayta hisoblanadi, qolganlari o'zgarmaydi.
  MeshBuilder reshape(
      (Vector3, (double, double, double)) Function(
              Vector3 p, (double, double, double) color)
          f) {
    final out = MeshBuilder()..finish = finish;
    out._indices.addAll(_indices);
    out._finishes.addAll(_finishes);
    final n = vertexCount, moved = List.filled(vertexCount, false);
    for (var i = 0; i < n; i++) {
      final a = i * 3, c = i * 4;
      final p = v3(_positions[a], _positions[a + 1], _positions[a + 2]);
      final (q, (r, g, b)) =
          f(p, (_colors[c], _colors[c + 1], _colors[c + 2]));
      moved[i] = q.distanceToSquared(p) > 1e-7;
      out._positions.addAll([q.x, q.y, q.z]);
      out._colors.addAll([
        r.clamp(0.0, 1.0),
        g.clamp(0.0, 1.0),
        b.clamp(0.0, 1.0),
        _colors[c + 3],
      ]);
    }
    final sums = List<Vector3?>.filled(n, null);
    for (var t = 0; t < _indices.length; t += 3) {
      final ids = [_indices[t], _indices[t + 1], _indices[t + 2]];
      if (!ids.any((i) => moved[i])) continue;
      Vector3 at(int i) => v3(out._positions[i * 3], out._positions[i * 3 + 1],
          out._positions[i * 3 + 2]);
      final o = at(ids[0]);
      final face = (at(ids[1]) - o).cross(at(ids[2]) - o);
      for (final i in ids) {
        (sums[i] ??= Vector3.zero()).add(face);
      }
    }
    for (var i = 0; i < n; i++) {
      final s = sums[i];
      if (moved[i] && s != null && s.length2 > 1e-18) {
        s.normalize();
        out._normals.addAll([s.x, s.y, s.z]);
      } else {
        out._normals.addAll(_normals.getRange(i * 3, i * 3 + 3));
      }
    }
    return out;
  }

  /// Uchburchaklarni sirti bo'yicha va [cell] metrli kataklarga ajratadi: ekranga tushmaydigan
  /// kataklar umuman chizilmaydi. Juda katta uchburchaklar alohida qoladi.
  List<MeshBuilder> split(double cell) {
    final out = <(int, int, Finish), MeshBuilder>{};
    for (var t = 0; t < _indices.length; t += 3) {
      double at(int k, int axis) => _positions[_indices[t + k] * 3 + axis];
      var wide = false;
      for (final axis in const [0, 2]) {
        final a = at(0, axis), b = at(1, axis), c = at(2, axis);
        wide |= math.max(a, math.max(b, c)) - math.min(a, math.min(b, c)) >
            cell;
      }
      final skin = _finishes[_indices[t]];
      final key = wide
          ? (1 << 30, 0, skin)
          : ((at(0, 0) / cell).floor(), (at(0, 2) / cell).floor(), skin);
      final m = out[key] ??= MeshBuilder()..finish = skin;
      for (var k = 0; k < 3; k++) {
        final v = _indices[t + k];
        m._indices.add(m.vertexCount);
        m._positions.addAll(_positions.getRange(v * 3, v * 3 + 3));
        m._normals.addAll(_normals.getRange(v * 3, v * 3 + 3));
        m._finishes.add(skin);
        m._colors.addAll(_colors.getRange(v * 4, v * 4 + 4));
      }
    }
    return out.values.toList();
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
    _finishes.add(finish);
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

  /// Silliq sirt: [n] x [m] nuqtali to'r, normallar qo'shni yuzalardan
  /// o'rtachalanadi. [out] — sirt umuman qaysi tomonga qaragani.
  void grid(int n, int m, Vector3 Function(int i, int j) at,
      Color Function(int i, int j) color, Vector3 Function(Vector3 p) out) {
    final p = [
      for (var i = 0; i < n; i++)
        for (var j = 0; j < m; j++) at(i, j),
    ];
    final normals = [for (final _ in p) Vector3.zero()];
    final faces = <(int, int, int)>[];
    // Yo'nalish butun sirt uchun bitta: ovoz berish bilan aniqlanadi, aks
    // holda qirralarda ayrim uchburchaklar teskari bo'lib qolardi.
    var vote = 0.0;
    for (var i = 0; i + 1 < n; i++) {
      for (var j = 0; j + 1 < m; j++) {
        final a = i * m + j, b = a + m, c = b + 1, d = a + 1;
        for (final (x, y, z) in [(a, b, c), (a, c, d)]) {
          final f = (p[y] - p[x]).cross(p[z] - p[x]);
          if (f.length2 < 1e-12) continue;
          vote += f.dot(out((p[x] + p[y] + p[z]) / 3).normalized());
          normals[x].add(f);
          normals[y].add(f);
          normals[z].add(f);
          faces.add((x, y, z));
        }
      }
    }
    final flip = vote < 0;
    final ids = List.filled(p.length, -1);
    int vertex(int k) {
      if (ids[k] < 0) {
        final c = normals[k];
        if (flip) c.negate();
        c.length2 > 1e-18 ? c.normalize() : c.setValues(0, 1, 0);
        ids[k] = _vertex(p[k], c, color(k ~/ m, k % m));
      }
      return ids[k];
    }

    for (final (a, b, c) in faces) {
      final ia = vertex(a), ib = vertex(b), ic = vertex(c);
      _indices.addAll(flip ? [ia, ic, ib] : [ia, ib, ic]);
    }
  }

  /// Egri chiziq bo'ylab yumaloq quvur.
  void tube(List<Vector3> path, double Function(double t) radius, Color color,
      {int sides = 8}) {
    grid(path.length, sides + 1, (i, j) {
      final a = path[math.max(0, i - 1)];
      final b = path[math.min(path.length - 1, i + 1)];
      final d = (b - a).normalized();
      final ref = d.y.abs() > 0.9 ? v3(1, 0, 0) : v3(0, 1, 0);
      final u = d.cross(ref).normalized(), w = u.cross(d);
      final k = j * 2 * math.pi / sides;
      return path[i] +
          (u * math.cos(k) + w * math.sin(k)) *
              radius(i / (path.length - 1));
    }, (_, _) => color, (p) {
      var best = path.first;
      for (final q in path) {
        if (q.distanceToSquared(p) < best.distanceToSquared(p)) best = q;
      }
      return p - best;
    });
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
