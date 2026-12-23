import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// 界面主题风格。键名会写入本机设置，改名会让旧设置回落到默认风格。
enum AppThemeStyle {
  ochre(
    '丹霞',
    '杏纸 · 朱砂',
    12,
    Color(0xFFFAF4E9),
    Color(0xFF241C19),
    Color(0xFFA53B23),
    Color(0xFFFFAD8C),
    Color(0xFF775423),
    Color(0xFFEAC588),
  ),
  jade(
    '竹影',
    '青瓷 · 松烟',
    22,
    Color(0xFFEAF4EE),
    Color(0xFF10221E),
    Color(0xFF096353),
    Color(0xFF85DCC2),
    Color(0xFF68612C),
    Color(0xFFDCD18A),
  ),
  indigo(
    '海上月',
    '霜白 · 靛青',
    8,
    Color(0xFFEDF3FC),
    Color(0xFF111C32),
    Color(0xFF284CA2),
    Color(0xFFA7C5FF),
    Color(0xFF12697C),
    Color(0xFF83DCE6),
  ),
  plum(
    '花信',
    '藕粉 · 绛紫',
    28,
    Color(0xFFFAEFF6),
    Color(0xFF261B2B),
    Color(0xFF83386E),
    Color(0xFFF9ACDC),
    Color(0xFF784E43),
    Color(0xFFF4BB9F),
  );

  const AppThemeStyle(
    this.label,
    this.description,
    this.radius,
    this.paperLight,
    this.paperDark,
    this.primaryLight,
    this.primaryDark,
    this.secondaryLight,
    this.secondaryDark,
  );
  final String label;
  final String description;
  final double radius;
  final Color paperLight,
      paperDark,
      primaryLight,
      primaryDark,
      secondaryLight,
      secondaryDark;

  static AppThemeStyle fromKey(
    Object? value, {
    AppThemeStyle fallback = AppThemeStyle.ochre,
  }) {
    if (value is String) {
      for (final style in values) {
        if (style.name == value) return style;
      }
    }
    return fallback;
  }

  InterfacePalette colorsFor(Brightness brightness) {
    final light = brightness == Brightness.light;
    final paper = light ? paperLight : paperDark;
    final primary = light ? primaryLight : primaryDark;
    Color tint(Color target, double amount) =>
        Color.lerp(paper, target, amount)!;
    final ink = Color.lerp(
      light ? const Color(0xFF171819) : const Color(0xFFFFFBF6),
      primary,
      .13,
    )!;
    return InterfacePalette(
      paper: paper,
      paperDeep: tint(primary, light ? .09 : .055),
      card: tint(Colors.white, light ? .69 : .062),
      cardRaised: tint(Colors.white, light ? .92 : .115),
      cardSoft: tint(Colors.white, light ? .35 : .09),
      ink: ink,
      inkSoft: tint(ink, .76),
      line: tint(ink, .25),
      primary: primary,
      secondary: light ? secondaryLight : secondaryDark,
      onAccent: light ? Colors.white : paper,
    );
  }
}

class InterfacePalette {
  const InterfacePalette({
    required this.paper,
    required this.paperDeep,
    required this.card,
    required this.cardRaised,
    required this.cardSoft,
    required this.ink,
    required this.inkSoft,
    required this.line,
    required this.primary,
    required this.secondary,
    required this.onAccent,
  });
  final Color paper;
  final Color paperDeep;
  final Color card;
  final Color cardRaised;
  final Color cardSoft;
  final Color ink;
  final Color inkSoft;
  final Color line;
  final Color primary;
  final Color secondary;
  final Color onAccent;
}

/// The same miniature print appears in the theme chooser and on the title page.
class ThemePrint extends StatelessWidget {
  const ThemePrint(this.style, {super.key, this.width = 150});
  final AppThemeStyle style;
  final double width;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, width / 3),
    painter: _PrintPainter(style, Theme.of(context).brightness),
  );
}

class _PrintPainter extends CustomPainter {
  const _PrintPainter(this.style, this.brightness);
  final AppThemeStyle style;
  final Brightness brightness;
  @override
  void paint(Canvas canvas, Size size) {
    final light = brightness == Brightness.light;
    final ink = light ? style.primaryLight : style.primaryDark;
    final gold = light ? style.secondaryLight : style.secondaryDark;
    final paper = light ? style.paperLight : style.paperDark;
    canvas.save();
    canvas.scale(size.width / 150, size.height / 50);
    Paint brush(Color c, [double a = 1]) => Paint()
      ..color = c.withValues(alpha: a)
      ..isAntiAlias = true;
    void stem(Path path, double width, [double opacity = 1]) => canvas.drawPath(
      path,
      brush(ink, opacity)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width,
    );
    void leaf(double x, double y, double angle, double length, double opacity) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      canvas.drawPath(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(length * .5, -length * .28, length, 0)
          ..quadraticBezierTo(length * .48, length * .13, 0, 0),
        brush(ink, opacity),
      );
      canvas.restore();
    }

