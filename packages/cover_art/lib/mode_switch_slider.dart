import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// Shared capsule slider with spring overshoot, horizontal dragging,
/// tap-to-switch and long-press switching. The default constructor is the
/// two-mode switch used by the Android header and desktop top bar; [.tabs]
/// reuses the exact same capsule/thumb/label physics for multi-tab bars such as
/// the desktop settings tabs. Dragging the thumb past a midpoint updates the
/// selection live while the pointer is still down.
class ModeSwitchSlider extends StatefulWidget {
  const ModeSwitchSlider({
    super.key,
    required this.simple,
    required this.onChanged,
    this.onPositionChanged,
    this.onDraggingChanged,
    this.width = 150,
    this.height = 48,
    this.fontSize = 15,
    this.simpleLabel = '快速',
    this.detailedLabel = '详细',
    this.trackColor,
    this.thumbColor,
    this.selectedTextColor,
    this.unselectedTextColor,
    this.borderColor,
    this.fontFamily,
    this.fontFamilyFallback,
    this.trackVerticalInset = 3,
    this.thumbVerticalInset = 6,
    this.edgeInset = 3,
    this.optionPadding = const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
    this.simpleKey,
    this.detailedKey,
    this.thumbKey,
  }) : optionLabels = null,
       selectedIndex = null,
       onSelected = null,
       optionKeys = null;

  /// Multi-option capsule tab slider sharing the same track, thumb, spring
  /// physics and thumb-clipped label painting as the two-mode switch.
  const ModeSwitchSlider.tabs({
    super.key,
    required List<String> labels,
    required int selectedIndex,
    required this.onSelected,
    this.optionKeys,
    this.onDraggingChanged,
    this.width = 399,
    this.height = 40,
    this.fontSize = 13,
    this.trackColor,
    this.thumbColor,
    this.selectedTextColor,
    this.unselectedTextColor,
    this.borderColor,
    this.fontFamily,
    this.fontFamilyFallback,
    this.trackVerticalInset = 3,
    this.thumbVerticalInset = 6,
    this.edgeInset = 3,
    this.optionPadding = const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    this.thumbKey,
  }) : assert(labels.length >= 2),
       assert(selectedIndex >= 0 && selectedIndex < labels.length),
       optionLabels = labels,
       selectedIndex = selectedIndex,
       simple = selectedIndex == 0,
       onChanged = null,
       onPositionChanged = null,
       simpleLabel = '',
       detailedLabel = '',
       simpleKey = null,
       detailedKey = null;

  /// Two-mode fields (used by the default constructor).
  final bool simple;
  final ValueChanged<bool>? onChanged;
  final String simpleLabel;
  final String detailedLabel;
  final Key? simpleKey;
  final Key? detailedKey;

  /// Multi-option fields (used by [ModeSwitchSlider.tabs]).
  final List<String>? optionLabels;
  final int? selectedIndex;
  final ValueChanged<int>? onSelected;
  final List<Key?>? optionKeys;

  /// Continuous thumb position. For two options: 0 = 快速, 1 = 详细. For
  /// [ModeSwitchSlider.tabs]: continuous option index (0 .. labels.length - 1).
  final ValueChanged<double>? onPositionChanged;

  /// Fires true when a horizontal finger/pointer drag starts and false on
  /// release or cancel (not on simple taps or long-presses).
  final ValueChanged<bool>? onDraggingChanged;
  final double width;
  final double height;
  final double fontSize;
  final Color? trackColor;
  final Color? thumbColor;
  final Color? selectedTextColor;
  final Color? unselectedTextColor;
  final Color? borderColor;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  final double trackVerticalInset;
  final double thumbVerticalInset;
  final double edgeInset;
  final EdgeInsetsGeometry optionPadding;
  final Key? thumbKey;

  List<String> get _labels =>
      optionLabels ?? <String>[simpleLabel, detailedLabel];
  int get _selectedIndex => selectedIndex ?? (simple ? 0 : 1);
  bool get _enabled => onChanged != null || onSelected != null;
  double get _maxIndex => (_labels.length - 1).toDouble();

  void _selectIndex(int index) {
    final callback = onSelected;
    if (callback != null) {
      callback(index);
    } else {
      onChanged?.call(index == 0);
    }
  }

  @override
  State<ModeSwitchSlider> createState() => _ModeSwitchSliderState();
}

