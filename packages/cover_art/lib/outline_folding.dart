import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:material_ui/material_ui.dart';

/// 目录分组：保留原始卷名用于判断是否真有卷名，displayName 用于显示。
class OutlineGroup<T> {
  const OutlineGroup({
    required this.name,
    required this.displayName,
    required this.chapters,
  });

  final String name;
  final String displayName;
  final List<T> chapters;

  bool get hasRealName => name.trim().isNotEmpty;
}

/// 头尾折叠计划：总数不超过阈值时全部显示；超过阈值只显示头、尾各若干章，
/// 中间章节折叠成一次点击展开。
({int head, int tail, int hidden}) chapterFoldPlan(
  int count, {
  int threshold = 40,
  int head = 20,
  int tail = 20,
}) {
  if (count <= threshold || count <= head + tail) {
    return (head: count, tail: 0, hidden: 0);
  }
  return (head: head, tail: tail, hidden: count - head - tail);
}

/// 外部控制器：用于从搜索定位章节时自动展开所在卷与中间折叠段并滚动过去。
class CollapsibleOutlineController {
  void Function(bool Function(Object? item) predicate)? _revealHandler;

  void revealWhere(bool Function(Object? item) predicate) {
    _revealHandler?.call(predicate);
  }
}

/// 章节结构折叠列表（桌面与安卓共用）：
/// - 多卷且有卷名：默认按卷收起，点击卷名平滑展开该卷；卷内超过 50 章只显示头 20 + 尾 20 章，中间点击展开。
/// - 只有单卷或无卷名：直接平铺，超过头尾合计数量（默认 40）只显示头 20 + 尾 20 章，中间点击展开。
/// 组件自身不滚动（收缩包裹），放在外层 ListView 中统一滚动。
class CollapsibleOutline<T> extends StatefulWidget {
  const CollapsibleOutline({
    super.key,
    required this.groups,
    required this.titleOf,
    this.subtitleOf,
    this.trailingOf,
    this.itemTooltipOf,
    this.onChapterTap,
    this.isSelected,
    this.chapterBuilder,
    this.controller,
    this.compact = false,
    this.headCount = 20,
    this.tailCount = 20,
    this.volumeFoldThreshold = 50,
    this.emptyText = '暂未识别到章节标题。',
  });

  final List<OutlineGroup<T>> groups;
  final String Function(T item) titleOf;
  final String? Function(T item)? subtitleOf;
  final String? Function(T item)? trailingOf;
  final String? Function(T item)? itemTooltipOf;
  final ValueChanged<T>? onChapterTap;
  final bool Function(T item)? isSelected;

  /// 自定义章节行（桌面沿用原表格行样式）；onTap 为定位回调，indented 表示位于卷内。
  final Widget Function(
    BuildContext context,
    T item,
    bool selected,
    VoidCallback? onTap,
    bool indented,
  )?
  chapterBuilder;

  final CollapsibleOutlineController? controller;
  final bool compact;
  final int headCount;
  final int tailCount;
  final int volumeFoldThreshold;
  final String emptyText;

  @override
  State<CollapsibleOutline<T>> createState() => _CollapsibleOutlineState<T>();
}

class _CollapsibleOutlineState<T> extends State<CollapsibleOutline<T>> {
  final Set<int> _expandedGroups = <int>{};
  final Set<int> _expandedMiddles = <int>{};
  final Map<int, GlobalKey> _itemKeys = <int, GlobalKey>{};

  bool get _useVolumes =>
      widget.groups.length > 1 &&
      widget.groups.any((group) => group.hasRealName);

  @override
  void initState() {
    super.initState();
    widget.controller?._revealHandler = _revealWhere;
  }

