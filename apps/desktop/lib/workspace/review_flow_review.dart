part of 'review_flow.dart';

extension ReviewFlowReview on ReviewFlowState {
  bridge.ReviewRow? get _current =>
      (_page?.rows.isEmpty ?? true) ? null : _page!.rows[_index];

  String _categoryFor(bridge.ReviewRow row) => CleanupReviewCategory.forReason(
    row.reason,
    categoryCode: row.categoryCode,
  );

  CleanupReviewDecision? _reviewDecision(bridge.ReviewRow row) {
    if (_splits.containsKey(row.line) ||
        _manual.containsKey(row.line) ||
        (_manual.containsKey(row.line - 1) && _manual[row.line - 1] == null)) {
      return CleanupReviewDecision.edited;
    }
    if (_keptLines.contains(row.line)) {
      return CleanupReviewDecision.keepOriginal;
    }
    if (_decisions.containsKey(row.line)) {
      return _decisions[row.line] == row.replacement
          ? CleanupReviewDecision.acceptCleanup
          : CleanupReviewDecision.edited;
    }
    return CleanupReviewCategory.defaultDecisionForReason(
      row.reason,
      categoryCode: row.categoryCode,
    );
  }

  bool _willClean(bridge.ReviewRow row) => switch (_reviewDecision(row)) {
    CleanupReviewDecision.acceptCleanup || CleanupReviewDecision.edited => true,
    _ => false,
  };

  CleanupReviewState<bridge.ReviewRow> _cleanupReviewState(
    bridge.ReviewPage page,
  ) => CleanupReviewState(
    items: [
      for (final row in page.rows)
        CleanupReviewItem(
          line: row.line,
          reason: row.reason,
          categoryCode: row.categoryCode,
          value: row,
        ),
    ],
    decisions: {
      for (final row in page.rows)
        if (_reviewDecision(row) != null) row.line: _reviewDecision(row)!,
    },
    defaultDecisionFor: (item) =>
        CleanupReviewCategory.defaultDecisionForReason(
          item.reason,
          categoryCode: item.categoryCode,
        ),
  );

  CleanupReviewState<bridge.ReviewRow> get _inventoryState =>
      _cleanupReviewState(
        bridge.ReviewPage(
          total: _page?.total ?? 0,
          offset: 0,
          rows: _inventoryComplete ? _reviewInventory : _page?.rows ?? const [],
        ),
      );

  void _invalidateCategoryInventory() {
    _inventoryRequest++;
    _inventoryLoading = false;
    _inventoryComplete = false;
    _inventoryAttempted = false;
    _inventoryError = null;
    _inventoryReadCount = 0;
    _reviewInventory = const [];
    _categoryFocusInitialized = false;
    _lastCategoryPending.clear();
  }

  Future<void> _loadCategoryInventory() async {
    if (_inventoryLoading || _page == null) return;
    final request = ++_inventoryRequest;
    final first = _page!;
    final allow = [..._protected, ..._customEntries];
    setState(() {
      _inventoryAttempted = true;
      _inventoryLoading = true;
      _inventoryError = null;
    });
    try {
      final rows = <bridge.ReviewRow>[];
      final seen = <int>{};
      var offset = 0;
      while (true) {
        final page = offset == 0 && first.offset == 0
            ? first
            : await widget.load(
                path: widget.path,
                fingerprint: widget.fingerprint,
                allowlist: allow,
                offset: offset,
              );
        if (!mounted || request != _inventoryRequest) return;
        if (page.rows.isEmpty && offset < page.total) {
          throw StateError('Incomplete category inventory');
        }
        for (final row in page.rows) {
          if (!seen.add(row.line)) {
            throw StateError('Duplicate category inventory page');
          }
          rows.add(row);
        }
        offset += page.rows.length;
        setState(() => _inventoryReadCount = offset);
        if (offset >= page.total) break;
      }
      setState(() {
        _reviewInventory = rows;
        _inventoryComplete = true;
      });
    } on Object catch (_) {
      if (mounted && request == _inventoryRequest) {
        setState(() => _inventoryError = '类别状态尚未完整核对，请重试。');
      }
    } finally {
      if (mounted && request == _inventoryRequest) {
        setState(() => _inventoryLoading = false);
      }
    }
  }

