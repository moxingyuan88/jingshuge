import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'desk_chrome.dart';
import 'desk_theme.dart';

/// Reusable step navigation bar module. Driven purely by step data and
/// callbacks; it has no dependency on DeskHome or any specific page state.
///
/// Motion borrows the Android [WorkflowDock] approach: one continuous step
/// position glides toward [step] (interruptible mid-flight), and each node
/// colors its circle, border, numeral and label from a smoothstep proximity
/// value with fixed font weight so text never reflows during the transition.
class DeskStepBar extends StatefulWidget {
  const DeskStepBar({
    super.key,
    required this.step,
    required this.ready,
    this.labels = defaultLabels,
    this.numerals = defaultNumerals,
    this.keyPrefix = 'workflow-step-',
    this.onSelect,
    this.height = 46,
    this.maxWidth = 1100,
  });

  static const defaultLabels = <String>[
    '选择文件',
    '章节分卷',
    '清理正文',
    '书籍信息',
    '排版',
    '导出',
  ];
  static const defaultNumerals = <String>['一', '二', '三', '四', '五', '六'];

  final int step;
  final List<String> labels;
  final List<String> numerals;
  final String keyPrefix;
  final bool ready;
  final ValueChanged<int>? onSelect;
  final double height;
  final double maxWidth;

  @override
  State<DeskStepBar> createState() => _DeskStepBarState();
}