  @override
  void didUpdateWidget(covariant CollapsibleOutline<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._revealHandler = null;
      widget.controller?._revealHandler = _revealWhere;
    }
  }

  @override
  void dispose() {
    widget.controller?._revealHandler = null;
    super.dispose();
  }

  bool _isMiddleIndex(int localIndex, int count, int threshold) {
    final plan = chapterFoldPlan(
      count,
      threshold: threshold,
      head: widget.headCount,
      tail: widget.tailCount,
    );
    return plan.hidden > 0 &&
        localIndex >= plan.head &&
        localIndex < count - plan.tail;
  }

  void _revealWhere(bool Function(Object? item) predicate) {
    var globalIndex = -1;
    final middleKeys = <int>{};
    final groupKeys = <int>{};

    if (_useVolumes) {
      var offset = 0;
      for (var g = 0; g < widget.groups.length; g++) {
        final chapters = widget.groups[g].chapters;
        for (var i = 0; i < chapters.length; i++) {
          if (predicate(chapters[i])) {
            globalIndex = offset + i;
            groupKeys.add(g);
            if (_isMiddleIndex(
              i,
              chapters.length,
              widget.volumeFoldThreshold,
            )) {
              middleKeys.add(g);
            }
            break;
          }
        }
        if (globalIndex >= 0) break;
        offset += chapters.length;
      }
    } else {
      var flatIndex = 0;
      var found = false;
      final flatThreshold = widget.headCount + widget.tailCount;
      final total = widget.groups.fold<int>(
        0,
        (sum, group) => sum + group.chapters.length,
      );
      for (final group in widget.groups) {
        for (final chapter in group.chapters) {
          if (predicate(chapter)) {
            found = true;
            break;
          }
          flatIndex++;
        }
        if (found) break;
      }
      if (found) {
        globalIndex = flatIndex;
        if (_isMiddleIndex(flatIndex, total, flatThreshold)) {
          middleKeys.add(-1);
        }
      }
    }

    if (globalIndex < 0 || !mounted) return;
    setState(() {
      _expandedGroups.addAll(groupKeys);
      _expandedMiddles.addAll(middleKeys);
    });
    void scrollToRow() {
      if (!mounted) return;
      final context = _itemKeys[globalIndex]?.currentContext;
      if (context == null || !context.mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: MediaQuery.disableAnimationsOf(this.context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: .3,
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      scrollToRow();
      Future<void>.delayed(const Duration(milliseconds: 300), () {
        if (mounted) scrollToRow();
      });
    });
  }

  void _toggleGroup(int index) {
    setState(() {
      if (!_expandedGroups.add(index)) _expandedGroups.remove(index);
    });
  }

  void _toggleMiddle(int groupKey) {
    setState(() {
      if (!_expandedMiddles.add(groupKey)) _expandedMiddles.remove(groupKey);
    });
  }

  @override
  Widget build(BuildContext context) {
    final totalChapters = widget.groups.fold<int>(
      0,
      (sum, group) => sum + group.chapters.length,
    );
    if (totalChapters == 0) {
      final colors = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            widget.emptyText,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }

    if (!_useVolumes) {
      final all = <T>[
        for (final group in widget.groups) ...group.chapters,
      ];
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.compact ? 2 : 0),
        child: _foldedChapters(
          all,
          groupKey: -1,
          threshold: widget.headCount + widget.tailCount,
          globalStart: 0,
          indented: false,
        ),
      );
    }

    final colors = Theme.of(context).colorScheme;
    final starts = <int>[];
    var running = 0;
    for (final group in widget.groups) {
      starts.add(running);
      running += group.chapters.length;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var g = 0; g < widget.groups.length; g++)
          _groupCard(g, widget.groups[g], starts[g], colors),
      ],
    );
  }

  Widget _groupCard(
    int index,
    OutlineGroup<T> group,
    int globalStart,
    ColorScheme colors,
  ) {
    final expanded = _expandedGroups.contains(index);
    final radius = BorderRadius.circular(widget.compact ? 7 : 14);
    return Padding(
      padding: EdgeInsets.only(bottom: widget.compact ? 6 : 10),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: radius,
          border: Border.all(
            color: expanded
                ? colors.primary.withValues(alpha: .45)
                : colors.outlineVariant,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: ValueKey('outline-group-$index'),
                onTap: () => _toggleGroup(index),
                borderRadius: radius,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compact ? 10 : 14,
                    vertical: widget.compact ? 9 : 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        expanded
                            ? Icons.folder_open_rounded
                            : Icons.folder_rounded,
                        size: widget.compact ? 17 : 19,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Tooltip(
                          message: group.displayName,
                          child: Text(
                            group.displayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: widget.compact ? 13.5 : 15,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${group.chapters.length} 章',
                        style: TextStyle(
                          fontSize: widget.compact ? 12 : 12.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 2),
                      AnimatedExpandChevron(
                        expanded: expanded,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SmoothExpandable(
              expanded: expanded,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.compact ? 4 : 8,
                  0,
                  widget.compact ? 4 : 8,
                  widget.compact ? 6 : 8,
                ),
                child: _foldedChapters(
                  group.chapters,
                  groupKey: index,
                  threshold: widget.volumeFoldThreshold,
                  globalStart: globalStart,
                  indented: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _foldedChapters(
    List<T> items, {
    required int groupKey,
    required int threshold,
    required int globalStart,
    required bool indented,
  }) {
    final plan = chapterFoldPlan(
      items.length,
      threshold: threshold,
      head: widget.headCount,
      tail: widget.tailCount,
    );
    if (plan.hidden == 0) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++)
            _chapterEntry(
              items[i],
              globalStart + i,
              indented: indented,
            ),
        ],
      );
    }
    final middleExpanded = _expandedMiddles.contains(groupKey);
    final tailStart = items.length - plan.tail;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < plan.head; i++)
          _chapterEntry(items[i], globalStart + i, indented: indented),
        _middleToggle(groupKey, plan.hidden, middleExpanded),
        SmoothExpandable(
          expanded: middleExpanded,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = plan.head; i < tailStart; i++)
                _chapterEntry(
                  items[i],
                  globalStart + i,
                  indented: indented,
                ),
            ],
          ),
        ),
        for (var i = tailStart; i < items.length; i++)
          _chapterEntry(items[i], globalStart + i, indented: indented),
      ],
    );
  }

  Widget _middleToggle(int groupKey, int hiddenCount, bool expanded) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: colors.primary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('outline-middle-toggle-$groupKey'),
          onTap: () => _toggleMiddle(groupKey),
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: widget.compact ? 6 : 9,
              horizontal: 8,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  expanded ? '收起中间章节' : '展开中间 $hiddenCount 章',
                  style: TextStyle(
                    fontSize: widget.compact ? 12.5 : 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedExpandChevron(
                  expanded: expanded,
                  size: 18,
                  color: colors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _chapterEntry(
    T item,
    int globalIndex, {
    required bool indented,
  }) {
    final key = _itemKeys.putIfAbsent(globalIndex, GlobalKey.new);
    final selected = widget.isSelected?.call(item) ?? false;
    final onTap = widget.onChapterTap == null
        ? null
        : () => widget.onChapterTap!(item);
    final builder = widget.chapterBuilder;
    final child = builder != null
        ? builder(context, item, selected, onTap, indented && _useVolumes)
        : _defaultChapterRow(item, selected: selected, onTap: onTap);
    return KeyedSubtree(key: key, child: child);
  }

  Widget _defaultChapterRow(
    T item, {
    required bool selected,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = widget.subtitleOf?.call(item);
    final trailing = widget.trailingOf?.call(item);
    return Material(
      color: selected
          ? colors.primary.withValues(alpha: .10)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 10 : 12,
            vertical: widget.compact ? 8 : 11,
          ),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: colors.outlineVariant.withValues(alpha: .55),
                width: .8,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.titleOf(item),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: widget.compact ? 13 : 14.5,
                        height: 1.3,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null && trailing.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(
                  trailing,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: widget.compact ? 11.5 : 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
