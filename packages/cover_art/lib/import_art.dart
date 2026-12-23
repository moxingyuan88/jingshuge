import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import 'interface_art.dart';
import 'xuan_paper.dart';

/// The sheet unrolls while the file is opening. The seal is reserved for success.
class ImportArt extends CustomPainter {
  const ImportArt({
    required this.style,
    required this.brightness,
    required this.gather,
    required this.idle,
    required this.finish,
    this.excerpt,
  });
  final AppThemeStyle style;
  final Brightness brightness;
  final double gather, idle, finish;
  final String? excerpt;
  static const _ink = Color(0xff24211d);
  static const _red = Color(0xffa32d20);
  static double _phase(double t, double start, double end) =>
      ((t - start) / (end - start)).clamp(0.0, 1.0);
  static Paint _wash(Color c, double a) =>
      Paint()..color = c.withValues(alpha: a.clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = math.min(size.width / 400, size.height / 320);
    canvas.save();
    canvas.translate(
      (size.width - 400 * scale) / 2,
      (size.height - 320 * scale) / 2,
    );
    canvas.scale(scale);
    paintXuanPaper(
      canvas,
      style,
      brightness,
      Curves.easeInOutCubic.transform(_phase(gather, 0, .42)),
    );
    if (gather > .19) {
      final lines = (excerpt ?? '')
          .split('\n')
          .where((s) => s.isNotEmpty)
          .take(3)
          .toList();
      final spread = _phase(gather, .19, 1);
      // A bead of ink falls on the first character; the loose ink disperses
      // before the writing settles. There are no simulated edits to the text.
      final fall = Curves.easeInQuad.transform(_phase(spread, 0, .65));
      final soak = _phase(spread, .65, 1);
      const origin = Offset(307, 82);
      if (fall < 1) {
        final y = 10 + 72 * fall;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(307, y),
            width: 10 - 3 * fall,
            height: 10 + 9 * fall,
          ),
          _wash(_ink, spread * 8),
        );
        canvas.drawCircle(Offset(308, y - 16), 1.7, _wash(_ink, fall));
      } else {
        final bloom = soak * .45 + .55 * _phase(finish, 0, .22);
        _bloom(canvas, origin, bloom, 1 + .06 * math.sin(idle * math.pi * 2));
      }
      if (soak > 0) {
        _column(
          canvas,
          '去芜存菁',
          307,
          82,
          45,
          38,
          soak * .20 + .80 * _phase(finish, 0, .29),
          _ink,
        );
        _column(
          canvas,
          '净字成书',
          250,
          99,
          45,
          38,
          _phase(finish, .13, .51),
          _ink,
        );
      }
      if (finish > 0) {
        final tint = Color.lerp(_ink, style.primaryLight, .23)!;
        final rule = Curves.easeOutCubic.transform(_phase(finish, .21, .6));
        canvas.drawLine(
          const Offset(211, 57),
          Offset(211, 57 + 199 * rule),
          _wash(style.secondaryLight, .42)..strokeWidth = .7,
        );
        for (var i = 0; i < lines.length; i++) {
          final start = .28 + .092 * i;
          _column(
            canvas,
            lines[i],
            174 - 34.0 * i,
            73 + 9.0 * i,
            19,
            16.5,
            _phase(finish, start, start + .31),
            tint,
          );
        }
        if (lines.isEmpty) {
          _column(
            canvas,
            '净书阁',
            175,
            155,
            25,
            20,
            _phase(finish, .44, .74),
            tint,
          );
        }
        _stamp(
          canvas,
          lines.isEmpty ? 141 : 175 - 34.0 * lines.length,
          _phase(finish, .75, .9),
        );
      }
    }
    canvas.restore();
  }

  void _bloom(Canvas canvas, Offset center, double t, double breath) {
    final reach = Curves.easeOutCubic.transform(t);
    final a = (1 - t);
    if (a <= 0) return;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    for (var i = 0; i < 5; i++) {
      final path = Path();
      for (var j = 0; j < 52; j++) {
        final theta = j * math.pi / 26;
        final r =
            (6 + reach * (12 + i * 4)) *
            breath *
            (1 +
                .09 * math.sin(theta * 5 + i) +
                .06 * math.cos(theta * 13 + 2 * i));
        final p = Offset.fromDirection(theta, r);
        if (j == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path..close(), _wash(_ink, a * a * (.5 - i * .1)));
    }
    for (var i = 0; i < 29; i++) {
      final p = Offset.fromDirection(i * 2.4, reach * (23 + 4 * (i % 9)));
      canvas.drawCircle(p, (.55 + i % 5 * .42) * a, _wash(_ink, a * .8));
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
          _wash(_ink, .56 * (1 - p)),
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
        color.withValues(alpha: .28 + .72 * coverage),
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

  void _stamp(Canvas canvas, double x, double t) {
    if (t <= 0) return;
    final drop = 1 - Curves.easeOutCubic.transform(t);
    canvas.save();
    canvas.translate(x, 222 - 8 * drop);
    canvas.rotate(-.048 - .12 * drop);
    canvas.scale(1 + .48 * drop);
    final red = _wash(_red, 1 - drop);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-10, -19, 20, 38),
        const Radius.circular(2),
      ),
      red,
    );
    canvas.drawRect(
      const Rect.fromLTWH(-8.6, -17.5, 17.2, 35),
      _wash(const Color(0xfff9eacf), .9 * (1 - drop))
        ..style = PaintingStyle.stroke
        ..strokeWidth = .68,
    );
    for (final char in ['净', '书']) {
      canvas.save();
      canvas.translate(0, char == '净' ? -8 : 8);
      _glyph(
        canvas,
        char,
        15,
        const Color(0xfffff1d8).withValues(alpha: 1 - drop),
      );
      canvas.restore();
    }
    for (var i = 0; i < 43; i++) {
      canvas.drawCircle(
        Offset(9 * math.sin(i * 17), 18 * math.cos(i * 13)),
        .42,
        _wash(const Color(0xffffedc5), .52 * (1 - drop)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ImportArt oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.brightness != brightness ||
      oldDelegate.excerpt != excerpt ||
      oldDelegate.gather != gather ||
      oldDelegate.idle != idle ||
      oldDelegate.finish != finish;
}