  void _observeCategoryCompletion() {
    if (!_inventoryComplete && !_inventoryAttempted && !_inventoryLoading) {
      _inventoryAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadCategoryInventory());
      });
    }
    if (!_inventoryComplete || _busy || _editing || _categoryFocusScheduled) {
      return;
    }
    final state = _inventoryState;
    final pending = {
      for (final name in CleanupReviewCategory.values)
        name: state.categorySummary(name, complete: true).progress.pending,
    };
    String? revived;
    for (final name in CleanupReviewCategory.values.skip(1)) {
      if (_lastCategoryPending[name] == 0 && pending[name]! > 0) {
        revived = name;
        break;
      }
    }
    final finished =
        !_reviewCollapsed &&
        (_lastCategoryPending[_reviewCategory] ?? 0) > 0 &&
        pending[_reviewCategory] == 0;
    final focus =
        !_categoryFocusInitialized ||
        finished ||
        revived != null ||
        (_reviewCollapsed && state.progress.pending > 0);
    _lastCategoryPending = pending;
    if (!focus) return;
    _categoryFocusScheduled = true;
    final inventoryRequest = _inventoryRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _categoryFocusScheduled = false;
      if (!mounted) return;
      if (_busy ||
          _editing ||
          !_inventoryComplete ||
          inventoryRequest != _inventoryRequest) {
        _categoryFocusInitialized = false;
        return;
      }
      final currentState = _inventoryState;
      final next =
          revived != null &&
              currentState
                      .categorySummary(revived, complete: true)
                      .progress
                      .pending >
                  0
          ? revived
          : currentState.firstPendingCategory;
      setState(() {
        _categoryFocusInitialized = true;
        _reviewCollapsed = next == null;
        _expandedReviewCategory = null;
      });
      if (next == null) return;
      final item = _inventoryState
          .visible(next)
          .firstWhere((item) => _reviewDecision(item.value) == null);
      final index = _reviewInventory.indexWhere((row) => row.line == item.line);
      final offset =
          (index ~/ ReviewFlowState._groupSize) * ReviewFlowState._groupSize;
      if (_page?.offset != offset) await _load(offset, category: next);
      if (!mounted || _page == null) return;
      final selected = _page!.rows.indexWhere((row) => row.line == item.line);
      if (selected < 0) return;
      setState(() {
        _reviewCategory = next;
        _reviewCollapsed = false;
        _expandedReviewCategory = next;
        _select(selected);
      });
      _recenterReviewWindow(item.line);
    });
  }

  Future<void> _openInventoryCategory(
    String category, {
    bool expand = false,
  }) async {
    if (_page == null) return;
    if (_editing) {
      _beforeLeaving(
        () => unawaited(_openInventoryCategory(category, expand: expand)),
      );
      return;
    }

    final currentRows = _indicesFor(_page!, category);
    if (currentRows.isEmpty && _inventoryComplete) {
      final position = _reviewInventory.indexWhere(
        (row) => _categoryFor(row) == category,
      );
      if (position < 0) return;
      await _load(
        (position ~/ ReviewFlowState._groupSize) * ReviewFlowState._groupSize,
        category: category,
      );
      if (!mounted) return;
    }
    _beforeLeaving(() {
      _switchReviewCategory(category);
      setState(() {
        _reviewCollapsed = false;
        _categoryFocusInitialized = true;
        if (expand) _expandedReviewCategory = category;
      });
    });
  }

  Future<bool> _confirmCleanupBeforeExport() async {
    var offset = 0;
    final pending = <bridge.ReviewRow>[];
    final all = <bridge.ReviewRow>[];
    final seen = <int>{};
    int? total;
    while (true) {
      final page = await widget.load(
        path: widget.path,
        fingerprint: widget.fingerprint,
        allowlist: [..._protected, ..._customEntries],
        offset: offset,
      );
      if (!mounted) return false;
      total ??= page.total;
      if (total != page.total ||
          page.offset != offset ||
          (page.rows.isEmpty && offset < page.total)) {
        throw StateError('未完整读取清理建议，导出已停止。');
      }
      for (final row in page.rows) {
        if (!seen.add(row.line)) throw StateError('清理分页重复，导出已停止。');
        all.add(row);
        if (_reviewDecision(row) == null) pending.add(row);
      }
      offset += page.rows.length;
      if (offset >= page.total) break;
    }
    if (offset != total) throw StateError('清理建议数量不一致，请重试。');
    setState(() {
      _reviewInventory = all;
      _inventoryComplete = true;
      _inventoryError = null;
    });
    final large = _pendingLarge;
    if (pending.isEmpty && large.isEmpty) return true;
    setState(() => _waitingExportConfirmation = true);
    final choice = await confirmExportPreflight(
      context,
      pendingCleanup: pending.length,
      pendingLarge: large.length,
    );
    if (!mounted) return false;
    setState(() => _waitingExportConfirmation = false);
    if (choice == ExportPreflightChoice.reviewStructure &&
        widget.onOpenStructureWorkspace != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onOpenStructureWorkspace!();
      });
      return false;
    }
    if (choice == ExportPreflightChoice.reviewCleanup ||
        choice == ExportPreflightChoice.reviewStructure) {
      setState(() {
        _tab = _Tab.cleanup;
        _cleanTab = choice == ExportPreflightChoice.reviewStructure
            ? _CleanTab.large
            : _CleanTab.review;
      });
      if (widget.embedded) widget.onStepChanged?.call(2);
      return false;
    }
    if (choice == null) return false;
    setState(() {
      _captureReviewUndo(pending, '导出前批量确认');
      for (final row in pending) {
        if (choice == ExportPreflightChoice.keepPending) {
          _keepLine(row.line);
        } else {
          _keptLines.remove(row.line);
          _decisions[row.line] = row.replacement;
        }
      }
      _largeConfirmed.addAll(large.map((chapter) => chapter.chapterIndex));
    });
    return true;
  }

  List<int> _indicesFor(bridge.ReviewPage page, String category) => [
    for (final (index, row) in page.rows.indexed)
      if (category == CleanupReviewCategory.all ||
          CleanupReviewCategory.forReason(
                row.reason,
                categoryCode: row.categoryCode,
              ) ==
              category)
        index,
  ];

  String _defaultCategory(bridge.ReviewPage page, {String? prefer}) {
    if (page.rows.isEmpty) return '全部';
    if (prefer != null &&
        prefer != '全部' &&
        page.rows.any((row) => _categoryFor(row) == prefer)) {
      return prefer;
    }
    return _categoryFor(page.rows.first);
  }

  List<bridge.ReviewRow> get _categoryRows => [
    for (final row in _page?.rows ?? const <bridge.ReviewRow>[])
      if (_reviewCategory == '全部' || _categoryFor(row) == _reviewCategory) row,
  ];

  bool get _canPageWindowBack =>
      !_reviewWindowLoading &&
      (_reviewWindowLoadedStart ?? _reviewWindowStart) > 1 &&
      _reviewWindowLines.isNotEmpty;

  bool get _canPageWindowForward {
    if (_reviewWindowLoading || _reviewWindowLines.isEmpty) return false;
    final total = _reviewTotalLines;
    if (total == null) return true;
    final start = _reviewWindowLoadedStart ?? _reviewWindowStart;
    return start + _reviewWindowLines.length - 1 < total;
  }

  Future<void> _loadReviewWindow(
    int start, {
    int count = ReviewFlowState._reviewSpan,
    bool focusIssue = true,
    bool alignEnd = false,
  }) async {
    final total = _reviewTotalLines;
    var target = math.max(1, start);
    if (total != null && total > 0 && target > total) target = total;
    final request = ++_reviewWindowRequest;
    setState(() {
      _reviewWindowStart = target;
      _reviewWindowLoading = true;
      _reviewWindowError = null;
      _reviewWindowLines.clear();
      _reviewWindowLoadedStart = null;
    });
    try {
      final range = await widget.loadLargeLines(
        path: widget.path,
        fingerprint: widget.fingerprint,
        startLine: target,
        count: count,
      );
      if (!mounted || request != _reviewWindowRequest) return;
      final mapped = <int, String>{
        for (var i = 0; i < range.lines.length; i++)
          range.startLine + i: range.lines[i],
      };
      int? inferred;
      if (range.lines.length < count) {
        inferred = range.lines.isEmpty
            ? range.startLine - 1
            : range.startLine + range.lines.length - 1;
      }
      setState(() {
        _reviewWindowStart = range.startLine;
        _reviewWindowLoadedStart = range.startLine;
        _reviewWindowLines
          ..clear()
          ..addAll(mapped);
        if (inferred != null) _reviewTotalLines = inferred;
        _reviewWindowLoading = false;
      });
      if (focusIssue) {
        _scheduleReviewFocusScroll();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              request != _reviewWindowRequest ||
              !_reviewWindowScroll.hasClients) {
            return;
          }
          final position = _reviewWindowScroll.position;
          position.jumpTo(
            alignEnd ? position.maxScrollExtent : position.minScrollExtent,
          );
        });
      }
    } on Object catch (error) {
      if (!mounted || request != _reviewWindowRequest) return;
      setState(() {
        _reviewWindowLoading = false;
        _reviewWindowError = engineFailure(error, '正文窗口暂时无法读取。').message;
      });
    }
  }

  void _scheduleReviewFocusScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _reviewFocusKey.currentContext;
      if (target == null || !_reviewWindowScroll.hasClients) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: .5,
          duration: Duration.zero,
        ),
      );
    });
  }

  void _recenterReviewWindow(int line) {
    final target = math.max(1, line - 4);
    if (!_reviewWindowLoading &&
        _reviewWindowLoadedStart == target &&
        _reviewWindowLines.containsKey(line)) {
      _scheduleReviewFocusScroll();
      return;
    }
    unawaited(_loadReviewWindow(target));
  }

  void _ensureReviewWindow() {
    if (_reviewWindowLoading) return;
    final row = _current;
    if (row == null) {
      if (_reviewWindowLines.isEmpty) {
        unawaited(_loadReviewWindow(_reviewWindowStart));
      }
      return;
    }
    if (_reviewWindowLines.containsKey(row.line)) {
      _scheduleReviewFocusScroll();
      return;
    }
    _recenterReviewWindow(row.line);
  }

  void _pageReviewWindow(int direction) {
    if (_busy ||
        (direction < 0 ? !_canPageWindowBack : !_canPageWindowForward)) {
      return;
    }
    final loaded = _reviewWindowLoadedStart ?? _reviewWindowStart;
    final target = direction > 0
        ? loaded + _reviewWindowLines.length
        : math.max(1, loaded - ReviewFlowState._reviewSpan);
    final count = direction > 0 ? ReviewFlowState._reviewSpan : loaded - target;
    // Reading adjacent source text must never commit/discard the current draft.
    unawaited(
      _loadReviewWindow(
        target,
        count: count,
        focusIssue: false,
        alignEnd: direction < 0,
      ),
    );
  }

  void _scrollReviewSource(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        !_reviewWindowScroll.hasClients ||
        _reviewWindowLoading ||
        _busy) {
      return;
    }
    final position = _reviewWindowScroll.position;
    final backwards = event.scrollDelta.dy < 0;
    final forwards = event.scrollDelta.dy > 0;
    if ((backwards &&
            position.pixels <= position.minScrollExtent + .5 &&
            _canPageWindowBack) ||
        (forwards &&
            position.pixels >= position.maxScrollExtent - .5 &&
            _canPageWindowForward)) {
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (_) => _pageReviewWindow(backwards ? -1 : 1),
      );
    }
  }

  void _jumpReviewLine() {
    final value = int.tryParse(_goLine.text.trim());
    if (value == null || value < 1) return;
    final total = _reviewTotalLines;
    final target = total != null && total > 0
        ? value.clamp(1, total).toInt()
        : value;
    _beforeLeaving(() => unawaited(_loadReviewWindow(target)));
  }

  void _toggleReviewLine(int sourceIndex) {
    final page = _page;
    if (page == null || sourceIndex < 0 || sourceIndex >= page.rows.length) {
      return;
    }
    final row = page.rows[sourceIndex];
    _beforeLeaving(() {
      _captureReviewUndo([row], '决定第 ${row.line} 行');
      setState(() {
        _reviewedLines.add(row.line);
        final clean = _willClean(row);
        if (clean) {
          _keepLine(row.line);
        } else {
          _keptLines.remove(row.line);
          if (CleanupReviewCategory.defaultDecisionForReason(
                row.reason,
                categoryCode: row.categoryCode,
              ) ==
              null) {
            _decisions[row.line] = row.replacement;
          }
        }
        _select(sourceIndex);
      });
      _scheduleReviewFocusScroll();
    });
  }

  void _clearManualAt(int line) {
    _manual.remove(line);
    if (_manual[line - 1] == null) _manual.remove(line - 1);
  }

  /// Keep one row original and drop any conflicting per-line override.
  void _keepLine(int line) {
    _reviewedLines.add(line);
    _keptLines.add(line);
    _decisions.remove(line);
    _clearManualAt(line);
    _splits.remove(line);
  }

  void _captureReviewUndo(List<bridge.ReviewRow> rows, String label) {
    _lastReviewedUndo = Set.of(_reviewedLines);
    _lastReviewUndo = {
      for (final row in rows)
        row.line: _ReviewDecisionSnapshot(
          kept: _keptLines.contains(row.line),
          decision: _decisions[row.line],
          hasManual: _manual.containsKey(row.line),
          manual: _manual[row.line],
          hasPreviousManual: _manual.containsKey(row.line - 1),
          previousManual: _manual[row.line - 1],
          split: _splits[row.line],
        ),
    };
  }

  void _undoLastReviewDecision() {
    final snapshots = _lastReviewUndo;
    if (snapshots == null || snapshots.isEmpty) return;
    _beforeLeaving(() {
      setState(() {
        // Clear the complete touched set first: adjacent snapshot restoration
        // must not erase a manual edit restored by the preceding iteration.
        for (final line in snapshots.keys) {
          _manual.remove(line);
          _manual.remove(line - 1);
        }
        if (_lastReviewedUndo != null) {
          _reviewedLines
            ..clear()
            ..addAll(_lastReviewedUndo!);
        }
        for (final entry in snapshots.entries) {
          final line = entry.key;
          final snapshot = entry.value;
          snapshot.kept ? _keptLines.add(line) : _keptLines.remove(line);
          if (snapshot.decision == null) {
            _decisions.remove(line);
          } else {
            _decisions[line] = snapshot.decision!;
          }
          if (snapshot.hasManual) _manual[line] = snapshot.manual;
          if (snapshot.hasPreviousManual) {
            _manual[line - 1] = snapshot.previousManual;
          }
          if (snapshot.split == null) {
            _splits.remove(line);
          } else {
            _splits[line] = snapshot.split!;
          }
        }
        _lastReviewUndo = null;
        _lastReviewedUndo = null;
        final row = _current;
        if (row != null) {
          _edit.text = _chosen(row);
          _draftLine = null;
        }
      });
    });
  }

  void _setCategoryClean(bool keep) {
    _setReviewRowsClean(_categoryRows, keep);
  }

  void _setReviewRowsClean(List<bridge.ReviewRow> rows, bool keep) {
    final page = _page;
    if (page == null || rows.isEmpty) return;
    final current = _cleanupReviewState(page);
    final target =
        CleanupReviewState<bridge.ReviewRow>(
          items: [
            for (final row in rows)
              CleanupReviewItem(
                line: row.line,
                reason: row.reason,
                categoryCode: row.categoryCode,
                value: row,
              ),
          ],
          decisions: current.decisions,
          defaultDecisionFor: current.defaultDecisionFor,
        ).decideVisible(
          CleanupReviewCategory.all,
          keep
              ? CleanupReviewDecision.keepOriginal
              : CleanupReviewDecision.acceptCleanup,
        );
    _beforeLeaving(() {
      _captureReviewUndo(rows, keep ? '保留本批建议' : '采纳本批清理');
      setState(() {
        for (final item in target.items) {
          final row = item.value;
          _reviewedLines.add(row.line);
          if (target.decisionFor(item) == CleanupReviewDecision.keepOriginal) {
            _keepLine(row.line);
          } else {
            _keptLines.remove(row.line);
            if (CleanupReviewCategory.defaultDecisionForReason(
                  row.reason,
                  categoryCode: row.categoryCode,
                ) ==
                null) {
              _decisions[row.line] = row.replacement;
            } else {
              _decisions.remove(row.line);
            }
            _clearManualAt(row.line);
            _splits.remove(row.line);
          }
        }
        final row = _current;
        if (row != null) {
          _edit.text = _chosen(row);
          _draftLine = null;
        }
      });
    });
  }

  OutlineChapter? _chapterForReviewLine(int line) {
    final outline = widget.inspection?.outline;
    if (outline == null) return null;
    for (final volume in outline.volumes) {
      for (final chapter in volume.chapters) {
        if (line >= chapter.startLine && line <= chapter.endLineInclusive) {
          return chapter;
        }
      }
    }
    return null;
  }

  List<bridge.ReviewRow> _currentChapterRows() {
    final line = _current?.line;
    final page = _page;
    if (line == null || page == null) return const [];
    final chapter = _chapterForReviewLine(line);
    if (chapter == null) return const [];
    return [
      for (final row in page.rows)
        if (row.line >= chapter.startLine &&
            row.line <= chapter.endLineInclusive)
          row,
    ];
  }

  void _acceptCurrentChapter() {
    final line = _current?.line;
    final chapter = line == null ? null : _chapterForReviewLine(line);
    if (chapter == null) return;
    _acceptReviewBatch(CleanupReviewCategory.all, chapter: chapter);
  }

  void _acceptReviewBatch(String category, {OutlineChapter? chapter}) {
    if (_busy || _inventoryLoading) return;
    _beforeLeaving(
      () => unawaited(_applyReviewBatch(category, chapter: chapter)),
    );
  }

  Future<void> _applyReviewBatch(
    String category, {
    OutlineChapter? chapter,
  }) async {
    if (!_inventoryComplete) await _loadCategoryInventory();
    if (!mounted || !_inventoryComplete) return;
    _beforeLeaving(() {
      final rows = _inventoryState
          .cleanupCandidates(category)
          .where(
            (item) =>
                chapter == null ||
                (item.line >= chapter.startLine &&
                    item.line <= chapter.endLineInclusive),
          )
          .map((item) => item.value)
          .toList();
      _setReviewRowsClean(rows, false);
    });
  }

  void _switchReviewCategory(String category) {
    if (category == _reviewCategory || _page == null) return;
    final visible = _indicesFor(_page!, category);
    if (visible.isEmpty) return;
    _beforeLeaving(() {
      setState(() {
        _reviewCategory = category;
        if (_expandedReviewCategory != category) {
          _expandedReviewCategory = null;
          _categoryItemPage = 0;
        }
        _select(visible.first);
      });
      final row = _current;
      if (row != null) _recenterReviewWindow(row.line);
    });
  }

  void _toggleReviewCategory(String category) {
    final page = _page;
    if (page == null) return;
    if (!page.rows.any((row) => _categoryFor(row) == category)) return;
    setState(() {
      if (_expandedReviewCategory == category) {
        _expandedReviewCategory = null;
      } else {
        _expandedReviewCategory = category;
        _categoryItemPage = 0;
      }
    });
  }

  void _setCategoryItemPage(String category, int page) {
    if (_expandedReviewCategory != category) return;
    setState(() => _categoryItemPage = math.max(0, page));
  }

  void _goToCategoryRow(String category, bridge.ReviewRow target) {
    final page = _page;
    if (page == null) return;
    final index = page.rows.indexWhere((row) => row.line == target.line);
    if (index < 0) {
      if (!_inventoryComplete || _busy) return;
      final position = _reviewInventory.indexWhere(
        (row) => row.line == target.line,
      );
      if (position < 0) return;
      final offset =
          (position ~/ ReviewFlowState._groupSize) * ReviewFlowState._groupSize;
      _beforeLeaving(
        () => unawaited(
          _load(
            offset,
            category: category,
            selectedLine: target.line,
            preserveCategoryPanel: true,
          ),
        ),
      );
      return;
    }
    if (index == _index && _reviewCategory == category) {
      _recenterReviewWindow(target.line);
      return;
    }
    _beforeLeaving(() {
      setState(() {
        _reviewCategory = category;
        _select(index);
      });
      _recenterReviewWindow(target.line);
    });
  }

  void _stepReview(int direction) {
    if (_busy || !_inventoryComplete || _reviewCollapsed) return;
    final cursor = _inventoryState.positionIn(
      _reviewCategory,
      line: _current?.line,
    );
    final target = direction < 0 ? cursor.previous : cursor.next;
    if (target == null) return;
    _goToCategoryRow(_reviewCategory, target.value);
  }

  Future<void> _loadLargeChapterPreview(_LargeChapter chapter) async {
    if (_largeBodyLoading.contains(chapter.chapterIndex) ||
        _largeBodyPreview.containsKey(chapter.chapterIndex)) {
      return;
    }
    setState(() => _largeBodyLoading.add(chapter.chapterIndex));
    try {
      final count = (chapter.endLineInclusive - chapter.startLine + 1).clamp(
        1,
        48,
      );
      final range = await widget.loadLargeLines(
        path: widget.path,
        fingerprint: widget.fingerprint,
        startLine: chapter.startLine,
        count: count,
      );
      if (!mounted) return;
      setState(
        () => _largeBodyPreview[chapter.chapterIndex] = range.lines.join('\n'),
      );
    } on Object {
      if (mounted) {
        setState(() => _largeBodyPreview[chapter.chapterIndex] = '正文预览暂时无法读取。');
      }
    } finally {
      if (mounted) {
        setState(() => _largeBodyLoading.remove(chapter.chapterIndex));
      }
    }
  }

  bool get _editing {
    final row = _current;
    return row != null && _draftLine == row.line;
  }

  String _chosen(bridge.ReviewRow row) =>
      !_willClean(row) ? row.original : _decisions[row.line] ?? row.replacement;

  Future<void> _previewLine() async {
    if (_line.text.trim().isEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.edit_note_rounded),
          title: const Text('按原稿行号修订'),
          content: TextField(
            key: const ValueKey('body-line'),
            controller: _line,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '原稿行号（从 1 开始）',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => Navigator.pop(dialogContext, true),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('预览原文'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    final line = int.tryParse(_line.text.trim());
    if (line == null || line < 1 || line > 0xffffffff) {
      setState(() => _error = '请输入从 1 开始的原稿行号。');
      return;
    }
    final hasManual = _manual.containsKey(line);
    final conflict =
        _splits.containsKey(line) ||
        (_manual.containsKey(line - 1) && _manual[line - 1] == null);
    if (conflict) {
      setState(() => _error = '第 $line 行已有保留、采纳或切分，请先撤销对应的行操作。');
      return;
    }
    setState(() => _previewingLine = true);
    try {
      final body = await widget.preview(
        path: widget.path,
        fingerprint: widget.fingerprint,
        allowlist: List.of(_protected),
        line: line,
      );
      if (!mounted) return;
      final nextLine = line + 1;
      final nextFree =
          !_keptLines.contains(nextLine) &&
          !_decisions.containsKey(nextLine) &&
          !_manual.containsKey(nextLine) &&
          !_splits.containsKey(nextLine);
      final result = await showDialog<({String? replacement, bool remove})>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _LineDialog(
          line: line,
          original: body.original,
          next: nextFree ? body.next : null,
          canRemove: hasManual,
          initialReplacement: hasManual ? _manual[line] : _decisions[line],
        ),
      );
      if (mounted && result != null) {
        setState(() {
          if (result.remove) {
            _manual.remove(line);
          } else {
            _keptLines.remove(line);
            _decisions.remove(line);
            _manual[line] = result.replacement;
          }
          _line.clear();
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _notice(error));
    } finally {
      if (mounted) setState(() => _previewingLine = false);
    }
  }

  void _accept(bridge.ReviewRow row) {
    _captureReviewUndo([row], '修改本条决定');
    _reviewedLines.add(row.line);
    _keptLines.remove(row.line);
    _clearManualAt(row.line);
    _splits.remove(row.line);
    if (_edit.text == row.replacement &&
        CleanupReviewCategory.defaultDecisionForReason(
              row.reason,
              categoryCode: row.categoryCode,
            ) !=
            null) {
      _decisions.remove(row.line);
    } else {
      _decisions[row.line] = _edit.text;
    }
    _draftLine = null;
  }

  // Leaving a row must not discard an unconfirmed replacement, or silently
  // substitute a proposed deletion for a hand-edited line during bulk approval.
  void _beforeLeaving(VoidCallback action) {
    if (_editing) {
      setState(() => _pendingNavigation = action);
    } else {
      action();
    }
  }

  void _resolveEdit({required bool accept}) {
    final action = _pendingNavigation!;
    final row = _current!;
    setState(() {
      if (accept) _accept(row);
      _edit.text = _chosen(row);
      _draftLine = null;
      _pendingNavigation = null;
    });
    action();
  }

  void _select(int i) {
    final rows = _page?.rows ?? const <bridge.ReviewRow>[];
    _index = rows.isEmpty ? 0 : i.clamp(0, rows.length - 1);
    final row = _current;
    _edit.text = row == null ? '' : _chosen(row);
    _draftLine = null;
    _reviewFocusLine = row?.line ?? 0;
  }

  void _notice(Object e) {
    _error = engineFailure(e, '操作未完成，请检查文件权限和书稿格式。').message;
  }

  Future<void> _load(
    int offset, {
    _Tab? showTab,
    bool applyWords = false,
    bool last = false,
    String? category,
    int? selectedLine,
    bool preserveCategoryPanel = false,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
      _confirm = false;
      _saved = null;
    });
    try {
      final result = await widget.load(
        path: widget.path,
        fingerprint: widget.fingerprint,
        allowlist: [...(applyWords ? _draft : _protected), ..._customEntries],
        offset: offset,
      );
      if (!mounted) return;
      setState(() {
        if (applyWords) {
          _invalidateCategoryInventory();
          _lastReviewUndo = null;
          _lastReviewedUndo = null;
          _reviewedLines.clear();
          _protected
            ..clear()
            ..addAll(_draft);
          _decisions.clear();
          _keptLines.clear();
          _manual.clear();
          _splits.clear();
        }
        _page = result;
        _draftLine = null;
        if (!preserveCategoryPanel) {
          _expandedReviewCategory = null;
          _categoryItemPage = 0;
        }
        if (result.rows.isEmpty) {
          _reviewCategory = '全部';
          _select(0);
        } else if (last && category == null) {
          final index = result.rows.length - 1;
          _reviewCategory = _categoryFor(result.rows[index]);
          _select(index);
        } else {
          final targetCategory = _defaultCategory(result, prefer: category);
          final indices = _indicesFor(result, targetCategory);
          _reviewCategory = targetCategory;
          final selected = result.rows.indexWhere(
            (row) => row.line == selectedLine,
          );
          _select(
            selected >= 0 ? selected : (last ? indices.last : indices.first),
          );
        }
        if (showTab != null) {
          _tab = showTab;
        } else if (_tab != _Tab.save) {
          _tab = _Tab.cleanup;
          _cleanTab = _CleanTab.review;
        }
        if (applyWords) _cleanTab = _CleanTab.review;
      });
      if (_tab == _Tab.cleanup && _cleanTab == _CleanTab.review) {
        final row = _current;
        if (row != null) _recenterReviewWindow(row.line);
      }
    } on Object catch (e) {
      if (mounted) setState(() => _notice(e));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_openStructureAfterLoad && _error == null) openStructureCheck();
      }
    }
  }
}
