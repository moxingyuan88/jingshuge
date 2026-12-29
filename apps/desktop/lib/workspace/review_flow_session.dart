part of 'review_flow.dart';

extension ReviewFlowSession on ReviewFlowState {
  void _onSessionTextChanged() {
    widget.onStateChanged?.call();
  }

  String _sessionCoverPng() {
    if (_coverPng.isEmpty) return '';
    if (identical(_coverPng, _coverSessionSource)) return _coverSessionBase64;
    _coverSessionSource = _coverPng;
    _coverSessionBase64 = base64Encode(_coverPng);
    return _coverSessionBase64;
  }

  /// Snapshot of the whole review workflow for the installer's update resume.
  Map<String, Object?>? exportSession() {
    if (_page == null) return null;
    return <String, Object?>{
      'version': 1,
      'protectedWords': List<String>.of(_protected),
      'keepLines': _keptLines.toList()..sort(),
      'edits': _decisions.map((key, value) => MapEntry('$key', value)),
      'manual': _manual.map((key, value) => MapEntry('$key', value)),
      'splits': [
        for (final split in _splits.values)
          <String, Object?>{
            'line': split.line,
            'chapterIndex': split.chapterIndex,
            'heading': split.heading,
            'replacement': split.replacement,
            'firstUnits': split.firstUnits,
            'secondUnits': split.secondUnits,
          },
      ],
      'largeConfirmed': _largeConfirmed.toList()..sort(),
      'format': _format,
      'title': _title.text,
      'author': _author.text,
      'metadata': <String, Object?>{
        'translator': _translator.text,
        'publisher': _publisher.text,
        'isbn': _isbn.text,
        'language': _language.text,
        'subjects': _subjects.text,
        'description': _description.text,
      },
      'layout': <String, Object?>{
        'fontKey': _fontKey,
        'fontSize': _fontSize,
        'lineHeight': _lineHeight,
        'margin': _margin,
        'indent': _indent,
        'tocPage': _tocPage,
        'customCss': _customCss.text,
        'readerProfile': _readerProfile.id,
        'readerLayout': _readerLayout,
        'mergeLines': _mergeLines,
        'preserveSourceCss': _preserveSourceCss,
        'refreshIdentifier': _refreshIdentifier,
      },
      'outputDirectory': _outputDirectory.text,
      'volumeStarts': _volumeStarts.map(
        (key, value) => MapEntry('$key', value),
      ),
      'coverPng': _sessionCoverPng(),
      'coverStyle': _coverStyle,
      'coverPalette': _coverPalette,
      'cleanTab': _cleanTab.name,
      'reviewCategory': _reviewCategory,
      'selectedLine': _current?.line,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Future<void> _restoreSession(Map<String, dynamic> plan, _Tab showTab) async {
    try {
      if (plan['version'] != 1) throw const FormatException();
      final rawWords = plan['protectedWords'];
      if (rawWords is! List || rawWords.length > 5000) {
        throw const FormatException();
      }
      final words = <String>[];
      for (final word in rawWords) {
        if (word is! String || word.length > 2000) {
          throw const FormatException();
        }
        words.add(word);
      }
      final savedFormat = plan['format'];
      if (savedFormat is! String || !deskExportFormats.contains(savedFormat)) {
        throw const FormatException();
      }
      final title = plan['title'];
      final author = plan['author'];
      if (title is! String ||
          author is! String ||
          title.length > 1000 ||
          author.length > 1000) {
        throw const FormatException();
      }
      final metadata = plan['metadata'];
      final layout = plan['layout'];
      String meta(String key, String fallback) {
        if (metadata is! Map) return fallback;
        final value = metadata[key];
        return value is String && value.length <= 65536 ? value : fallback;
      }

      int layoutInt(String key, int fallback, int min, int max) {
        if (layout is! Map) return fallback;
        final value = layout[key];
        if (value is num && value >= min && value <= max) {
          return value.toInt();
        }
        return fallback;
      }

      Map<int, T> indexed<T>(String field, {int minimum = 1}) {
        final raw = plan[field];
        if (raw is! Map) throw const FormatException();
        final result = <int, T>{};
        for (final entry in raw.entries) {
          if (entry.key is! String) throw const FormatException();
          final n = int.parse(entry.key as String);
          if (n < minimum || n > 0xffffffff || result.containsKey(n)) {
            throw const FormatException();
          }
          if (entry.value is! T) throw const FormatException();
          result[n] = entry.value as T;
        }
        return result;
      }

      final starts = indexed<String>('volumeStarts', minimum: 0);
      final edits = indexed<String>('edits');
      final manual = indexed<String?>('manual');
      final rawKept = plan['keepLines'];
      if (rawKept is! List) throw const FormatException();
      final kept = <int>{};
      for (final item in rawKept) {
        if (item is! int || item < 1 || item > 0xffffffff) {
          throw const FormatException();
        }
        kept.add(item);
      }
      final rawCover = plan['coverPng'];
      if (rawCover is! String || rawCover.length > 24 * 1024 * 1024) {
        throw const FormatException();
      }
      final cover = rawCover.isEmpty ? Uint8List(0) : base64Decode(rawCover);
      if (cover.length > 16 * 1024 * 1024) throw const FormatException();
      if (edits.values.any((v) => v.contains(RegExp(r'[\r\n\x00]'))) ||
          manual.values.whereType<String>().any((v) => !_validBodyEdit(v))) {
        throw const FormatException();
      }
      final occupied = <int>{};
      for (final n in [
        ...kept,
        ...edits.keys,
        ...manual.keys,
        for (final e in manual.entries)
          if (e.value == null) e.key + 1,
      ]) {
        if (n < 1 || n > 0xffffffff || !occupied.add(n)) {
          throw const FormatException();
        }
      }
      final splits = <int, _SplitEntry>{};
      final rawSplits = plan['splits'];
      if (rawSplits is! List) throw const FormatException();
      for (final item in rawSplits) {
        if (item is! Map) throw const FormatException();
        final line = item['line'];
        final chapterIndex = item['chapterIndex'];
        final heading = item['heading'];
        final replacement = item['replacement'];
        final firstUnits = item['firstUnits'];
        final secondUnits = item['secondUnits'];
        if (line is! int ||
            chapterIndex is! int ||
            heading is! String ||
            replacement is! String ||
            line < 1 ||
            line > 0xffffffff ||
            chapterIndex < 0 ||
            heading.trim().isEmpty ||
            heading.contains(RegExp(r'[\r\n\x00]')) ||
            replacement.contains(RegExp(r'[\r\x00]')) ||
            !replacement.contains('\n') ||
            replacement.length > 256 * 1024 ||
            occupied.contains(line)) {
          throw const FormatException();
        }
        splits[line] = _SplitEntry(
          line: line,
          chapterIndex: chapterIndex,
          heading: heading.trim(),
          replacement: replacement,
          firstUnits: firstUnits is int && firstUnits >= 0 ? firstUnits : 0,
          secondUnits: secondUnits is int && secondUnits >= 0 ? secondUnits : 0,
        );
        occupied.add(line);
      }
      final confirmed = <int>{};
      final rawConfirmed = plan['largeConfirmed'];
      if (rawConfirmed is! List) throw const FormatException();
      for (final item in rawConfirmed) {
        if (item is! int || item < 0) throw const FormatException();
        confirmed.add(item);
      }
      final page = await widget.load(
        path: widget.path,
        fingerprint: widget.fingerprint,
        allowlist: [...words, ..._customEntries],
        offset: 0,
      );
      if (!mounted) return;
      if (kept.length + edits.length > page.total) {
        throw const FormatException();
      }
      final layoutFont = layout is Map ? layout['fontKey'] : null;
      final savedOutput = plan['outputDirectory'];
      final savedCategory = plan['reviewCategory'];
      final selectedLine = plan['selectedLine'];
      final cleanTabName = plan['cleanTab'];
      setState(() {
        _protected
          ..clear()
          ..addAll(words);
        _format = savedFormat;
        _title.text = title;
        _author.text = author;
        _translator.text = meta('translator', '');
        _publisher.text = meta('publisher', '');
        _isbn.text = meta('isbn', '');
        _language.text = meta('language', 'zh-CN');
        _subjects.text = meta('subjects', '');
        _description.text = meta('description', '');
        _fontKey =
            layoutFont is String && deskFontPresets.containsKey(layoutFont)
            ? layoutFont
            : widget.preferences.defaultFont;
        _fontSize = layoutInt(
          'fontSize',
          widget.preferences.layoutFontSize,
          60,
          200,
        );
        _lineHeight = layoutInt(
          'lineHeight',
          widget.preferences.layoutLineHeight,
          100,
          300,
        );
        _margin = layoutInt('margin', widget.preferences.layoutMargin, 1, 40);
        _indent = layoutInt('indent', widget.preferences.layoutIndent, 0, 40);
        _tocPage = layout is Map && layout['tocPage'] is bool
            ? layout['tocPage'] as bool
            : widget.preferences.tocPage;
        final css = layout is Map ? layout['customCss'] : null;
        _customCss.text = css is String && css.length <= 65536 ? css : '';
        _readerProfile = ReaderProfile.fromId(
          layout is Map ? layout['readerProfile'] : null,
        );
        final savedReaderLayout = layout is Map ? layout['readerLayout'] : null;
        _readerLayout =
            savedReaderLayout is String &&
                const [
                  'standard',
                  'no-indent',
                  'preserve',
                ].contains(savedReaderLayout)
            ? savedReaderLayout
            : 'standard';
        _mergeLines = layout is Map && layout['mergeLines'] is bool
            ? layout['mergeLines'] as bool
            : false;
        _preserveSourceCss =
            layout is Map && layout['preserveSourceCss'] is bool
            ? layout['preserveSourceCss'] as bool
            : false;
        _refreshIdentifier =
            layout is Map && layout['refreshIdentifier'] is bool
            ? layout['refreshIdentifier'] as bool
            : false;
        _layoutPreset = _matchingLayoutPreset();
        if (savedOutput is String && savedOutput.trim().isNotEmpty) {
          _outputDirectory.text = savedOutput.trim();
        }
        _volumeStarts = starts;
        _keptLines
          ..clear()
          ..addAll(kept);
        _decisions
          ..clear()
          ..addAll(edits);
        _manual
          ..clear()
          ..addAll(manual);
        _splits
          ..clear()
          ..addAll(splits);
        _largeConfirmed
          ..clear()
          ..addAll(confirmed);
        _coverPng = cover;
        _coverSessionSource = null;
        _coverStyle = normalizeDeskCoverStyle(plan['coverStyle']);
        _coverPalette = normalizeDeskCoverPalette(plan['coverPalette']);
        _reviewCategory =
            savedCategory is String &&
                (savedCategory == '全部' ||
                    ReviewFlowState._reviewCategories.contains(savedCategory))
            ? savedCategory
            : '全部';
        final visible = _indicesFor(page, _reviewCategory);
        if (visible.isEmpty) _reviewCategory = _defaultCategory(page);
        final target = selectedLine is int
            ? page.rows.indexWhere((row) => row.line == selectedLine)
            : -1;
        _expandedReviewCategory = null;
        _categoryItemPage = 0;
        _lastReviewUndo = null;
        _lastReviewedUndo = null;
        _reviewedLines.clear();
        _invalidateCategoryInventory();
        _page = page;
        _select(target >= 0 ? target : 0);
        _tab = showTab;
        _cleanTab = cleanTabName == 'large'
            ? _CleanTab.large
            : cleanTabName == 'protect'
            ? _CleanTab.protect
            : cleanTabName == 'manual'
            ? _CleanTab.manual
            : _CleanTab.review;
        _busy = false;
        _error = null;
      });
      widget.onRestoreVolumes?.call(starts);
      if (_tab == _Tab.layout) unawaited(_loadChapterPreview());
      if (_tab == _Tab.cleanup && _cleanTab == _CleanTab.review) {
        final row = _current;
        if (row != null) _recenterReviewWindow(row.line);
      }
    } on Object {
      if (!mounted) return;
      await _load(0, showTab: showTab);
      if (!mounted) return;
      setState(() => _error = '上次的工作流程未能恢复，已重新载入书稿。');
    }
  }
}
