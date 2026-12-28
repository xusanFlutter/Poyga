import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/arena.dart';
import 'theme.dart';

/// Har kuchning rangi: koshinkorlik ranglaridan.
Color powerColor(Power p) => switch (p) {
      Power.burgut => const Color(0xFFE5703B),
      Power.gumbaz => const Color(0xFF1C9FA6),
      Power.shamol => const Color(0xFF5B8DEF),
      Power.boron => const Color(0xFFD9A441),
      Power.arqon => const Color(0xFF9B5DA8),
      Power.usta => const Color(0xFF5DAA4E),
    };

/// Sakkiz qirrali koshin yulduzi ichida kuch belgisi; markazi (0,0).
void paintPower(Canvas canvas, Power p, double r) {
  final star = Path();
  for (var i = 0; i < 16; i++) {
    final a = i * math.pi / 8, k = i.isEven ? r : r * 0.78;
    final o = Offset(math.cos(a) * k, math.sin(a) * k);
    i == 0 ? star.moveTo(o.dx, o.dy) : star.lineTo(o.dx, o.dy);
  }
  star.close();
  canvas
    ..drawPath(star, Paint()..color = powerColor(p))
    ..drawPath(
        star,
        Paint()
          ..color = Palette.sand
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = r * 0.09);
  final fill = Paint()..color = Palette.sand;
  final line = Paint()
    ..color = Palette.sand
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = r * 0.13;
  Offset o(double x, double y) => Offset(x * r, y * r);
  Path poly(List<Offset> v) => Path()..addPolygon(v, true);
  switch (p) {
    case Power.burgut:
      canvas
        ..drawPath(
            poly([
              o(0, -0.12), o(0.3, -0.34), o(0.62, -0.2), o(0.4, 0.02), //
              o(0.12, 0.14), o(0.14, 0.44), o(0, 0.34), o(-0.14, 0.44),
              o(-0.12, 0.14), o(-0.4, 0.02), o(-0.62, -0.2), o(-0.3, -0.34),
            ]),
            fill)
        ..drawCircle(o(0, -0.26), r * 0.12, fill);
    case Power.gumbaz:
      canvas
        ..drawPath(
            Path()
              ..moveTo(-0.34 * r, 0.2 * r)
              ..cubicTo(-0.6 * r, -0.2 * r, -0.12 * r, -0.3 * r, 0, -0.56 * r)
              ..cubicTo(
                  0.12 * r, -0.3 * r, 0.6 * r, -0.2 * r, 0.34 * r, 0.2 * r)
              ..close(),
            fill)
        ..drawRect(Rect.fromLTRB(-0.42 * r, 0.27 * r, 0.42 * r, 0.42 * r), fill);
    case Power.shamol:
      for (final (y, w) in const [(-0.28, 0.42), (0.0, 0.55), (0.28, 0.32)]) {
        canvas.drawPath(
            Path()
              ..moveTo(-0.5 * r, y * r)
              ..quadraticBezierTo(
                  0, (y - 0.16) * r, (w - 0.1) * r, (y + 0.02) * r),
            line);
      }
    case Power.boron:
      for (final (y, w) in const [
        (-0.4, 0.5), (-0.14, 0.36), (0.12, 0.23), (0.36, 0.1), //
      ]) {
        canvas.drawLine(o(-w + y * 0.1, y), o(w + y * 0.1, y), line);
      }
    case Power.arqon:
      canvas
        ..drawOval(
            Rect.fromCenter(
                center: o(0.12, -0.14), width: r * 0.68, height: r * 0.5),
            line)
        ..drawPath(
            Path()
              ..moveTo(-0.18 * r, 0.02 * r)
              ..quadraticBezierTo(-0.5 * r, 0.2 * r, -0.36 * r, 0.5 * r),
            line);
    case Power.usta:
      canvas
        ..save()
        ..rotate(-0.7)
        ..drawRect(Rect.fromLTRB(-0.08 * r, -0.2 * r, 0.08 * r, 0.56 * r), fill)
        ..drawRect(Rect.fromLTRB(-0.32 * r, -0.5 * r, 0.32 * r, -0.2 * r), fill)
        ..restore();
  }
}

class PowerIcon extends CustomPainter {
  const PowerIcon(this.power);
  final Power? power;

  @override
  void paint(Canvas canvas, Size size) {
    final p = power;
    if (p == null) return;
    canvas.translate(size.width / 2, size.height / 2);
    paintPower(canvas, p, size.shortestSide / 2);
  }

  @override
  bool shouldRepaint(PowerIcon old) => old.power != power;
}
