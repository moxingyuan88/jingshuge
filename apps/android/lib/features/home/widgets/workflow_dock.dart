import 'dart:ui' show ImageFilter;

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

/// 圆角胶囊悬浮底栏：选中胶囊随页面滑动，未选中项使用普通描边图标。
class WorkflowDock extends StatelessWidget {
  const WorkflowDock({
    super.key,
    required this.controller,
    required this.currentIndex,
    required this.tabs,
    required this.onSelect,
  });

  final PageController controller;
  final int currentIndex;
  final List<WorkflowDockTab> tabs;
  final ValueChanged<int> onSelect;

  static const double _height = 68;
  static const double _radius = 34;

  double _page() {
    if (controller.hasClients && controller.position.haveDimensions) {
      return controller.page ?? currentIndex.toDouble();
    }
    return currentIndex.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_radius),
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
        borderRadius: BorderRadius.circular(_radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            height: _height,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest.withValues(
                alpha: light ? .86 : .8,
              ),
              borderRadius: BorderRadius.circular(_radius),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: .55),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final slot = constraints.maxWidth / tabs.length;
                  final indicator = colors.primary.withValues(
                    alpha: light ? .13 : .2,
                  );
                  return AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      final page = _page();
                      return Stack(
                        children: [
                          Positioned(
                            left: slot * page + 5,
                            top: 4,
                            bottom: 4,
                            width: slot - 10,
                            child: DecoratedBox(
                              key: const ValueKey('workflow-dock-indicator'),
                              decoration: BoxDecoration(
                                color: indicator,
                                borderRadius: BorderRadius.circular(
                                  _radius - 4,
                                ),
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              for (var index = 0; index < tabs.length; index++)
                                Expanded(
                                  child: _DockItem(
                                    tab: tabs[index],
                                    index: index,
                                    selected: index == currentIndex,
                                    onTap: () => onSelect(index),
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
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.tab,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final WorkflowDockTab tab;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = selected ? colors.primary : colors.onSurfaceVariant;
    final labelStyle =
        theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11);
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: InkWell(
        key: ValueKey('workflow-dock-$index'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(WorkflowDock._radius - 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: Icon(
                selected ? tab.selectedIcon : tab.icon,
                key: ValueKey<bool>(selected),
                size: 24,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: labelStyle.copyWith(
                color: color,
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                height: 1.2,
              ),
              child: Text(tab.label, maxLines: 1),
            ),
          ],
        ),
      ),
    );
  }
}
