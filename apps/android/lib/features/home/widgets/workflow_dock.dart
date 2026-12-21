import 'package:material_ui/material_ui.dart';

import 'workflow_dock_motion.dart';
import 'workflow_dock_presentation.dart';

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

/// 圆角胶囊悬浮底栏，按 iOS 26 液态玻璃底栏的手感实现：
/// 按下（或长按）时选中玻璃块抬起、变宽变高并放大下面的图标；按住拖动时玻璃块
/// 1:1 跟着手指走，沿运动方向拉长、垂直方向压扁成对称胶囊，停下时像果冻一样弹一下；
/// 松手后落到最近的步骤并沉回底栏。所有弹簧在固定 4ms 步长里积分，静止后自动停表。
class WorkflowDock extends StatefulWidget {
  const WorkflowDock({
    super.key,
    required this.controller,
    required this.currentIndex,
    required this.tabs,
    required this.onSelect,
  }) : assert(tabs.length > 0);

  final PageController controller;
  final int currentIndex;
  final List<WorkflowDockTab> tabs;
  final ValueChanged<int> onSelect;

  static const double _height = 68;
  static const double _radius = 34;

  @override
  State<WorkflowDock> createState() => _WorkflowDockState();
}

class _WorkflowDockState extends State<WorkflowDock>
    with SingleTickerProviderStateMixin {
  late final WorkflowDockMotion _motion;

  @override
  void initState() {
    super.initState();
    _motion = WorkflowDockMotion(
      vsync: this,
      controller: widget.controller,
      tabCount: widget.tabs.length,
      currentIndex: widget.currentIndex,
      onSelect: widget.onSelect,
    );
  }

  @override
  void didUpdateWidget(covariant WorkflowDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _motion.update(
      controller: widget.controller,
      tabCount: widget.tabs.length,
      currentIndex: widget.currentIndex,
      onSelect: widget.onSelect,
    );
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _motion.handleTapDown,
        onTapUp: _motion.handleTapUp,
        onTapCancel: _motion.handleTapCancel,
        onHorizontalDragStart: _motion.handleDragStart,
        onHorizontalDragUpdate: _motion.handleDragUpdate,
        onHorizontalDragEnd: _motion.handleDragEnd,
        onHorizontalDragCancel: _motion.handleDragCancel,
        child: SizedBox(
          height: WorkflowDock._height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slot = constraints.maxWidth / widget.tabs.length;
              _motion.setSlotWidth(slot);
              return AnimatedBuilder(
                animation: _motion,
                builder: (context, _) {
                  final baseW = slot - 10;
                  final baseH = WorkflowDock._height - 10;
                  final lift = _motion.lift.clamp(0.0, 1.0);
                  final metrics = _motion.pillMetrics(
                    slotWidth: slot,
                    baseWidth: baseW,
                    baseHeight: baseH,
                  );
                  return Transform.scale(
                    scale: metrics.pressScale,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: WorkflowDockSurface(
                              colors: colors,
                              light: light,
                              radius: WorkflowDock._radius,
                            ),
                          ),
                        ),
                        Positioned(
                          left: metrics.centerX - metrics.width / 2,
                          top: WorkflowDock._height / 2 - metrics.height / 2,
                          width: metrics.width,
                          height: metrics.height,
                          child: IgnorePointer(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                key: const ValueKey('workflow-dock-indicator'),
                                painter: WorkflowDockPillPainter(
                                  colors: colors,
                                  light: light,
                                  lift: lift,
                                  flash: _motion.flash.clamp(0.0, 1.0),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: Row(
                            children: [
                              for (var i = 0; i < widget.tabs.length; i++)
                                Expanded(
                                  child: WorkflowDockItem(
                                    label: widget.tabs[i].label,
                                    icon: widget.tabs[i].icon,
                                    selectedIcon: widget.tabs[i].selectedIcon,
                                    index: i,
                                    proximity: 1 - (_motion.position - i).abs(),
                                    lift: lift,
                                    selected: i == widget.currentIndex,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
