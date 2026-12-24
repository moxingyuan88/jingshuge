import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'desk_theme.dart';

/// Warm paper fibres, two soft light pools and a barely visible ink wash.
class PaperBackdrop extends StatelessWidget {
  const PaperBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ColoredBox(
      color: palette.paper,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _PaperPainter(palette))),
          child,
        ],
      ),
    );
  }
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.palette);

  final DeskPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.paper, palette.glowBottom, palette.paper],
          stops: const [0, .55, 1],
        ).createShader(rect),
    );

    void glow(Offset center, double radius, Color color) {
      final circle = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(circle),
      );
    }

    final dark = palette.isDark;
    glow(
      Offset(size.width * .78, size.height * .12),
      math.max(size.width, size.height) * (dark ? .46 : .52),
      palette.glowTop.withValues(alpha: dark ? .24 : .88),
    );
    glow(
      Offset(size.width * .18, size.height * .92),
      math.max(size.width, size.height) * .5,
      palette.glowBottom.withValues(alpha: dark ? .38 : .55),
    );

    final random = math.Random(39);
    final fibre = Paint()
      ..color = palette.fiber
      ..strokeWidth = .55
      ..isAntiAlias = false;
    final count = (size.width * size.height / 3600).clamp(130, 520).toInt();
    for (var i = 0; i < count; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final length = 4 + random.nextDouble() * 21;
      final slant = (random.nextDouble() - .5) * 1.4;
      canvas.drawLine(Offset(x, y), Offset(x + slant, y + length), fibre);
    }
    // Faint vertical laid-paper ruled lines in light mode.
    if (!dark) {
      final rule = Paint()
        ..color = palette.line.withValues(alpha: .08)
        ..strokeWidth = 1;
      for (var x = 0.0; x < size.width; x += 16) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), rule);
      }
    }
    // A low, asymmetrical ink cloud that keeps large brown areas alive.
    final cloud = Path()
      ..moveTo(-size.width * .1, size.height * .8)
      ..cubicTo(
        size.width * .3,
        size.height * .72,
        size.width * .44,
        size.height * .99,
        size.width * .72,
        size.height * .88,
      )
      ..cubicTo(
        size.width * .9,
        size.height * .82,
        size.width * 1.02,
        size.height * .92,
        size.width * 1.05,
        size.height * .84,
      )
      ..lineTo(size.width * 1.05, size.height * 1.02)
      ..lineTo(-size.width * .1, size.height * 1.02)
      ..close();
    canvas.drawPath(
      cloud,
      Paint()
        ..shader = LinearGradient(
          colors: [
            palette.cinnabar.withValues(alpha: dark ? .025 : .022),
            palette.gold.withValues(alpha: dark ? .018 : .028),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_PaperPainter oldDelegate) =>
      oldDelegate.palette != palette;
}

/// The red seal used on decorative book headers.
class DeskSeal extends StatelessWidget {
  const DeskSeal({super.key, this.size = 28, this.glyph = '卷'});

  final double size;
  final String glyph;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .2),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.cinnabarBright, palette.cinnabar],
        ),
        boxShadow: [
          BoxShadow(
            color: palette.cinnabar.withValues(alpha: .24),
            blurRadius: size * .28,
            offset: Offset(0, size * .08),
          ),
          BoxShadow(
            color: palette.onAccent.withValues(alpha: .25),
            blurRadius: size * .12,
            offset: Offset(0, -size * .035),
            spreadRadius: -size * .05,
          ),
        ],
      ),
      child: Container(
        margin: EdgeInsets.all(size * .1),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .11),
          border: Border.all(color: palette.onAccent.withValues(alpha: .25)),
        ),
        child: Text(
          glyph,
          style: TextStyle(
            fontFamily: DeskType.serif,
            fontFamilyFallback: const ['SimSun'],
            color: palette.onAccent,
            fontSize: size * .6,
            height: 1,
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

class DeskLoadingIndicator extends StatelessWidget {
  const DeskLoadingIndicator({super.key, required this.title, this.detail});

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Image(
                image: AssetImage('assets/app_icon.png'),
                width: 35,
                height: 35,
                filterQuality: FilterQuality.high,
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (detail != null) ...[
                    const SizedBox(height: 2),
                    Text(detail!, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 15),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              minHeight: 5,
              backgroundColor: palette.paperDeep,
              color: palette.cinnabar,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared grid for loaded manuscripts. The empty drop target has its own frame.
abstract final class DeskGrid {
  static const width = 1160.0;
  static const rowGap = SizedBox(height: 12);
  static const columnGap = SizedBox(width: 14);
  static const titleGap = SizedBox(height: 10);
  static const panel = EdgeInsets.symmetric(horizontal: 16, vertical: 14);
  static const compactPanel = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 10,
  );
  static double gutter(double width) => width < 620 ? 12 : 20;
}

class DeskCard extends StatelessWidget {
  const DeskCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin,
    this.color,
    this.borderColor,
    this.radius = 10,
    this.shadow = true,
    this.gradient,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final bool shadow;
  final Gradient? gradient;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(radius);
    final surface = color ?? palette.card;
    final decoration = BoxDecoration(
      color: surface,
      gradient:
          gradient ??
          (palette.isDark
              ? null
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [palette.cardRaised.withValues(alpha: .94), surface],
                )),
      borderRadius: shape,
      border: Border.all(color: borderColor ?? palette.line),
      boxShadow: shadow && !palette.isDark
          ? [
              BoxShadow(
                color: palette.shadowSoft,
                blurRadius: 24,
                offset: const Offset(0, 8),
                spreadRadius: -12,
              ),
              BoxShadow(
                color: palette.shadowSoft,
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ]
          : null,
    );
    final content = Padding(padding: padding, child: child);
    if (onTap == null) {
      return Container(margin: margin, decoration: decoration, child: content);
    }
    return Container(
      margin: margin,
      decoration: decoration,
      child: Material(
        color: Colors.transparent,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

class DeskSectionTitle extends StatelessWidget {
  const DeskSectionTitle(
    this.title, {
    super.key,
    this.note,
    this.trailing,
    this.compact = false,
  });

  final String title;
  final String? note;
  final Widget? trailing;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 3,
          height: compact ? 15 : 18,
          decoration: BoxDecoration(
            color: palette.cinnabar,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        SizedBox(width: compact ? 7 : 9),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: DeskType.serif,
            fontFamilyFallback: const ['SimSun', 'Microsoft YaHei UI'],
            fontSize: DeskType.section,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: palette.ink,
            decoration: TextDecoration.none,
          ),
        ),
        if (note != null && note!.isNotEmpty) ...[
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              note!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.inkFaint,
                height: 1.25,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ] else
          const Spacer(),
        if (trailing != null) ...[const SizedBox(width: 10), trailing!],
      ],
    );
  }
}

class DeskSegmented<T> extends StatelessWidget {
  const DeskSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.compact = false,
    this.expand = false,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;
  final bool compact;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < options.length; i++) {
      final (optionValue, label) = options[i];
      final selected = optionValue == value;
      children.add(
        _DeskSegment(
          selected: selected,
          compact: compact,
          expand: expand,
          label: label,
          onTap: onChanged == null || selected
              ? null
              : () => onChanged!(optionValue),
        ),
      );
    }
    final row = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          expand ? Expanded(child: children[i]) : children[i],
        ],
      ],
    );
    return row;
  }
}