class _ModeSwitchSliderState extends State<ModeSwitchSlider>
    with SingleTickerProviderStateMixin {
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 460,
    damping: 32,
  );

  double get _target => widget._selectedIndex.toDouble();
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: _target,
  );
  bool _reduceMotion = false;
  bool _dragging = false;
  int? _lastDragRequestIndex;

  @override
  void initState() {
    super.initState();
    _position.addListener(_emitPosition);
  }

  void _emitPosition() {
    widget.onPositionChanged?.call(_position.value);
  }

  @override
  void dispose() {
    _position.removeListener(_emitPosition);
    _position.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && _position.isAnimating && !_dragging) {
      _position.value = _target;
    }
  }

  @override
  void didUpdateWidget(ModeSwitchSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget._enabled) {
      final wasDragging = _dragging;
      _dragging = false;
      _position.stop();
      if (wasDragging) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onDraggingChanged?.call(false);
        });
      }
      return;
    }
    if (oldWidget._selectedIndex != widget._selectedIndex && !_dragging) {
      _settle();
    }
  }

  void _settle({double velocity = 0}) {
    _position.stop();
    if (_reduceMotion || (_position.value - _target).abs() < 1e-4) {
      _position.value = _target;
      return;
    }
    _position.animateWith(
      SpringSimulation(
        _spring,
        _position.value,
        _target,
        velocity,
        snapToEnd: true,
      ),
    );
  }

  void _updateDrag(double delta) {
    _position.value = (_position.value + delta).clamp(0.0, widget._maxIndex);
    // Nearest segment: at 0.5 round() = 1, identical to the two-mode `< .5`.
    final nearest = _position.value.round().clamp(0, widget._labels.length - 1);
    final baseline = _lastDragRequestIndex ?? widget._selectedIndex;
    if (nearest != baseline) {
      _lastDragRequestIndex = nearest;
      widget._selectIndex(nearest);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labels = widget._labels;
    final count = labels.length;
    final maxIndex = widget._maxIndex;
    final enabled = widget._enabled;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final trackShape = StadiumBorder(
      side: widget.borderColor == null
          ? BorderSide.none
          : BorderSide(color: widget.borderColor!),
    );
    final slider = Center(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final step = constraints.maxWidth / count;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              excludeFromSemantics: true,
              onHorizontalDragStart: enabled
                  ? (_) {
                      _dragging = true;
                      _lastDragRequestIndex = null;
                      _position.stop();
                      widget.onDraggingChanged?.call(true);
                    }
                  : null,
              onHorizontalDragUpdate: enabled
                  ? (event) => _updateDrag(direction * event.delta.dx / step)
                  : null,
              onHorizontalDragCancel: enabled
                  ? () {
                      _dragging = false;
                      widget.onDraggingChanged?.call(false);
                      _settle();
                    }
                  : null,
              onHorizontalDragEnd: enabled
                  ? (event) {
                      _dragging = false;
                      widget.onDraggingChanged?.call(false);
                      final speed =
                          direction * event.velocity.pixelsPerSecond.dx;
                      final current = _position.value.round();
                      final resolvedIndex = speed.abs() > 350
                          ? (speed > 0
                                ? (current + 1).clamp(0, count - 1)
                                : (current - 1).clamp(0, count - 1))
                          : _position.value.round().clamp(0, count - 1);
                      final initialVelocity = (speed / step).clamp(-35.0, 35.0);
                      final target = resolvedIndex.toDouble();
                      final lastRequested =
                          _lastDragRequestIndex ?? widget._selectedIndex;
                      if (resolvedIndex != lastRequested) {
                        widget._selectIndex(resolvedIndex);
                      }
                      _lastDragRequestIndex = resolvedIndex;
                      if (_reduceMotion ||
                          (_position.value - target).abs() < 1e-4) {
                        _position.value = target;
                      } else {
                        _position.animateWith(
                          SpringSimulation(
                            _spring,
                            _position.value,
                            target,
                            initialVelocity,
                            snapToEnd: true,
                          ),
                        );
                      }
                    }
                  : null,
              child: AnimatedBuilder(
                animation: _position,
                builder: (context, _) {
                  final overshoot = .035 / maxIndex;
                  final progress = _position.value.clamp(
                    -overshoot,
                    maxIndex + overshoot,
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: widget.trackVerticalInset,
                        ),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: trackShape,
                            color:
                                widget.trackColor ??
                                colors.surfaceContainerHighest,
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        start: widget.edgeInset + step * progress,
                        width: step - 2 * widget.edgeInset,
                        top: widget.thumbVerticalInset,
                        bottom: widget.thumbVerticalInset,
                        child: DecoratedBox(
                          key: widget.thumbKey,
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: widget.thumbColor ?? colors.primary,
                          ),
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < count; i++)
                            Expanded(
                              child: _ModeSwitchOption(
                                key: widget.optionLabels == null
                                    ? (i == 0
                                          ? widget.simpleKey
                                          : widget.detailedKey)
                                    : (widget.optionKeys != null &&
                                              i < widget.optionKeys!.length
                                          ? widget.optionKeys![i]
                                          : null),
                                label: labels[i],
                                fontSize: widget.fontSize,
                                padding: widget.optionPadding,
                                selected: i == widget._selectedIndex,
                                textColor:
                                    widget.unselectedTextColor ??
                                    colors.onSurfaceVariant,
                                fontFamily: widget.fontFamily,
                                fontFamilyFallback: widget.fontFamilyFallback,
                                onTap: enabled && widget._selectedIndex != i
                                    ? () => widget._selectIndex(i)
                                    : null,
                                onLongPress:
                                    enabled && widget._selectedIndex != i
                                    ? () => widget._selectIndex(i)
                                    : null,
                              ),
                            ),
                        ],
                      ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _ThumbLabelsPainter(
                              progress: progress,
                              labels: labels,
                              edgeInset: widget.edgeInset,
                              thumbVerticalInset: widget.thumbVerticalInset,
                              padding: widget.optionPadding.resolve(
                                direction < 0
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                              ),
                              style: modeSwitchLabelStyle(
                                Theme.of(context),
                                fontSize: widget.fontSize,
                                color:
                                    widget.selectedTextColor ??
                                    colors.onPrimary,
                                fontFamily: widget.fontFamily,
                                fontFamilyFallback: widget.fontFamilyFallback,
                              ),
                              textScaler: MediaQuery.textScalerOf(context),
                              textDirection: direction < 0
                                  ? TextDirection.rtl
                                  : TextDirection.ltr,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
    return slider;
  }
}

class _ModeSwitchOption extends StatelessWidget {
  const _ModeSwitchOption({
    super.key,
    required this.label,
    required this.fontSize,
    required this.padding,
    required this.selected,
    required this.textColor,
    required this.onTap,
    required this.onLongPress,
    this.fontFamily,
    this.fontFamilyFallback,
  });

  final String label;
  final double fontSize;
  final EdgeInsetsGeometry padding;
  final bool selected;
  final Color textColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Plain GestureDetector instead of InkWell: hover/press/splash overlays on
    // Material paint on top of the sliding thumb and look like a grey film.
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: padding,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: modeSwitchLabelStyle(
                  theme,
                  fontSize: fontSize,
                  color: textColor,
                  fontFamily: fontFamily,
                  fontFamilyFallback: fontFamilyFallback,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

TextStyle modeSwitchLabelStyle(
  ThemeData theme, {
  required double fontSize,
  required Color color,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  return theme.textTheme.labelLarge?.copyWith(
        fontSize: fontSize,
        height: 1.2,
        color: color,
        fontWeight: FontWeight.w700,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
      ) ??
      TextStyle(
        fontSize: fontSize,
        height: 1.2,
        color: color,
        fontWeight: FontWeight.w700,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
      );
}

/// Paints a copy of all labels in [selectedColor] clipped to the thumb's
/// stadium shape. Glyphs under the thumb are always on-thumb colored and glyphs
/// outside are always track colored, so sliding the thumb never flips a whole
/// label's light/dark color at a threshold.
class _ThumbLabelsPainter extends CustomPainter {
  _ThumbLabelsPainter({
    required this.progress,
    required this.labels,
    required this.edgeInset,
    required this.thumbVerticalInset,
    required this.padding,
    required this.style,
    required this.textScaler,
    required this.textDirection,
  });

  final double progress;
  final List<String> labels;
  final double edgeInset;
  final double thumbVerticalInset;
  final EdgeInsets padding;
  final TextStyle style;
  final TextScaler textScaler;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final count = labels.length;
    if (size.isEmpty || count < 2 || size.width <= 2 * edgeInset) return;
    final ltr = textDirection == TextDirection.ltr;
    final step = size.width / count;
    final thumbWidth = step - 2 * edgeInset;
    final thumbHeight = size.height - 2 * thumbVerticalInset;
    if (thumbWidth <= 0 || thumbHeight <= 0) return;
    final start = edgeInset + step * progress;
    final thumbLeft = ltr ? start : size.width - start - thumbWidth;
    final thumbRect = Rect.fromLTWH(
      thumbLeft,
      thumbVerticalInset,
      thumbWidth,
      thumbHeight,
    );
    canvas.save();
    canvas.clipPath(
      Path()..addRRect(
        RRect.fromRectAndRadius(thumbRect, Radius.circular(thumbHeight / 2)),
      ),
    );

    for (var i = 0; i < count; i++) {
      final slotLeft = ltr ? i * step : (count - 1 - i) * step;
      final painter = TextPainter(
        text: TextSpan(text: labels[i], style: style),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final availableW = step - padding.left - padding.right;
      final centerX = slotLeft + (padding.left + step - padding.right) / 2;
      final centerY = (padding.top + size.height - padding.bottom) / 2;
      final scale = painter.width > availableW && availableW > 0
          ? availableW / painter.width
          : 1.0;
      canvas.save();
      canvas.translate(centerX, centerY);
      canvas.scale(scale);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
      painter.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThumbLabelsPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.labels != labels ||
      oldDelegate.edgeInset != edgeInset ||
      oldDelegate.thumbVerticalInset != thumbVerticalInset ||
      oldDelegate.padding != padding ||
      oldDelegate.style != style ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.textDirection != textDirection;
}
