import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cleanup_review/cleanup_review.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/review_hit_text.dart';
import 'package:jingshuge_cover_art/review_category_badge.dart';
import 'package:jingshuge_cover_art/review_issue_navigation.dart';
import 'package:jingshuge_cover_art/review_batch_actions.dart';

import '../../../core/engine/book_probe.dart';
import '../../../core/engine/manual_revision.dart';
import '../home_controller.dart';
import '../manual_revision_controller.dart';
import '../pages/suggestion_editor.dart';

/// Inline review with no inner vertical scroll or second-level review route.
class CleanupReviewModule extends StatefulWidget {
  const CleanupReviewModule({
    super.key,
    required this.controller,
    required this.manual,
    this.onFinished,
  });
  final HomeController controller;
  final ManualRevisionController manual;
  final VoidCallback? onFinished;
  @override
  State<CleanupReviewModule> createState() => _CleanupReviewModuleState();
}

class _CleanupReviewModuleState extends State<CleanupReviewModule> {
  String _category = CleanupReviewCategory.all;
  int? _line;
  bool _working = false;
  bool _completed = false;
  bool _detailsOpen = false;
  bool _focusInitialized = false;
  bool _inventoryAttempted = false;
  bool _focusScheduled = false;
  Map<String, int> _lastPending = {};
  String? _message;
  double _drag = 0;
  final Map<int, Future<ReviewContext>> _contexts = {};
  final Set<String> _expanded = {};
  HomeController get home => widget.controller;
  bool get busy => _working || home.reviewing;

  CleanupReviewState<CleanupSuggestion> get queue => CleanupReviewState(
    items: [
      for (final row in home.reviewRows)
        CleanupReviewItem(
          line: row.line,
          reason: row.reason,
          categoryCode: row.categoryCode,
          value: row,
        ),
    ],
    decisions: {
      for (final line in home.acceptedLines)
        line: CleanupReviewDecision.acceptCleanup,
      for (final line in home.keptLines)
        line: CleanupReviewDecision.keepOriginal,
      for (final revision in widget.manual.revisions) ...{
        revision.line: CleanupReviewDecision.edited,
        if (revision.kind == ManualRevisionKind.join)
          revision.line + 1: CleanupReviewDecision.edited,
      },
    },
    defaultDecisionFor: (item) =>
        CleanupReviewCategory.defaultDecisionForReason(
          item.reason,
          categoryCode: item.categoryCode,
        ),
  );

  List<CleanupSuggestion> get visible => [
    for (final item in queue.visible(_category)) item.value,
  ];

