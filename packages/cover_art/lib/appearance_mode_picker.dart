import 'package:material_ui/material_ui.dart';

import 'interface_art.dart';

/// Appearance (brightness) selector used in settings on both desktop and
/// Android. Instead of three plain buttons or a slider (a continuous gesture
/// model that does not fit three discrete modes well), each option shows a
/// miniature page preview — light page, dark page, or a half-light/half-dark
/// split page with the classic half-filled auto emblem — plus a small icon
/// label and a selected check badge, matching the theme-style cards below it.
class AppearanceModePicker extends StatelessWidget {
  const AppearanceModePicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.style,
    this.order = const [ThemeMode.light, ThemeMode.dark, ThemeMode.system],
    this.optionKeys,
    this.previewHeight = 52,
    this.spacing = 8,
    this.fontSize = 13,
    this.fontFamily,
    this.fontFamilyFallback,
  }) : assert(order.length == 3);

  final ThemeMode value;
  final ValueChanged<ThemeMode>? onChanged;

  /// Palette style used to paint the miniature page previews and card ink.
  final AppThemeStyle style;
  final List<ThemeMode> order;
  final Map<ThemeMode, Key>? optionKeys;
  final double previewHeight;
  final double spacing;
  final double fontSize;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;

  @override
  Widget build(BuildContext context) {
    final palette = style.colorsFor(Theme.of(context).brightness);
    return Row(
      children: [
        for (var i = 0; i < order.length; i++) ...[
          if (i > 0) SizedBox(width: spacing),
          Expanded(
            child: _AppearanceCard(
              key: optionKeys?[order[i]],
              mode: order[i],
              selected: order[i] == value,
              palette: palette,
              lightPalette: style.colorsFor(Brightness.light),
              darkPalette: style.colorsFor(Brightness.dark),
              previewHeight: previewHeight,
              fontSize: fontSize,
              fontFamily: fontFamily,
              fontFamilyFallback: fontFamilyFallback,
              onTap: onChanged == null || order[i] == value
                  ? null
                  : () => onChanged!(order[i]),
            ),
          ),
        ],
      ],
    );
  }
}

String appearanceModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.light => '浅色',
  ThemeMode.dark => '深色',
  ThemeMode.system => '跟随系统',
};

IconData _appearanceModeIcon(ThemeMode mode) => switch (mode) {
  ThemeMode.light => Icons.light_mode_rounded,
  ThemeMode.dark => Icons.dark_mode_rounded,
  ThemeMode.system => Icons.brightness_auto_rounded,
};

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({
    super.key,
    required this.mode,
    required this.selected,
    required this.palette,
    required this.lightPalette,
    required this.darkPalette,
    required this.previewHeight,
    required this.fontSize,
    required this.fontFamily,
    required this.fontFamilyFallback,
    required this.onTap,
  });

  final ThemeMode mode;
  final bool selected;
  final InterfacePalette palette;
  final InterfacePalette lightPalette;
  final InterfacePalette darkPalette;
  final double previewHeight;
  final double fontSize;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final label = appearanceModeLabel(mode);
    final accent = p.primary;
    final fill = selected
        ? Color.lerp(p.cardRaised, accent, .055)
        : p.cardRaised;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: fill,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? accent : p.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          hoverColor: accent.withValues(alpha: .07),
          splashColor: accent.withValues(alpha: .10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: previewHeight,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: _AppearancePreviewPainter(
                          mode: mode,
                          light: lightPalette,
                          dark: darkPalette,
                          frameColor: p.line,
                        ),
                      ),
                      if (selected)
                        Positioned(
                          top: 3,
                          right: 3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: p.cardRaised,
                                width: 1.2,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(1.5),
                              child: Icon(
                                Icons.check_rounded,
                                size: 10,
                                color: p.onAccent,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _appearanceModeIcon(mode),
                        size: fontSize + 2,
                        color: selected ? accent : p.inkSoft,
                      ),
                      SizedBox(width: fontSize * .3),
                      Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: fontSize,
                          height: 1.2,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected ? accent : p.inkSoft,
                          decoration: TextDecoration.none,
                          fontFamily: fontFamily,
                          fontFamilyFallback: fontFamilyFallback,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppearancePreviewPainter extends CustomPainter {
  const _AppearancePreviewPainter({
    required this.mode,
    required this.light,
    required this.dark,
    required this.frameColor,
  });

  final ThemeMode mode;
  final InterfacePalette light;
  final InterfacePalette dark;
  final Color frameColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(7),
    );
    canvas.save();
    canvas.clipRRect(rrect);
    switch (mode) {
      case ThemeMode.light:
        _paintPage(canvas, size, light);
      case ThemeMode.dark:
        _paintPage(canvas, size, dark);
      case ThemeMode.system:
        _paintPage(canvas, size, light);
        final half = size.width / 2;
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(half, 0, size.width, size.height));
        _paintPage(canvas, size, dark);
        canvas.restore();

        final linePaint = Paint()
          ..color = light.primary.withValues(alpha: .75)
          ..strokeWidth = 1;
        canvas.drawLine(Offset(half, 0), Offset(half, size.height), linePaint);

        // Classic half-light / half-dark circle emblem for auto/system mode.
        final center = Offset(half, size.height / 2);
        const radius = 7.5;
        canvas.drawCircle(center, radius, Paint()..color = dark.paper);
        canvas.save();
        canvas.clipRect(
          Rect.fromLTRB(
            center.dx - radius - 1,
            center.dy - radius - 1,
            center.dx,
            center.dy + radius + 1,
          ),
        );
        canvas.drawCircle(center, radius, Paint()..color = light.paper);
        canvas.restore();
        canvas.drawCircle(
          center,
          radius - .6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = light.primary,
        );
    }
    canvas.restore();

    canvas.drawRRect(
      rrect.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = frameColor,
    );
  }

  void _paintPage(Canvas canvas, Size size, InterfacePalette p) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = p.paper);

    final barH = (h * .24).clamp(9.0, 14.0);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, barH),
      Paint()..color = p.cardRaised,
    );
    canvas.drawCircle(Offset(9, barH / 2), 2.3, Paint()..color = p.primary);
    _bar(
      canvas,
      15,
      barH / 2 - 1.4,
      w * .28,
      2.8,
      p.inkSoft.withValues(alpha: .5),
    );

    final startY = barH + 6.5;
    final gap = (h * .13).clamp(4.5, 7.0);
    final widths = <double>[.76, .60, .70];
    for (var i = 0; i < widths.length; i++) {
      _bar(
        canvas,
        8,
        startY + i * gap,
        w * widths[i],
        2.5,
        p.ink.withValues(alpha: .28),
      );
    }

    final pillW = w * .24;
    const pillH = 6.0;
    _bar(
      canvas,
      w - pillW - 8,
      h - pillH - 5.5,
      pillW,
      pillH,
      p.primary.withValues(alpha: .88),
      radius: 3,
    );
  }

  void _bar(
    Canvas canvas,
    double x,
    double y,
    double w,
    double h,
    Color color, {
    double radius = 1.3,
  }) {
    if (w <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(radius),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_AppearancePreviewPainter oldDelegate) =>
      oldDelegate.mode != mode ||
      oldDelegate.light != light ||
      oldDelegate.dark != dark ||
      oldDelegate.frameColor != frameColor;
}
