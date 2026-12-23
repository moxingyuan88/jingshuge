import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import 'interface_art.dart';

/// An irregular advancing ink front, centred on the accepted gesture.
class ImportArt extends CustomPainter {
  const ImportArt({
    required this.style,
    required this.gather,
    required this.idle,
    required this.finish,
    this.origin,
    this.insets = EdgeInsets.zero,
  });
  final AppThemeStyle style;
  final double gather, idle, finish;
  final Offset? origin;
  final EdgeInsets insets;
  static const _ink = Color(0xff24211d);
  static double _phase(double t, double start, double end) =>
      ((t - start) / (end - start)).clamp(0.0, 1.0);
  static Paint _wash(Color c, double a) =>
      Paint()..color = c.withValues(alpha: a.clamp(0.0, 1.0));

  // Closed contours are deterministic so the edge diffuses instead of flickering.
  static final _rings = List.generate(10, (layer) {
    final grain = math.Random(271 + layer);
    final path = Path();
    for (var j = 0; j < 720; j++) {
      final a = j * math.pi / 360;
      final r =
          1 +
          .054 * math.sin(5 * a) +
          .041 * math.cos(9 * a + layer * .25) +
          .024 * math.sin(19 * a + layer * .58) +
          .014 * math.cos(47 * a + layer) +
          .009 * math.sin(101 * a + layer) +
          (.004 + layer * .002) * grain.nextDouble();
      final p = Offset.fromDirection(a, r);
      if (j == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final start = origin ?? size.center(Offset.zero);
    final point = Offset(
      start.dx.clamp(0.0, size.width),
      start.dy.clamp(0.0, size.height),
    );
    final far = Offset(
      math.max(point.dx, size.width - point.dx),
      math.max(point.dy, size.height - point.dy),
    ).distance;
    final flow = const Cubic(.36, .13, .62, .83).transform(gather);
    final radius =
        6 +
        17 * Curves.easeOut.transform(_phase(gather, 0, .24)) +
        far * flow * 1.32;
    const pigment = Color(0xff07080a);
    final fringe = Color.lerp(pigment, style.primaryLight, .12)!;
    final ebb = Curves.easeInOut.transform(_phase(finish, 0, .47));
    canvas.save();
    canvas.translate(point.dx, point.dy);
    if (ebb < 1) {
      // Clear water runs ahead of the pigment. Keep the soft fringe narrow
      // on large monitors instead of scaling it up with the entire stain.
      final wick = math.min(radius * .032, 9.0);
      for (var i = _rings.length - 1; i >= 0; i--) {
        canvas.save();
        canvas.scale(radius * .94 + i * wick);
        canvas.drawPath(
          _rings[i],
          _wash(
            i == 0 ? pigment : fringe,
            i == 0
                ? 1 - ebb
                : .44 * math.pow(1 - i / 11, 1.6) * (1 - ebb) * (1 - ebb),
          ),
        );
        canvas.restore();
      }
      // Tiny splashes stay put until the main pool absorbs them.
      for (var i = 0; i < 32 && radius < 168; i++) {
        final d = 16.0 + (i * 47 % 101);
        canvas.drawCircle(
          Offset.fromDirection(i * 2.4, d),
          (.5 + i % 3) * _phase(radius, d * .33, d * .69),
          _wash(pigment, .62),
        );
      }
    }
    canvas.restore();
    if (gather < .8) return;
    final area = insets.deflateRect(Offset.zero & size);
    if (area.isEmpty) return;
    final scale = math.min(area.width / 245, area.height / 320);
    final breath = math.sin(idle * 2 * math.pi);
    final ink = Color.lerp(
      const Color(0xfffff3d7),
      _ink,
      Curves.easeInOut.transform(_phase(ebb, .52, .68)),
    )!;
    canvas.save();
    canvas.translate(area.center.dx, area.center.dy);
    canvas.scale(scale * (1 + .012 * breath));
    final time = gather + finish;
    _column(
      canvas,
      '去芜存菁',
      34,
      -91,
      54,
      45,
      Curves.easeOut.transform(_phase(time, .8, 1.21)),
      ink,
    );
    _column(
      canvas,
      '净字成书',
      -34,
      -71,
      54,
      45,
      Curves.easeOut.transform(_phase(time, .96, 1.49)),
      ink,
    );
    if (finish > .49) _seal(canvas, _phase(finish, .49, .59));
    canvas.restore();
  }

  void _seal(Canvas canvas, double t) {
    final press = Curves.easeOutCubic.transform(t);
    final paper = const Color(0xffffeed0).withValues(alpha: press);
    canvas.save();
    canvas.translate(-83, 79 - 7 * (1 - press));
    canvas.rotate(-.048);
    canvas.scale(1 + .23 * (1 - press));
    const face = Rect.fromLTRB(-12, -32, 12, 32);
    canvas.drawRRect(
      RRect.fromRectAndRadius(face, const Radius.circular(2)),
      _wash(const Color(0xffaf281c), .96 * press),
    );
    canvas.drawRect(
      face.deflate(1.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .78
        ..color = paper,
    );
    const name = '净书阁';
    for (var i = 0; i < name.length; i++) {
      canvas.save();
      canvas.translate(0, (i - 1) * 19.0);
      _glyph(canvas, name[i], 18, paper);
      canvas.restore();
    }
    final worn = _wash(paper, .52 * press);
    for (var i = 0; i < 68; i++) {
      canvas.drawCircle(
        Offset(11.6 * math.sin(i * 13), 31.6 * math.cos(i * 7)),
        .25 + .13 * (i % 3),
        worn,
      );
    }
    canvas.restore();
  }

  void _column(
    Canvas canvas,
    String text,
    double x,
    double y,
    double step,
    double size,
    double t,
    Color color,
  ) {
    if (t <= 0) return;
    final chars = text.runes.take(10).toList();
    for (var i = 0; i < chars.length; i++) {
      final p = (t * (chars.length + 1.6) - i).clamp(0.0, 2.6) / 2.6;
      if (p == 0) break;
      final at = Offset(x + math.sin(i * 3.1 + x) * .65, y + step * i);
      final coverage = Curves.easeOutCubic.transform(p);
      if (p < 1) {
        final dot = at + Offset(-size * .12, size * (coverage - .5));
        canvas.drawCircle(
          dot,
          size * .15 * (1 - p),
          _wash(color, .56 * (1 - p)),
        );
        canvas.drawCircle(
          dot,
          size * .32 * coverage,
          _wash(color, .12 * (1 - p)),
        );
      }
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(.022 * math.sin(x + i * 7));
      if (p < 1) {
        canvas.clipPath(
          Path()..addOval(
            Rect.fromCenter(
              center: Offset(-size * .13, -size * .42),
              width: size * 2.2 * coverage,
              height: size * 2.4 * coverage,
            ),
          ),
        );
      }
      _glyph(
        canvas,
        String.fromCharCode(chars[i]),
        size,
        color.withValues(alpha: coverage),
      );
      canvas.restore();
    }
  }

  void _glyph(Canvas canvas, String char, double size, Color color) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: char,
        style: TextStyle(
          fontFamily: '净书阁楷体',
          fontFamilyFallback: const ['serif'],
          fontSize: size,
          color: color,
          height: 1,
        ),
      ),
    )..layout();
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    painter.dispose();
  }

  @override
  bool shouldRepaint(ImportArt oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.insets != insets ||
      oldDelegate.origin != origin ||
      oldDelegate.gather != gather ||
      oldDelegate.idle != idle ||
      oldDelegate.finish != finish;
}
