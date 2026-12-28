import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/car.dart';
import '../core/track.dart';
import 'theme.dart';

class Decor {
  const Decor(this.pos, this.r, {this.house = false});
  final Offset pos;
  final double r;
  final bool house;
}

/// Trassaning xaritadagi chizig'i va atrofidagi bezaklar joyi.
class TrackArt {
  TrackArt._(this.track) {
    center = _path();
    bounds = center.getBounds();
    _buildDecor();
  }

  static final _cache = <String, TrackArt>{};
  static TrackArt of(Track t) => _cache[t.id] ??= TrackArt._(t);

  final Track track;
  late final Path center;
  late final Rect bounds;
  final decor = <Decor>[];
  final spots = <Decor>[];

  Path _path() {
    final p = Path()..moveTo(track.xs[0], track.ys[0]);
    for (var i = 1; i < track.count; i++) {
      p.lineTo(track.xs[i], track.ys[i]);
    }
    return p..close();
  }

  void _buildDecor() {
    final rnd = math.Random(track.id.length * 7 + 3);
    final area = bounds.inflate(2200);
    // Kattaroq xaritada bezak ham ko'proq, zichlik bir xil qoladi.
    final total = track.hilly ? 3600 : 1500;
    final village = track.hilly ? track.pointAt(track.length * 0.94) : null;
    final lake = track.lake;
    for (var n = 0; n < total; n++) {
      final p = Offset(area.left + rnd.nextDouble() * area.width,
          area.top + rnd.nextDouble() * area.height);
      final r = 22 + rnd.nextDouble() * 34;
      if (lake != null) {
        final ex = (p.dx - lake.$1) / (lake.$3 + 160);
        final ey = (p.dy - lake.$2) / (lake.$4 + 160);
        if (ex * ex + ey * ey < 1) continue;
      }
      if (n < 600) {
        spots.add(Decor(p, r * 2.2));
        continue;
      }
      var clear = true;
      for (var i = 0; i < track.count && clear; i += 2) {
        final dx = p.dx - track.xs[i], dy = p.dy - track.ys[i];
        final need = track.halves[i] +
            Track.shoulder +
            r +
            24 +
            (track.hilly ? 50 + track.heights[i] * 0.3 : 0);
        clear = dx * dx + dy * dy > need * need;
      }
      if (!clear) continue;
      // Start oldidagi qishloq: yo'l yaqinida uylar daraxtdan ko'p.
      final near = village != null &&
          (p - Offset(village.$1, village.$2)).distance < 1900;
      decor.add(Decor(p, r, house: near && n % 5 < 2));
    }
  }

  static Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = w;

}

/// Mashinani markazi (0,0), burni +x tomonga qarab chizadi.
void paintCar(Canvas canvas, Color color,
    {bool nitro = false,
    double flicker = 0,
    bool lights = false,
    CarKind kind = CarKind.karvon}) {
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
  final body = Paint()..color = color, edge = Paint()..color = dark;
  final glass = Paint()..color = const Color(0xFF7FA8C9);
  final cream = Paint()..color = const Color(0xFFF4F1EA);
  switch (kind) {
    case CarKind.karvon:
      break;
    case CarKind.lochin:
      // Tor burun, orqada yoyilgan qanotlar, ochiq haydovchi o'rni.
      final wing = Path()
        ..moveTo(9, -7)
        ..lineTo(-22, -13)
        ..lineTo(-22, 13)
        ..lineTo(9, 7)
        ..close();
      final nose = Path()
        ..moveTo(27, -2)
        ..lineTo(-2, -7)
        ..lineTo(-25, -5)
        ..lineTo(-25, 5)
        ..lineTo(-2, 7)
        ..lineTo(27, 2)
        ..close();
      canvas
        ..drawPath(wing, edge)
        ..drawPath(nose, body)
        ..drawRRect(box(20, -11, 24, 11, 2), black)
        ..drawRRect(box(-27, -14, -21, -10, 1), body)
        ..drawRRect(box(-27, 10, -21, 14, 1), body)
        ..drawRRect(box(-10, -4, 4, 4, 3), black)
        ..drawCircle(const Offset(-5, 0), 3, cream);
      return;
    case CarKind.arxar:
      canvas
        ..drawRRect(box(-25, -13, 25, 13, 4), edge)
        ..drawRRect(box(-24, -11.5, 23, 11.5, 3), body)
        ..drawRRect(box(3, -10, 11, 10, 2), glass)
        ..drawRRect(box(-22, -9.5, 4, 9.5, 2), edge)
        ..drawRRect(box(-19, -6.5, -8, 6.5, 1),
            Paint()..color = const Color(0xFF8C6B45))
        ..drawRRect(box(-6, -4, 1, 6, 1),
            Paint()..color = const Color(0xFF4F6B55))
        ..drawRRect(box(24, -10, 27, 10, 1), black);
      return;
    case CarKind.qorgon:
      canvas
        ..drawRRect(box(-27, -15, 26, 15, 3), edge)
        ..drawRRect(box(-26, -13, 25, 13, 3), body)
        ..drawRRect(box(-17, -10.5, 4, 10.5, 3), black)
        ..drawRRect(box(-16, -9, -2, 9, 2), body)
        ..drawRRect(box(0, -9, 3.5, 9, 1), glass)
        ..drawRRect(box(8, -4, 18, 4, 1), edge)
        ..drawRRect(box(25, -14, 29, 14, 1), black);
      for (final y in const [-10.0, -5.0, 0.0, 5.0, 10.0]) {
        canvas.drawRect(
            Rect.fromCenter(center: Offset(27, y), width: 3, height: 2.6),
            cream);
      }
      return;
  }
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
