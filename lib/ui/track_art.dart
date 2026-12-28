import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/track.dart';
import 'theme.dart';

class Decor {
  const Decor(this.pos, this.r);
  final Offset pos;
  final double r;
}

/// Trassa chizmasi: yo'llar bir marta quriladi va qayta ishlatiladi.
class TrackArt {
  TrackArt._(this.track) : colors = TrackColors.of(track.theme) {
    center = _path();
    bounds = center.getBounds();
    _buildKerbs();
    _buildDecor();
  }

  static final _cache = <String, TrackArt>{};
  static TrackArt of(Track t) => _cache[t.id] ??= TrackArt._(t);

  final Track track;
  final TrackColors colors;
  late final Path center;
  late final Rect bounds;
  final _kerbRed = Path(), _kerbWhite = Path();
  final _dashes = Path();
  final decor = <Decor>[];
  final spots = <Decor>[];

  Path _path() {
    final p = Path()..moveTo(track.xs[0], track.ys[0]);
    for (var i = 1; i < track.count; i++) {
      p.lineTo(track.xs[i], track.ys[i]);
    }
    return p..close();
  }

  void _buildKerbs() {
    for (var i = 0; i < track.count; i++) {
      final s = i * track.spacing;
      final k = track.curvature[i];
      if (k.abs() > 1 / 620) {
        // Kerb burilishning ichki tomonida.
        final lat = (Track.roadHalf - 5) * k.sign;
        final a = track.pointAt(s, lat);
        final b = track.pointAt(s + track.spacing, lat);
        (i.isEven ? _kerbRed : _kerbWhite)
          ..moveTo(a.$1, a.$2)
          ..lineTo(b.$1, b.$2);
      }
      if (i % 5 < 2) {
        final a = track.pointAt(s), b = track.pointAt(s + track.spacing);
        _dashes
          ..moveTo(a.$1, a.$2)
          ..lineTo(b.$1, b.$2);
      }
    }
  }

  void _buildDecor() {
    final rnd = math.Random(track.id.length * 7 + 3);
    final area = bounds.inflate(2200);
    for (var n = 0; n < 1500; n++) {
      final p = Offset(area.left + rnd.nextDouble() * area.width,
          area.top + rnd.nextDouble() * area.height);
      final r = 22 + rnd.nextDouble() * 34;
      if (n < 600) {
        spots.add(Decor(p, r * 2.2));
        continue;
      }
      var clear = true;
      for (var i = 0; i < track.count && clear; i += 2) {
        final dx = p.dx - track.xs[i], dy = p.dy - track.ys[i];
        final need = Track.wallHalf + r + 24;
        clear = dx * dx + dy * dy > need * need;
      }
      if (clear) decor.add(Decor(p, r));
    }
  }

  static Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = w;

  late final _wall = _stroke(colors.wall, Track.wallHalf * 2 + 16);
  late final _shoulder = _stroke(colors.shoulder, Track.wallHalf * 2);
  late final _edge =
      _stroke(const Color(0xDDF4F1EA), Track.roadHalf * 2 + 4);
  late final _road = _stroke(colors.road, Track.roadHalf * 2 - 6);
  late final _dash = _stroke(const Color(0x55F4F1EA), 4);
  late final _red = _stroke(const Color(0xFFD7352C), 14);
  late final _white = _stroke(const Color(0xFFF4F1EA), 14);

  void paintGround(Canvas canvas, Rect view) {
    canvas.drawRect(view, Paint()..color = colors.ground);
    final spot = Paint()..color = colors.groundDetail;
    for (final d in spots) {
      if (view.inflate(d.r * 2).contains(d.pos)) {
        canvas.drawOval(
            Rect.fromCenter(center: d.pos, width: d.r * 2.4, height: d.r),
            spot);
      }
    }
    canvas
      ..drawPath(center, _wall)
      ..drawPath(center, _shoulder)
      ..drawPath(center, _edge)
      ..drawPath(center, _road)
      ..drawPath(_dashes, _dash)
      ..drawPath(_kerbRed, _red)
      ..drawPath(_kerbWhite, _white);
    _paintStart(canvas);
  }

  void _paintStart(Canvas canvas) {
    canvas
      ..save()
      ..translate(track.xs[0], track.ys[0])
      ..rotate(track.angles[0]);
    const n = 12;
    const cell = (Track.roadHalf * 2 - 6) / n;
    final light = Paint()..color = const Color(0xFFF4F1EA);
    final dark = Paint()..color = const Color(0xFF17191F);
    for (var col = 0; col < 2; col++) {
      for (var i = 0; i < n; i++) {
        canvas.drawRect(
            Rect.fromLTWH((col - 1) * cell, -Track.roadHalf + 3 + i * cell,
                cell, cell),
            (i + col).isEven ? light : dark);
      }
    }
    canvas.restore();
  }