    switch (style) {
      case AppThemeStyle.ochre:
        canvas.drawCircle(const Offset(95, 16), 11, brush(ink, .9));
        canvas.drawPath(
          Path()
            ..moveTo(4, 42)
            ..lineTo(42, 19)
            ..lineTo(50, 22)
            ..lineTo(69, 10)
            ..lineTo(102, 37)
            ..lineTo(145, 42)
            ..close(),
          brush(gold, .29),
        );
        canvas.drawPath(
          Path()
            ..moveTo(4, 42)
            ..lineTo(32, 27)
            ..lineTo(68, 39)
            ..lineTo(114, 20)
            ..lineTo(146, 42)
            ..close(),
          brush(ink, .44),
        );
        canvas.drawPath(
          Path()
            ..moveTo(4, 42)
            ..quadraticBezierTo(49, 16, 85, 40)
            ..quadraticBezierTo(112, 29, 146, 42)
            ..close(),
          brush(ink, .86),
        );
      case AppThemeStyle.jade:
        canvas.drawCircle(const Offset(81, 24), 20, brush(gold, .17));
        for (final x in [46.0, 64.0, 90.0]) {
          canvas.save();
          canvas.translate(x, 47);
          canvas.rotate((x - 62) / 100);
          for (var i = 0; i < 3; i++) {
            final y = -i * 14.0;
            stem(
              Path()
                ..moveTo(0, y)
                ..lineTo(0, y - 12),
              3,
              x == 64 ? 1 : .6,
            );
            final sign = i.isEven ? 1 : -1;
            leaf(0, y - 12, sign > 0 ? -.44 : 3.58, 18, .9);
            leaf(0, y - 12, sign > 0 ? .27 : 2.86, 23, .66);
          }
          canvas.restore();
        }
      case AppThemeStyle.indigo:
        canvas.drawCircle(const Offset(88, 16), 13, brush(gold, .85));
        canvas.drawCircle(const Offset(82, 12), 11, brush(paper));
        for (var i = 0; i < 4; i++) {
          final y = 29.0 + i * 5;
          final dx = i.isEven ? 0.0 : 7.0;
          stem(
            Path()
              ..moveTo(8 + dx, y)
              ..cubicTo(32, y - 10, 46, y + 6, 75, y)
              ..cubicTo(99, y - 7, 112, y + 5, 141 - dx, y),
            1.6,
            .38 + i * .19,
          );
        }
        stem(
          Path()
            ..moveTo(39, 13)
            ..lineTo(46, 16)
            ..lineTo(51, 11),
          1.5,
        );
      case AppThemeStyle.plum:
        stem(
          Path()
            ..moveTo(17, 44)
            ..quadraticBezierTo(47, 25, 72, 29)
            ..lineTo(106, 12)
            ..lineTo(132, 9),
          2.1,
        );
        stem(
          Path()
            ..moveTo(51, 29)
            ..lineTo(60, 12)
            ..lineTo(79, 6)
            ..moveTo(86, 22)
            ..lineTo(102, 33)
            ..lineTo(124, 37),
          1.3,
        );
        for (final (x, y, r) in [
          (42.0, 30.0, 6.0),
          (60.0, 12.0, 9.0),
          (78.0, 25.0, 6.0),
          (103.0, 14.0, 10.0),
          (114.0, 35.0, 7.0),
          (130.0, 9.0, 4.0),
        ]) {
          canvas.save();
          canvas.translate(x, y);
          for (var i = 0; i < 5; i++) {
            canvas.rotate(math.pi * .4);
            canvas.drawCircle(Offset(r * .58, 0), r * .48, brush(ink, .73));
          }
          canvas.drawCircle(Offset.zero, r * .28, brush(paper));
          canvas.drawCircle(Offset.zero, r * .16, brush(gold));
          canvas.restore();
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PrintPainter oldDelegate) =>
      style != oldDelegate.style || brightness != oldDelegate.brightness;
}