class _DeskStepBarState extends State<DeskStepBar>
    with TickerProviderStateMixin {
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.step.toDouble(),
  );
  late final AnimationController _readyProgress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: widget.ready ? 1 : 0,
  );
  late final Listenable _motion = Listenable.merge([_position, _readyProgress]);

  @override
  void didUpdateWidget(covariant DeskStepBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.stop();
      _position.value = widget.step.toDouble();
      _readyProgress.stop();
      _readyProgress.value = widget.ready ? 1 : 0;
      return;
    }
    if (oldWidget.step != widget.step) {
      _position.animateTo(
        widget.step.toDouble(),
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    }
    if (oldWidget.ready != widget.ready) {
      _readyProgress.animateTo(
        widget.ready ? 1 : 0,
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _readyProgress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: widget.height,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxWidth),
          child: DeskCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            radius: 12,
            shadow: false,
            color: palette.card,
            borderColor: palette.line,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: math.max(
                  300 +
                      20 *
                          MediaQuery.textScalerOf(context)
                              .scale(DeskType.label),
                  math.min(
                    widget.maxWidth,
                    MediaQuery.sizeOf(context).width - 90,
                  ),
                ),
                child: AnimatedBuilder(
                  animation: _motion,
                  builder: (context, _) {
                    final position = _position.value;
                    final readyT = _readyProgress.value.clamp(0.0, 1.0);
                    return Row(
                      children: [
                        for (var i = 0; i < widget.labels.length; i++) ...[
                          if (i > 0)
                            Expanded(
                              child: _StepConnector(
                                fill:
                                    (position - (i - 1)).clamp(0.0, 1.0) *
                                    readyT,
                              ),
                            ),
                          _StepNode(
                            key: ValueKey('${widget.keyPrefix}${i + 1}'),
                            index: i,
                            numeral: i < widget.numerals.length
                                ? widget.numerals[i]
                                : '${i + 1}',
                            label: widget.labels[i],
                            active: i == widget.step,
                            activeT: _smoothProximity(position, i),
                            doneT: (position - i).clamp(0.0, 1.0) * readyT,
                            enabled:
                                widget.onSelect != null &&
                                (i == 0 || widget.ready || i == widget.step),
                            onTap: () => widget.onSelect?.call(i),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _smoothProximity(double position, int index) {
  final proximity = (1 - (position - index).abs()).clamp(0.0, 1.0);
  return proximity * proximity * (3 - 2 * proximity);
}

class _StepConnector extends StatelessWidget {
  const _StepConnector({required this.fill});

  final double fill;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final start = Directionality.of(context) == TextDirection.rtl
        ? Alignment.centerRight
        : Alignment.centerLeft;
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 9),
      child: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: palette.line)),
            Align(
              alignment: start,
              child: Container(
                height: 1,
                width: constraints.maxWidth * fill.clamp(0.0, 1.0),
                color: palette.cinnabar,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({
    super.key,
    required this.index,
    required this.numeral,
    required this.label,
    required this.active,
    required this.activeT,
    required this.doneT,
    required this.enabled,
    required this.onTap,
  });

  final int index;
  final String numeral;
  final String label;
  final bool active;
  final double activeT;
  final double doneT;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final presence = (activeT + doneT).clamp(0.0, 1.0);
    final accentHue = palette.cinnabar;
    final circleFill = Color.lerp(Colors.transparent, accentHue, presence)!;
    final baseBorder = palette.inkFaint.withValues(alpha: enabled ? .55 : .3);
    final circleBorder = Color.lerp(baseBorder, accentHue, presence)!;
    final numeralColor = Color.lerp(
      palette.inkFaint,
      palette.onAccent,
      presence,
    )!;
    final baseTextColor = palette.inkFaint.withValues(
      alpha: enabled ? 1.0 : .55,
    );
    final labelColor = Color.lerp(baseTextColor, palette.cinnabar, activeT)!;

    return Semantics(
      button: true,
      selected: active,
      enabled: enabled,
      label: '第 ${index + 1} 步，$label',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: enabled ? onTap : null,
        child: Container(
          decoration: BoxDecoration(
            color: palette.cinnabar.withValues(alpha: .075 * activeT),
            borderRadius: BorderRadius.circular(22),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform.scale(
                scale: 1 + .08 * activeT,
                child: Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: circleFill,
                    shape: BoxShape.circle,
                    border: Border.all(color: circleBorder, width: 1),
                  ),
                  child: Text(
                    numeral,
                    style: TextStyle(
                      fontFamily: DeskType.serif,
                      fontFamilyFallback: const ['SimSun'],
                      fontSize: DeskType.caption,
                      height: 1,
                      fontWeight: FontWeight.w600,
                      color: numeralColor,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: DeskType.label,
                  height: 1.2,
                  // Fixed weight, same as Android dock: only color animates so
                  // glyph widths never change mid-transition.
                  fontWeight: FontWeight.w500,
                  color: labelColor,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable bottom action bar module with back button, step counter and a
/// primary action button. Pure data and callbacks, independent of DeskHome.
class DeskActionBar extends StatelessWidget {
  const DeskActionBar({
    super.key,
    required this.step,
    required this.canGoBack,
    required this.nextLabel,
    required this.onNext,
    this.stepCount = 6,
    this.onBack,
    this.backLabel = '上一步',
    this.statusText,
    this.maxWidth = DeskGrid.width,
    this.cardKey = const ValueKey('workflow-actions'),
  });

  final int step;
  final int stepCount;
  final bool canGoBack;
  final VoidCallback? onBack;
  final String nextLabel;
  final VoidCallback? onNext;
  final String backLabel;
  final String? statusText;
  final double maxWidth;
  final Key cardKey;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final size = MediaQuery.sizeOf(context);
    final margin = DeskGrid.gutter(size.width);
    final actionWidth = nextLabel.length > 3 ? 148.0 : 116.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin,
        0,
        margin,
        size.height < 720 ? 8 : 14,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: DeskCard(
          key: cardKey,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          radius: 12,
          shadow: false,
          color: palette.card,
          borderColor: palette.line,
          child: Row(
            children: [
              SizedBox(
                width: actionWidth,
                height: 38,
                child: OutlinedButton(
                  onPressed: canGoBack ? onBack : null,
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: palette.paperDeep.withValues(alpha: .55),
                  ),
                  child: Text(backLabel),
                ),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    statusText ?? '第 ${step + 1} 步 / 共 $stepCount 步',
                    style: TextStyle(
                      fontSize: DeskType.label,
                      color: palette.inkSoft,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: actionWidth,
                height: 38,
                child: FilledButton(
                  onPressed: onNext,
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  child: Text(nextLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum DeskBarEdge { top, bottom }

/// Coordinated rigid slide + fade wrapper modelled after the Android dock
/// motion (320ms easeInOutCubic). The bar translates rigidly while the outer
/// slot height changes by the same amount, so its inner edge always stays
/// flush with the expanding/contracting frame next to it: [DeskBarEdge.top]
/// slides up when hiding and down when showing, [DeskBarEdge.bottom] slides
/// down when hiding and up when showing. Changing [transitionTag] animates
/// the change; other [visible] changes apply at once so loading a manuscript
/// never leaves half-placed buttons on screen.
class DeskSlideBar extends StatefulWidget {
  const DeskSlideBar({
    super.key,
    required this.visible,
    required this.edge,
    required this.child,
    this.transitionTag,
    this.progress,
    this.duration = const Duration(milliseconds: 320),
    this.curve = Curves.easeInOutCubic,
  });

  final bool visible;
  final Object? transitionTag;

  /// Optional external continuous expansion factor (0 = collapsed, 1 = full).
  /// When supplied, the bar position/height follows it directly (scrubbable and
  /// interruptible) instead of running its own timer animation.
  final Animation<double>? progress;
  final DeskBarEdge edge;
  final Duration duration;
  final Curve curve;
  final Widget child;

  @override
  State<DeskSlideBar> createState() => _DeskSlideBarState();
}

class _DeskSlideBarState extends State<DeskSlideBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.visible ? 1 : 0,
  );

  @override
  void didUpdateWidget(covariant DeskSlideBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.progress != null) {
      _controller.stop();
      return;
    }
    final fromScrub = oldWidget.progress != null;
    if (fromScrub) {
      _controller.value = oldWidget.progress!.value.clamp(0.0, 1.0);
    }
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (!fromScrub && oldWidget.visible == widget.visible) return;
    final target = widget.visible ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context) ||
        (!fromScrub && oldWidget.transitionTag == widget.transitionTag)) {
      _controller.stop();
      _controller.value = target;
      return;
    }
    _controller.animateTo(
      target,
      duration: widget.duration,
      curve: widget.curve,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final alignment = widget.edge == DeskBarEdge.top
        ? Alignment.bottomCenter
        : Alignment.topCenter;
    return AnimatedBuilder(
      animation: widget.progress ?? _controller,
      builder: (context, child) {
        final double value;
        if (widget.progress != null) {
          value = widget.progress!.value.clamp(0.0, 1.0);
        } else if (reduce) {
          value = widget.visible ? 1.0 : 0.0;
        } else {
          value = _controller.value.clamp(0.0, 1.0);
        }
        // One constant widget subtree for every progress value so inner
        // buttons/fields never unmount mid-gesture. At value 1 Align(heightFactor: 1)
        // and Opacity(1) are layout- and pixel-identical to the bare child.
        return Offstage(
          offstage: value <= 0.001,
          child: ClipRect(
            child: Align(
              alignment: alignment,
              heightFactor: value,
              child: Opacity(
                opacity: value,
                child: IgnorePointer(ignoring: value < 1.0, child: child),
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
