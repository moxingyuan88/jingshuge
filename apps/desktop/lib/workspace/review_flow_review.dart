part of 'review_flow.dart';

extension ReviewFlowReview on ReviewFlowState {
  bridge.ReviewRow? get _current =>
      (_page?.rows.isEmpty ?? true) ? null : _page!.rows[_index];

  String _categoryFor(bridge.ReviewRow row) {
    final reason = row.reason;
    if (reason.contains('分隔线')) return '分隔线';
    if (reason.contains('网址') ||
        reason.contains('站点') ||
        reason.contains('阅读站名') ||
        reason == '行首站名') {
      return '章尾与网址';
    }
    if (reason.contains('广告') ||
        reason.contains('推广') ||
        reason.contains('水印') ||
        reason.contains('推广账号')) {
      return '广告类';
    }
    return '其他';
  }

  List<int> _indicesFor(bridge.ReviewPage page, String category) => [
    for (final (index, row) in page.rows.indexed)
      if (category == '全部' || _categoryFor(row) == category) index,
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

  List<int> get _reviewIndices {
    final page = _page;
    if (page == null) return const <int>[];
    return _indicesFor(page, _reviewCategory);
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
    if (_reviewWindowLines.length < ReviewFlowState._reviewSpan) return false;
    final total = _reviewTotalLines;
    if (total == null) return true;
    final start = _reviewWindowLoadedStart ?? _reviewWindowStart;
    return start + _reviewWindowLines.length - 1 < total;
  }

  Future<void> _loadReviewWindow(int start) async {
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
        count: ReviewFlowState._reviewSpan,
      );
      if (!mounted || request != _reviewWindowRequest) return;
      final mapped = <int, String>{
        for (var i = 0; i < range.lines.length; i++)
          range.startLine + i: range.lines[i],
      };
      int? inferred;
      if (range.lines.length < ReviewFlowState._reviewSpan) {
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
      _scheduleReviewFocusScroll();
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
          alignment: .3,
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
    if (direction < 0 ? !_canPageWindowBack : !_canPageWindowForward) return;
    final loaded = _reviewWindowLoadedStart ?? _reviewWindowStart;
    var target = loaded + direction * ReviewFlowState._reviewSpan;
    if (direction > 0) {
      final total = _reviewTotalLines;
      if (total != null && total >= ReviewFlowState._reviewSpan) {
        target = math.min(total - ReviewFlowState._reviewSpan + 1, target);
      }
      if (target <= loaded) target = loaded + ReviewFlowState._reviewSpan;
    } else {
      target = math.max(1, target);
    }
    _beforeLeaving(() => unawaited(_loadReviewWindow(target)));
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
      setState(() {
        final clean = !_keptLines.contains(row.line);
        if (clean) {
          _keepLine(row.line);
        } else {
          _keptLines.remove(row.line);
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
    _keptLines.add(line);
    _decisions.remove(line);
    _clearManualAt(line);
    _splits.remove(line);
  }

  void _setCategoryClean(bool keep) {
    final rows = _categoryRows;
    if (rows.isEmpty) return;
    _beforeLeaving(() {
      setState(() {
        for (final row in rows) {
          if (keep) {
            _keepLine(row.line);
          } else {
            _keptLines.remove(row.line);
            _decisions.remove(row.line);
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
    if (index < 0) return;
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

  void _goToReviewRow(int index, {bool recenter = true}) {
    if (index == _index && !recenter) return;
    _beforeLeaving(() {
      setState(() => _select(index));
      final row = _current;
      if (row == null) return;
      if (recenter) {
        _recenterReviewWindow(row.line);
      } else {
        _scheduleReviewFocusScroll();
      }
    });
  }

  void _stepReview(int direction) {
    final page = _page;
    if (page == null || page.rows.isEmpty) return;
    final visible = _reviewIndices;
    if (visible.isEmpty) return;
    final currentPosition = visible.indexOf(_index);
    if (currentPosition >= 0) {
      final next = currentPosition + direction;
      if (next >= 0 && next < visible.length) {
        _goToReviewRow(visible[next]);
        return;
      }
    }
    final grouped = page.total > ReviewFlowState._groupSize;
    final nextOffset = page.offset + direction * ReviewFlowState._groupSize;
    if (grouped && nextOffset >= 0 && nextOffset < page.total) {
      _beforeLeaving(
        () => _load(nextOffset, last: direction < 0, category: _reviewCategory),
      );
      return;
    }
    final wrap = direction > 0 ? visible.first : visible.last;
    _goToReviewRow(wrap);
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

  String _chosen(bridge.ReviewRow row) => _keptLines.contains(row.line)
      ? row.original
      : _decisions[row.line] ?? row.replacement;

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
        _keptLines.contains(line) ||
        _decisions.containsKey(line) ||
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
          initialReplacement: hasManual ? _manual[line] : null,
        ),
      );
      if (mounted && result != null) {
        setState(() {
          if (result.remove) {
            _manual.remove(line);
          } else {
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
    _keptLines.remove(row.line);
    _clearManualAt(row.line);
    _splits.remove(row.line);
    if (_edit.text == row.replacement) {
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
        _expandedReviewCategory = null;
        _categoryItemPage = 0;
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
          _select(last ? indices.last : indices.first);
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
      if (mounted) setState(() => _busy = false);
    }
  }
}
