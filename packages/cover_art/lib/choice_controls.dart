import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:material_ui/material_ui.dart';

/// 单个可选项数据：文字之外可附带图标、色点或字体预览样式。
class ChoiceOption<T> {
  const ChoiceOption({
    required this.value,
    required this.label,
    this.icon,
    this.swatch,
    this.textStyle,
  });

  final T value;
  final String label;
  final IconData? icon;
  final Color? swatch;
  final TextStyle? textStyle;
}

/// 双端统一的单选按钮：选中用主题主色实心填充与 onPrimary 高对比文字，
/// 未选中用浅色纸面与细描边，切换时颜色与描边平滑过渡。
class ChoiceButton extends StatelessWidget {
  const ChoiceButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatch,
    this.icon,
    this.compact = false,
    this.radius = 10,
    this.fontSize,
    this.fontFamily,
    this.fontFamilyFallback,
    this.unselectedColor,
    this.textStyle,
    this.horizontalPadding,
    this.minHeight,
    this.trailing,
  });

  final Widget? trailing;
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? swatch;
  final IconData? icon;
  final bool compact;
  final double radius;
  final double? fontSize;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  final Color? unselectedColor;
  final TextStyle? textStyle;
  final double? horizontalPadding;
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final background = selected
        ? colors.primary
        : (unselectedColor ?? colors.surfaceContainerLowest);
    final foreground = selected
        ? colors.onPrimary
        : (enabled ? colors.onSurface : colors.onSurfaceVariant);
    final borderColor = selected ? colors.primary : colors.outlineVariant;
    final borderRadius = BorderRadius.circular(radius);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final baseStyle = TextStyle(
      fontSize: fontSize ?? (compact ? 12.5 : 14),
      height: 1.2,
      color: foreground,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      decoration: TextDecoration.none,
    ).merge(textStyle);
    final effectiveStyle = baseStyle.copyWith(
      color: foreground,
      fontWeight: selected ? FontWeight.w700 : baseStyle.fontWeight,
    );

    Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (swatch != null) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: swatch,
              border: Border.all(
                color: selected
                    ? colors.onPrimary.withValues(alpha: .55)
                    : colors.outline,
              ),
            ),
            child: const SizedBox.square(dimension: 11),
          ),
          const SizedBox(width: 6),
        ],
        if (icon != null) ...[
          Icon(icon, size: compact ? 14 : 16, color: foreground),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: effectiveStyle,
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 6), trailing!],
      ],
    );

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: AnimatedOpacity(
        opacity: enabled || selected ? 1 : .62,
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 160),
        child: AnimatedContainer(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: background,
            borderRadius: borderRadius,
            border: Border.all(color: borderColor, width: selected ? 1.4 : 1),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: borderRadius,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: minHeight ?? (compact ? 26 : 42),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding ?? (compact ? 8 : 12),
                    vertical: compact ? 5 : 9,
                  ),
                  child: Center(widthFactor: 1, child: content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 双端统一的单选按钮组：自适应等宽网格排列，窄屏或大字时自动降列，
/// 4 个及以上选项优先凑成整行方阵（如 4 项在窄屏排成 2×2），避免孤零零的尾行。
class ChoiceButtonGroup<T> extends StatelessWidget {
  const ChoiceButtonGroup({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.expand = true,
    this.compact = false,
    this.maxColumns,
    this.spacing = 8,
    this.runSpacing,
    this.minItemWidth,
    this.radius = 10,
    this.fontSize,
    this.fontFamily,
    this.fontFamilyFallback,
    this.unselectedColor,
    this.keyPrefix,
    this.optionKeys,
    this.minHeight,
    this.horizontalPadding,
    this.fixedColumns,
  });

  final T value;
  final List<ChoiceOption<T>> options;
  final ValueChanged<T>? onChanged;
  final bool expand;
  final bool compact;
  final int? maxColumns;
  final double spacing;
  final double? runSpacing;
  final double? minItemWidth;
  final double? minHeight;
  final double radius;
  final double? fontSize;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  final Color? unselectedColor;
  final String? keyPrefix;
  final Map<T, Key>? optionKeys;
  final double? horizontalPadding;

  /// When set, lays out a fixed number of equal-width columns without a
  /// [LayoutBuilder], so the group also works inside [IntrinsicHeight].
  final int? fixedColumns;

  Key? _keyFor(T optionValue) {
    final explicit = optionKeys?[optionValue];
    if (explicit != null) return explicit;
    final prefix = keyPrefix;
    if (prefix == null) return null;
    final id = optionValue is Enum
        ? (optionValue as Enum).name
        : '$optionValue';
    return ValueKey<String>('$prefix-$id');
  }

  Widget _buildOption(ChoiceOption<T> option) => ChoiceButton(
    key: _keyFor(option.value),
    label: option.label,
    selected: option.value == value,
    onTap: onChanged == null ? null : () => onChanged!(option.value),
    swatch: option.swatch,
    icon: option.icon,
    compact: compact,
    radius: radius,
    fontSize: fontSize,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    unselectedColor: unselectedColor,
    textStyle: option.textStyle,
    minHeight: minHeight,
    horizontalPadding: horizontalPadding,
  );

  Widget _fixedGrid(int columns) {
    final run = runSpacing ?? spacing;
    final rows = <Widget>[];
    for (var start = 0; start < options.length; start += columns) {
      if (rows.isNotEmpty) rows.add(SizedBox(height: run));
      final rowChildren = <Widget>[];
      for (var slot = 0; slot < columns; slot++) {
        if (slot > 0) rowChildren.add(SizedBox(width: spacing));
        final index = start + slot;
        rowChildren.add(
          Expanded(
            child: index < options.length
                ? _buildOption(options[index])
                : const SizedBox.shrink(),
          ),
        );
      }
      rows.add(Row(children: rowChildren));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    if (expand && fixedColumns != null && fixedColumns! > 0) {
      return _fixedGrid(fixedColumns!);
    }
    return LayoutBuilder(
      builder: (context, box) {
        if (!expand || !box.maxWidth.isFinite || box.maxWidth <= 0) {
          return Wrap(
            spacing: spacing,
            runSpacing: runSpacing ?? spacing,
            children: [for (final option in options) _buildOption(option)],
          );
        }
        final baseFont = fontSize ?? (compact ? 12.5 : 14);
        final scaledFont = MediaQuery.textScalerOf(context).scale(baseFont);
        double textUnits(String text) {
          var units = 0.0;
          for (final rune in text.runes) {
            units += rune < 128 ? .62 : 1.0;
          }
          return units;
        }

        final extraFixed = horizontalPadding != null
            ? horizontalPadding! * 2
            : (compact ? 16.0 : 24.0);
        var needed = minItemWidth ?? 0.0;
        for (final option in options) {
          final prefix = (option.swatch != null || option.icon != null)
              ? 20.0
              : 0.0;
          final width =
              textUnits(option.label) * scaledFont + prefix + extraFixed + 8;
          if (width > needed) needed = width;
        }
        final maxW = box.maxWidth;
        var fitColumns = ((maxW + spacing) / (needed + spacing)).floor();
        if (fitColumns < 1) fitColumns = 1;
        if (fitColumns > options.length) fitColumns = options.length;
        if (maxColumns != null && maxColumns! > 0 && fitColumns > maxColumns!) {
          fitColumns = maxColumns!;
        }

        var columns = fitColumns;
        if (fitColumns < options.length && options.length >= 4) {
          for (var candidate = fitColumns; candidate >= 2; candidate--) {
            if (options.length % candidate == 0) {
              columns = candidate;
              break;
            }
          }
        }
        final itemWidth = (maxW - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: runSpacing ?? spacing,
          children: [
            for (final option in options)
              SizedBox(
                width: math.max(0, itemWidth),
                child: _buildOption(option),
              ),
          ],
        );
      },
    );
  }
}

/// 双端统一的平滑展开容器：高度与透明度一起缓动，收起完成后卸载子树，
/// 不占位也不残留不可见文字；系统关闭动画时直接切换。
class SmoothExpandable extends StatefulWidget {
  const SmoothExpandable({
    super.key,
    required this.expanded,
    required this.child,
    this.duration = const Duration(milliseconds: 260),
  });

  final bool expanded;
  final Widget child;
  final Duration duration;

  @override
  State<SmoothExpandable> createState() => _SmoothExpandableState();
}

class _SmoothExpandableState extends State<SmoothExpandable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _size;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.expanded ? 1 : 0,
    );
    _size = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, .85, curve: Curves.easeOut),
      reverseCurve: const Interval(0, 1, curve: Curves.easeIn),
    );
  }

  @override
  void didUpdateWidget(covariant SmoothExpandable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.expanded != widget.expanded) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = widget.expanded ? 1 : 0;
      } else if (widget.expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _size.value.clamp(0.0, 1.0);
        if (t <= 0 && !widget.expanded) return const SizedBox.shrink();
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: t,
            child: FadeTransition(
              opacity: _fade,
              child: ExcludeSemantics(
                excluding: t < .98 && !widget.expanded,
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 展开箭头统一旋转动画，避免图标生硬跳变。
class AnimatedExpandChevron extends StatelessWidget {
  const AnimatedExpandChevron({
    super.key,
    required this.expanded,
    this.color,
    this.size = 20,
  });

  final bool expanded;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return AnimatedRotation(
      turns: expanded ? .5 : 0,
      duration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: Icon(
        Icons.expand_more_rounded,
        size: size,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 平滑展开选择器：替代系统下拉框，点击头部平滑展开共享单选按钮组，
/// 选中后自动收起并回调，展开过程不生硬。
class ExpandableSelect<T> extends StatefulWidget {
  const ExpandableSelect({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.headerKey,
    this.keyPrefix,
    this.initiallyExpanded = false,
    this.closeOnSelect = true,
    this.dense = false,
    this.radius = 10,
    this.fontSize,
    this.fontFamily,
    this.fontFamilyFallback,
    this.unselectedColor,
  });

  final String label;
  final T value;
  final List<ChoiceOption<T>> options;
  final ValueChanged<T>? onChanged;
  final Key? headerKey;
  final String? keyPrefix;
  final bool initiallyExpanded;
  final bool closeOnSelect;
  final bool dense;
  final double radius;
  final double? fontSize;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  final Color? unselectedColor;

  @override
  State<ExpandableSelect<T>> createState() => _ExpandableSelectState<T>();
}

class _ExpandableSelectState<T> extends State<ExpandableSelect<T>> {
  late bool _expanded = widget.initiallyExpanded;

  String get _selectedLabel {
    for (final option in widget.options) {
      if (option.value == widget.value) return option.label;
    }
    return widget.options.isEmpty ? '' : widget.options.first.label;
  }

  void _toggle() {
    if (widget.onChanged == null) return;
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radius = BorderRadius.circular(widget.radius);
    final enabled = widget.onChanged != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: _expanded,
          enabled: enabled,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: widget.unselectedColor ?? colors.surfaceContainerLowest,
              borderRadius: radius,
              border: Border.all(
                color: _expanded ? colors.primary : colors.outlineVariant,
                width: _expanded ? 1.4 : 1,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: widget.headerKey,
                onTap: enabled ? _toggle : null,
                borderRadius: radius,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.dense ? 10 : 12,
                    vertical: widget.dense ? 9 : 11,
                  ),
                  child: Row(
                    children: [
                      Text(
                        widget.label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: enabled
                              ? colors.onSurfaceVariant
                              : colors.outline,
                          fontSize: widget.dense ? 12 : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedLabel,
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (widget.dense
                                      ? theme.textTheme.bodyMedium
                                      : theme.textTheme.titleSmall)
                                  ?.copyWith(
                                    color: enabled
                                        ? colors.onSurface
                                        : colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                    fontFamily: widget.fontFamily,
                                    fontFamilyFallback:
                                        widget.fontFamilyFallback,
                                  ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedExpandChevron(
                        expanded: _expanded,
                        size: 20,
                        color: _expanded
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SmoothExpandable(
          expanded: _expanded,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ChoiceButtonGroup<T>(
              value: widget.value,
              options: widget.options,
              compact: widget.dense,
              minHeight: widget.dense ? 34 : null,
              radius: widget.radius,
              fontSize: widget.fontSize,
              fontFamily: widget.fontFamily,
              fontFamilyFallback: widget.fontFamilyFallback,
              unselectedColor: widget.unselectedColor,
              keyPrefix: widget.keyPrefix,
              onChanged: widget.onChanged == null
                  ? null
                  : (next) {
                      widget.onChanged!(next);
                      if (widget.closeOnSelect && mounted) {
                        setState(() => _expanded = false);
                      }
                    },
            ),
          ),
        ),
      ],
    );
  }
}