  /// Daraxtlar / binolar — mashinalar ustidan chiziladi.
  void paintDecor(Canvas canvas, Rect view) {
    final base = Paint()..color = colors.decor;
    final top = Paint()..color = colors.decorTop;
    final shadow = Paint()..color = const Color(0x33000000);
    final window = Paint()..color = const Color(0xFFFFD166);
    for (final d in decor) {
      if (!view.inflate(d.r * 2).contains(d.pos)) continue;
      final p = d.pos, r = d.r;
      if (track.theme == TrackTheme.night) {
        final box = Rect.fromCenter(center: p, width: r * 2, height: r * 1.7);
        canvas
          ..drawRect(box.shift(const Offset(10, 12)), shadow)
          ..drawRect(box, base)
          ..drawRect(box.deflate(6), top);
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(
              Rect.fromLTWH(box.left + 12 + i * r * 0.55, box.top + 14, 7, 7),
              window);
        }
      } else {
        canvas
          ..drawCircle(p + const Offset(8, 11), r, shadow)
          ..drawCircle(p, r, base)
          ..drawCircle(p - Offset(r * 0.2, r * 0.24), r * 0.62, top);
      }
    }
  }
}

/// Mashinani markazi (0,0), burni +x tomonga qarab chizadi.
void paintCar(Canvas canvas, Color color,
    {bool nitro = false, double flicker = 0, bool lights = false}) {
  if (lights) {
    final beam = Path()
      ..moveTo(24, -8)
      ..lineTo(230, -72)
      ..lineTo(230, 72)
      ..lineTo(24, 8)
      ..close();
    canvas.drawPath(
        beam,
        Paint()
          ..shader = ui.Gradient.linear(const Offset(24, 0),
              const Offset(230, 0), const [Color(0x55FFF3C4), Color(0x00FFF3C4)]));
  }
  if (nitro) {
    final len = 26 + 14 * flicker;
    for (final y in const [-6.0, 6.0]) {
      canvas
        ..drawPath(
            Path()
              ..moveTo(-25, y - 5)
              ..lineTo(-25 - len, y)
              ..lineTo(-25, y + 5)
              ..close(),
            Paint()..color = const Color(0xFF38D9F5))
        ..drawPath(
            Path()
              ..moveTo(-25, y - 2.5)
              ..lineTo(-25 - len * 0.55, y)
              ..lineTo(-25, y + 2.5)
              ..close(),
            Paint()..color = const Color(0xFFFFFFFF));
    }
  }
  RRect box(double l, double t, double r, double b, double rad) =>
      RRect.fromLTRBR(l, t, r, b, Radius.circular(rad));
  final black = Paint()..color = const Color(0xFF15171C);
  canvas.drawRRect(
      box(-25, -11, 29, 17, 8), Paint()..color = const Color(0x40000000));
  for (final x in const [-17.0, 11.0]) {
    canvas
      ..drawRRect(box(x, -15, x + 10, -9, 2), black)
      ..drawRRect(box(x, 9, x + 10, 15, 2), black);
  }
  final dark = Color.lerp(color, Colors.black, 0.35)!;
  canvas
    ..drawRRect(box(-26, -13, 26, 13, 8), Paint()..color = dark)
    ..drawRRect(box(-25, -11.5, 25, 11.5, 7), Paint()..color = color)
    ..drawRRect(box(-27, -13, -22, 13, 2), Paint()..color = dark)
    ..drawRRect(box(-14, -9, 11, 9, 5), black)
    ..drawRRect(box(-9, -8, 3, 8, 3), Paint()..color = color)
    ..drawRRect(box(4, -7.5, 9, 7.5, 2),
        Paint()..color = const Color(0xFF7FA8C9));
  final lamp = Paint()..color = const Color(0xFFFFF3C4);
  final tail = Paint()..color = const Color(0xFFFF4B3E);
  for (final y in const [-9.5, 5.5]) {
    canvas
      ..drawRRect(box(22, y, 25.5, y + 4, 1.5), lamp)
      ..drawRRect(box(-26.5, y, -24, y + 4, 1), tail);
  }
}

/// Kichik xarita; [dots] — mashinalar (joy, rang, o'zimmi).
class MiniMapPainter extends CustomPainter {
  MiniMapPainter(this.track, {this.dots, super.repaint, this.line = 7});

  final Track track;
  final Iterable<(Offset, Color, bool)> Function()? dots;
  final double line;

  @override
  void paint(Canvas canvas, Size size) {
    final art = TrackArt.of(track);
    final b = art.bounds.inflate(160);
    final k = math.min(size.width / b.width, size.height / b.height);
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(k)
      ..translate(-b.center.dx, -b.center.dy)
      ..drawPath(
          art.center, TrackArt._stroke(const Color(0x99080F26), (line + 4) / k))
      ..drawPath(art.center, TrackArt._stroke(Palette.sand, line / k));
    final a = track.pointAt(0, -line / k), c = track.pointAt(0, line / k);
    canvas.drawLine(Offset(a.$1, a.$2), Offset(c.$1, c.$2),
        TrackArt._stroke(Palette.red, 3 / k));
    for (final (p, color, me) 
        in dots?.call() ?? const <(Offset, Color, bool)>[]) {
      canvas
        ..drawCircle(p, (me ? 7 : 5) / k, Paint()..color = Palette.night)
        ..drawCircle(p, (me ? 5.5 : 3.5) / k, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(MiniMapPainter old) => old.track != track;
}
