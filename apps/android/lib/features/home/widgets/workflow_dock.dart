import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// 底部悬浮导航栏的一个入口。
class WorkflowDockTab {
  const WorkflowDockTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 圆角胶囊悬浮底栏：选中胶囊像液体一样跟随页面滑动，按住底栏可直接拖动切页，
/// 拖动时被拉长成水滴，松手回弹到最近的步骤。
class WorkflowDock extends StatefulWidget {
  const WorkflowDock({
    super.key,
    required this.controller,
    required this.currentIndex,
    required this.tabs,
    required this.onSelect,
    this.onDragStart,
  });

  final PageController controller;
  final int currentIndex;
  final List<WorkflowDockTab> tabs;
  final ValueChanged<int> onSelect;

  /// 开始拖动时通知外层，用来停掉正在进行的页面弹簧动画。
  final VoidCallback? onDragStart;

  static const double _height = 68;
  static const double _radius = 34;

  @override
  State<WorkflowDock> createState() => _WorkflowDockState();
}

class _WorkflowDockState extends State<WorkflowDock>
    with SingleTickerProviderStateMixin {
  /// 胶囊位置用页面单位记录，跟随 [PageController] 的弹簧动画。
  late final AnimationController _indicator;

  /// 略欠阻尼，收尾时带一点回弹。
  static const SpringDescription _spring = SpringDescription(
    mass: 1,
    stiffness: 900,
    damping: 55,
  );

  /// 超过这个位移就判定为拖动，不再当作点按。
  static const double _scrubSlop = 4;

  double _target = 0;
  int? _pressed;
  int? _pointer;
  Offset _downPosition = Offset.zero;
  bool _scrubbing = false;
  bool _scrubbed = false;
  double _dragStartPage = 0;
  double _dragDx = 0;

  @override
  void initState() {
    super.initState();
    _target = widget.currentIndex.toDouble();
    _indicator = AnimationController.unbounded(vsync: this, value: _target)
      ..addStatusListener(_snapWhenSettled);
    widget.controller.addListener(_syncTarget);
  }

  @override
  void didUpdateWidget(covariant WorkflowDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncTarget);
      widget.controller.addListener(_syncTarget);
    }
    if (!widget.controller.hasClients &&
        widget.currentIndex != oldWidget.currentIndex) {
      _springTo(widget.currentIndex.toDouble());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncTarget);
    _indicator.dispose();
    super.dispose();
  }

  double get _pageTarget {
    final controller = widget.controller;
    if (controller.hasClients) {
      final position = controller.position;
      if (position.haveDimensions) {
        final page = controller.page;
        if (page != null) {
          return page.clamp(0.0, (widget.tabs.length - 1).toDouble());
        }
      }
    }
    return widget.currentIndex.toDouble();
  }

  void _syncTarget() {
    if (!mounted) return;
    final target = _pageTarget;
    if ((target - _target).abs() < 0.002 && _indicator.isAnimating) return;
    _springTo(target);
  }

  void _springTo(double target) {
    final velocity = _indicator.isAnimating ? _indicator.velocity : 0.0;
    _target = target;
    if ((_indicator.value - target).abs() < 0.0005 && velocity.abs() < 0.02) {
      _indicator.stop();
      _indicator.value = target;
      return;
    }
    _indicator.animateWith(
      SpringSimulation(_spring, _indicator.value, target, velocity),
    );
  }

  void _snapWhenSettled(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if ((_indicator.value - _target).abs() > 1e-4) {
      _indicator.value = _target;
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    final controller = widget.controller;
    _pointer = event.pointer;
    _downPosition = event.localPosition;
    _scrubbing = false;
    _scrubbed = false;
    _dragDx = 0;
    _dragStartPage = controller.hasClients && controller.position.haveDimensions
        ? (controller.page ?? widget.currentIndex.toDouble())
        : widget.currentIndex.toDouble();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final controller = widget.controller;
    if (!_scrubbing) {
      final travel = event.localPosition - _downPosition;
      if (travel.distance < _scrubSlop) return;
      if (travel.dx.abs() <= travel.dy.abs()) return;
      _scrubbing = true;
      _scrubbed = true;
      if (_pressed != null) setState(() => _pressed = null);
      widget.onDragStart?.call();
      // 从手指接管时的实际页面开始算，避免和正在回弹的页面错位。
      _dragStartPage = controller.hasClients
          ? (controller.page ?? _dragStartPage)
          : _dragStartPage;
      _dragDx = 0;
    }
    _scrubBy(event.delta.dx);
  }

  void _scrubBy(double dx) {
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final position = controller.position;
    final width = position.viewportDimension;
    if (width <= 0) return;
    _dragDx += dx;
    final page = (_dragStartPage - _dragDx / width).clamp(
      0.0,
      (widget.tabs.length - 1).toDouble(),
    );
    // 不能用 controller.jumpTo：它末尾会触发 PageScrollPhysics 吸附回最近整页，
    // 把跟手的拖动拉回去；跳转后立刻回到 idle，页面就停在手指拖到的位置。
    position.jumpTo(page * width);
    if (position is ScrollPositionWithSingleContext) {
      position.goIdle();
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final scrubbing = _scrubbing;
    _pointer = null;
    _scrubbing = false;
    if (!scrubbing) return;
    // 点按识别器可能在本次抬起时同步触发 onTap，延后一拍再清标记，
    // 既吃掉误触发的点按，也不会吞掉下一次真正的点击。
    scheduleMicrotask(() => _scrubbed = false);
    final controller = widget.controller;
    final page = controller.hasClients ? (controller.page ?? _target) : _target;
    widget.onSelect(page.round().clamp(0, widget.tabs.length - 1));
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _scrubbing = false;
    _scrubbed = false;
  }

  void _handleTap(int index) {
    // 拖动松手时点按识别器可能也会触发一次，这里吃掉。
    if (_scrubbed) {
      _scrubbed = false;
      return;
    }
    widget.onSelect(index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(WorkflowDock._radius),
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: light ? .16 : .38),
              blurRadius: 26,
              offset: const Offset(0, 10),
              spreadRadius: -8,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(WorkflowDock._radius),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              height: WorkflowDock._height,
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest.withValues(
                  alpha: light ? .86 : .8,
                ),
                borderRadius: BorderRadius.circular(WorkflowDock._radius),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: .55),
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final slot = constraints.maxWidth / widget.tabs.length;
                    return AnimatedBuilder(
                      animation: _indicator,
                      builder: (context, _) {
                        final position = _indicator.value.clamp(
                          0.0,
                          (widget.tabs.length - 1).toDouble(),
                        );
                        final velocity = _indicator.isAnimating
                            ? _indicator.velocity
                            : 0.0;
                        // 速度越快胶囊拉得越长，像被手指拖着的水滴。
                        final maxStretch = slot * .24;
                        final stretch = (velocity.abs() * 9).clamp(
                          0.0,
                          maxStretch,
                        );
                        final liquid = maxStretch == 0
                            ? 0.0
                            : (stretch / maxStretch).clamp(0.0, 1.0);
                        final radius = 30 - 8 * liquid;
                        return Stack(
                          children: [
                            // 玻璃高光：顶部一片柔和的白色反光。
                            Positioned.fill(
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      WorkflowDock._radius,
                                    ),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      stops: const [0, .42, 1],
                                      colors: [
                                        Colors.white.withValues(
                                          alpha: light ? .34 : .09,
                                        ),
                                        Colors.white.withValues(
                                          alpha: light ? .07 : .02,
                                        ),
                                        Colors.white.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: slot * position + 5 - stretch / 2,
                              top: 4 + 3 * liquid,
                              bottom: 4 + 3 * liquid,
                              width: slot - 10 + stretch,
                              child: DecoratedBox(
                                key: const ValueKey('workflow-dock-indicator'),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(radius),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      colors.primary.withValues(
                                        alpha: light
                                            ? .2 + .08 * liquid
                                            : .3 + .08 * liquid,
                                      ),
                                      colors.primary.withValues(
                                        alpha: light ? .1 : .16,
                                      ),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: colors.primary.withValues(
                                      alpha: .18 + .12 * liquid,
                                    ),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: colors.primary.withValues(
                                        alpha:
                                            (light ? .16 : .24) *
                                            (.5 + .5 * liquid),
                                      ),
                                      blurRadius: 10 + 10 * liquid,
                                      spreadRadius: -2,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                for (
                                  var index = 0;
                                  index < widget.tabs.length;
                                  index++
                                )
                                  Expanded(
                                    child: _DockItem(
                                      tab: widget.tabs[index],
                                      index: index,
                                      proximity: 1 - (position - index).abs(),
                                      selected: index == widget.currentIndex,
                                      pressed: _pressed == index,
                                      onTap: () => _handleTap(index),
                                      onHighlightChanged: (highlighted) {
                                        setState(() {
                                          _pressed = highlighted ? index : null;
                                        });
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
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

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.tab,
    required this.index,
    required this.proximity,
    required this.selected,
    required this.pressed,
    required this.onTap,
    required this.onHighlightChanged,
  });

  final WorkflowDockTab tab;
  final int index;

  /// 胶囊与该入口重合的程度（0 到 1），滑动过程中连续变化。
  final double proximity;
  final bool selected;
  final bool pressed;
  final VoidCallback onTap;
  final ValueChanged<bool> onHighlightChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final eased = Curves.easeOutCubic.transform(proximity.clamp(0.0, 1.0));
    final iconColor = Color.lerp(
      colors.onSurfaceVariant,
      colors.primary,
      eased,
    );
    final labelColor = Color.lerp(
      colors.onSurfaceVariant.withValues(alpha: .78),
      colors.primary,
      eased,
    );
    final base = theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11);
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: InkWell(
        key: ValueKey('workflow-dock-$index'),
        onTap: onTap,
        onHighlightChanged: onHighlightChanged,
        borderRadius: BorderRadius.circular(WorkflowDock._radius - 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.translate(
              offset: Offset(0, -2 * eased),
              child: Transform.scale(
                scale: 1 + .16 * eased,
                child: AnimatedScale(
                  scale: pressed ? .86 : 1,
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOut,
                  child: Icon(
                    selected ? tab.selectedIcon : tab.icon,
                    size: 24,
                    color: iconColor,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              tab.label,
              maxLines: 1,
              style: base.copyWith(
                color: labelColor,
                fontSize: 11.5,
                fontWeight: FontWeight.lerp(
                  FontWeight.w500,
                  FontWeight.w700,
                  eased,
                ),
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