  @override
  void didUpdateWidget(covariant CleanupReviewModule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _contexts.clear();
      _expanded.clear();
      _line = null;
      _focusInitialized = false;
      _inventoryAttempted = false;
      _lastPending.clear();
    }
  }

  void _observeCategories(
    CleanupReviewState<CleanupSuggestion> state,
    bool complete,
  ) {
    if (!complete && !_inventoryAttempted && !home.reviewing) {
      _inventoryAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(home.loadCompleteReview());
      });
    }
    if (!complete || busy || _focusScheduled) return;
    final summaries = {
      for (final name in CleanupReviewCategory.values)
        name: state.categorySummary(name, complete: true),
    };
    final finishedCurrent =
        _detailsOpen &&
        (_lastPending[_category] ?? 0) > 0 &&
        summaries[_category]!.resolved;
    final reopenPending = !_detailsOpen && state.progress.pending > 0;
    final revived = CleanupReviewCategory.values
        .skip(1)
        .any(
          (name) =>
              _lastPending[name] == 0 && summaries[name]!.progress.pending > 0,
        );
    final shouldFocus =
        !_focusInitialized || finishedCurrent || reopenPending || revived;
    _lastPending = {
      for (final entry in summaries.entries)
        entry.key: entry.value.progress.pending,
    };
    if (!shouldFocus) return;
    _focusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusScheduled = false;
      if (!mounted) return;
      if (busy) {
        _focusInitialized = false;
        return;
      }
      final now = queue;
      final next = now.firstPendingCategory;
      setState(() {
        _focusInitialized = true;
        _detailsOpen = next != null;
        _completed = next == null;
        _category = next ?? CleanupReviewCategory.all;
        _line = next == null
            ? null
            : now
                  .visible(next)
                  .firstWhere((item) => now.decisionFor(item) == null)
                  .line;
      });
    });
  }

  int _index(List<CleanupSuggestion> rows) {
    final index = rows.indexWhere((row) => row.line == _line);
    return index < 0 ? 0 : index;
  }

  void _move(int direction) {
    if (busy) return;
    final cursor = queue.positionIn(_category, line: _line);
    final target = direction < 0 ? cursor.previous : cursor.next;
    if (target == null) return;
    setState(() => _line = target.line);
  }

  Future<ReviewContext> _context(CleanupSuggestion row) {
    if (_contexts.length >= 24 && !_contexts.containsKey(row.line)) {
      _contexts.remove(_contexts.keys.first);
    }
    return _contexts.putIfAbsent(
      row.line,
      () => ReviewContext.read(
        line: row.line,
        total: home.probe!.lineCount,
        read: home.sourceContext,
      ),
    );
  }

  CleanupReviewDecision? _decision(CleanupSuggestion row) => queue.decisionFor(
    CleanupReviewItem(
      line: row.line,
      reason: row.reason,
      categoryCode: row.categoryCode,
      value: row,
    ),
  );

  String _chapter(int line) {
    BookChapter? current;
    String volume = '';
    for (final v in home.probe?.volumes ?? <BookVolume>[]) {
      for (final chapter in v.chapters) {
        if (chapter.startLine <= line &&
            (current == null || chapter.startLine >= current.startLine)) {
          current = chapter;
          volume = v.name;
        }
      }
    }
    return current == null
        ? '卷前正文 / 未分章'
        : '${volume.isEmpty ? '' : '$volume · '}${current.displayTitle}';
  }

  Future<void> _advance() async {
    final book = home.probe;
    while (mounted && identical(book, home.probe)) {
      final rows = visible;
      final order = [...rows.skip(_index(rows) + 1), ...rows];
      final pending = order.where((row) => _decision(row) == null);
      if (pending.isNotEmpty) {
        setState(() => _line = pending.first.line);
        return;
      }
      if (home.reviewRows.length < home.reviewTotal) {
        final count = home.reviewRows.length;
        await home.loadMoreReview();
        if (!mounted || home.reviewRows.length <= count) return;
        continue;
      }
      final elsewhere = home.reviewRows.where((row) => _decision(row) == null);
      if (elsewhere.isNotEmpty) {
        setState(() {
          _category = CleanupReviewCategory.forReason(
            elsewhere.first.reason,
            categoryCode: elsewhere.first.categoryCode,
          );
          _detailsOpen = true;
          _line = elsewhere.first.line;
        });
      } else {
        setState(() {
          _completed = true;
          _detailsOpen = false;
        });
        widget.onFinished?.call();
      }
      return;
    }
  }

  Future<void> _decide(CleanupSuggestion row, bool accept) async {
    if (busy) return;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      widget.manual.remove(row.line);
      home.setSuggestionAccepted(row.line, accept);
      if (widget.onFinished != null) {
        await _advance();
      } else {
        setState(
          () => _completed =
              home.reviewRows.length == home.reviewTotal &&
              queue.progress.pending == 0,
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _edit(CleanupSuggestion row) async {
    if (busy) return;
    setState(() => _working = true);
    try {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => SuggestionEditor(
            row: row,
            chapter: _chapter(row.line),
            manual: widget.manual,
          ),
        ),
      );
      if (!mounted || saved != true) return;
      home.setSuggestionAccepted(row.line, false);
      await _advance();
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _batch(String category) async {
    if (busy) return;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      final count = await home.acceptCategory(
        category,
        protectedLines: () => {
          for (final edit in widget.manual.revisions) ...[
            edit.line,
            if (edit.kind == ManualRevisionKind.join) edit.line + 1,
          ],
        },
      );
      if (!mounted || count == null) return;
      setState(() {
        _message = '已采纳$category $count 条；明确保留和手工修订不变。';
        _completed = queue.progress.pending == 0;
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _undoBatch() {
    home.undoCategory();
    setState(() {
      _message = '已撤销本次批量，恢复原决定。';
      _completed = false;
    });
  }

  Widget _text(String text, String id, {bool muted = false}) {
    final expanded = _expanded.contains(id);
    final long = text.runes.length > 180 || '\n'.allMatches(text).length > 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text.isEmpty ? '（空行）' : text,
          maxLines: expanded ? null : (muted ? 4 : 6),
          overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            height: 1.6,
            color: muted
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : null,
          ),
        ),
        if (long)
          TextButton(
            onPressed: () => setState(() {
              expanded ? _expanded.remove(id) : _expanded.add(id);
            }),
            child: Text(expanded ? '收起正文' : '展开完整内容'),
          ),
      ],
    );
  }

  Widget _result(CleanupSuggestion row) {
    final revision = widget.manual.revisionFor(row.line);
    if (revision?.kind == ManualRevisionKind.join) {
      return FutureBuilder(
        future: home.sourceContext(row.line, 2),
        builder: (context, snapshot) {
          final next = snapshot.data;
          return _text(
            next != null && next.length == 2
                ? '${row.original}${next[1]}'
                : '与下一行接句（保留两行正文）',
            '${row.line}-result',
          );
        },
      );
    }
    return _text(
      (revision?.kind == ManualRevisionKind.deleteLine
              ? '整行清理（导出时删除，原稿不变）'
              : revision?.replacement) ??
          (_decision(row) != CleanupReviewDecision.acceptCleanup
              ? row.original
              : row.deleteLine
              ? '删除整行（只去除此行杂质，正文结构保留）'
              : row.replacement),
      '${row.line}-result',
    );
  }

  Widget _surrounding(CleanupSuggestion row, bool before) => FutureBuilder(
    key: ValueKey('context-${row.line}-$before'),
    future: _context(row),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        if (!before) return const SizedBox.shrink();
        return TextButton.icon(
          onPressed: () => setState(() {
            _contexts.remove(row.line);
          }),
          icon: const Icon(Icons.refresh),
          label: const Text('上下文读取失败，点击重试'),
        );
      }
      final range = snapshot.data;
      final lines = range == null
          ? <ReviewSourceLine>[]
          : before
          ? range.before
          : range.after;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              before ? '前文' : '后文',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            _text(
              range == null
                  ? '正在读取上下文…'
                  : lines.isEmpty
                  ? '（附近没有非空正文）'
                  : lines.map((line) => line.text).join('\n'),
              '${row.line}-$before',
              muted: true,
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([home, widget.manual]),
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      if (!home.reviewLoaded) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('分析后在本页直接核对原文、上下文与处理结果。'),
            FilledButton.tonalIcon(
              onPressed: home.reviewing ? null : home.loadReview,
              icon: const Icon(Icons.search),
              label: Text(
                home.reviewing
                    ? (home.reviewPreparedTotal == null
                          ? '正在分析…'
                          : '正在读取 ${home.reviewPreparedCount} / ${home.reviewPreparedTotal}')
                    : '载入清理建议',
              ),
            ),
            if (home.reviewError != null)
              Text(home.reviewError!, style: TextStyle(color: colors.error)),
          ],
        );
      }
      final state = queue;
      final rows = visible;
      final index = _index(rows);
      final current = rows.isEmpty ? null : rows[index];
      if (_detailsOpen &&
          current != null &&
          widget.manual.selectedSourceLine != current.line) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.manual.selectSourceLine(current.line);
        });
      }

      final complete = home.reviewRows.length >= home.reviewTotal;
      _observeCategories(state, complete);
      final categories = {
        for (final name in CleanupReviewCategory.values)
          name: state.visible(name).length,
      };
      return Column(
        key: const ValueKey('cleanup-inline-review'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _completed
                ? '本轮复核完成，可继续整理'
                : '默认/已采纳 ${state.progress.acceptedCleanup} · 待确认 ${state.progress.pending}${complete ? '' : '（另有未载入）'}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          const SizedBox(height: 6),
          Text(
            complete && state.progress.pending == 0
                ? '各类已处理，可点类别展开复查。'
                : '广告、网址与乱码已默认采纳；其他类型请确认。',
          ),
          if (CleanupReviewCategory.description(_category).isNotEmpty)
            Text(CleanupReviewCategory.description(_category)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final name in CleanupReviewCategory.values)
                if (!complete ||
                    categories[name]! > 0 ||
                    name == _category ||
                    name == CleanupReviewCategory.all)
                  Builder(
                    builder: (context) {
                      final summary = state.categorySummary(
                        name,
                        complete: complete,
                      );
                      final selected = _detailsOpen && _category == name;
                      return Tooltip(
                        message: summary.detail,
                        child: ChoiceButton(
                          key: ValueKey('cleanup-category-$name'),
                          label: '$name ${categories[name]}',
                          selected: selected,
                          compact: true,
                          minHeight: 40,
                          trailing: ReviewCategoryBadge(
                            key: ValueKey('cleanup-status-$name'),
                            label: summary.label,
                            resolved: summary.resolved,
                            onSelected: selected,
                          ),
                          onTap: busy
                              ? null
                              : () => setState(() {
                                  _detailsOpen = selected && summary.resolved
                                      ? false
                                      : true;
                                  _focusInitialized = true;
                                  _category = name;
                                  _line = null;
                                  _message = null;
                                }),
                        ),
                      );
                    },
                  ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '点类别查看或修改；清理决定在导出时生效，原稿未改。',
            style: TextStyle(fontSize: 12),
          ),
          if (!_detailsOpen && complete)
            Padding(
              key: const ValueKey('cleanup-completed-collapsed'),
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                home.reviewTotal == 0
                    ? '没有需要清理的项目。'
                    : '所有类别已处理，已折叠。可继续书籍信息与导出。',
              ),
            ),
          if (home.canUndoBatch && !_detailsOpen)
            TextButton.icon(
              key: const ValueKey('cleanup-undo-batch'),
              onPressed: busy ? null : _undoBatch,
              icon: const Icon(Icons.undo),
              label: const Text('撤销本次批量'),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_message!),
            ),
          if (home.reviewError != null)
            Text(home.reviewError!, style: TextStyle(color: colors.error)),
          const SizedBox(height: 12),
          if (_detailsOpen) ...[
            if (current == null)
              Text(complete ? '此类别没有清理建议。' : '此类别尚无已载入建议；一键操作会检查全部分页。')
            else
              GestureDetector(
                onHorizontalDragStart: (_) => _drag = 0,
                onHorizontalDragUpdate: (e) => _drag += e.primaryDelta ?? 0,
                onHorizontalDragEnd: (_) {
                  if (_drag.abs() >= 72) _move(_drag < 0 ? 1 : -1);
                },
                child: Container(
                  key: const ValueKey('review-current-card'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _chapter(current.line),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text('原稿第 ${current.line} 行 · ${current.reason}'),
                      _surrounding(current, true),
                      Builder(
                        builder: (context) {
                          final diff = CleanupTextChange.between(
                            current.original,
                            current.deleteLine ? '' : current.replacement,
                          );
                          return ReviewHitText(
                            key: ValueKey('cleanup-hit-${current.line}'),
                            prefix: diff.prefix,
                            hit: diff.removed,
                            suffix: diff.suffix,
                            label: '命中原文 · 高亮为规则匹配内容',
                          );
                        },
                      ),
                      _surrounding(current, false),
                      const Divider(),
                      const Text(
                        '实际采用结果',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      _result(current),
                      Text(
                        widget.manual.revisionFor(current.line) != null
                            ? '使用手工修订'
                            : home.keptLines.contains(current.line)
                            ? '保留原文'
                            : _decision(current) ==
                                  CleanupReviewDecision.acceptCleanup
                            ? '已采纳清理'
                            : '待确认 · 尚未采纳',
                        style: TextStyle(color: colors.primary),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        alignment: WrapAlignment.center,
                        children: [
                          ChoiceButton(
                            key: const ValueKey('review-keep-original'),
                            label: '保留原文',
                            selected:
                                _decision(current) ==
                                CleanupReviewDecision.keepOriginal,
                            minHeight: 40,
                            horizontalPadding: 10,
                            onTap: busy ? null : () => _decide(current, false),
                          ),
                          ChoiceButton(
                            key: const ValueKey('review-accept-cleanup'),
                            label:
                                current.categoryCode == 'anomaly' &&
                                    !current.deleteLine
                                ? '仅清理乱码字符'
                                : '采纳清理',
                            selected:
                                _decision(current) ==
                                CleanupReviewDecision.acceptCleanup,
                            minHeight: 40,
                            horizontalPadding: 10,
                            onTap: busy ? null : () => _decide(current, true),
                          ),
                          if (current.categoryCode == 'anomaly')
                            OutlinedButton(
                              key: const ValueKey('review-delete-anomaly-line'),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          title: const Text('清理整行？'),
                                          content: const Text(
                                            '这一行中的正常文字也会被删除。仅想去掉乱码时，请选择「仅清理乱码字符」。',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, false),
                                              child: const Text('取消'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, true),
                                              child: const Text('确认整行清理'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirmed == true && mounted) {
                                        final ok = await widget.manual
                                            .deleteSuggestionLine(current.line);
                                        if (mounted) {
                                          setState(
                                            () => _message = ok
                                                ? '已记录整行清理，可从正文修订中撤销。'
                                                : widget.manual.actionError,
                                          );
                                        }
                                      }
                                    },
                              child: const Text('整行清理'),
                            ),
                          ChoiceButton(
                            key: const ValueKey('review-edit-line'),
                            label: '编辑正文',
                            selected:
                                _decision(current) ==
                                CleanupReviewDecision.edited,
                            minHeight: 40,
                            horizontalPadding: 10,
                            onTap: busy ? null : () => _edit(current),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      ReviewBatchActions(
                        category: _category,
                        busy: busy,
                        onCategory: _category == CleanupReviewCategory.all
                            ? null
                            : () => _batch(_category),
                        onBook: () => _batch(CleanupReviewCategory.all),
                        onUndo: home.canUndoBatch ? _undoBatch : null,
                      ),
                      const SizedBox(height: 16),
                      ReviewIssueNavigation(
                        positionLabel: '${index + 1} / ${rows.length}',
                        onPrevious: busy || index == 0 ? null : () => _move(-1),
                        onNext: busy || index + 1 >= rows.length
                            ? null
                            : () => _move(1),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (!complete)
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      _inventoryAttempted = true;
                      unawaited(home.loadCompleteReview());
                    },
              child: Text(
                '载入更多（${home.reviewRows.length}/${home.reviewTotal}）',
              ),
            ),
          if (widget.onFinished != null)
            TextButton(
              key: const ValueKey('review-finish'),
              onPressed: busy ? null : widget.onFinished,
              child: const Text('完成复核 · 返回整理'),
            ),
        ],
      );
    },
  );
}
