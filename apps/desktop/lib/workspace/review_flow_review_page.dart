part of 'review_flow.dart';

extension _FlowReviewPage on ReviewFlowState {
  Widget _review(bool wide, bool short) {
    final palette = context.palette;
    final page = _page!;
    final rows = page.rows;
    final row = _current;
    if (rows.isEmpty || row == null) {
      return _message('未发现需要复核的清理建议。\n仍可将书稿另存为 TXT、EPUB、AZW3 或 KFX。', [
        FilledButton(
          onPressed: () => _switch(_Tab.save),
          child: const Text('前往导出'),
        ),
      ]);
    }
    _observeCategoryCompletion();
    final inventoryState = _inventoryState;
    final compact = !wide || short;
    final category = _reviewCategory;
    final categoryRows = _categoryRows;
    final cursor = inventoryState.positionIn(category, line: row.line);
    final position = page.offset + _index;
    final kept = _keptLines.contains(row.line);
    final active = _reviewDecision(row) == CleanupReviewDecision.edited;
    final accepted =
        _reviewDecision(row) == CleanupReviewDecision.acceptCleanup;
    final editing = _editing;
    final grouped = page.total > ReviewFlowState._groupSize;
    final groupNumber = page.offset ~/ ReviewFlowState._groupSize + 1;
    final groupCount =
        (page.total + ReviewFlowState._groupSize - 1) ~/
        ReviewFlowState._groupSize;
    final cleanCount = categoryRows.where(_willClean).length;
    final classAllClean =
        categoryRows.isNotEmpty && cleanCount == categoryRows.length;
    final classAllKeep =
        categoryRows.isNotEmpty &&
        categoryRows.every(
          (item) => _reviewDecision(item) == CleanupReviewDecision.keepOriginal,
        );
    final categoryCounts = <String, int>{};
    for (final item in _inventoryComplete ? _reviewInventory : rows) {
      final name = _categoryFor(item);
      categoryCounts[name] = (categoryCounts[name] ?? 0) + 1;
    }
    final categories = [
      for (final name in ReviewFlowState._reviewCategories)
        if ((categoryCounts[name] ?? 0) > 0) name,
    ];
    final windowStart = _reviewWindowLoadedStart;
    final windowEnd = windowStart == null || _reviewWindowLines.isEmpty
        ? null
        : windowStart + _reviewWindowLines.length - 1;
    final inWindowHits = windowStart == null || windowEnd == null
        ? 0
        : categoryRows
              .where(
                (item) => item.line >= windowStart && item.line <= windowEnd,
              )
              .length;
    final focusInWindow =
        windowStart != null &&
        windowEnd != null &&
        _reviewFocusLine >= windowStart &&
        _reviewFocusLine <= windowEnd;
    final rangeLabel = windowStart == null || windowEnd == null
        ? '原文'
        : '原文 $windowStart–$windowEnd · 本屏 $inWindowHits 处'
              '${focusInWindow ? ' · 定位 $_reviewFocusLine' : ''}';
    final chapters = windowStart == null || windowEnd == null
        ? const <_PreviewChapter>[]
        : _previewChaptersForRange(windowStart, windowEnd);
    final currentChapterRows = _currentChapterRows();
    final unconfirmedCount = _cleanupReviewState(page).progress.pending;

    void changeGroup(int direction) {
      final offset = page.offset + direction * ReviewFlowState._groupSize;
      if (offset < 0 || offset >= page.total) return;
      _beforeLeaving(() => _load(offset));
    }

    Widget groupButton(String label, int direction, bool enabled) => TextButton(
      onPressed: enabled ? () => changeGroup(direction) : null,
      style: TextButton.styleFrom(
        minimumSize: const Size(52, 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      child: Text(label, style: const TextStyle(fontSize: DeskType.caption)),
    );

    Widget navigation(Widget child) => Shortcuts(
      shortcuts: _editing
          ? const <ShortcutActivator, Intent>{}
          : const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.arrowLeft): _ReviewStepIntent(
                -1,
              ),
              SingleActivator(LogicalKeyboardKey.arrowRight): _ReviewStepIntent(
                1,
              ),
            },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ReviewStepIntent: CallbackAction<_ReviewStepIntent>(
            onInvoke: (intent) {
              if (!_busy && !_editing && _pendingNavigation == null) {
                _stepReview(intent.direction);
              }
              return null;
            },
          ),
        },
        child: FocusTraversalGroup(child: child),
      ),
    );

    Widget undoButton() => OutlinedButton.icon(
      key: const ValueKey('review-undo-decision'),
      onPressed: _undoLastReviewDecision,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      icon: const Icon(Icons.undo_rounded, size: 14),
      label: const Text('撤销决定', style: TextStyle(fontSize: DeskType.caption)),
    );

    final splitBar = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: palette.cardSoft,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                category,
                style: TextStyle(
                  fontSize: DeskType.label,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '采纳清理 $cleanCount · 保留原文 ${categoryRows.where((r) => _reviewDecision(r) == CleanupReviewDecision.keepOriginal).length}',
                style: TextStyle(
                  fontSize: DeskType.label,
                  color: palette.inkSoft,
                ),
              ),
            ],
          ),
          Tooltip(
            message: '只作用于当前组已加载的「$category」建议（每组最多 128 条）',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '本组本类',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.inkFaint,
                  ),
                ),
                const SizedBox(width: 6),
                _ReviewChoice(
                  key: const ValueKey('review-class-clear'),
                  label: '采纳清理',
                  selected: classAllClean,
                  color: palette.cinnabar,
                  onTap: () => _setCategoryClean(false),
                ),
                const SizedBox(width: 4),
                _ReviewChoice(
                  key: const ValueKey('review-class-keep'),
                  label: '保留',
                  selected: classAllKeep,
                  color: palette.jade,
                  onTap: () => _setCategoryClean(true),
                ),
              ],
            ),
          ),
          if (grouped)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                groupButton('上一组', -1, groupNumber > 1),
                Tooltip(
                  message:
                      '待核对行每组最多 $ReviewFlowState._groupSize 条，本组为第 ${page.offset + 1}–${page.offset + page.rows.length} 条',
                  child: Text(
                    '第 $groupNumber / $groupCount 组',
                    style: TextStyle(
                      fontSize: DeskType.caption,
                      color: palette.inkSoft,
                    ),
                  ),
                ),
                groupButton('下一组', 1, groupNumber < groupCount),
              ],
            ),
          Text(
            '${position + 1} / ${page.total}',
            style: TextStyle(
              fontSize: DeskType.caption,
              fontFamily: 'Consolas',
              color: palette.inkSoft,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '跳到第',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  color: palette.inkFaint,
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 62,
                height: 28,
                child: TextField(
                  key: const ValueKey('review-go'),
                  controller: _goLine,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _jumpReviewLine(),
                  style: const TextStyle(fontSize: DeskType.label),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                    hintText: '行号',
                    hintStyle: const TextStyle(fontSize: DeskType.caption),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                key: const ValueKey('review-go-button'),
                onPressed: _jumpReviewLine,
                style: TextButton.styleFrom(
                  minimumSize: const Size(40, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text(
                  '跳转',
                  style: TextStyle(fontSize: DeskType.caption),
                ),
              ),
              Text(
                '行',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  color: palette.inkFaint,
                ),
              ),
            ],
          ),
          OutlinedButton(
            key: const ValueKey('review-edit-line'),
            onPressed: _previewingLine ? null : _previewLine,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              _previewingLine ? '读取中…' : '按行号修订',
              style: const TextStyle(fontSize: DeskType.caption),
            ),
          ),
        ],
      ),
    );

    Color dotColor(String name) => switch (name) {
      '广告类' => palette.cinnabar,
      '分隔线' => palette.gold,
      '章尾与网址' => palette.jade,
      _ => palette.inkFaint,
    };

    final nav = Container(
      width: compact ? 216 : 232,
      color: palette.cardSoft,
      padding: EdgeInsets.fromLTRB(6, 6, 6, compact ? 0 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
            child: Text(
              '问题分类',
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.inkFaint,
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final labelSize = MediaQuery.textScalerOf(context)
                    .scale(DeskType.label);
                final categoryExtent =
                    12 + math.max(20, (labelSize * 1.5).ceil());
                const panelExtent = 9.0;
                const itemExtent = 23.0;
                const pagerExtent = 18.0;
                final expanded =
                    _expandedReviewCategory != null &&
                    categories.contains(_expandedReviewCategory);
                final free =
                    box.maxHeight -
                    categories.length * categoryExtent -
                    (expanded ? panelExtent + pagerExtent : 0);
                final expandedCount =
                    categoryCounts[_expandedReviewCategory] ?? 0;
                final slots = (free / itemExtent)
                    .floor()
                    .clamp(
                      math.min(5, math.max(1, expandedCount)),
                      ReviewFlowState._categoryItemPageSize,
                    )
                    .toInt();
                final list = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final name in categories) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: _ReviewNavItem(
                          key: ValueKey('review-category-$name'),
                          label: name,
                          count: categoryCounts[name] ?? 0,
                          selected: !_reviewCollapsed && name == category,
                          status: inventoryState.categorySummary(
                            name,
                            complete: _inventoryComplete,
                          ),
                          expanded: _expandedReviewCategory == name,
                          expandKey: ValueKey('review-category-toggle-$name'),
                          expandTooltip: _expandedReviewCategory == name
                              ? '收起 $name 的问题项目'
                              : '展开 $name 的问题项目',
                          dotColor: dotColor(name),
                          onTap: () => unawaited(_openInventoryCategory(name)),
                          onToggleExpand: () {
                            if (_expandedReviewCategory == name) {
                              _toggleReviewCategory(name);
                            } else {
                              unawaited(
                                _openInventoryCategory(name, expand: true),
                              );
                            }
                          },
                        ),
                      ),
                      if (_expandedReviewCategory == name)
                        _categoryItemPanel(
                          name,
                          _inventoryComplete ? _reviewInventory : rows,
                          slots,
                        ),
                    ],
                  ],
                );
                return free <
                        (expanded
                            ? math.min(slots, expandedCount) * itemExtent
                            : 0)
                    ? SingleChildScrollView(
                        key: const ValueKey('review-category-scroll'),
                        child: list,
                      )
                    : list;
              },
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(4, 2, 4, compact ? 0 : 6),
            child: Text(
              grouped
                  ? '本组 ${page.offset + 1}–${page.offset + rows.length} · 本组未处理 $unconfirmedCount / 共 ${page.total} 条'
                  : '共 ${rows.length} 条 · 未处理 $unconfirmedCount',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DeskType.caption,
                height: 1.35,
                color: palette.inkFaint,
              ),
            ),
          ),
          ReviewIssueNavigation(
            compact: true,
            onPrevious:
                _busy ||
                    !_inventoryComplete ||
                    _reviewCollapsed ||
                    cursor.previous == null
                ? null
                : () => _stepReview(-1),
            onNext:
                _busy ||
                    !_inventoryComplete ||
                    _reviewCollapsed ||
                    cursor.next == null
                ? null
                : () => _stepReview(1),
          ),
        ],
      ),
    );

    Widget paneHeader(String label, {List<Widget> trailing = const []}) =>
        Container(
          height: 30,
          padding: const EdgeInsets.only(left: 10, right: 2),
          decoration: BoxDecoration(
            color: palette.cardSoft,
            border: Border(bottom: BorderSide(color: palette.line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.inkFaint,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              ...trailing,
            ],
          ),
        );

    Widget centerBody() {
      if (_reviewWindowLoading && _reviewWindowLines.isEmpty) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(height: 8),
              Text(
                '正在读取原文窗口…',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  color: palette.inkFaint,
                ),
              ),
            ],
          ),
        );
      }
      if (_reviewWindowError != null && _reviewWindowLines.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _reviewWindowError!,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DeskType.label,
                    color: palette.inkSoft,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () =>
                      unawaited(_loadReviewWindow(_reviewWindowStart)),
                  child: const Text('重新读取'),
                ),
              ],
            ),
          ),
        );
      }
      return SingleChildScrollView(
        key: const ValueKey('review-window-scroll'),
        controller: _reviewWindowScroll,
        padding: EdgeInsets.only(bottom: compact ? 6 : 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _reviewWindowWidgets(page, compact: compact),
        ),
      );
    }

    Widget rightBody() {
      if (_reviewWindowLoading && _reviewWindowLines.isEmpty) {
        return Center(
          child: Text(
            '正在生成处理后预览…',
            style: TextStyle(
              fontSize: DeskType.caption,
              color: palette.inkFaint,
            ),
          ),
        );
      }
      if (_reviewWindowError != null && _reviewWindowLines.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '请重新读取正文后预览。',
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.inkFaint,
              ),
            ),
          ),
        );
      }
      if (chapters.isEmpty) {
        return Center(
          child: Text(
            '这一屏还没有成章的内容。',
            style: TextStyle(
              fontSize: DeskType.caption,
              color: palette.inkFaint,
            ),
          ),
        );
      }
      return SingleChildScrollView(
        key: const ValueKey('review-output-scroll'),
        controller: _reviewOutputScroll,
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, chapter) in chapters.indexed) ...[
              if (index > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Divider(height: 1, color: palette.lineSoft),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        chapter.title,
                        style: TextStyle(
                          fontFamily: DeskType.serif,
                          fontFamilyFallback: const [
                            'SimSun',
                            'Microsoft YaHei UI',
                          ],
                          fontSize: DeskType.body,
                          fontWeight: FontWeight.w600,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    if (chapter.volume.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 88),
                          child: Text(
                            chapter.volume,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: DeskType.caption,
                              color: palette.inkFaint,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (chapter.paragraphs.isEmpty)
                Text(
                  '这一章没有正文',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.inkFaint,
                  ),
                )
              else ...[
                for (final paragraph in chapter.paragraphs.take(60))
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: 5,
                      left: 18,
                      right: 2,
                    ),
                    child:
                        ReviewFlowState._illustrationPattern.hasMatch(paragraph)
                        ? Text(
                            '〔插图〕',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: DeskType.caption,
                              color: palette.inkFaint,
                            ),
                          )
                        : Text(
                            paragraph,
                            style: TextStyle(
                              fontSize: DeskType.label,
                              height: 1.7,
                              color: palette.inkSoft,
                            ),
                          ),
                  ),
                if (chapter.paragraphs.length > 60)
                  Text(
                    '…这一章还有 ${chapter.paragraphs.length - 60} 段，往下翻或看成品',
                    style: TextStyle(
                      fontSize: DeskType.caption,
                      color: palette.inkFaint,
                    ),
                  ),
              ],
            ],
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '仅预览本组已加载的建议，未加载分组暂按原文显示。',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  height: 1.45,
                  color: palette.inkFaint,
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget editor() {
      final status = kept
          ? '已保留原文'
          : active
          ? '已自定义修订'
          : accepted
          ? (_decisions.containsKey(row.line) ? '已确认采纳' : '默认采纳建议')
          : '待确认 · 暂未采纳';
      final statusColor = _reviewDecision(row) == null
          ? palette.gold
          : active
          ? palette.cinnabar
          : palette.jade;
      final field = TextField(
        key: const ValueKey('revision'),
        controller: _edit,
        maxLines: 1,
        style: const TextStyle(fontSize: DeskType.label),
        onChanged: (_) => setState(() {
          _draftLine = _edit.text == _chosen(row) ? null : row.line;
        }),
        decoration: InputDecoration(
          isDense: true,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 8,
          ),
          labelText: '本条替换文字',
          hintText: row.deleteLine ? '留空表示删除此行' : '输入替换内容',
          hintStyle: const TextStyle(fontSize: DeskType.label),
        ),
      );
      final keepButton = ChoiceButton(
        key: const ValueKey('review-keep-original'),
        label: '保留原文',
        selected: kept,
        compact: true,
        minHeight: 32,
        onTap: () => setState(() {
          _captureReviewUndo([row], '保留本条原文');
          _keepLine(row.line);
          _edit.text = row.original;
          _draftLine = null;
        }),
      );
      final applyButton = ChoiceButton(
        key: const ValueKey('review-apply-revision'),
        label: editing
            ? '保存修订'
            : row.categoryCode == 'anomaly' && !row.deleteLine
            ? '仅清理乱码字符'
            : '采纳清理',
        selected: accepted || active,
        compact: true,
        minHeight: 32,
        onTap: () => setState(() {
          if (!editing) {
            _edit.text = row.replacement;
            _draftLine = null;
          }
          _accept(row);
        }),
      );
      return Container(
        padding: EdgeInsets.fromLTRB(
          compact ? 6 : 8,
          compact ? 2 : 6,
          compact ? 6 : 8,
          compact ? 2 : 7,
        ),
        decoration: BoxDecoration(
          color: palette.cardSoft,
          border: Border(top: BorderSide(color: palette.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ReviewBatchActions(
              category: category,
              compact: true,
              busy: _busy || _inventoryLoading,
              onCategory: () => _acceptReviewBatch(category),
              onBook: () => _acceptReviewBatch(CleanupReviewCategory.all),
              onChapter: currentChapterRows.isEmpty
                  ? null
                  : _acceptCurrentChapter,
            ),
            const SizedBox(height: 4),
            if (_lastReviewUndo != null)
              Align(alignment: Alignment.centerRight, child: undoButton()),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '第 ${row.line} 行 · ${row.categoryLabel.isEmpty ? row.reason : '${row.categoryLabel} · ${row.reason}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: DeskType.caption,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                ),
                if (widget.onPreferencesChanged != null &&
                    row.original.trim().isNotEmpty &&
                    row.original.trim().runes.length <= 200)
                  Tooltip(
                    message: '将这行加入设置中的整行白名单，下次复核起生效',
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed:
                          widget.preferences.customAllowLines.contains(
                                row.original.trim(),
                              ) ||
                              widget.preferences.customAllowLines.length >= 2000
                          ? null
                          : () {
                              setState(() {
                                _keepLine(row.line);
                                _edit.text = row.original;
                                _draftLine = null;
                              });
                              widget.onPreferencesChanged!(
                                widget.preferences.copyWith(
                                  customAllowLines: [
                                    ...widget.preferences.customAllowLines,
                                    row.original.trim(),
                                  ],
                                ),
                              );
                            },
                      child: Text(
                        widget.preferences.customAllowLines.contains(
                              row.original.trim(),
                            )
                            ? '已加入白名单'
                            : '以后都保留',
                        style: const TextStyle(fontSize: DeskType.caption),
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                Text(
                  status,
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ],
            ),
            SizedBox(height: compact ? 3 : 5),
            if (_inlineRevisionOpen || editing) ...[
              field,
              const SizedBox(height: 5),
            ],
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                keepButton,
                applyButton,
                if (row.categoryCode == 'anomaly')
                  OutlinedButton(
                    key: const ValueKey('review-delete-anomaly-line'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('清理整行？'),
                          content: const Text(
                            '这一行中的正常文字也会被删除。仅想去掉乱码时，请选择「仅清理乱码字符」。',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('确认整行清理'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true && mounted) {
                        setState(() {
                          _edit.text = '';
                          _accept(row);
                        });
                      }
                    },
                    child: const Text('整行清理'),
                  ),
                OutlinedButton(
                  key: const ValueKey('review-toggle-inline-editor'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _beforeLeaving(
                    () => setState(
                      () => _inlineRevisionOpen = !_inlineRevisionOpen,
                    ),
                  ),
                  child: Text(
                    _inlineRevisionOpen ? '收起编辑' : '编辑本条',
                    style: const TextStyle(fontSize: DeskType.label),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final centerPane = Container(
      color: palette.cardRaised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          paneHeader(
            rangeLabel,
            trailing: [
              if (_reviewWindowLoading)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  ),
                ),
            ],
          ),
          Expanded(
            child: Listener(
              onPointerSignal: _scrollReviewSource,
              child: centerBody(),
            ),
          ),
          editor(),
        ],
      ),
    );

    final rightPane = Container(
      color: palette.cardRaised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          paneHeader(
            chapters.isEmpty || widget.inspection?.outline == null
                ? '处理后'
                : '处理后 · ${chapters.length} 章',
          ),
          Expanded(child: rightBody()),
        ],
      ),
    );

    final split = Container(
      decoration: BoxDecoration(
        color: palette.cardRaised,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(7),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          nav,
          Container(width: 1, color: palette.line),
          if (_reviewCollapsed)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    key: const ValueKey('review-completed-collapsed'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.task_alt_rounded, size: 30),
                      const SizedBox(height: 12),
                      Text(
                        _inventoryComplete
                            ? '所有类别已处理，明细已折叠'
                            : '正在读取清理建议 $_inventoryReadCount / ${page.total}…',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '清理决定在导出时生效，原稿未改。点击左侧类别可重新查看或修改。',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      const Text('下一步：书籍信息 → 排版 → 导出'),
                      if (_lastReviewUndo != null) ...[
                        const SizedBox(height: 12),
                        undoButton(),
                      ],
                      if (_inventoryError != null)
                        TextButton(
                          onPressed: _loadCategoryInventory,
                          child: Text(_inventoryError!),
                        ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            Expanded(flex: 5, child: centerPane),
            Container(width: 1, color: palette.line),
            Expanded(flex: 4, child: rightPane),
          ],
        ],
      ),
    );

    return navigation(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_reviewCollapsed) splitBar,
          if (_inventoryError != null && !_reviewCollapsed)
            TextButton(
              onPressed: _loadCategoryInventory,
              child: Text(_inventoryError!),
            ),
          SizedBox(height: compact ? 5 : 7),
          Expanded(child: split),
        ],
      ),
    );
  }

  void _addWord() {
    final word = _word.text.trim();
    if (word.isEmpty) return;
    setState(() {
      if (!_draft.contains(word)) _draft.add(word);
      _wordAnchor = _draft.indexOf(word);
      _word.clear();
      _confirm = false;
    });
  }

  Widget _words() {
    if (_confirm) {
      return _message('更新保护词会重新检查书稿，并清除 $_count 项保留和修订选择。', [
        TextButton(
          onPressed: () => setState(() => _confirm = false),
          child: const Text('返回保护词'),
        ),
        FilledButton(
          onPressed: () => _load(0, applyWords: true),
          child: const Text('确认重新检查'),
        ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '保留含关键词的整行，仅本次复核生效。',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _word,
                onSubmitted: (_) => _addWord(),
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  hintText: '输入要保护的文字',
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: _addWord, child: const Text('添加')),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _draft.isEmpty
              ? const Center(child: Text('还没有保护词'))
              : PagedRows(
                  label: '保护词',
                  anchor: _wordAnchor,
                  count: _draft.length,
                  rowHeight: 46,
                  onAnchorChanged: (i) => setState(() => _wordAnchor = i),
                  itemBuilder: (context, i) => Row(
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 17,
                        color: context.palette.jade,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _draft[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: '移除保护词',
                        onPressed: () => setState(() {
                          _draft.removeAt(i);
                          _wordAnchor = 0;
                        }),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: () {
              _addWord();
              if (_draft.length == _protected.length &&
                  _draft.toSet().containsAll(_protected)) {
                _switchClean(_CleanTab.review);
              } else if (_count > 0) {
                setState(() => _confirm = true);
              } else {
                _load(0, applyWords: true);
              }
            },
            child: const Text('应用保护词'),
          ),
        ),
      ],
    );
  }
}
