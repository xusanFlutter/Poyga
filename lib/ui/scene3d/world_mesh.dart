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
  WorldMesh(this.track, {this.rich = true})
      : colors = TrackColors.of(track.theme),
        _art = TrackArt.of(track) {
    _ground();
    _road();
    _walls();
    _relief();
    _tunnel();
    _bridge();
    _lake();
    _signs();
    _gantry();
    _decor();
    if (rich && track.theme != TrackTheme.night) _tufts();
    if (track.theme == TrackTheme.night) _streetLamps();
  }

  final Track track;

  /// Kuchli qurilmalar uchun: quyuq daraxtlar va yo'l bo'yidagi o'tlar.
  final bool rich;
  final TrackColors colors;
  final TrackArt _art;
  final lit = MeshBuilder();
  final glow = MeshBuilder();

  /// Haqiqiy yorug'lik manbalari: joyi va rangi.
  final lamps = <(Vector3, Color)>[];

  static const _white = Color(0xFFF1EEE6);
  static const _black = Color(0xFF17191F);
  static final _up = v3(0, 1, 0);

  /// Yo'l sathidan [h] metr balandlikdagi nuqta. [end] — bo'lakning oxiri:
  /// tramplin labida oldingi bo'lak baland, keyingisi past boshlanadi.
  Vector3 _at(int i, double lateral, {double h = 0, bool end = false}) {
    final k = i % track.count;
    final a = track.angles[k];
    final z = end ? track.heights[k] : track.bases[k];
    return toWorld(track.xs[k] - math.sin(a) * lateral,
        track.ys[k] + math.cos(a) * lateral, z * worldScale + h);
  }

  double _half(int i) => track.halves[i % track.count];
  double _wall(int i) => _half(i) + Track.shoulder;

  /// i-bo'lakdagi yo'l tasmasi: chetlari har nuqtada alohida hisoblanadi.
  void _strip(int i, double Function(int) l0, double Function(int) l1, Color c,
          {double h0 = 0, double h1 = 0, Finish finish = Finish.plain}) =>
      (lit..finish = finish).flat(
          _at(i, l0(i), h: h0),
          _at(i, l1(i), h: h1),
          _at(i + 1, l1(i + 1), h: h1, end: true),
          _at(i + 1, l0(i + 1), h: h0, end: true),
          c);

  void _ground() {
    lit.finish = Finish.grass;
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
    lit.finish = Finish.plain;
    final road2 = Color.lerp(colors.road, _black, 0.08)!;
    for (var i = 0; i < track.count; i++) {
      if (track.voids[i]) continue;
      // Navbatma-navbat och-to'q bo'laklar tezlik hissini beradi.
      final road = (i ~/ 4).isEven ? colors.road : road2;
      for (final s in const [-1.0, 1.0]) {
        final cliff = _isCliff(i, s);
        _strip(i, (k) => s * _half(k), (k) => s * _wall(k),
            cliff ? const Color(0xFF8A7B66) : colors.shoulder,
            finish: cliff ? Finish.rock : Finish.grass);
        _strip(i, (k) => s * (_half(k) - 5), (k) => s * _half(k),
            cliff && i.isEven ? _danger : _white);
      }
      _strip(i, (k) => 5 - _half(k), (k) => _half(k) - 5, road,
          finish: Finish.asphalt);
      lit.finish = Finish.plain;
      if (track.ramps[i]) {
        _rampArrow(i);
      } else if (i % 5 < 2) {
        _strip(i, (_) => -2.5, (_) => 2.5, const Color(0xFFB9B8B4),
            h0: 0.015, h1: 0.015);
      }
      final k = track.curvature[i];
      if (k.abs() > 1 / 620) {
        final c = i.isEven ? const Color(0xFFD7352C) : _white;
        final s = k.sign;
        _strip(i, (k) => s * (_half(k) - 14), (k) => s * (_half(k) + 4), c,
            h0: 0.02, h1: 0.09);
        final b0 = _at(i, s * (_half(i) + 4), h: 0.09);
        final b1 = _at(i + 1, s * (_half(i + 1) + 4), h: 0.09, end: true);
        lit.quad(
            b0,
            b1,
            _at(i + 1, s * (_half(i + 1) + 4), end: true),
            _at(i, s * (_half(i) + 4)),
            c,
            b0 - _at(i, 0));
      }
    }
    final inner = _half(0) - 5;
    // Start chizig'i.
    const n = 12;
    final w = inner * 2 / n;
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

  static const _danger = Color(0xFFE5483B);

  bool _isCliff(int i, double side) =>
      (side > 0 ? track.cliffRight : track.cliffLeft)[i % track.count];

  /// Tramplin ustidagi oldinga qaragan o'q-yoylar.
  void _rampArrow(int i) {
    if (i.isOdd) return;
    for (final s in const [-1.0, 1.0]) {
      lit.flat(
          _at(i + 1, 0, h: 0.03, end: true),
          _at(i, s * (_half(i) - 12), h: 0.03),
          _at(i + 1, s * (_half(i + 1) - 12), h: 0.03, end: true),
          _at(i + 2, 0, h: 0.03, end: true),
          Palette.saffron);
    }
  }

  void _walls() {
    lit.finish = Finish.plain;
    const h = 0.75, t = 6.0;
    final night = track.theme == TrackTheme.night;
    for (var i = 0; i < track.count; i++) {
      if (track.voids[i]) continue;
      final c = (i ~/ 4).isEven ? colors.wall : _white;
      for (final s in const [-1.0, 1.0]) {
        if (_isCliff(i, s)) {
          // Devor o'rniga past qizil ustunchalar: tashqarisi — jar.
          if (i % 3 == 0) {
            lit.box(_at(i, s * _wall(i)), 0.12, 0.12, 0, 0.6, _danger,
                top: _white);
          }
          continue;
        }
        double near(int k) => s * _wall(k);
        double far(int k) => s * (_wall(k) + t);
        final a = _at(i, near(i)), b = _at(i + 1, near(i + 1), end: true);
        final a1 = _at(i, near(i), h: h);
        final b1 = _at(i + 1, near(i + 1), h: h, end: true);
        final c1 = _at(i + 1, far(i + 1), h: h, end: true);
        final d1 = _at(i, far(i), h: h);
        final inward = a - _at(i, far(i));
        final side = night ? colors.shoulder : c;
        lit
          ..quad(a, b, b1, a1, side, inward)
          ..quad(_at(i, far(i)), _at(i + 1, far(i + 1), end: true), c1, d1,
              side, -inward);
        // Tunda devor tepasi neon chiziq bo'lib yonadi.
        (night ? glow : lit).flat(a1, b1, c1, d1, night ? colors.wall : c);
      }
    }
  }

  /// Yo'l ostidagi tog': yonbag'irlar, qoyalar va jar devorlari.
  void _relief() {
    if (!track.hilly) return;
    lit.finish = Finish.rock;
    const rock = Color(0xFF8B8378), rockDark = Color(0xFF6E675F);
    final grass = colors.groundDetail;
    final n = track.count;
    // Har beshinchi nuqtada tasodifiy, orasi silliq: yirik qoyalar chiqadi.
    final rnd = math.Random(23);
    final peaks = [for (var i = 0; i < 2 * n; i++) 0.3 + rnd.nextDouble()];
    double jag(int k, double s) {
      final last = (n - 1) ~/ 5, c = k ~/ 5, o = s > 0 ? n : 0;
      final p = peaks[o + c], q = peaks[o + (c == last ? 0 : c + 1)];
      final len = c == last ? n - last * 5 : 5;
      return p + (q - p) * (k - c * 5) / len;
    }

    List<Vector3> profile(int node, double s, bool cliff, bool end) {
      final k = node % n;
      final z = end ? track.heights[k] : track.bases[k];
      final j = jag(k, s);
      final edge = _wall(k) + (cliff ? 0 : 6);
      // Balandroq yo'l yonida qoyalar ham balandroq.
      final up = cliff ? 0.0 : j * 3.2 * math.min(1.0, z / 160);
      final top = edge + (cliff ? 2 + j * 6 : 26 + j * 16);
      final foot = top + z * (cliff ? 0.1 : 0.3);
      final down = -z * worldScale - 0.06;
      return [
        _at(k, s * edge, end: end),
        _at(k, s * top, h: up, end: end),
        _at(k, s * (top + (foot - top) * (0.3 + j * 0.2)),
            h: down * 0.5, end: end),
        _at(k, s * foot, h: down, end: end),
        _at(k, s * edge, h: down, end: end),
      ];
    }

    for (var i = 0; i < n; i++) {
      if (_open(i) || track.tunnels[i]) continue;
      for (final s in const [-1.0, 1.0]) {
        final cliff = _isCliff(i, s);
        final before = (i - 1 + n) % n;
        if (_isCliff(before, s) != cliff && !_open(before)) {
          // Jar chekkasi qoyaga ulanadigan joy: oradagi tirqish yopiladi.
          final p = profile(i, s, true, false), q = profile(i, s, false, false);
          final g = track.angles[i];
          final along = v3(math.cos(g), 0, math.sin(g));
          for (final out in [along, -along]) {
            for (var k = 0; k < 3; k++) {
              lit.quad(p[k], q[k], q[k + 1], p[k + 1], rockDark, out);
            }
          }
        }
        final a = profile(i, s, cliff, false);
        final b = profile(i + 1, s, cliff, true);
        final out = _at(i, s * 10) - _at(i, 0) + v3(0, 0.4, 0);
        final shade = (i ~/ 5).isEven ? rock : rockDark;
        lit
          ..finish = cliff ? Finish.rock : Finish.grass
          ..quad(a[0], b[0], b[1], a[1], cliff ? rock : grass, _up)
          ..finish = Finish.rock
          ..quad(a[1], b[1], b[2], a[2], shade, out)
          ..quad(a[2], b[2], b[3], a[3],
              cliff ? rockDark : Color.lerp(shade, grass, 0.6)!, out);
      }
    }
    for (var i = 0; i < n; i++) {
      final lip = track.heights[i] != track.bases[i];
      final p = (i - 1 + n) % n;
      final next = _open(i), prev = _open(p);
      final edge = next != prev;
      if (!lip && !edge && track.voids[i] == track.voids[p]) continue;
      // Jar devori, ko'prik uchi yoki tramplinning orqa yuzi.
      final a = track.angles[i];
      final forward = v3(math.cos(a), 0, math.sin(a));
      final faceForward = lip || (edge ? next : track.voids[i]);
      final half = lip && !next && !prev ? _wall(i) : _wall(i) + 6;
      final low = edge
          ? -track.bases[i] * worldScale - 0.06
          : next
              ? -_deck
              : 0.0;
      lit.quad(
          _at(i, -half, end: faceForward),
          _at(i, half, end: faceForward),
          _at(i, half, h: low),
          _at(i, -half, h: low),
          next || prev ? rockDark : Palette.saffron,
          faceForward ? forward : -forward);
      if (!edge) continue;
      // Tog'ning kesilgan yon tomonlari ham yopiladi.
      for (final s in const [-1.0, 1.0]) {
        final p = profile(i, s, false, next);
        for (var k = 0; k < 3; k++) {
          lit.tri(p[4], p[k], p[k + 1], rockDark, next ? forward : -forward);
        }
      }
    }
  }

  /// Ko'prik qoplamasining qalinligi, metr.
  static const _deck = 1.2;

  /// Ostida tog' yo'q: jar yoki ko'prik.
  bool _open(int i) => track.voids[i] || track.bridges[i];

  /// Tog' ichidagi yo'l: ichki gumbaz, chiroqlar, ustidagi tepalik va
  /// kirish-chiqish peshtoqlari.
  void _tunnel() {
    lit.finish = Finish.rock;
    const stone = Color(0xFF77716B), dark = Color(0xFF57524E);
    final hill = colors.groundDetail;
    final n = track.count;
    List<Vector3> inner(int i) {
      final w = _wall(i) + 6;
      return [
        for (final (l, h) in const [
          (-1.0, 0.0), (-1.0, 4.6), (-0.68, 6.9), (0.0, 7.8), //
          (0.68, 6.9), (1.0, 4.6), (1.0, 0.0),
        ])
          _at(i, l * w, h: h, end: true),
      ];
    }

    final rnd = math.Random(31);
    final bump = [for (var i = 0; i < n; i++) rnd.nextDouble()];
    List<Vector3> outer(int i) {
      final k = i % n, w = _wall(i), j = bump[k ~/ 5];
      final z = track.heights[k], down = -z * worldScale - 0.06;
      return [
        _at(i, -(w + 60 + z * 0.3), h: down, end: true),
        _at(i, -(w + 50), h: 6 + j * 2, end: true),
        _at(i, -w * 0.6, h: 13 + j * 3, end: true),
        _at(i, 0, h: 15 + j * 5, end: true),
        _at(i, w * 0.6, h: 14 + j * 2, end: true),
        _at(i, w + 50, h: 7 - j * 2, end: true),
        _at(i, w + 60 + z * 0.3, h: down, end: true),
      ];
    }

    for (var i = 0; i < n; i++) {
      if (!track.tunnels[i]) continue;
      final a = inner(i), b = inner(i + 1), oa = outer(i), ob = outer(i + 1);
      final mid = _at(i, 0, h: 3), low = _at(i, 0, h: -20);
      for (var k = 0; k < 6; k++) {
        final c = (a[k] + a[k + 1]) * 0.5, o = (oa[k] + oa[k + 1]) * 0.5;
        lit
          ..quad(a[k], b[k], b[k + 1], a[k + 1],
              (i ~/ 4).isEven ? stone : dark, mid - c)
          ..quad(oa[k], ob[k], ob[k + 1], oa[k + 1],
              k == 0 || k == 5 ? const Color(0xFF8B8378) : hill, o - low);
      }
      if (i % 12 == 0) {
        lamps.add((_at(i, 0, h: 6.6), const Color(0xFFFFDCA0)));
      }
      // Shift bo'ylab chiroqlar, devorlarda yo'l ko'rsatuvchi chiziq.
      if (i % 4 < 2) {
        glow.quad(
            _at(i, -7, h: 7.55, end: true),
            _at(i + 1, -7, h: 7.55, end: true),
            _at(i + 1, 7, h: 7.55, end: true),
            _at(i, 7, h: 7.55, end: true),
            const Color(0xFFFFE9B0),
            v3(0, -1, 0));
      }
      for (final s in const [-1.0, 1.0]) {
        final l0 = s * (_wall(i) + 4), l1 = s * (_wall(i + 1) + 4);
        glow.quad(
            _at(i, l0, h: 1.9, end: true),
            _at(i + 1, l1, h: 1.9, end: true),
            _at(i + 1, l1, h: 2.1, end: true),
            _at(i, l0, h: 2.1, end: true),
            Palette.turquoise,
            _at(i, 0) - _at(i, s * 10));
      }
      for (final (at, sign) in [(i, -1.0), (i + 1, 1.0)]) {
        if (track.tunnels[(at + (sign < 0 ? -1 : 0)) % n]) continue;
        final p = inner(at), q = outer(at), g = track.angles[at % n];
        final out = v3(math.cos(g), 0, math.sin(g)) * sign;
        for (var k = 0; k < 6; k++) {
          lit.quad(p[k], p[k + 1], q[k + 1], q[k], stone, out);
          // Peshtoq hoshiyasi — koshin rangida.
          final rim = [
            for (final e in [k, k + 1])
              p[e] + (q[e] - p[e]).normalized() * 0.7 + out * 0.05,
          ];
          lit.quad(p[k] + out * 0.05, p[k + 1] + out * 0.05, rim[1], rim[0],
              Palette.turquoise, out);
        }
      }
    }
  }

  void _bridge() {
    lit.finish = Finish.rock;
    const stone = Color(0xFFB9A88C), dark = Color(0xFF8F8069);
    final down = v3(0, -1, 0);
    for (var i = 0; i < track.count; i++) {
      if (!track.bridges[i] || track.voids[i]) continue;
      double edge(int k) => _wall(k) + 6;
      Vector3 a(double s, double h) => _at(i, s * edge(i), h: h);
      Vector3 b(double s, double h) =>
          _at(i + 1, s * edge(i + 1), h: h, end: true);
      for (final s in const [-1.0, 1.0]) {
        lit.quad(a(s, 0), b(s, 0), b(s, -_deck), a(s, -_deck), stone,
            _at(i, s * 10) - _at(i, 0));
      }
      lit.quad(a(-1, -_deck), b(-1, -_deck), b(1, -_deck), a(1, -_deck), dark,
          down);
      if (i % 9 != 4) continue;
      final h = track.bases[i] * worldScale;
      for (final s in const [-0.6, 0.6]) {
        lit.box(_at(i, s * edge(i)), 1.1, 1.5, -h - 0.06, -_deck, stone,
            angle: -track.angles[i]);
      }
    }
  }

  void _lake() {
    final l = track.lake;
    if (l == null) return;
    const n = 40;
    Vector3 p(int i, double k, double h) {
      final a = i * 2 * math.pi / n;
      // Qirg'oq tekis ellips emas, biroz egri-bugri.
      final w = k * (1 + 0.07 * math.sin(a * 3) + 0.05 * math.cos(a * 5));
      return toWorld(l.$1 + math.cos(a) * l.$3 * w,
          l.$2 + math.sin(a) * l.$4 * w, h);
    }

    final c = toWorld(l.$1, l.$2, 0.2);
    for (var i = 0; i < n; i++) {
      lit
        ..finish = Finish.grass
        ..quad(p(i, 1.08, -0.06), p(i + 1, 1.08, -0.06), p(i + 1, 1, 0.2),
            p(i, 1, 0.2), const Color(0xFFD8C08A), _up)
        ..finish = Finish.water
        ..quad(p(i, 1, 0.2), p(i + 1, 1, 0.2), p(i + 1, 0.7, 0.2),
            p(i, 0.7, 0.2), const Color(0xFF3FA7B8), _up)
        ..tri(p(i, 0.7, 0.2), p(i + 1, 0.7, 0.2), c, const Color(0xFF2C86A6),
            _up);
    }
  }

  /// Tog' qishlog'ining uyi: oq devor, qizg'ish nishab tom.
  void _house(Vector3 p, double r, math.Random rnd) {
    lit.finish = Finish.plain;
    final w = r * 0.8, d = r * 0.6, h = 2.6 + rnd.nextDouble();
    final a = rnd.nextInt(8) * math.pi / 8, y = h + 1.7;
    const roofs = [Color(0xFFB4553A), Color(0xFF9C6B3F), Color(0xFF3E7C86)];
    final roof = roofs[rnd.nextInt(3)];
    lit.box(p, w, d, 0, h, _vary(const Color(0xFFEDE3CF), rnd), angle: a);
    final ux = v3(math.cos(a), 0, -math.sin(a));
    final uz = v3(math.sin(a), 0, math.cos(a));
    Vector3 q(double x, double z, double y) =>
        p + ux * (x * w * 1.12) + uz * (z * d * 1.15) + v3(0, y, 0);
    for (final s in const [-1.0, 1.0]) {
      lit
        ..quad(q(-1, s, h - 0.1), q(1, s, h - 0.1), q(1, 0, y), q(-1, 0, y),
            roof, uz * s + _up)
        ..tri(q(s, -1, h - 0.1), q(s, 1, h - 0.1), q(s, 0, y),
            const Color(0xFFD9C7A3), ux * s);
    }
    for (final x in const [-0.45, 0.45]) {
      final c = p + ux * (x * w) + uz * (d + 0.03) + v3(0, h * 0.5, 0);
      final hx = ux * (w * 0.14), hy = v3(0, 0.45, 0);
      lit.quad(c - hx - hy, c + hx - hy, c + hx + hy, c - hx + hy,
          const Color(0xFF3B5568), uz);
    }
  }

  /// Keskin burilishning tashqi tomonidagi yo'naltiruvchi taxtachalar.
  void _signs() {
    lit.finish = Finish.plain;
    if (!track.hilly) return;
    for (var i = 0; i < track.count; i += 4) {
      final k = track.curvature[i];
      if (k.abs() < 1 / 420 || track.voids[i]) continue;
      final out = -k.sign, a = track.angles[i];
      final base = _at(i, out * (_wall(i) + 12));
      final back = v3(-math.cos(a), 0, -math.sin(a));
      final turn = v3(math.sin(a), 0, -math.cos(a)) * out;
      Vector3 p(double u, double y, [double lift = 0]) =>
          base + turn * u + v3(0, y, 0) + back * lift;
      lit
        ..box(base, 0.07, 0.07, 0, 1.2, _black, angle: -a)
        ..quad(p(-1, 1.1), p(1, 1.1), p(1, 2.7), p(-1, 2.7), _black, back)
        ..quad(p(-1, 1.1), p(1, 1.1), p(1, 2.7), p(-1, 2.7), _black, -back);
      for (final y in const [1.25, 2.55]) {
        glow.quad(p(-0.6, y, 0.04), p(0, y, 0.04), p(0.7, 1.9, 0.04),
            p(0.1, 1.9, 0.04), Palette.saffron, back);
      }
    }
  }

  void _gantry() {
    lit.finish = Finish.plain;
    final a = track.angles[0];
    final lat = _wall(0) + 14;
    const h0 = 5.2, h1 = 6.6;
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
          if (d.house) {
            _house(p, r + 1.5, rnd);
          } else {
            n % 9 == 0 ? _rock(p, r, rnd) : _spruce(p, r, rnd);
          }
        case TrackTheme.night:
          _tower(p, r, rnd);
      }
    }
  }

  /// Yo'l bo'yidagi o't tutamlari: tezlik hissini va jonlilikni oshiradi.
  void _tufts() {
    lit.finish = Finish.plain;
    final rnd = math.Random(41);
    final dry = track.theme == TrackTheme.steppe;
    final low = Color.lerp(colors.shoulder, _black, 0.25)!;
    final high = dry ? const Color(0xFFE3CB84) : const Color(0xFF9CC765);
    for (var i = 0; i < track.count; i++) {
      if (_open(i) || track.tunnels[i]) continue;
      for (final s in const [-1.0, 1.0]) {
        if (_isCliff(i, s)) continue;
        for (var k = 0; k < 3; k++) {
          final l = s * (_half(i) + 7 + rnd.nextDouble() * (Track.shoulder - 14));
          final c = Vector3.copy(_at(i, l)) +
              (_at(i + 1, l, end: true) - _at(i, l)) * rnd.nextDouble();
          for (var b = 0; b < 4; b++) {
            final a = rnd.nextDouble() * 2 * math.pi;
            final h = 0.22 + rnd.nextDouble() * 0.38;
            final w = v3(math.cos(a), 0, math.sin(a)) * 0.05;
            final lean = v3(-math.sin(a), 0, math.cos(a)) *
                (rnd.nextDouble() - 0.5) * 0.4;
            final foot = c + v3(math.cos(a), 0, math.sin(a)) * 0.12;
            for (final out in [lean + _up * 0.2, -lean - _up * 0.2]) {
              lit.tri(foot - w, foot + w, foot + lean + v3(0, h, 0), low, out,
                  colorB: low, colorC: high);
            }
          }
        }
      }
    }
  }

  /// Tungi ko'cha chiroqlari: ustun, qo'l va porlovchi fonus.
  void _streetLamps() {
    lit.finish = Finish.plain;
    for (var i = 6; i < track.count; i += 12) {
      final s = (i ~/ 12).isEven ? 1.0 : -1.0, a = track.angles[i];
      final base = _at(i, s * (_wall(i) + 10));
      final arm = (_at(i, 0) - base).normalized();
      lit
        ..box(base, 0.10, 0.10, 0, 7, const Color(0xFF3A4468), angle: -a)
        ..box(base + arm * 1.1, 0.09, 1.2, 6.9, 7.05, const Color(0xFF3A4468),
            angle: -a);
      final color = (i ~/ 12) % 3 == 0
          ? const Color(0xFF8FE8FF)
          : const Color(0xFFFFD9A0);
      glow.box(base + arm * 2.1, 0.22, 0.42, 6.74, 6.88, color, angle: -a);
      lamps.add((base + arm * 3 + v3(0, 6.3, 0), color));
    }
  }

  Vector3 _groundPoint(Offset o) => toWorld(o.dx, o.dy, -0.06);

  Color _vary(Color c, math.Random rnd) =>
      Color.lerp(c, rnd.nextBool() ? _white : _black, rnd.nextDouble() * 0.14)!;

  void _bush(Vector3 p, double r, math.Random rnd) {
    lit.finish = Finish.foliage;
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
    lit.finish = Finish.foliage;
    if (!rich) {
      for (var k = 0; k < 3; k++) {
        final y = h * (0.16 + k * 0.25), w = r * (0.9 - k * 0.22);
        lit.lathe(p, [(w, y), (0, y + h * 0.38)], 7, Color.lerp(c, t, k / 2)!,
            phase: k * 0.4);
      }
      return;
    }
    // Quyuq archa: ustma-ust besh qavat, uchlari pastga egilgan shoxlar.
    for (var k = 0; k < 5; k++) {
      final y = h * (0.14 + k * 0.155), w = r * (0.95 - k * 0.155);
      final col = Color.lerp(c, t, k / 4)!, phase = k * 0.7 + rnd.nextDouble();
      const n = 7;
      for (var i = 0; i < n; i++) {
        final a = phase + i * 2 * math.pi / n;
        final b = a + 2 * math.pi / n, m = (a + b) / 2;
        final top = p + v3(0, y + h * 0.27, 0);
        final l = p + v3(math.cos(a) * w * 0.72, y + h * 0.05,
            math.sin(a) * w * 0.72);
        final q = p + v3(math.cos(b) * w * 0.72, y + h * 0.05,
            math.sin(b) * w * 0.72);
        final tip = p + v3(math.cos(m) * w * 1.12, y - h * 0.02,
            math.sin(m) * w * 1.12);
        final out = v3(math.cos(m), 0.7, math.sin(m));
        lit
          ..tri(top, l, tip, col, out,
              colorB: Color.lerp(col, _black, 0.25))
          ..tri(top, tip, q, col, out,
              colorC: Color.lerp(col, _black, 0.25));
      }
    }
  }

  void _rock(Vector3 p, double r, math.Random rnd) =>
      (lit..finish = Finish.rock).lathe(
      p,
      [(r * 0.9, 0), (r * 0.7, r * 0.5), (r * 0.25, r * 0.95), (0, r)],
      5,
      const Color(0xFF7C8086),
      topColor: const Color(0xFFB4B8BC),
      phase: rnd.nextDouble() * 3);

  /// Feruza gumbazli maqbara — Samarqand manzarasi uchun.
  void _dome(Vector3 p, double r, math.Random rnd) {
    lit.finish = Finish.plain;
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
    lit.finish = Finish.plain;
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
///
/// [mountainsOnly] — osmonning o'zi dvigatelda hisoblanganda.
MeshBuilder buildSky(TrackTheme theme, {bool mountainsOnly = false}) {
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
  for (var k = 0; !mountainsOnly && k + 1 < rings.length; k++) {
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
  for (var i = 0; !mountainsOnly && i < 20; i++) {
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
      if (mountainsOnly) {
        // Havo qatlami: etagi ufq rangiga singadi, qirralari har xil yorishadi.
        final haze = theme == TrackTheme.steppe
            ? const Color(0xFFE2BC92)
            : const Color(0xFFA9C3DC);
        final k = 0.5 + 0.35 * math.sin(i * 2.7) * math.cos(i * 1.3);
        final face = Color.lerp(color, const Color(0xFF3C5A72), 0.25 + 0.25 * k)!;
        final peak = snow
            ? Color.lerp(const Color(0xFFB9CCE0), const Color(0xFFF6FAFF), k)!
            : face;
        m.quad(p(a, -0.1, r), p(b, -0.1, r), p(b, h[(i + 1) % n], r),
            p(a, h[i], r), Color.lerp(face, haze, 0.75)!, -p(a, 0),
            far: Color.lerp(peak, haze, amp > 0.05 * high ? 0.35 : 0.2));
        continue;
      }
      m.quad(p(a, -0.1, r), p(b, -0.1, r), p(b, h[(i + 1) % n], r),
          p(a, h[i], r), color, -p(a, 0),
          far: snow ? const Color(0xFFE6EEF4) : null);
    }
  }
  return m;
}

/// Osmon gumbazidagi bulutlar: shaffofligi shovqindan olingan silliq to'r.
MeshBuilder buildClouds(TrackTheme theme) {
  final m = MeshBuilder();
  final rnd = math.Random(9);
  // Yumshoq to'plamlar: har bulut bir nechta doiraviy bo'lakdan iborat.
  final blobs = <(double, double, double, double)>[];
  for (var c = 0; c < 26; c++) {
    final az = rnd.nextDouble() * 2 * math.pi;
    final el = 0.16 + rnd.nextDouble() * 0.55;
    final n = 5 + rnd.nextInt(6);
    for (var i = 0; i < n; i++) {
      blobs.add((
        az + (rnd.nextDouble() - 0.5) * 0.42,
        el + (rnd.nextDouble() - 0.35) * 0.055,
        0.05 + rnd.nextDouble() * 0.09,
        0.022 + rnd.nextDouble() * 0.028,
      ));
    }
  }
  final golden = theme == TrackTheme.steppe;
  final bright = golden ? const Color(0xFFFFE9CF) : const Color(0xFFFFFFFF);
  final shade = golden ? const Color(0xFFD99A78) : const Color(0xFF9FB2CC);
  const cols = 220, rows = 40, lo = 0.09, hi = 0.86, radius = 865.0;
  double azAt(int i) => i * 2 * math.pi / cols;
  double elAt(int k) => lo + (hi - lo) * k / rows;
  Color at(int i, int k) {
    final az = azAt(i % cols), el = elAt(k);
    var density = 0.0, top = 0.0;
    for (final (a, e, w, h) in blobs) {
      final dx = wrapAngle(az - a) / w, dy = (el - e) / h;
      final d = dx * dx + dy * dy;
      if (d >= 1) continue;
      final f = (1 - d) * (1 - d);
      density += f;
      top += f * dy;
    }
    if (density <= 0) return bright.withValues(alpha: 0);
    final light = (0.62 + 0.6 * top / density).clamp(0.0, 1.0);
    return Color.lerp(shade, bright, light)!
        .withValues(alpha: math.min(0.92, density * 1.1));
  }

  Vector3 p(int i, int k) {
    final a = azAt(i), e = elAt(k);
    return v3(math.cos(a) * math.cos(e), math.sin(e), math.sin(a) * math.cos(e)) *
        radius;
  }

  for (var k = 0; k < rows; k++) {
    for (var i = 0; i < cols; i++) {
      final a = at(i, k), b = at(i + 1, k), c = at(i + 1, k + 1), d = at(i, k + 1);
      if (a.a + b.a + c.a + d.a < 0.01) continue;
      final out = -p(i, k);
      m
        ..tri(p(i, k), p(i + 1, k), p(i + 1, k + 1), a, out,
            colorB: b, colorC: c)
        ..tri(p(i, k), p(i + 1, k + 1), p(i, k + 1), a, out,
            colorB: c, colorC: d);
    }
  }
  return m;
}