class _DeskSegment extends StatelessWidget {
  const _DeskSegment({
    required this.selected,
    required this.compact,
    required this.expand,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final bool compact;
  final bool expand;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(6);
    return Material(
      color: selected ? palette.cinnabarWash : palette.cardRaised,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          width: expand ? null : null,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 13,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(
              color: selected ? palette.cinnabar : palette.line,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? DeskType.label : DeskType.body,
              height: 1.2,
              color: selected ? palette.cinnabar : palette.inkSoft,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              decoration: TextDecoration.none,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
            ),
          ),
        ),
      ),
    );
  }
}

/// A form field label with the same small rhythm as the old settings drawer.
class DeskFieldLabel extends StatelessWidget {
  const DeskFieldLabel(this.text, {super.key, this.note});

  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 5, top: 2),
    child: Row(
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: DeskType.label,
            color: context.palette.inkSoft,
            fontFamily: DeskType.sans,
            fontFamilyFallback: DeskType.fallback,
            decoration: TextDecoration.none,
          ),
        ),
        if (note != null) ...[
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              note!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DeskType.caption,
                color: context.palette.inkFaint,
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class DeskNotice extends StatelessWidget {
  const DeskNotice(
    this.message, {
    super.key,
    this.kind = DeskNoticeKind.info,
    this.icon,
  });

  final String message;
  final DeskNoticeKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = switch (kind) {
      DeskNoticeKind.info => palette.inkSoft,
      DeskNoticeKind.warning => palette.warning,
      DeskNoticeKind.error => palette.cinnabar,
      DeskNoticeKind.success => palette.jade,
    };
    final fill = switch (kind) {
      DeskNoticeKind.info => palette.paperDeep,
      DeskNoticeKind.warning => palette.warningWash,
      DeskNoticeKind.error => palette.cinnabarWash,
      DeskNoticeKind.success => palette.jadeWash,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ??
                switch (kind) {
                  DeskNoticeKind.info => Icons.info_outline_rounded,
                  DeskNoticeKind.warning => Icons.warning_amber_rounded,
                  DeskNoticeKind.error => Icons.error_outline_rounded,
                  DeskNoticeKind.success => Icons.check_circle_outline_rounded,
                },
            color: color,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: palette.ink,
                fontSize: DeskType.label,
                height: 1.55,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum DeskNoticeKind { info, warning, error, success }

/// Styled slider showing the live amount next to its label.
class DeskLabeledSlider extends StatelessWidget {
  const DeskLabeledSlider({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
            const Spacer(),
            Text(
              valueLabel,
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.cinnabar,
                fontWeight: FontWeight.w600,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
        SizedBox(
          height: 28,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: palette.cinnabar,
              inactiveTrackColor: palette.line,
              thumbColor: palette.cinnabar,
              overlayColor: palette.cinnabarWash,
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              showValueIndicator: ShowValueIndicator.never,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class DeskCheck extends StatelessWidget {
  const DeskCheck({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.note,
  });

  final bool value;
  final String label;
  final String? note;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      borderRadius: BorderRadius.circular(5),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: Checkbox(
                value: value,
                onChanged: onChanged == null
                    ? null
                    : (next) => onChanged!(next ?? false),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                activeColor: palette.cinnabar,
                side: BorderSide(color: palette.inkFaint, width: 1.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: DeskType.label,
                  color: palette.inkSoft,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            if (note != null)
              Text(
                note!,
                style: TextStyle(
                  fontSize: DeskType.caption,
                  color: palette.inkFaint,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
