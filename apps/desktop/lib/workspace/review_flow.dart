import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api.dart' as bridge;
import 'book_inspection.dart';
import 'cover_art.dart';
import 'desk_chrome.dart';
import 'desk_theme.dart';
import 'paged_rows.dart';
import 'desktop_data.dart';

/// Expired decisions are deliberately scoped to one open review, never a path.
Future<void> showReviewFlow(
  BuildContext context,
  String path,
  String fingerprint,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => ReviewFlow(path: path, fingerprint: fingerprint),
);

typedef ReviewLoader = Future<bridge.ReviewPage> Function({
  required String path,
  required String fingerprint,
  required List<String> allowlist,
  required int offset,
});
typedef BookWriter = Future<bridge.ExportReceipt> Function({
  required String path,
  required String fingerprint,
  required String output,
  required String title,
  required List<String> allowlist,
  required List<bridge.ReviewEdit> edits,
  required List<bridge.ReviewEdit> manualEdits,
  required List<int> joins,
  DesktopExportPlan? plan,
});

typedef LargeLineLoader = Future<bridge.BodyRange> Function({
  required String path,
  required String fingerprint,
  required int startLine,
  required int count,
});
typedef SplitPlanLoader = Future<bridge.SplitPlan> Function({
  required String path,
  required String fingerprint,
  required List<String> allowlist,
  required int chapterIndex,
});
typedef SplitPreviewer = Future<bridge.SplitPreview> Function({
  required String path,
  required String fingerprint,
  required List<String> allowlist,
  required int chapterIndex,
  required int line,
  required String heading,
});

class DesktopExportPlan {
  const DesktopExportPlan({
    this.keepLines = const [],
    this.author = '',
    this.coverPng = const [],
    this.volumeStarts = const [],
    this.metadata,
    this.layout,
  });
  final List<int> keepLines;
  final String author;
  final List<int> coverPng;
  final List<({int chapterIndex, String name})> volumeStarts;
  final bridge.BookMetadata? metadata;
  final bridge.LayoutPlan? layout;
}

class ReviewFlow extends StatefulWidget {
  const ReviewFlow({
    super.key,
    required this.path,
    required this.fingerprint,
    this.inspection,
    this.initialTitle,
    this.initialAuthor,
    this.preferences = const DesktopPreferences(),
    this.store,
    this.onRestoreVolumes,
    this.volumeStarts = const {},
    this.volumeCount,
    this.chapterCount,
    this.load = bridge.reviewBook,
    this.preview = bridge.previewBodyLine,
    this.loadLargeLines = bridge.previewLargeLines,
    this.loadSplitPlan = bridge.largeChapterSplitPlan,
    this.previewSplit = bridge.previewChapterSplit,
    this.write,
    this.startOnExport = false,
    this.initialTabIndex = 0,
    this.initialSession,
    this.onStateChanged,
    this.onStepChanged,
    this.onExportComplete,
    this.onExportLocation,
  });

  final String path;
  final String fingerprint;
  final BookInspection? inspection;
  final String? initialTitle;
  final String? initialAuthor;
  final DesktopPreferences preferences;
  final DesktopStore? store;
  final ValueChanged<Map<int, String>>? onRestoreVolumes;
  final Map<int, String> volumeStarts;
  final int? volumeCount;
  final int? chapterCount;
  final ReviewLoader load;
  final Future<bridge.BodyLine> Function({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int line,
  })
  preview;
  final LargeLineLoader loadLargeLines;
  final SplitPlanLoader loadSplitPlan;
  final SplitPreviewer previewSplit;
  final BookWriter? write;
  final bool startOnExport;
  final int initialTabIndex;
  final Map<String, dynamic>? initialSession;
  final VoidCallback? onStateChanged;
  bool get embedded => onStepChanged != null;
  final ValueChanged<int>? onStepChanged;
  final ValueChanged<String>? onExportComplete;
  final ValueChanged<String>? onExportLocation;

  @override
  State<ReviewFlow> createState() => ReviewFlowState();
}

enum _Tab { cleanup, info, layout, save }

enum _CleanTab { review, large, protect }

const _layoutPresets =
    <String, ({int fontSize, int lineHeight, int margin, int indent})>{
      '标准': (fontSize: 100, lineHeight: 180, margin: 11, indent: 20),
      '舒朗': (fontSize: 105, lineHeight: 165, margin: 13, indent: 20),
      '紧凑': (fontSize: 100, lineHeight: 150, margin: 8, indent: 20),
    };

const _largeChapterThreshold = 20000;

String _formatCount(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

class _LargeChapter {
  const _LargeChapter({
    required this.chapterIndex,
    required this.volumeIndex,
    required this.chapterOrdinal,
    required this.chapter,
  });
  final int chapterIndex;
  final int volumeIndex;
  final int chapterOrdinal;
  final OutlineChapter chapter;

  int get units => chapter.effectiveBodyUnits;
  int get startLine => chapter.startLine;
  int get endLineInclusive => chapter.endLineInclusive;
  String get title => chapter.title.trim();
  String get displayTitle => title.isEmpty ? '第 ${chapterIndex + 1} 章' : title;
  String get position => '卷 ${volumeIndex + 1} · 第 ${chapterOrdinal + 1} 章';
  String get mode => chapter.oversizedMode.trim();
  String get reason => chapter.oversizedReason.trim();
  bool get keepRecommended => mode == 'keep' || mode == 'both';
  String get modeLabel => switch (mode) {
    'keep' => '建议确认保留',
    'both' => '可切，建议保留',
    'suggest' => '建议切分',
    _ => '',
  };
}

class _SplitEntry {
  const _SplitEntry({
    required this.line,
    required this.chapterIndex,
    required this.heading,
    required this.replacement,
    this.firstUnits = 0,
    this.secondUnits = 0,
    this.natural = false,
  });
  final int line;
  final int chapterIndex;
  final String heading;
  final String replacement;
  final int firstUnits;
  final int secondUnits;
  final bool natural;
}

List<_LargeChapter> _largeChaptersFrom(BookInspection? inspection) {
  final outline = inspection?.outline;
  if (outline == null) return const [];
  final result = <_LargeChapter>[];
  var global = 0;
  for (var v = 0; v < outline.volumes.length; v++) {
    final volume = outline.volumes[v];
    for (var c = 0; c < volume.chapters.length; c++) {
      final chapter = volume.chapters[c];
      if (chapter.effectiveBodyUnits > _largeChapterThreshold) {
        result.add(
          _LargeChapter(
            chapterIndex: global,
            volumeIndex: v,
            chapterOrdinal: c,
            chapter: chapter,
          ),
        );
      }
      global++;
    }
  }
  return result;
}

String _defaultSplitHeading(OutlineChapter chapter, int chapterIndex) {
  final title = chapter.title.trim();
  final base = title.isEmpty ? '续章' : title;
  final number = chapter.number;
  if (number != null) return '第$number章 $base（续）';
  if (RegExp(
    r'^(?:楔\s*子|序\s*章|序\s*幕|序\s*言|引\s*子|前\s*言|自\s*序|代\s*序|译者序|编者序|后\s*记|尾\s*声|终\s*章|最\s*终\s*章|收官章|大\s*结\s*局|卷首诗|番外|附录|完本感言|作者的话|内容简介|跋|序)',
  ).hasMatch(title)) {
    return '$base（续）';
  }
  return '第${chapterIndex + 1}章 $base（续）';
}

class _PreviewChapter {
  const _PreviewChapter({
    required this.title,
    required this.volume,
    required this.paragraphs,
  });

  final String title;
  final String volume;
  final List<String> paragraphs;
}

class _ReviewStepIntent extends Intent {
  const _ReviewStepIntent(this.direction);
  final int direction;
}

class ReviewFlowState extends State<ReviewFlow> {
  static const _groupSize = 128;
  late final String _name = widget.path
      .split(RegExp(r'[/\\]'))
      .last
      .replaceFirst(RegExp(r'\.[^.]+$'), '');
  late final _title = TextEditingController(
    text: widget.initialTitle?.trim().isNotEmpty == true
        ? widget.initialTitle!.trim()
        : _name,
  );
  late final _author = TextEditingController(text: widget.initialAuthor ?? '');
  late final _translator = TextEditingController();
  late final _publisher = TextEditingController();
  late final _isbn = TextEditingController();
  late final _language = TextEditingController(text: 'zh-CN');
  late final _subjects = TextEditingController();
  late final _description = TextEditingController();
  late final _customCss = TextEditingController();
  late final _outputDirectory = TextEditingController(
    text: widget.preferences.effectiveOutputDirectory,
  );
  final _keptLines = <int>{};
  Uint8List _coverPng = Uint8List(0);
  final _word = TextEditingController();
  final _line = TextEditingController();
  final _edit = TextEditingController();
  final _decisions = <int, String>{};
  final _manual = <int, String?>{};
  final _splits = <int, _SplitEntry>{};
  final _largeConfirmed = <int>{};
  late List<_LargeChapter> _large;
  int get _count =>
      _decisions.length + _manual.length + _keptLines.length + _splits.length;
  int get _automatic =>
      (_page?.total ?? 0) - _keptLines.length - _decisions.length;
  final _protected = <String>[];
  final _draft = <String>[];
  late final List<String> _customEntries;
  int _wordAnchor = 0;
  _Tab _tab = _Tab.cleanup;
  _CleanTab _cleanTab = _CleanTab.review;
  late String _fontKey = widget.preferences.defaultFont;
  late int _fontSize = widget.preferences.layoutFontSize;
  late int _lineHeight = widget.preferences.layoutLineHeight;
  late int _margin = widget.preferences.layoutMargin;
  late int _indent = widget.preferences.layoutIndent;
  late bool _tocPage = widget.preferences.tocPage;
  String _readerLayout = 'standard';
  bool _mergeLines = false;
  bool _refreshIdentifier = false;
  String _layoutPreset = '自定义';
  late String _coverStyle = normalizeDeskCoverStyle(
    widget.preferences.coverStyle,
  );
  late String _coverPalette = normalizeDeskCoverPalette(
    widget.preferences.coverPalette,
  );
  bool _customCssOpen = false;
  bridge.ReviewPage? _page;
  int _index = 0;
  static const _reviewSpan = 200;
  static const _reviewCategories = ['广告类', '分隔线', '章尾与网址', '其他'];
  static final _illustrationPattern = RegExp(r'^\uE100[0-9]+\uE101$');
  String _reviewCategory = '全部';
  String? _expandedReviewCategory;
  static const _categoryItemPageSize = 4;
  int _categoryItemPage = 0;
  final _goLine = TextEditingController();
  final _reviewWindowScroll = ScrollController();
  final _reviewOutputScroll = ScrollController();
  final _reviewFocusKey = GlobalKey();
  bool _reviewWindowLoading = false;
  int _reviewWindowRequest = 0;
  int _reviewWindowStart = 1;
  int? _reviewWindowLoadedStart;
  final Map<int, String> _reviewWindowLines = <int, String>{};
  int? _reviewTotalLines;
  String? _reviewWindowError;
  int _reviewFocusLine = 0;
  final Map<int, String> _largeBodyPreview = <int, String>{};
  final Set<int> _largeBodyLoading = <int>{};
  bool _busy = true;
  bool _previewingLine = false;
  bool _saving = false;
  bridge.ExportTask? _task;
  Timer? _timer;
  String _stage = '';
  bool _stopping = false;
  String _chapterPreview = '';
  bool _chapterPreviewLoading = false;
  int _chapterPreviewRequest = 0;
  late String _format = normalizeDeskFormat(widget.preferences.defaultFormat);
  String? _error;
  String? _saved;
  bool _confirm = false;
  bool _confirmExit = false;
  VoidCallback? _pendingNavigation;
  Uint8List? _coverSessionSource;
  String _coverSessionBase64 = '';

  @override
  void initState() {
    super.initState();
    final inspectedLines = widget.inspection?.lineCount ?? 0;
    _reviewTotalLines = inspectedLines > 0 ? inspectedLines : null;
    _protected.addAll(widget.preferences.protectedWords);
    _draft.addAll(widget.preferences.protectedWords);
    _customEntries = List.unmodifiable(widget.preferences.customCleanupEntries);
    _layoutPreset = _matchingLayoutPreset();
    _large = _largeChaptersFrom(widget.inspection);
    final showTab = widget.startOnExport
        ? _Tab.save
        : _Tab.values[widget.initialTabIndex.clamp(0, 3).toInt()];
    _tab = showTab;
    for (final controller in <TextEditingController>[
      _title,
      _author,
      _translator,
      _publisher,
      _isbn,
      _language,
      _subjects,
      _description,
      _customCss,
      _outputDirectory,
    ]) {
      controller.addListener(_onSessionTextChanged);
    }
    final restored = widget.initialSession;
    if (restored != null) {
      unawaited(_restoreSession(restored, showTab));
    } else {
      _load(0, showTab: showTab);
      if (showTab == _Tab.layout) unawaited(_loadChapterPreview());
    }
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    widget.onStateChanged?.call();
  }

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
        'readerLayout': _readerLayout,
        'mergeLines': _mergeLines,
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

  Future<void> _restoreSession(
    Map<String, dynamic> plan,
    _Tab showTab,
  ) async {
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
      if (rawCover is! String) throw const FormatException();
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
          secondUnits: secondUnits is int && secondUnits >= 0
              ? secondUnits
              : 0,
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
        _margin = layoutInt(
          'margin',
          widget.preferences.layoutMargin,
          1,
          40,
        );
        _indent = layoutInt(
          'indent',
          widget.preferences.layoutIndent,
          0,
          40,
        );
        _tocPage = layout is Map && layout['tocPage'] is bool
            ? layout['tocPage'] as bool
            : widget.preferences.tocPage;
        final css = layout is Map ? layout['customCss'] : null;
        _customCss.text = css is String && css.length <= 65536 ? css : '';
        final savedReaderLayout = layout is Map ? layout['readerLayout'] : null;
        _readerLayout =
            savedReaderLayout is String &&
                const ['standard', 'no-indent', 'preserve'].contains(
                  savedReaderLayout,
                )
            ? savedReaderLayout
            : 'standard';
        _mergeLines = layout is Map && layout['mergeLines'] is bool
            ? layout['mergeLines'] as bool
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
                    _reviewCategories.contains(savedCategory))
            ? savedCategory
            : '全部';
        final visible = _indicesFor(page, _reviewCategory);
        if (visible.isEmpty) _reviewCategory = _defaultCategory(page);
        final target = selectedLine is int
            ? page.rows.indexWhere((row) => row.line == selectedLine)
            : -1;
        _expandedReviewCategory = null;
        _categoryItemPage = 0;
        _page = page;
        _select(target >= 0 ? target : 0);
        _tab = showTab;
        _cleanTab = cleanTabName == 'large'
            ? _CleanTab.large
            : cleanTabName == 'protect'
            ? _CleanTab.protect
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

  @override
  void didUpdateWidget(covariant ReviewFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousDefault = oldWidget.preferences.effectiveOutputDirectory;
    final nextDefault = widget.preferences.effectiveOutputDirectory;
    if (previousDefault != nextDefault &&
        _outputDirectory.text.trim() == previousDefault) {
      _outputDirectory.text = nextDefault;
    }
    if (!identical(oldWidget.inspection, widget.inspection)) {
      final inspectedLines = widget.inspection?.lineCount ?? 0;
      _reviewTotalLines = inspectedLines > 0 ? inspectedLines : null;
      _large = _largeChaptersFrom(widget.inspection);
      _largeConfirmed.retainWhere(
        (index) => _large.any((chapter) => chapter.chapterIndex == index),
      );
      _splits.removeWhere(
        (_, split) => !_large.any(
          (chapter) => chapter.chapterIndex == split.chapterIndex,
        ),
      );
    }
  }

  bool get saving => _saving;
  bool get busy => _busy;
  bool get exported => _saved != null;
  bool get _formatted => _format != 'txt';
  bool get hasUnconfirmedEdit => _editing;
  bool get hasPendingDecision => _pendingNavigation != null;
  bool get hasUnsaved => unsaved;
  void exportNow() {
    if (_tab == _Tab.save && !_busy && _saved == null) unawaited(_save());
  }

  Future<bool> confirmLargeBeforeNext() async {
    final pending = _pendingLarge;
    if (pending.isEmpty) return true;
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: context.palette.warning,
          size: 34,
        ),
        title: Text('还有 ${pending.length} 个超大章节未检查'),
        content: const Text(
          '建议先在「超大章」中查看正文，选择人工切分或确认保留原文。你也可以继续填写书籍信息，导出前仍需再次确认。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('先去检查'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('继续下一步'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (choice != true) {
      setState(() {
        _tab = _Tab.cleanup;
        _cleanTab = _CleanTab.large;
      });
      widget.onStepChanged?.call(2);
      return false;
    }
    return true;
  }

  void selectWorkflowStep(int step) {
    if (_busy || step < 0 || step > 5) return;
    _beforeLeaving(() {
      if (step < 2) {
        widget.onStepChanged?.call(step);
      } else {
        final target = _Tab.values[step - 2];
        if (target == _Tab.cleanup) _cleanTab = _CleanTab.review;
        _switch(target);
      }
    });
  }

  void updateVolumeStarts(Map<int, String> starts) {
    if (!mounted) return;
    setState(() => _volumeStarts = Map.of(starts));
  }

  late Map<int, String> _volumeStarts = Map.of(widget.volumeStarts);

  bool get unsaved =>
      _saved == null &&
      (_editing ||
          _count > 0 ||
          _protected.isNotEmpty ||
          _coverPng.isNotEmpty ||
          _translator.text.isNotEmpty ||
          _publisher.text.isNotEmpty ||
          _isbn.text.isNotEmpty ||
          _subjects.text.isNotEmpty ||
          _description.text.isNotEmpty ||
          _language.text != 'zh-CN' ||
          _customCss.text.isNotEmpty ||
          _fontKey != widget.preferences.defaultFont ||
          _fontSize != widget.preferences.layoutFontSize ||
          _lineHeight != widget.preferences.layoutLineHeight ||
          _margin != widget.preferences.layoutMargin ||
          _indent != widget.preferences.layoutIndent ||
          _tocPage != widget.preferences.tocPage ||
          _author.text != (widget.initialAuthor ?? '') ||
          _title.text !=
              (widget.initialTitle?.trim().isNotEmpty == true
                  ? widget.initialTitle!.trim()
                  : _name));

  void showExport(bool export) {
    if (_busy || _page == null || _pendingNavigation != null) return;
    if (export == (_tab == _Tab.save)) return;
    _beforeLeaving(() => _switch(export ? _Tab.save : _Tab.cleanup));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _task?.cancel();
    _word.dispose();
    _line.dispose();
    _edit.dispose();
    _title.dispose();
    _author.dispose();
    _translator.dispose();
    _publisher.dispose();
    _isbn.dispose();
    _language.dispose();
    _subjects.dispose();
    _description.dispose();
    _customCss.dispose();
    _outputDirectory.dispose();
    _goLine.dispose();
    _reviewWindowScroll.dispose();
    _reviewOutputScroll.dispose();
    super.dispose();
  }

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
    if (_reviewWindowLines.length < _reviewSpan) return false;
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
        count: _reviewSpan,
      );
      if (!mounted || request != _reviewWindowRequest) return;
      final mapped = <int, String>{
        for (var i = 0; i < range.lines.length; i++)
          range.startLine + i: range.lines[i],
      };
      int? inferred;
      if (range.lines.length < _reviewSpan) {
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
        _reviewWindowError = error is String && error.isNotEmpty
            ? error
            : '正文窗口暂时无法读取。';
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
    var target = loaded + direction * _reviewSpan;
    if (direction > 0) {
      final total = _reviewTotalLines;
      if (total != null && total >= _reviewSpan) {
        target = math.min(total - _reviewSpan + 1, target);
      }
      if (target <= loaded) target = loaded + _reviewSpan;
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
    final grouped = page.total > _groupSize;
    final nextOffset = page.offset + direction * _groupSize;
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

  int? _draftLine;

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
    _error = e is String ? e : '操作未完成，请检查文件权限和书稿格式。';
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

  void _switch(_Tab tab) {
    setState(() {
      _tab = tab;
      _confirm = _confirmExit = false;
      _saved = _error = null;
    });
    if (widget.embedded) {
      widget.onStepChanged?.call(2 + _Tab.values.indexOf(tab));
    }
    if (tab == _Tab.cleanup && _cleanTab == _CleanTab.review) {
      _ensureReviewWindow();
    }
    if (tab == _Tab.layout) unawaited(_loadChapterPreview());
  }

  Future<void> _loadChapterPreview() async {
    if (_chapterPreview.isNotEmpty || _chapterPreviewLoading) return;
    final chapter = widget.inspection?.outline?.volumes
        .expand((volume) => volume.chapters)
        .firstOrNull;
    if (chapter == null) return;
    final request = ++_chapterPreviewRequest;
    setState(() => _chapterPreviewLoading = true);
    try {
      final count = (chapter.endLineInclusive - chapter.startLine + 1).clamp(
        1,
        80,
      );
      final range = await widget.loadLargeLines(
        path: widget.path,
        fingerprint: widget.fingerprint,
        startLine: chapter.startLine,
        count: count,
      );
      if (!mounted || request != _chapterPreviewRequest) return;
      final text = range.lines.skip(1).join('\n').trim();
      setState(
        () => _chapterPreview = text.length > 9000
            ? text.substring(0, 9000)
            : text,
      );
    } on Object {
      if (mounted && request == _chapterPreviewRequest) {
        setState(() => _chapterPreview = '无法读取本章预览。');
      }
    } finally {
      if (mounted && request == _chapterPreviewRequest) {
        setState(() => _chapterPreviewLoading = false);
      }
    }
  }

  void _switchClean(_CleanTab tab) {
    if (_busy || tab == _cleanTab) return;
    _beforeLeaving(() {
      setState(() {
        _cleanTab = tab;
        _error = null;
        if (tab == _CleanTab.protect) {
          _draft
            ..clear()
            ..addAll(_protected);
          _word.clear();
          _wordAnchor = 0;
        }
      });
      if (tab == _CleanTab.review) _ensureReviewWindow();
    });
  }

  String _matchingLayoutPreset() {
    for (final entry in _layoutPresets.entries) {
      final preset = entry.value;
      if (_fontSize == preset.fontSize &&
          _lineHeight == preset.lineHeight &&
          _margin == preset.margin &&
          _indent == preset.indent) {
        return entry.key;
      }
    }
    return '自定义';
  }

  Future<void> _save() async {
    if (_busy) return;
    final ext = _format;
    final title = _title.text.trim();
    if (_formatted && title.isEmpty) {
      setState(() => _error = '请填写书名。');
      return;
    }
    final directory = _outputDirectory.text.trim();
    if (directory.isEmpty) {
      setState(() => _error = '请选择输出文件夹。');
      return;
    }
    final pendingLarge = _pendingLarge;
    if (pendingLarge.isNotEmpty) {
      final proceed = await _confirmLargeBeforeExport(pendingLarge);
      if (!mounted || !proceed) return;
    }
    setState(() {
      _error = _saved = null;
      _saving = _busy = true;
    });
    if (widget.embedded) widget.onStepChanged?.call(5);
    final conflicts = _decisions.keys.toSet().intersection(_keptLines);
    if (conflicts.isNotEmpty) {
      setState(() {
        _error = '同一行不能同时恢复清理和保留原文。';
        _saving = _busy = false;
      });
      return;
    }
    String? completionNotice;
    String? completedOutput;
    try {
      final base = _safeFileBase(title.isEmpty ? _name : title);
      final separator = directory.endsWith(r'\') || directory.endsWith('/')
          ? ''
          : Platform.pathSeparator;
      final output = '$directory$separator$base.$ext';
      completedOutput = output;
      if (widget.write == null) {
        await Directory(directory).create(recursive: true);
      }
      var fontBytes = Uint8List(0);
      var fontName = '';
      var fontExtension = '';
      if (_formatted && _fontKey != 'none') {
        final preset = deskFontPresets[_fontKey]!;
        try {
          final data = await rootBundle.load(preset.asset!);
          fontBytes = data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } on Object {
          throw '字体文件未能读取，请取消嵌入字体或选择其他字体后重试。';
        }
        fontName = preset.family ?? '';
        fontExtension = preset.extension ?? '';
      }
      final subjects = _subjects.text
          .split(RegExp(r'[,，;；\n]'))
          .map((subject) => subject.trim())
          .where((subject) => subject.isNotEmpty)
          .take(64)
          .toList(growable: false);
      final language = _language.text.trim().isEmpty
          ? 'zh-CN'
          : _language.text.trim();
      final metadata = bridge.BookMetadata(
        translator: _translator.text.trim(),
        publisher: _publisher.text.trim(),
        isbn: _isbn.text.trim(),
        language: language,
        subjects: subjects,
        description: _description.text.trim(),
      );
      final layout = bridge.LayoutPlan(
        fontSizePercent: _fontSize,
        lineHeightPercent: _lineHeight,
        pageMarginTenths: _margin,
        firstLineIndentTenths: _indent,
        fontName: fontName,
        fontBytes: fontBytes,
        fontExtension: fontExtension,
        tocPage: _tocPage,
        customCss: _customCss.text,
        readerLayout: _readerLayout,
        mergeLines: _mergeLines,
        refreshIdentifier: _refreshIdentifier,
      );
      final write = widget.write ?? _runTask;
      final receipt = await write(
        path: widget.path,
        fingerprint: widget.fingerprint,
        output: output,
        title: title,
        allowlist: [..._protected, ..._customEntries],
        edits: [
          for (final e in _decisions.entries)
            bridge.ReviewEdit(line: e.key, replacement: e.value),
        ],
        manualEdits: [
          for (final e in _manual.entries)
            if (e.value != null)
              bridge.ReviewEdit(line: e.key, replacement: e.value!),
          for (final split in _splits.values)
            bridge.ReviewEdit(line: split.line, replacement: split.replacement),
        ],
        joins: [
          for (final e in _manual.entries)
            if (e.value == null) e.key,
        ],
        plan: DesktopExportPlan(
          keepLines: _keptLines.toList()..sort(),
          author: _formatted ? _author.text.trim() : '',
          coverPng: _formatted ? _coverPng : const [],
          volumeStarts: [
            if (_formatted)
              for (final i in _volumeStarts.keys.toList()..sort())
                (chapterIndex: i, name: _volumeStarts[i]!),
          ],
          metadata: metadata,
          layout: layout,
        ),
      );
      if (!mounted) return;
      var warning = '';
      try {
        await widget.store?.addHistory({
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'source': widget.path,
          'output': output,
          'fingerprint': widget.fingerprint,
          'format': ext,
          'volumes': receipt.volumes,
          'chapters': receipt.chapters,
          'applied': receipt.applied,
          'outputHash': receipt.outputHash,
        });
      } on Exception {
        warning = '\n处理记录未能保存。';
      }
      if (!mounted) return;
      setState(() {
        _saved =
            '已另存 · ${receipt.volumes} 卷 ${receipt.chapters} 章 · 已修订 ${receipt.applied} 行\n$output$warning';
      });
      if (widget.embedded) {
        completionNotice =
            '导出完成 · ${receipt.volumes} 卷 · ${receipt.chapters} 章';
      }
      if (widget.embedded) widget.onStepChanged?.call(5);
    } on Object catch (e) {
      if (mounted && e.toString().contains('目标文件已存在')) {
        _timer?.cancel();
        _task?.dispose();
        _task = null;
        setState(() => _busy = _saving = false);
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: Icon(
              Icons.error_outline_rounded,
              size: 38,
              color: context.palette.warning,
            ),
            title: const Text('目标文件已存在'),
            content: const Text('为保护已有文件，本次没有导出。请更换书名或保存文件夹后重试。'),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('修改保存位置'),
              ),
            ],
          ),
        );
      } else if (mounted) {
        setState(() => _notice(e));
      }
    } finally {
      _timer?.cancel();
      _task?.dispose();
      _task = null;
      if (mounted) {
        setState(() => _busy = _saving = false);
        if (widget.embedded) widget.onStepChanged?.call(5);
      }
    }
    if (mounted && completionNotice != null) {
      widget.onExportComplete?.call(completionNotice);
      if (completedOutput != null) {
        widget.onExportLocation?.call(completedOutput);
      }
    }
  }

  Future<void> _savePlan() async {
    final store = widget.store;
    if (store == null) return;
    var input = '';
    final result = await showDialog<({String name, bool delete})>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('保存复核方案'),
          content: TextField(
            onChanged: (value) => input = value,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '方案名称',
              helperText: '含修订文字、人工切分和所选封面，保存在本机。同名覆盖。',
              helperMaxLines: 3,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (name: input.trim(), delete: false)),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    final name = result?.name;
    if (name == null || name.isEmpty || !mounted) return;
    final plan = <String, Object?>{
      'version': 4,
      'name': name,
      'path': widget.path,
      'fingerprint': widget.fingerprint,
      'protectedWords': List<String>.of(_protected),
      'keepLines': _keptLines.toList(),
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
      'epub': _formatted,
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
        'readerLayout': _readerLayout,
        'mergeLines': _mergeLines,
        'refreshIdentifier': _refreshIdentifier,
      },
      'outputDirectory': _outputDirectory.text,
      'volumeStarts': _volumeStarts.map(
        (key, value) => MapEntry('$key', value),
      ),
      'coverPng': base64Encode(_coverPng),
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await store.savePlan(plan);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已保存方案“$name”')));
      }
    } on Exception {
      if (mounted) setState(() => _error = '无法保存复核方案，请检查配置目录权限。');
    }
  }

  Future<void> _loadPlan() async {
    final store = widget.store;
    if (store == null) return;
    final plans = await store.plans();
    if (!mounted) return;
    if (plans.isEmpty) {
      setState(() => _error = '还没有保存的复核方案。');
      return;
    }
    final plan = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('载入复核方案'),
        children: [
          for (final plan in plans)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, plan),
              child: Row(
                children: [
                  Expanded(child: Text(plan['name']?.toString() ?? '未命名方案')),
                  IconButton(
                    tooltip: '删除方案',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => Navigator.pop(context, <String, dynamic>{
                      '__deleteName': plan['name'],
                    }),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (plan == null || !mounted) return;
    if (plan['__deleteName'] case final String name) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('删除复核方案？'),
          content: Text('“$name”将从本机删除。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        try {
          await store.deletePlan(name);
        } on Exception {
          if (mounted) setState(() => _error = '无法删除复核方案，请检查配置目录权限。');
        }
      }
      return;
    }
    final bound =
        plan['path'] == widget.path &&
        plan['fingerprint'] == widget.fingerprint;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('应用复核方案？'),
        content: Text(
          bound
              ? '将替换当前保护词、修订、卷首、书目信息、排版、封面、保存目录和导出格式。'
              : '书稿路径或指纹不同。仅应用保护词和导出格式，重新检查将清除当前 $_count 项修订和保留选择。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('应用方案'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _busy = true);
    try {
      if (plan['version'] != 1 &&
          plan['version'] != 2 &&
          plan['version'] != 3 &&
          plan['version'] != 4) {
        throw const FormatException();
      }
      final words = List<String>.from(plan['protectedWords'] as List);
      final savedFormat = plan['format'];
      final format =
          savedFormat is String && deskExportFormats.contains(savedFormat)
          ? savedFormat
          : plan['epub'] == true
          ? 'epub'
          : 'txt';
      final title = bound ? plan['title'] as String : _title.text;
      final author = bound ? plan['author'] as String : _author.text;
      final kept = bound ? Set<int>.from(plan['keepLines'] as List) : <int>{};
      final metadata = bound && plan['metadata'] is Map
          ? plan['metadata'] as Map
          : null;
      final layout = bound && plan['layout'] is Map
          ? plan['layout'] as Map
          : null;
      String meta(String key, String fallback) =>
          metadata?[key] is String ? metadata![key] as String : fallback;
      int layoutInt(String key, int fallback, int min, int max) {
        final value = layout?[key];
        if (value is num && value >= min && value <= max) {
          return value.toInt();
        }
        return fallback;
      }

      final layoutFont = layout?['fontKey'];
      final savedOutput = plan['outputDirectory'];
      Map<int, T> indexed<T>(String field, {int minimum = 1}) {
        if (!bound) return {};
        return (plan[field] as Map).map((key, value) {
          final n = int.parse(key as String);
          if (n < minimum || n > 0xffffffff) throw const FormatException();
          return MapEntry(n, value as T);
        });
      }

      final starts = indexed<String>('volumeStarts', minimum: 0);
      final edits = indexed<String>('edits');
      final manual = indexed<String?>('manual');
      final cover = bound
          ? base64Decode(plan['coverPng'] as String? ?? '')
          : _coverPng;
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
      if (bound && plan['splits'] != null) {
        final raw = plan['splits'];
        if (raw is! List) throw const FormatException();
        for (final item in raw) {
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
            secondUnits: secondUnits is int && secondUnits >= 0
                ? secondUnits
                : 0,
          );
          occupied.add(line);
        }
      }
      final confirmed = <int>{};
      if (bound && plan['largeConfirmed'] != null) {
        final raw = plan['largeConfirmed'];
        if (raw is! List) throw const FormatException();
        for (final item in raw) {
          if (item is! int || item < 0) throw const FormatException();
          confirmed.add(item);
        }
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
      setState(() {
        _protected
          ..clear()
          ..addAll(words);
        _format = format;
        _title.text = title;
        _author.text = author;
        if (bound) {
          _translator.text = meta('translator', _translator.text);
          _publisher.text = meta('publisher', _publisher.text);
          _isbn.text = meta('isbn', _isbn.text);
          _language.text = meta('language', _language.text);
          _subjects.text = meta('subjects', _subjects.text);
          _description.text = meta('description', _description.text);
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
          _tocPage = layout?['tocPage'] is bool
              ? layout!['tocPage'] as bool
              : widget.preferences.tocPage;
          final css = layout?['customCss'];
          _customCss.text = css is String && css.length <= 65536 ? css : '';
          _layoutPreset = _matchingLayoutPreset();
          if (savedOutput is String && savedOutput.trim().isNotEmpty) {
            _outputDirectory.text = savedOutput.trim();
          }
        }
        if (bound) _volumeStarts = starts;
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
        _reviewCategory = _defaultCategory(page);
        _expandedReviewCategory = null;
        _categoryItemPage = 0;
        _page = page;
        _select(0);
      });
      if (_tab == _Tab.cleanup && _cleanTab == _CleanTab.review) {
        final row = _current;
        if (row != null) _recenterReviewWindow(row.line);
      }
      if (bound) widget.onRestoreVolumes?.call(starts);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已应用方案“${plan['name']}”')));
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = e is String ? e : '复核方案不可用，已保留当前修订。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bridge.ExportReceipt> _runTask({
    required String path,
    required String fingerprint,
    required String output,
    required String title,
    required List<String> allowlist,
    required List<bridge.ReviewEdit> edits,
    required List<bridge.ReviewEdit> manualEdits,
    required List<int> joins,
    DesktopExportPlan? plan,
  }) => _startTask().run(
    path: path,
    fingerprint: fingerprint,
    output: output,
    title: title,
    allowlist: allowlist,
    edits: edits,
    manualEdits: manualEdits,
    joins: joins,
    plan: bridge.DesktopPlan(
      keepLines: plan?.keepLines ?? const [],
      author: plan?.author ?? '',
      coverPng: Uint8List.fromList(plan?.coverPng ?? const []),
      volumeStarts: [
        for (final v
            in plan?.volumeStarts ??
                const <({int chapterIndex, String name})>[])
          bridge.VolumeStart(chapterIndex: v.chapterIndex, name: v.name),
      ],
      metadata:
          plan?.metadata ??
          const bridge.BookMetadata(
            translator: '',
            publisher: '',
            isbn: '',
            language: 'zh-CN',
            subjects: <String>[],
            description: '',
          ),
      layout:
          plan?.layout ??
          bridge.LayoutPlan(
            fontSizePercent: 0,
            lineHeightPercent: 0,
            pageMarginTenths: 0,
            firstLineIndentTenths: 0,
            fontName: '',
            fontBytes: Uint8List(0),
            fontExtension: '',
            tocPage: false,
            customCss: '',
            readerLayout: 'standard',
            mergeLines: false,
            refreshIdentifier: false,
          ),
    ),
  );

  Future<void> _pickOutputDirectory() async {
    String? selected;
    try {
      selected = await getDirectoryPath(
        initialDirectory: Directory(_outputDirectory.text.trim()).existsSync()
            ? _outputDirectory.text.trim()
            : null,
        confirmButtonText: '选择文件夹',
      );
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开文件夹选择器，请直接输入路径。')));
      }
    }
    final path = selected;
    if (!mounted || path == null) return;
    setState(() => _outputDirectory.text = path);
  }

  Future<void> _pickCover() async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: '图片（PNG / JPEG / WebP）',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    final length = await file.length();
    if (length > 16 * 1024 * 1024 || length < 12) {
      setState(() => _error = '请选择不超过 16 MiB 的有效 PNG、JPEG 或 WebP 图片。');
      return;
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > 16 * 1024 * 1024 || bytes.length < 12) {
      setState(() => _error = '请选择不超过 16 MiB 的有效 PNG、JPEG 或 WebP 图片。');
      return;
    }
    final isPng =
        bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a;
    final isJpeg =
        bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff;
    final isWebp =
        bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50;
    if ((!isPng && !isJpeg && !isWebp) ||
        (isPng && _pngDimensions(bytes) == null)) {
      setState(() => _error = '请选择不超过 16 MiB 的有效 PNG、JPEG 或 WebP 图片。');
      return;
    }
    var normalized = Uint8List(0);
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final width = image.width;
      final height = image.height;
      if (width <= 0 || height <= 0 || width * height > 64000000) {
        image.dispose();
        codec.dispose();
        throw const FormatException();
      }
      if (isPng) {
        normalized = bytes;
      } else {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          image.dispose();
          codec.dispose();
          throw const FormatException();
        }
        final png = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (png.length > 16 * 1024 * 1024 || _pngDimensions(png) == null) {
          image.dispose();
          codec.dispose();
          throw const FormatException();
        }
        normalized = png;
      }
      image.dispose();
      codec.dispose();
    } on Object {
      if (mounted) {
        setState(
          () => _error = '请选择有效且不超过 64 百万像素的 PNG、JPEG 或 WebP 图片。',
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _coverPng = normalized);
  }

  Future<void> _generateCover() async {
    try {
      final bytes = await renderCoverPng(
        title: _title.text.trim().isEmpty ? '无题' : _title.text.trim(),
        author: _author.text.trim(),
        styleKey: _coverStyle,
        paletteKey: _coverPalette,
      );
      if (mounted) setState(() => _coverPng = bytes);
    } on Object {
      if (mounted) {
        setState(() => _error = '封面生成未完成，请稍后重试。');
      }
    }
  }

  bridge.ExportTask _startTask() {
    final task = bridge.createExportTask();
    setState(() {
      _task = task;
      _stage = '';
      _stopping = false;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final stage = task.stage();
      if (stage != _stage) setState(() => _stage = stage);
    });
    return task;
  }

  void _cancelExport() {
    _task?.cancel();
    setState(() => _stopping = true);
  }

  void _close() {
    if (_busy) return;
    if (widget.embedded) {
      widget.onStepChanged!(0);
    } else if (_pendingNavigation != null) {
      setState(() => _pendingNavigation = null);
    } else if (!_confirmExit && unsaved) {
      setState(() => _confirmExit = true);
    } else {
      Navigator.of(context).pop();
    }
  }

  List<_SplitEntry> _splitsFor(int chapterIndex) {
    final found =
        _splits.values
            .where((split) => split.chapterIndex == chapterIndex)
            .toList()
          ..sort((a, b) => a.line.compareTo(b.line));
    return found;
  }

  bool _isLargeResolved(_LargeChapter chapter) =>
      _splitsFor(chapter.chapterIndex).isNotEmpty ||
      _largeConfirmed.contains(chapter.chapterIndex);

  List<_LargeChapter> get _pendingLarge => [
    for (final chapter in _large)
      if (!_isLargeResolved(chapter)) chapter,
  ];

  void _toggleLargeConfirmed(_LargeChapter chapter) {
    setState(() {
      if (!_largeConfirmed.remove(chapter.chapterIndex)) {
        _largeConfirmed.add(chapter.chapterIndex);
      }
    });
  }

  void _confirmAllLarge() {
    setState(() {
      _largeConfirmed.addAll(_large.map((chapter) => chapter.chapterIndex));
    });
  }

  Future<bool> _confirmLargeBeforeExport(List<_LargeChapter> pending) async {
    final keepCount = pending
        .where((chapter) => chapter.keepRecommended)
        .length;
    final splitCount = pending.length - keepCount;
    final breakdown = keepCount == 0
        ? '这些章节超过 2 万字，建议先复核切分方案或确认保留。'
        : '其中 $keepCount 个建议确认保留'
              '${splitCount > 0 ? '，$splitCount 个建议切分' : ''}。';
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('仍有 ${pending.length} 个超大章节未确认'),
        content: Text(
          '这些章节超过 2 万字。$breakdown请先到“清理正文 → 超大章”中逐章确认保留或人工切分；也可以现在确认全部保留并继续导出。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('cancel'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('go'),
            child: const Text('去处理'),
          ),
          FilledButton(
            key: const ValueKey('confirm-large-export'),
            onPressed: () => Navigator.of(context).pop('confirm'),
            child: const Text('全部确认保留并继续'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (choice == 'confirm') {
      setState(() {
        _largeConfirmed.addAll(pending.map((chapter) => chapter.chapterIndex));
        _error = null;
      });
      return true;
    }
    if (choice == 'go') {
      setState(() {
        _tab = _Tab.cleanup;
        _cleanTab = _CleanTab.large;
        _saved = _error = null;
      });
      if (widget.embedded) widget.onStepChanged?.call(2);
    }
    return false;
  }

  void _removeSplit(_SplitEntry split) {
    setState(() => _splits.remove(split.line));
  }

  Future<void> _openSplitDialog(_LargeChapter chapter) async {
    final result = await showDialog<List<_SplitEntry>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SplitDialog(
        chapter: chapter,
        loadLines: (start, count) => widget.loadLargeLines(
          path: widget.path,
          fingerprint: widget.fingerprint,
          startLine: start,
          count: count,
        ),
        loadPlan: () => widget.loadSplitPlan(
          path: widget.path,
          fingerprint: widget.fingerprint,
          allowlist: [..._protected, ..._customEntries],
          chapterIndex: chapter.chapterIndex,
        ),
        preview: (line, heading) => widget.previewSplit(
          path: widget.path,
          fingerprint: widget.fingerprint,
          allowlist: [..._protected, ..._customEntries],
          chapterIndex: chapter.chapterIndex,
          line: line,
          heading: heading,
        ),
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;
    int? conflict;
    for (final entry in result) {
      if (_manual.containsKey(entry.line) ||
          _manual.containsKey(entry.line - 1) ||
          _decisions.containsKey(entry.line) ||
          _keptLines.contains(entry.line) ||
          _splits.containsKey(entry.line)) {
        conflict = entry.line;
        break;
      }
    }
    if (conflict != null) {
      setState(() {
        _error = '第 $conflict 行已有修订、保留或切分；请先撤销对应的行操作再重试。';
      });
      return;
    }
    setState(() {
      for (final entry in result) {
        _splits[entry.line] = entry;
      }
      _largeConfirmed.remove(chapter.chapterIndex);
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final small = size.width < 610;
    if (widget.embedded) {
      return _embeddedContent(context);
    }
    return PopScope(
      canPop: !_busy && (_confirmExit || !unsaved),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _close();
      },
      child: Dialog(
        insetPadding: EdgeInsets.all(small ? 8 : 22),
        backgroundColor: context.palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: context.palette.line),
        ),
        child: _content(small),
      ),
    );
  }

  Widget _embeddedContent(BuildContext context) {
    if (_pendingNavigation != null) {
      return Center(
        child: DeskCard(
          padding: const EdgeInsets.all(24),
          child: _message('第 ${_current!.line} 行的手工修订尚未采纳。\n放弃修改会恢复这行上一次的选择。', [
            TextButton(
              onPressed: () => setState(() => _pendingNavigation = null),
              child: const Text('继续编辑'),
            ),
            OutlinedButton(
              onPressed: () => _resolveEdit(accept: false),
              child: const Text('放弃修改'),
            ),
            FilledButton(
              onPressed: () => _resolveEdit(accept: true),
              child: const Text('采纳并继续'),
            ),
          ]),
        ),
      );
    }
    if (_busy) return _statusCard(context);
    if (_error != null) {
      return Center(
        child: DeskCard(
          padding: const EdgeInsets.all(24),
          child: _message(_error!, [
            if (_page != null)
              TextButton(
                onPressed: () => setState(() => _error = null),
                child: const Text('返回'),
              ),
            if (_page == null)
              FilledButton(
                onPressed: () => _load(0),
                child: const Text('重新检查'),
              ),
          ]),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 880;
        final short = box.maxHeight < 520;
        return _tabContent(_tab, wide, short);
      },
    );
  }

  Widget _statusCard(BuildContext context) => Center(
    child: DeskCard(
      padding: const EdgeInsets.all(24),
      child: Semantics(
        liveRegion: true,
        label: _saving ? '正在导出' : '正在检查书稿',
        value: _stage,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DeskLoadingIndicator(
              title: _stopping
                  ? '正在停止当前任务'
                  : _saving
                  ? (_stage.isEmpty ? '正在导出书稿' : '正在$_stage')
                  : '正在准备书稿',
              detail: _stopping
                  ? '请稍候，等引擎完成安全收尾。'
                  : _saving
                  ? '请稍候，书稿只在本机处理。'
                  : '正在检查当前书稿。',
            ),
            const SizedBox(height: 12),
            if (_task != null) ...[
              TextButton(
                onPressed: _stopping ? null : _cancelExport,
                child: const Text('取消另存'),
              ),
            ] else
              Text(_saving ? '正在另存新文件…' : '正在本机检查书稿…'),
          ],
        ),
      ),
    ),
  );

  Widget _content(bool small) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: widget.embedded ? 1200 : 962,
      maxHeight: widget.embedded ? double.infinity : 626,
    ),
    child: Padding(
      padding: EdgeInsets.all(small ? 12 : 24),
      child: LayoutBuilder(
        builder: (context, box) {
          final short = box.maxHeight < 436;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '清理与导出',
                      style: TextStyle(
                        fontFamily: DeskType.serif,
                        fontFamilyFallback: const ['SimSun'],
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: context.palette.ink,
                      ),
                    ),
                  ),
                  if (!small && !widget.embedded)
                    Expanded(
                      flex: 2,
                      child: Text(
                        _name,
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (widget.embedded)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () {
                              if (_tab == _Tab.save) {
                                showExport(false);
                              } else {
                                widget.onStepChanged!(1);
                              }
                            },
                      child: Text(_tab == _Tab.save ? '返回清理建议' : '返回目录'),
                    )
                  else
                    IconButton(
                      tooltip: '关闭复核',
                      onPressed: _busy ? null : _close,
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
              if ((box.maxHeight < 323 || box.maxWidth < 260) &&
                  !widget.embedded)
                const Expanded(child: Center(child: Text('请放大窗口或收起键盘。')))
              else if (_pendingNavigation != null)
                Expanded(
                  child: _message(
                    '第 ${_current!.line} 行的手工修订尚未采纳。\n放弃修改会恢复这行上一次的选择。',
                    [
                      TextButton(
                        onPressed: () =>
                            setState(() => _pendingNavigation = null),
                        child: const Text('继续编辑'),
                      ),
                      OutlinedButton(
                        onPressed: () => _resolveEdit(accept: false),
                        child: const Text('放弃修改'),
                      ),
                      FilledButton(
                        onPressed: () => _resolveEdit(accept: true),
                        child: const Text('采纳并继续'),
                      ),
                    ],
                  ),
                )
              else if (_confirmExit)
                Expanded(
                  child: _message(
                    _editing
                        ? '本次手工修订尚未采纳，关闭后将丢失修改和未导出的选择。'
                        : '本次选择未导出，关闭后将丢失。',
                    [
                      TextButton(
                        onPressed: () => setState(() => _confirmExit = false),
                        child: const Text('继续复核'),
                      ),
                      FilledButton(
                        onPressed: _close,
                        child: const Text('放弃并关闭'),
                      ),
                    ],
                  ),
                )
              else ...[
                if (!short) const SizedBox(height: 8),
                if (!widget.embedded)
                  Row(
                    children: [
                      _tabButton(_Tab.cleanup, '清理正文'),
                      _tabButton(_Tab.info, '书籍信息'),
                      _tabButton(_Tab.layout, '排版'),
                      _tabButton(_Tab.save, '导出'),
                    ],
                  ),
                Divider(height: 18, color: context.palette.line),
                Expanded(
                  child: _busy
                      ? Semantics(
                          liveRegion: true,
                          label: _saving ? '正在导出' : '正在检查书稿',
                          value: _stage,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator(strokeWidth: 2),
                                const SizedBox(height: 14),
                                if (_task != null) ...[
                                  Text(
                                    _stopping
                                        ? '正在停止，等待引擎确认…'
                                        : _stage.isEmpty
                                        ? '正在另存新文件…'
                                        : '正在$_stage…',
                                  ),
                                  TextButton(
                                    onPressed: _stopping ? null : _cancelExport,
                                    child: const Text('取消另存'),
                                  ),
                                ] else
                                  Text(_saving ? '正在另存新文件…' : '正在本机检查书稿…'),
                              ],
                            ),
                          ),
                        )
                      : _error != null
                      ? _message(_error!, [
                          if (_page != null)
                            TextButton(
                              onPressed: () => setState(() => _error = null),
                              child: const Text('返回'),
                            ),
                          if (_page == null)
                            FilledButton(
                              onPressed: () => _load(0),
                              child: const Text('重新检查'),
                            ),
                        ])
                      : _tabContent(_tab, box.maxWidth >= 715, short),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );

  Widget _tabContent(_Tab tab, bool wide, bool short) => switch (tab) {
    _Tab.cleanup => _cleanupPage(wide, short),
    _Tab.info => _bookInfoPage(wide, short),
    _Tab.layout => _layoutPage(wide, short),
    _Tab.save => _exportPage(wide, short),
  };

  Widget _tabButton(_Tab tab, String text) => TextButton(
    onPressed: _busy || _page == null || _tab == tab
        ? null
        : () => _beforeLeaving(() => _switch(tab)),
    style: TextButton.styleFrom(
      disabledForegroundColor: context.palette.cinnabar,
      foregroundColor: context.palette.inkSoft,
      backgroundColor: _tab == tab ? context.palette.cinnabarWash : null,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      minimumSize: const Size(60, 34),
    ),
    child: Text(text),
  );

  Widget _message(String text, List<Widget> actions) {
    final palette = context.palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Tooltip(
              message: text,
              child: Text(
                text,
                textAlign: TextAlign.center,
                maxLines: 8,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: palette.ink,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: actions,
          ),
        ],
      ),
    );
  }

  Widget _cleanupPage(bool wide, bool short) {
    final palette = context.palette;
    final count = _page?.total ?? 0;
    final note = switch (_cleanTab) {
      _CleanTab.review => '共 $count 项 · 先选左侧行，再逐条核对',
      _CleanTab.large =>
        '共 ${_large.length} 个超 2 万字章节 · 待确认 ${_pendingLarge.length} 个',
      _CleanTab.protect => '命中的整行不参与清理',
    };
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '清理正文',
            note: note,
            compact: true,
            trailing: Text(
              '自动清理 $_automatic 条',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.cinnabar,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  _CleanSectionButton(
                    label: '清理建议',
                    selected: _cleanTab == _CleanTab.review,
                    onTap: _busy ? null : () => _switchClean(_CleanTab.review),
                  ),
                  _CleanSectionButton(
                    label: _pendingLarge.isEmpty ? '超大章' : '超大章',
                    key: const ValueKey('cleanup-large-section'),
                    badge: _pendingLarge.isEmpty ? null : _pendingLarge.length,
                    selected: _cleanTab == _CleanTab.large,
                    warning: _pendingLarge.isNotEmpty,
                    onTap: _busy ? null : () => _switchClean(_CleanTab.large),
                  ),
                  _CleanSectionButton(
                    label: '保护词',
                    selected: _cleanTab == _CleanTab.protect,
                    onTap: _busy ? null : () => _switchClean(_CleanTab.protect),
                  ),
                ],
              ),
              const Spacer(),
              if (widget.store != null) ...[
                TextButton(
                  key: const ValueKey('save-plan'),
                  onPressed: _busy || _page == null ? null : _savePlan,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  child: const Text('保存当前复核方案'),
                ),
                TextButton(
                  onPressed: _busy || _page == null ? null : _loadPlan,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  child: const Text('载入方案'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Divider(height: 1, color: palette.line),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 7),
              child: switch (_cleanTab) {
                _CleanTab.review => _review(wide, short),
                _CleanTab.large => _largeChapters(wide, short),
                _CleanTab.protect => _words(),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _largeChapters(bool wide, bool short) {
    if (_large.isEmpty) {
      return _message('当前目录没有超过 2 万字的章节。', const <Widget>[]);
    }
    final pending = _pendingLarge.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                '共 ${_large.length} 个超 2 万字章节，待确认 $pending 个。按“建议切分 / 可切、建议保留 / 建议确认保留”分别处理。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.palette.inkSoft,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ),
            if (pending > 0) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('confirm-all-large'),
                onPressed: _busy ? null : _confirmAllLarge,
                child: const Text('全部确认保留'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '切分方案按自然标题分组、最少刀数生成，必要时在长段内按段落补齐；方括号、编号列表等小节不会默认逐个切分。建议确认保留的章节，优先“确认保留原文”，如确需拆分再手动选行。',
          style: TextStyle(
            fontSize: 12,
            color: context.palette.inkSoft,
            fontFamily: DeskType.sans,
            fontFamilyFallback: DeskType.fallback,
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListView.separated(
            itemCount: _large.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: context.palette.lineSoft),
            itemBuilder: (_, index) => _largeChapterRow(_large[index]),
          ),
        ),
      ],
    );
  }

  Widget _largeChapterRow(_LargeChapter chapter) {
    final palette = context.palette;
    final splits = _splitsFor(chapter.chapterIndex);
    final confirmed = _largeConfirmed.contains(chapter.chapterIndex);
    final status = splits.isNotEmpty
        ? '已人工切分 ${splits.length} 处'
        : confirmed
        ? '已确认保留'
        : '待确认';
    final statusColor = splits.isNotEmpty || confirmed
        ? palette.jade
        : palette.warning;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${chapter.position} · ${chapter.displayTitle}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '约 ${_formatCount(chapter.units)} 字 · 第 ${chapter.startLine}–${chapter.endLineInclusive} 行',
            style: TextStyle(
              fontSize: 12,
              color: palette.inkSoft,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
            ),
          ),
          if (chapter.modeLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (chapter.mode == 'suggest'
                                  ? palette.jade
                                  : palette.warning)
                              .withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      chapter.modeLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: chapter.mode == 'suggest'
                            ? palette.jade
                            : palette.warning,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  if (chapter.reason.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        chapter.reason,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.inkSoft,
                          fontFamily: DeskType.sans,
                          fontFamilyFallback: DeskType.fallback,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (chapter.units > 80000)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '体量很大（超过 8 万字）：可能需要多次切分，或直接确认保留。',
                style: TextStyle(
                  fontSize: 11.5,
                  color: palette.warning,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: _largeBodyLoading.contains(chapter.chapterIndex)
                ? null
                : () {
                    if (_largeBodyPreview.containsKey(chapter.chapterIndex)) {
                      setState(
                        () => _largeBodyPreview.remove(chapter.chapterIndex),
                      );
                    } else {
                      unawaited(_loadLargeChapterPreview(chapter));
                    }
                  },
            icon: Icon(
              _largeBodyPreview.containsKey(chapter.chapterIndex)
                  ? Icons.visibility_off_outlined
                  : Icons.article_outlined,
              size: 17,
            ),
            label: Text(
              _largeBodyLoading.contains(chapter.chapterIndex)
                  ? '正在读取正文…'
                  : _largeBodyPreview.containsKey(chapter.chapterIndex)
                  ? '收起正文预览'
                  : '展开正文预览',
            ),
          ),
          if (_largeBodyPreview.containsKey(chapter.chapterIndex))
            Container(
              height: 150,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.cardRaised,
                border: Border.all(color: palette.line),
                borderRadius: BorderRadius.circular(6),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _largeBodyPreview[chapter.chapterIndex]!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.7,
                    color: palette.ink,
                  ),
                ),
              ),
            ),
          for (final split in splits)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '第 ${split.line} 行前插入「${split.heading}」${split.secondUnits > 0 ? ' · ${split.natural ? '自然边界' : '段落补齐'}，新章约 ${_formatCount(split.secondUnits)} 字' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.inkSoft,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _removeSplit(split),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 30),
                    ),
                    child: const Text('移除切分'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (splits.isEmpty && chapter.keepRecommended)
                FilledButton(
                  key: ValueKey('large-confirm-${chapter.chapterIndex}'),
                  onPressed: _busy
                      ? null
                      : () => _toggleLargeConfirmed(chapter),
                  child: Text(confirmed ? '撤销确认' : '确认保留原文'),
                ),
              if (splits.isEmpty && !chapter.keepRecommended)
                OutlinedButton(
                  key: ValueKey('large-split-${chapter.chapterIndex}'),
                  onPressed: _busy ? null : () => _openSplitDialog(chapter),
                  child: const Text('人工切分'),
                ),
              if (splits.isEmpty && chapter.keepRecommended) ...[
                const SizedBox(width: 6),
                OutlinedButton(
                  key: ValueKey('large-split-${chapter.chapterIndex}'),
                  onPressed: _busy ? null : () => _openSplitDialog(chapter),
                  child: Text(chapter.mode == 'keep' ? '仍要人工切分' : '查看切分方案'),
                ),
              ],
              if (splits.isEmpty && !chapter.keepRecommended) ...[
                const SizedBox(width: 6),
                TextButton(
                  key: ValueKey('large-confirm-${chapter.chapterIndex}'),
                  onPressed: _busy
                      ? null
                      : () => _toggleLargeConfirmed(chapter),
                  child: Text(confirmed ? '撤销确认' : '确认保留原文'),
                ),
              ],
              if (splits.isNotEmpty) ...[
                OutlinedButton(
                  key: ValueKey('large-split-${chapter.chapterIndex}'),
                  onPressed: _busy ? null : () => _openSplitDialog(chapter),
                  child: const Text('继续切分'),
                ),
              ],
              if (splits.isNotEmpty)
                Text(
                  '可继续切分；导出会按插入的新标题行重排目录。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.inkFaint,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _reviewWindowWidgets(
    bridge.ReviewPage page, {
    required bool compact,
  }) {
    final palette = context.palette;
    final start = _reviewWindowLoadedStart;
    if (start == null || _reviewWindowLines.isEmpty) return const [];
    final rowsByLine = <int, ({int index, bridge.ReviewRow row})>{
      for (final (index, item) in page.rows.indexed)
        item.line: (index: index, row: item),
    };
    final currentLine = _reviewFocusLine;
    final widgets = <Widget>[];
    for (var line = start; line < start + _reviewWindowLines.length; line++) {
      final raw = _reviewWindowLines[line] ?? '';
      final text = raw.trim();
      if (text.isEmpty) continue;
      final display = text.length > 300 ? '${text.substring(0, 300)}…' : text;
      final entry = rowsByLine[line];
      final item = entry?.row;
      final hit =
          item != null &&
          (_reviewCategory == '全部' || _categoryFor(item) == _reviewCategory);
      final clean = item != null && !_keptLines.contains(line);
      final current = line == currentLine;
      final Color? background = item == null
          ? null
          : clean
          ? (hit ? palette.cinnabarWash : palette.cinnabarFaint)
          : (hit ? palette.jadeWash : palette.jadeWash.withValues(alpha: .08));
      final borderColor = item == null
          ? Colors.transparent
          : (clean ? palette.cinnabar : palette.jade);
      final textColor = item == null
          ? palette.inkSoft
          : (hit ? palette.ink : palette.inkFaint);
      final side = current
          ? BorderSide(color: palette.inkSoft.withValues(alpha: .7), width: 1)
          : BorderSide.none;
      final sourceIndex = entry?.index;
      final content = Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 6 : 8,
          compact ? 2 : 3,
          compact ? 8 : 10,
          compact ? 2 : 3,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: compact ? 40 : 48,
                  child: Text(
                    '$line',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: 10.5,
                      height: 1.65,
                      color: palette.inkFaint,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    display,
                    style: TextStyle(
                      fontSize: compact ? 12 : 13,
                      height: 1.6,
                      color: textColor,
                      decoration: clean
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                      decorationColor: palette.inkFaint,
                    ),
                  ),
                ),
              ],
            ),
            if (hit && sourceIndex != null)
              Padding(
                padding: EdgeInsets.only(
                  left: (compact ? 40 : 48) + 7,
                  top: 1,
                  bottom: 1,
                ),
                child: Wrap(
                  spacing: 5,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _ReviewLineToggle(
                      key: ValueKey('review-line-toggle-$line'),
                      label: clean ? '清除' : '保留',
                      clean: clean,
                      onTap: () => _toggleReviewLine(sourceIndex),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: palette.cardRaised.withValues(alpha: .8),
                        border: Border.all(color: palette.line),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Tooltip(
                          message: '命中规则：${item.reason}',
                          child: Text(
                            item.reason,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              color: palette.inkFaint,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_decisions.containsKey(line))
                      Text(
                        '已改写',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: palette.cinnabar,
                        ),
                      ),
                    if (_manual.containsKey(line))
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '已修订',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: palette.jade,
                            ),
                          ),
                          const SizedBox(width: 4),
                          TextButton(
                            key: ValueKey('review-undo-manual-$line'),
                            onPressed: () =>
                                setState(() => _manual.remove(line)),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 24),
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text(
                              '撤销修订',
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            if (!hit)
              if (_manual.containsKey(line))
                Padding(
                  padding: EdgeInsets.only(left: (compact ? 40 : 48) + 7),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: ValueKey('review-undo-manual-$line'),
                      onPressed: () => setState(() => _manual.remove(line)),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 24),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        '已修订 · 撤销修订',
                        style: TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      );
      final tile = Container(
        key: ValueKey('review-line-$line'),
        decoration: BoxDecoration(
          color: background,
          border: Border(
            left: BorderSide(color: borderColor, width: 3),
            top: side,
            right: side,
            bottom: side,
          ),
        ),
        child: hit && sourceIndex != null
            ? Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _toggleReviewLine(sourceIndex),
                  child: Tooltip(
                    message: clean ? '这一行会清掉，点一下改成保留' : '这一行会留着，点一下改成清除',
                    waitDuration: const Duration(milliseconds: 600),
                    child: content,
                  ),
                ),
              )
            : content,
      );
      widgets.add(
        current ? KeyedSubtree(key: _reviewFocusKey, child: tile) : tile,
      );
    }
    if (widgets.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            '这一屏没有正文。',
            style: TextStyle(fontSize: 12, color: palette.inkFaint),
          ),
        ),
      ];
    }
    return widgets;
  }

  List<String> _processedParagraphs(int from, int to) {
    final rowsByLine = <int, bridge.ReviewRow>{
      for (final row in _page?.rows ?? const <bridge.ReviewRow>[])
        row.line: row,
    };
    final lines = _reviewWindowLines;
    final result = <String>[];
    var line = from;
    while (line <= to) {
      final raw = lines[line];
      if (raw == null) {
        line++;
        continue;
      }
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        line++;
        continue;
      }
      if (_keptLines.contains(line)) {
        result.add(trimmed);
        line++;
        continue;
      }
      if (_splits.containsKey(line)) {
        final split = _splits[line]!;
        for (final part in split.replacement.split('\n')) {
          final value = part.trim();
          if (value.isNotEmpty) result.add(value);
        }
        line++;
        continue;
      }
      if (_manual.containsKey(line)) {
        final manual = _manual[line];
        if (manual == null) {
          final nextRaw = lines[line + 1] ?? '';
          final joined = '$raw$nextRaw'.trim();
          if (joined.isNotEmpty) result.add(joined);
          line += 2;
          continue;
        }
        for (final part in manual.split('\n')) {
          final value = part.trim();
          if (value.isNotEmpty) result.add(value);
        }
        line++;
        continue;
      }
      final row = rowsByLine[line];
      if (row == null) {
        result.add(trimmed);
        line++;
        continue;
      }
      final decision = _decisions[line];
      if (decision != null) {
        final value = decision.trim();
        if (value.isNotEmpty) result.add(value);
        line++;
        continue;
      }
      if (row.deleteLine) {
        line++;
        continue;
      }
      for (final part in row.replacement.split('\n')) {
        final value = part.trim();
        if (value.isNotEmpty) result.add(value);
      }
      line++;
    }
    return result;
  }

  List<_PreviewChapter> _previewChaptersForRange(int from, int to) {
    final outline = widget.inspection?.outline;
    final specs = <({String title, String volume, int bodyStart, int end})>[];
    if (outline != null) {
      for (final volume in outline.volumes) {
        for (final chapter in volume.chapters) {
          if (chapter.endLineInclusive < from || chapter.startLine > to) {
            continue;
          }
          final titleText = chapter.title.trim();
          final title = chapter.number != null
              ? '第 ${chapter.number} 章${titleText.isEmpty ? '' : ' · $titleText'}'
              : (titleText.isEmpty ? '（无标题）' : titleText);
          specs.add((
            title: title,
            volume: volume.name.trim(),
            bodyStart: chapter.startLine + 1,
            end: chapter.endLineInclusive,
          ));
        }
      }
    }
    if (specs.isEmpty) {
      specs.add((title: '本屏正文', volume: '', bodyStart: from, end: to));
    }
    return [
      for (final spec in specs)
        _PreviewChapter(
          title: spec.title,
          volume: spec.volume,
          paragraphs: _processedParagraphs(
            math.max(spec.bodyStart, from),
            math.min(spec.end, to),
          ),
        ),
    ];
  }

  Widget _categoryItemPanel(
    String category,
    List<bridge.ReviewRow> rows,
    int pageSize,
  ) {
    final palette = context.palette;
    final items = [
      for (final row in rows)
        if (_categoryFor(row) == category) row,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    final perPage = pageSize.clamp(1, _categoryItemPageSize).toInt();
    final pageCount = (items.length / perPage).ceil();
    final page = _categoryItemPage.clamp(0, pageCount - 1).toInt();
    final start = page * perPage;
    final end = math.min(items.length, start + perPage);
    return Container(
      key: ValueKey('review-category-panel-$category'),
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.fromLTRB(3, 2, 3, 2),
      decoration: BoxDecoration(
        color: palette.cardRaised,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in items.sublist(start, end))
            _ReviewCategoryItem(
              key: ValueKey('review-category-item-${row.line}'),
              line: row.line,
              reason: row.reason,
              selected: row.line == _current?.line,
              onTap: () => _goToCategoryRow(category, row),
            ),
          if (pageCount > 1)
            SizedBox(
              height: 18,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${start + 1}–$end/${items.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontFamily: 'Consolas',
                        color: palette.inkFaint,
                      ),
                    ),
                  ),
                  _ReviewPagerButton(
                    key: ValueKey('review-category-page-prev-$category'),
                    tooltip: '上一页问题',
                    icon: Icons.chevron_left_rounded,
                    enabled: page > 0,
                    onTap: () => _setCategoryItemPage(category, page - 1),
                  ),
                  _ReviewPagerButton(
                    key: ValueKey('review-category-page-next-$category'),
                    tooltip: '下一页问题',
                    icon: Icons.chevron_right_rounded,
                    enabled: page + 1 < pageCount,
                    onTap: () => _setCategoryItemPage(category, page + 1),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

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
    final compact = !wide || short;
    final category = _reviewCategory;
    final categoryRows = _categoryRows;
    final visible = _reviewIndices;
    final position = page.offset + _index;
    final kept = _keptLines.contains(row.line);
    final active = _decisions.containsKey(row.line);
    final editing = _editing;
    final grouped = page.total > _groupSize;
    final groupNumber = page.offset ~/ _groupSize + 1;
    final groupCount = (page.total + _groupSize - 1) ~/ _groupSize;
    final cleanCount = categoryRows
        .where((item) => !_keptLines.contains(item.line))
        .length;
    final classAllClean =
        categoryRows.isNotEmpty && cleanCount == categoryRows.length;
    final classAllKeep = categoryRows.isNotEmpty && cleanCount == 0;
    final categoryCounts = <String, int>{};
    for (final item in rows) {
      final name = _categoryFor(item);
      categoryCounts[name] = (categoryCounts[name] ?? 0) + 1;
    }
    final categories = [
      for (final name in _reviewCategories)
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

    void changeGroup(int direction) {
      final offset = page.offset + direction * _groupSize;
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
      child: Text(label, style: const TextStyle(fontSize: 11.5)),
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
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '清除 $cleanCount · 保留 ${categoryRows.length - cleanCount}',
                style: TextStyle(fontSize: 12, color: palette.inkSoft),
              ),
            ],
          ),
          Tooltip(
            message: '只作用于当前组已加载的「$category」建议（每组最多 128 条）',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '本类全部',
                  style: TextStyle(fontSize: 11, color: palette.inkFaint),
                ),
                const SizedBox(width: 6),
                _ReviewChoice(
                  key: const ValueKey('review-class-clear'),
                  label: '清除',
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
                      '待核对行每组最多 $_groupSize 条，本组为第 ${page.offset + 1}–${page.offset + page.rows.length} 条',
                  child: Text(
                    '第 $groupNumber / $groupCount 组',
                    style: TextStyle(fontSize: 11.5, color: palette.inkSoft),
                  ),
                ),
                groupButton('下一组', 1, groupNumber < groupCount),
              ],
            ),
          Text(
            '${position + 1} / ${page.total}',
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'Consolas',
              color: palette.inkSoft,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '跳到第',
                style: TextStyle(fontSize: 11, color: palette.inkFaint),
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
                  style: const TextStyle(fontSize: 12),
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
                    hintStyle: const TextStyle(fontSize: 11),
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
                child: const Text('跳转', style: TextStyle(fontSize: 11.5)),
              ),
              Text(
                '行',
                style: TextStyle(fontSize: 11, color: palette.inkFaint),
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
              style: const TextStyle(fontSize: 11.5),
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
      width: compact ? 126 : 150,
      color: palette.cardSoft,
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
            child: Text(
              '问题分类',
              style: TextStyle(fontSize: 10.5, color: palette.inkFaint),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                const categoryExtent = 28.0;
                const panelExtent = 3.0 + 2.0 + 4.0;
                const itemExtent = 23.0;
                const pagerExtent = 18.0;
                final expanded =
                    _expandedReviewCategory != null &&
                    categories.contains(_expandedReviewCategory);
                final free =
                    box.maxHeight -
                    categories.length * categoryExtent -
                    (expanded ? panelExtent + pagerExtent : 0);
                final slots = free <= 0
                    ? 1
                    : (free / itemExtent).floor().clamp(
                        1,
                        _categoryItemPageSize,
                      );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final name in categories) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: _ReviewNavItem(
                          key: ValueKey('review-category-$name'),
                          label: name,
                          count: categoryCounts[name] ?? 0,
                          selected: name == category,
                          expanded: _expandedReviewCategory == name,
                          expandKey: ValueKey('review-category-toggle-$name'),
                          expandTooltip: _expandedReviewCategory == name
                              ? '收起 $name 的问题项目'
                              : '展开 $name 的问题项目',
                          dotColor: dotColor(name),
                          onTap: () => _switchReviewCategory(name),
                          onToggleExpand: () => _toggleReviewCategory(name),
                        ),
                      ),
                      if (_expandedReviewCategory == name)
                        _categoryItemPanel(name, rows, slots),
                    ],
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
            child: Text(
              grouped
                  ? '本组 ${page.offset + 1}–${page.offset + rows.length} · 共 ${page.total} 条'
                  : '共 ${rows.length} 条建议',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                height: 1.35,
                color: palette.inkFaint,
              ),
            ),
          ),
          _ReviewFootButton(
            key: const ValueKey('review-window-prev'),
            label: '↑ 上翻 $_reviewSpan 行',
            enabled: _canPageWindowBack,
            onTap: () => _pageReviewWindow(-1),
          ),
          const SizedBox(height: 4),
          _ReviewFootButton(
            key: const ValueKey('review-window-next'),
            label: '↓ 下翻 $_reviewSpan 行',
            enabled: _canPageWindowForward,
            onTap: () => _pageReviewWindow(1),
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
                    fontSize: 11.5,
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
                style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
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
                  style: TextStyle(fontSize: 12, color: palette.inkSoft),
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
            style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
          ),
        );
      }
      if (_reviewWindowError != null && _reviewWindowLines.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '正文窗口尚未读取，暂时无法预览。',
              style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
            ),
          ),
        );
      }
      if (chapters.isEmpty) {
        return Center(
          child: Text(
            '这一屏还没有成章的内容。',
            style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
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
                          fontSize: 13,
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
                              fontSize: 10,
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
                  style: TextStyle(fontSize: 11, color: palette.inkFaint),
                )
              else ...[
                for (final paragraph in chapter.paragraphs.take(60))
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: 5,
                      left: 18,
                      right: 2,
                    ),
                    child: _illustrationPattern.hasMatch(paragraph)
                        ? Text(
                            '〔插图〕',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: palette.inkFaint,
                            ),
                          )
                        : Text(
                            paragraph,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.7,
                              color: palette.inkSoft,
                            ),
                          ),
                  ),
                if (chapter.paragraphs.length > 60)
                  Text(
                    '…这一章还有 ${chapter.paragraphs.length - 60} 段，往下翻或看成品',
                    style: TextStyle(fontSize: 10.5, color: palette.inkFaint),
                  ),
              ],
            ],
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '预览基于本屏原文与已加载的本组清理建议；未加载分组暂按原文显示。',
                style: TextStyle(
                  fontSize: 10.5,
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
          ? '已保留'
          : active
          ? '已采纳'
          : '将自动清理';
      final statusColor = active ? palette.cinnabar : palette.jade;
      final field = TextField(
        key: const ValueKey('revision'),
        controller: _edit,
        maxLines: 1,
        style: const TextStyle(fontSize: 12.5),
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
          hintText: row.deleteLine ? '留空表示删除此行' : '输入替换内容',
          hintStyle: const TextStyle(fontSize: 12),
        ),
      );
      final keepButton = OutlinedButton(
        key: const ValueKey('review-keep-original'),
        onPressed: () => setState(() {
          _keepLine(row.line);
          _edit.text = row.original;
          _draftLine = null;
        }),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        child: const Text('保留原文', style: TextStyle(fontSize: 12)),
      );
      final applyButton = FilledButton(
        key: const ValueKey('review-apply-revision'),
        onPressed: () => setState(() {
          if (!editing) {
            _edit.text = row.replacement;
            _draftLine = null;
          }
          _accept(row);
        }),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        child: Text(
          editing ? '采纳修订' : '恢复清理',
          style: const TextStyle(fontSize: 12),
        ),
      );
      return Container(
        padding: EdgeInsets.fromLTRB(
          compact ? 6 : 8,
          compact ? 4 : 6,
          compact ? 6 : 8,
          compact ? 5 : 7,
        ),
        decoration: BoxDecoration(
          color: palette.cardSoft,
          border: Border(top: BorderSide(color: palette.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '第 ${row.line} 行 · ${row.reason}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ],
            ),
            SizedBox(height: compact ? 3 : 5),
            LayoutBuilder(
              builder: (context, box) {
                if (box.maxWidth < 300) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      field,
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          keepButton,
                          const SizedBox(width: 6),
                          applyButton,
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: field),
                    const SizedBox(width: 6),
                    keepButton,
                    const SizedBox(width: 6),
                    applyButton,
                  ],
                );
              },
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
              IconButton(
                tooltip: '上一条',
                onPressed: visible.isEmpty ? null : () => _stepReview(-1),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              IconButton(
                tooltip: '下一条',
                onPressed: visible.isEmpty ? null : () => _stepReview(1),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          Expanded(child: centerBody()),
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
          Expanded(flex: 5, child: centerPane),
          Container(width: 1, color: palette.line),
          Expanded(flex: 4, child: rightPane),
        ],
      ),
    );

    return navigation(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          splitBar,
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
          '包含关键词的整行会保留。应用后仅在这次复核中生效。',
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

  Widget _metaField({
    required String label,
    required TextEditingController controller,
    String? hint,
    String? note,
    Key? fieldKey,
    int maxLines = 1,
    bool expand = false,
    ValueChanged<String>? onChanged,
  }) {
    final field = TextField(
      key: fieldKey,
      controller: controller,
      maxLines: expand ? null : maxLines,
      expands: expand,
      textAlignVertical: expand ? TextAlignVertical.top : null,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 11,
          vertical: 10,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskFieldLabel(label, note: note),
        if (expand) Expanded(child: field) else field,
      ],
    );
  }

  Widget _bookInfoPage(bool wide, bool short) {
    return LayoutBuilder(
      builder: (context, box) {
        final fill = box.maxWidth >= 1040 && box.maxHeight >= 480;
        if (fill) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 7,
                child: _bookInfoCard(context, fillHeight: true),
              ),
              const SizedBox(width: 12),
              Expanded(flex: 5, child: _coverCard(context, fillHeight: true)),
            ],
          );
        }
        final info = _bookInfoCard(context, fillHeight: false);
        final cover = _coverCard(context, fillHeight: false);
        return SingleChildScrollView(
          child: box.maxWidth >= 980
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: info),
                    const SizedBox(width: 12),
                    Expanded(flex: 5, child: cover),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [info, const SizedBox(height: 10), cover],
                ),
        );
      },
    );
  }

  Widget _bookInfoCard(BuildContext context, {required bool fillHeight}) {
    const header = DeskSectionTitle(
      '书目信息',
      note: '书名会用作出文件名，其他可以不填',
      compact: true,
    );
    if (!fillHeight) {
      return DeskCard(
        key: const ValueKey('book-info-card'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 11),
            _bookInfoForm(fill: false),
          ],
        ),
      );
    }
    return DeskCard(
      key: const ValueKey('book-info-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 11),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                if (box.maxHeight >= 320) {
                  return _bookInfoForm(fill: true);
                }
                return SingleChildScrollView(child: _bookInfoForm(fill: false));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _bookInfoForm({required bool fill}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxWidth < 520;
        final fillRows = fill && !tight;
        Widget row(
          List<Widget> children,
          List<int> flex, {
          bool stretch = false,
        }) {
          if (tight) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  children[i],
                ],
              ],
            );
          }
          return Row(
            crossAxisAlignment: stretch
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(flex: flex[i], child: children[i]),
              ],
            ],
          );
        }

        final titleField = _metaField(
          label: '书名',
          controller: _title,
          fieldKey: const ValueKey('epub-title'),
          hint: '留空则取文件名',
          note: '电子书必填',
          onChanged: (_) => setState(() {}),
        );
        final authorField = _metaField(
          label: '作者',
          controller: _author,
          fieldKey: const ValueKey('epub-author'),
          hint: '可留空',
          onChanged: (_) => setState(() {}),
        );
        final translatorField = _metaField(
          label: '译者',
          controller: _translator,
          fieldKey: const ValueKey('book-translator'),
          hint: '可留空',
        );
        final publisherField = _metaField(
          label: '出版社',
          controller: _publisher,
          fieldKey: const ValueKey('book-publisher'),
          hint: '可留空',
        );
        final isbnField = _metaField(
          label: 'ISBN',
          controller: _isbn,
          fieldKey: const ValueKey('book-isbn'),
          hint: '可留空，写入电子书元数据',
        );
        final languageField = _metaField(
          label: '语言',
          controller: _language,
          fieldKey: const ValueKey('book-language'),
          hint: 'zh-CN',
        );
        final subjectsField = _metaField(
          label: '分类（逗号分隔）',
          controller: _subjects,
          fieldKey: const ValueKey('book-subjects'),
          hint: '例如：古典文学, 章回小说',
        );
        final descriptionField = _metaField(
          label: '简介',
          controller: _description,
          fieldKey: const ValueKey('book-description'),
          hint: '可留空；会显示在阅读器的书籍详情里',
          maxLines: 3,
          expand: fillRows,
        );
        if (fillRows) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row([titleField, authorField], [2, 1]),
              const SizedBox(height: 10),
              row([translatorField, publisherField], [1, 1]),
              const SizedBox(height: 10),
              row([isbnField, languageField], [1, 1]),
              const SizedBox(height: 12),
              Expanded(
                child: row(
                  [subjectsField, descriptionField],
                  [1, 2],
                  stretch: true,
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row([titleField, authorField], [2, 1]),
            const SizedBox(height: 10),
            row([translatorField, publisherField], [1, 1]),
            const SizedBox(height: 10),
            row([isbnField, languageField], [1, 1]),
            const SizedBox(height: 10),
            row([subjectsField, descriptionField], [1, 2]),
          ],
        );
      },
    );
  }

  Widget _coverCard(BuildContext context, {required bool fillHeight}) {
    final palette = context.palette;
    final actions = Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        OutlinedButton(
          onPressed: _pickCover,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          ),
          child: Text(_coverPng.isEmpty ? '选择图片' : '更换图片'),
        ),
        if (_coverPng.isNotEmpty)
          TextButton(
            key: const ValueKey('remove-cover'),
            onPressed: () => setState(() => _coverPng = Uint8List(0)),
            child: const Text('移除'),
          ),
      ],
    );
    final description = Text(
      '选择图片会直接作为导出封面。生成的封面也可以覆盖当前图片。',
      style: TextStyle(fontSize: 11.5, height: 1.55, color: palette.inkFaint),
    );
    final count = _coverPng.isNotEmpty
        ? Text(
            '当前封面 ${(_coverPng.length / 1024).ceil()} KiB',
            style: TextStyle(fontSize: 11.5, color: palette.inkSoft),
          )
        : null;
    final styleGroup = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '封面样式',
          style: TextStyle(
            fontSize: 12,
            color: palette.inkSoft,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        _choiceGrid(
          values: deskCoverStyles,
          selected: _coverStyle,
          onTap: (value) => setState(() => _coverStyle = value),
        ),
        const SizedBox(height: 8),
        Text(
          '配色',
          style: TextStyle(
            fontSize: 12,
            color: palette.inkSoft,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        _choiceGrid(
          values: deskCoverPalettes,
          selected: _coverPalette,
          onTap: (value) => setState(() => _coverPalette = value),
        ),
      ],
    );
    final generateGroup = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: _generateCover,
          icon: const Icon(Icons.auto_awesome_rounded, size: 16),
          label: const Text('生成并使用此封面'),
        ),
        const SizedBox(height: 5),
        Text(
          '生成结果会立即替换左侧封面，并同步用于导出。',
          style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
        ),
      ],
    );
    const header = DeskSectionTitle('封面', note: '导出后显示在书架上', compact: true);
    if (!fillHeight) {
      return DeskCard(
        key: const ValueKey('cover-edit-card'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _coverPreview(context, width: 132, height: 176),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      actions,
                      const SizedBox(height: 7),
                      description,
                      if (count != null) ...[const SizedBox(height: 5), count],
                      const SizedBox(height: 8),
                      styleGroup,
                      const SizedBox(height: 8),
                      generateGroup,
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return DeskCard(
      key: const ValueKey('cover-edit-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final previewWidth = (box.maxWidth - 25 - 250).clamp(
                  132.0,
                  162.0,
                );
                final previewHeight = previewWidth * 4 / 3;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: previewWidth,
                      child: Center(
                        child: _coverPreview(
                          context,
                          width: previewWidth,
                          height: previewHeight,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(width: 1, color: palette.lineSoft),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  actions,
                                  const SizedBox(height: 7),
                                  description,
                                  if (count != null) ...[
                                    const SizedBox(height: 5),
                                    count,
                                  ],
                                ],
                              ),
                              styleGroup,
                              Divider(height: 1, color: palette.lineSoft),
                              generateGroup,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverPreview(
    BuildContext context, {
    required double width,
    required double height,
  }) {
    final palette = context.palette;
    if (_coverPng.isEmpty) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: palette.paperDeep.withValues(alpha: .35),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: palette.line),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.add_photo_alternate_outlined,
              size: 34,
              color: palette.inkFaint,
            ),
            const SizedBox(height: 8),
            Text(
              '选择自己的封面',
              style: TextStyle(fontSize: 12, color: palette.inkSoft),
            ),
            const SizedBox(height: 3),
            Text(
              '可留空',
              style: TextStyle(fontSize: 11, color: palette.inkFaint),
            ),
          ],
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: palette.shadowStrong.withValues(alpha: .45),
            blurRadius: 12,
            offset: const Offset(3, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.memory(
          _coverPng,
          key: const ValueKey('cover-preview'),
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _choiceGrid({
    required Map<String, String> values,
    required String selected,
    required ValueChanged<String> onTap,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth < 250 ? 2 : 3;
      final width = (constraints.maxWidth - 4 * (columns - 1)) / columns;
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final entry in values.entries)
            SizedBox(
              width: width,
              child: _MiniChoice(
                label: entry.value,
                selected: entry.key == selected,
                onTap: () => onTap(entry.key),
              ),
            ),
        ],
      );
    },
  );

  String get _fontLabel => deskFontPresets[_fontKey]?.label ?? '系统宋体（不嵌入）';

  String? get _fontFamily => deskFontPresets[_fontKey]?.family;

  Widget _layoutPage(bool wide, bool short) {
    return LayoutBuilder(
      builder: (context, box) {
        final sideBySide = box.maxWidth >= 760;
        final preview = _layoutPreviewCard(context);
        final controls = _layoutControlsCard(context, scroll: sideBySide);
        if (!sideBySide) {
          return SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(height: 360, child: preview),
                const SizedBox(height: 10),
                controls,
              ],
            ),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 5, child: preview),
            const SizedBox(width: 10),
            Expanded(flex: 4, child: controls),
          ],
        );
      },
    );
  }

  Widget _layoutPreviewCard(BuildContext context) {
    final palette = context.palette;
    final family = _fontFamily ?? DeskType.serif;
    final chapterTitle = widget.inspection?.outline?.volumes
        .expand((volume) => volume.chapters)
        .firstOrNull
        ?.title;
    final paragraphs = _chapterPreview
        .split(RegExp(r'\n\s*\n+'))
        .map((text) => text.trim())
        .where((text) => text.isNotEmpty)
        .take(28);
    final size = 15.5 * _fontSize / 100;
    final height = _lineHeight / 100;
    final indent = size * _indent / 10;
    final bodyStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: const ['净书阁宋体', 'SimSun'],
      fontSize: size,
      height: height,
      color: palette.ink,
      decoration: TextDecoration.none,
    );
    Widget paragraph(String text, {bool indentFirst = true}) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text.rich(
        TextSpan(
          children: [
            if (indentFirst && indent > 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: SizedBox(width: indent),
              ),
            TextSpan(text: text),
          ],
        ),
        style: bodyStyle,
      ),
    );
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '本书预览',
            note: chapterTitle?.trim().isNotEmpty == true
                ? chapterTitle!.trim()
                : '第一章',
            compact: true,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: palette.cardRaised,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: palette.line),
                boxShadow: [
                  BoxShadow(
                    color: palette.shadowSoft,
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  18 + _margin * 1.4,
                  22,
                  18 + _margin * 1.4,
                  22,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      chapterTitle?.trim().isNotEmpty == true
                          ? chapterTitle!.trim()
                          : '第一章',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: family,
                        fontFamilyFallback: const [
                          '净书阁宋体',
                          'SimSun',
                        ],
                        fontSize: size * 1.28,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_chapterPreviewLoading)
                      const DeskLoadingIndicator(
                        title: '正在读取第一章',
                        detail: '只读取预览所需的少量正文。',
                      )
                    else if (_chapterPreview.isEmpty)
                      Text('本章暂无正文预览。', style: bodyStyle)
                    else
                      for (final text in paragraphs) paragraph(text),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            '使用本书第一章检查字体、行高、页边距和缩进效果。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: palette.inkFaint,
            ),
          ),
        ],
      ),
    );
  }

  Widget _layoutControlsCard(BuildContext context, {required bool scroll}) {
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DeskSectionTitle('正文', note: '临时调整，不写回设置', compact: true),
          const SizedBox(height: 9),
          if (scroll)
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(right: 2),
                child: _layoutControls(context),
              ),
            )
          else
            _layoutControls(context),
        ],
      ),
    );
  }

  Widget _layoutControls(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskSegmented<String>(
          value: _layoutPreset,
          options: const [
            ('标准', '标准'),
            ('舒朗', '舒朗'),
            ('紧凑', '紧凑'),
            ('自定义', '自定义'),
          ],
          compact: true,
          expand: true,
          onChanged: (value) {
            final preset = _layoutPresets[value];
            setState(() {
              _layoutPreset = value;
              if (preset != null) {
                _fontSize = preset.fontSize;
                _lineHeight = preset.lineHeight;
                _margin = preset.margin;
                _indent = preset.indent;
              }
            });
          },
        ),
        const SizedBox(height: 9),
        Text(
          '阅读器排版',
          style: TextStyle(
            fontSize: 12.5,
            color: palette.inkSoft,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        DeskSegmented<String>(
          value: _readerLayout,
          options: const [
            ('standard', '两端对齐'),
            ('no-indent', '无缩进'),
            ('preserve', '保留换行'),
          ],
          compact: true,
          expand: true,
          onChanged: (value) => setState(() => _readerLayout = value),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Text(
              '字体',
              style: TextStyle(
                fontSize: 12.5,
                color: palette.inkSoft,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            Text(
              _fontLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: palette.cinnabar),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 10) / 3;
            return Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final entry in deskFontPresets.entries)
                  SizedBox(
                    width: width,
                    child: _MiniChoice(
                      label: entry.key == 'none' ? '不嵌入' : entry.value.label,
                      selected: entry.key == _fontKey,
                      onTap: () => setState(() => _fontKey = entry.key),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        DeskLabeledSlider(
          label: '字号',
          valueLabel: '$_fontSize%',
          value: _fontSize.toDouble(),
          min: 60,
          max: 200,
          divisions: 28,
          onChanged: (value) => setState(() {
            _fontSize = value.round();
            _layoutPreset = '自定义';
          }),
        ),
        DeskLabeledSlider(
          label: '行高',
          valueLabel: (_lineHeight / 100).toStringAsFixed(2),
          value: _lineHeight.toDouble(),
          min: 100,
          max: 300,
          divisions: 40,
          onChanged: (value) => setState(() {
            _lineHeight = value.round();
            _layoutPreset = '自定义';
          }),
        ),
        DeskLabeledSlider(
          label: '左右边距',
          valueLabel: '${(_margin / 10).toStringAsFixed(1)}em',
          value: _margin.toDouble(),
          min: 1,
          max: 40,
          divisions: 40,
          onChanged: (value) => setState(() {
            _margin = value.round();
            _layoutPreset = '自定义';
          }),
        ),
        DeskLabeledSlider(
          label: '首行缩进',
          valueLabel: '${(_indent / 10).toStringAsFixed(1)}em',
          value: _indent.toDouble(),
          min: 0,
          max: 40,
          divisions: 8,
          onChanged: (value) => setState(() {
            _indent = value.round();
            _layoutPreset = '自定义';
          }),
        ),
        const SizedBox(height: 2),
        Tooltip(
          message: '在正文开头增加一页可点击的目录，方便阅读器内快速跳转章节。',
          child: DeskCheck(
            value: _tocPage,
            label: '正文目录页',
            note: '悬停查看说明',
            onChanged: (value) => setState(() => _tocPage = value),
          ),
        ),
        Tooltip(
          message: '把连续的非空原文行合并为一段，遇到空行再分段；适合被硬换行切断的文本。',
          child: DeskCheck(
            value: _mergeLines,
            label: '合并软换行',
            note: '空行分段',
            onChanged: (value) => setState(() => _mergeLines = value),
          ),
        ),
        Tooltip(
          message: '重新导出时生成新的书籍标识，避免阅读器继续使用旧缓存中的排版或封面。',
          child: DeskCheck(
            value: _refreshIdentifier,
            label: '刷新书籍标识',
            note: '避免阅读器旧缓存',
            onChanged: (value) =>
                setState(() => _refreshIdentifier = value),
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => setState(() => _customCssOpen = !_customCssOpen),
          borderRadius: BorderRadius.circular(5),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: palette.cardSoft,
              border: Border.all(color: palette.line),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              children: [
                Text(
                  '自定义 CSS',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: palette.inkSoft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Icon(
                  _customCssOpen
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 20,
                  color: palette.cinnabar,
                ),
              ],
            ),
          ),
        ),
        if (_customCssOpen) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _customCss,
            minLines: 3,
            maxLines: 5,
            style: const TextStyle(
              fontSize: 12,
              fontFamily: DeskType.sans,
              height: 1.45,
            ),
            decoration: const InputDecoration(
              hintText: '留空则不追加，例如：p { color: #333; }',
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '追加到电子书样式表，最多 64 KiB。',
            style: TextStyle(fontSize: 10.5, color: palette.inkFaint),
          ),
        ],
        const SizedBox(height: 5),
        Text(
          '字体只在选中时嵌入 EPUB，AZW3/KFX 由该 EPUB 转换；TXT 不受排版影响。两端对齐/无缩进使用内联样式与全角空格缩进，阅读器兼容性更好；保留换行沿用原始空白。',
          style: TextStyle(fontSize: 11, height: 1.5, color: palette.inkFaint),
        ),
      ],
    );
  }

  String get _exportTitle {
    final value = _title.text.trim();
    return value.isEmpty ? _name : value;
  }

  String get _exportFormat => _format;

  Widget _exportPage(bool wide, bool short) {
    if (_saved != null) {
      final actions = <Widget>[
        OutlinedButton(
          onPressed: () {
            setState(() => _saved = null);
            if (widget.embedded) widget.onStepChanged?.call(5);
          },
          child: const Text('另存一份'),
        ),
        if (widget.embedded)
          FilledButton(
            onPressed: () => _switch(_Tab.cleanup),
            child: const Text('返回清理'),
          )
        else
          FilledButton(onPressed: _close, child: const Text('完成')),
      ];
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DeskCard(
            padding: const EdgeInsets.all(24),
            child: _message(_saved!, actions),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final fill = box.maxWidth >= 1040 && box.maxHeight >= 520;
        if (fill) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 7,
                child: _exportCoverCard(context, fillHeight: true),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 5,
                child: _exportDetails(context, fillHeight: true),
              ),
            ],
          );
        }
        final cover = _exportCoverCard(context, fillHeight: false);
        final details = _exportDetails(context, fillHeight: false);
        return SingleChildScrollView(
          child: box.maxWidth >= 980
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: cover),
                    const SizedBox(width: 12),
                    Expanded(flex: 5, child: details),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [cover, const SizedBox(height: 10), details],
                ),
        );
      },
    );
  }

  Widget _exportCoverCard(BuildContext context, {required bool fillHeight}) {
    final palette = context.palette;
    final preview = _exportCoverPreview(context);
    final title = Text(
      _title.text.trim().isEmpty ? '未填写书名' : _title.text.trim(),
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: DeskType.serif,
        fontFamilyFallback: const ['SimSun'],
        fontSize: 13,
        color: palette.inkSoft,
      ),
    );
    const header = DeskSectionTitle('封面', note: '导出后显示在书架上', compact: true);
    if (!fillHeight) {
      return DeskCard(
        key: const ValueKey('export-cover-card'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 12),
            Center(child: SizedBox(width: 300, height: 400, child: preview)),
            const SizedBox(height: 9),
            title,
          ],
        ),
      );
    }
    return DeskCard(
      key: const ValueKey('export-cover-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 10),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 380,
                  maxHeight: 500,
                ),
                child: AspectRatio(aspectRatio: 3 / 4, child: preview),
              ),
            ),
          ),
          const SizedBox(height: 10),
          title,
        ],
      ),
    );
  }

  Widget _exportCoverPreview(BuildContext context) {
    final palette = context.palette;
    if (_coverPng.isEmpty) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.paperDeep.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: palette.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '书',
              style: TextStyle(
                fontFamily: DeskType.serif,
                fontSize: 68,
                color: palette.inkFaint.withValues(alpha: .68),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '还没有封面',
              style: TextStyle(fontSize: 12, color: palette.inkFaint),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => _switch(_Tab.info),
              child: const Text('去第 4 步生成'),
            ),
          ],
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: palette.shadowStrong.withValues(alpha: .55),
            blurRadius: 22,
            offset: const Offset(5, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.memory(
          _coverPng,
          key: const ValueKey('cover-preview'),
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _exportDetails(BuildContext context, {required bool fillHeight}) {
    final palette = context.palette;
    final title = _exportTitle;
    final ext = _exportFormat;
    final fileName = '${_safeFileBase(title)}.$ext';
    final author = _author.text.trim();
    final translator = _translator.text.trim();
    final subjects = _subjects.text.trim();
    final extracted = !widget.path.toLowerCase().endsWith('.txt');
    final layoutLine = _formatted
        ? '$_fontLabel · $_fontSize% · 行高 ${(_lineHeight / 100).toStringAsFixed(2)}'
        : 'TXT 纯文本 · 不应用排版';
    final description = switch (_format) {
      'txt' => '按 UTF-8 编码另存纯文本，保留未修改行的原始换行。',
      'epub' =>
        extracted
            ? '按提取后的正文生成 EPUB，不保留原书插图、样式和附件。'
            : '按整理后的正文生成 EPUB 3，包含卷章导航、书目信息、封面和排版。',
      'azw3' || 'kfx' =>
        extracted
            ? '整理后的书稿会转成 Kindle 可打开的文件。原书里的图片和旧版式不会带入。'
            : '整理后的正文、目录、书名和封面会一起保存为 Kindle 可打开的文件。',
      _ => '',
    };
    final formatNote = switch (_format) {
      'txt' => 'TXT 不受书目、排版和字体影响。',
      'epub' => 'EPUB 3 可直接阅读，也可作为本地转换的中间格式。',
      'azw3' => '适用于 Kindle 设备和阅读应用。',
      'kfx' => '适用于较新的 Kindle 设备和阅读应用；不同设备的封面和目录显示可能略有差异。',
      _ => '',
    };
    final output = _outputDirectory.text.trim();
    final summarySection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeskSectionTitle('书目', compact: true),
        const SizedBox(height: 7),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: DeskType.serif,
            fontFamilyFallback: const ['SimSun'],
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (author.isNotEmpty) author else '作者未填写',
            if (translator.isNotEmpty) '译 $translator',
            if (widget.volumeCount != null && widget.chapterCount != null)
              '${widget.volumeCount} 卷 ${widget.chapterCount! + _splits.length} 章${_splits.isNotEmpty ? '（含人工切分 ${_splits.length} 处）' : ''}',
          ].join('  ·  '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: palette.inkSoft),
        ),
        const SizedBox(height: 7),
        _exportInfoLine(context, '文件名', fileName),
        _exportInfoLine(context, '排版', layoutLine),
        if (subjects.isNotEmpty) _exportInfoLine(context, '分类', subjects),
        const SizedBox(height: 6),
        Divider(height: 1, color: palette.lineSoft),
        const SizedBox(height: 6),
        Text(
          '自动清理 $_automatic 条 · 保留原文 ${_keptLines.length} 条 · 手工修订 ${_manual.length + _decisions.length} 项${_splits.isNotEmpty ? ' · 人工切分 ${_splits.length} 处' : ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.45,
            color: palette.inkFaint,
          ),
        ),
      ],
    );
    final formatSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeskSectionTitle('导出格式', compact: true),
        const SizedBox(height: 8),
        DeskSegmented<String>(
          value: _format,
          options: const [
            ('epub', 'EPUB 3'),
            ('azw3', 'AZW3'),
            ('kfx', 'KFX'),
            ('txt', 'UTF-8 TXT'),
          ],
          onChanged: _busy
              ? null
              : (value) => setState(() {
                  if (deskExportFormats.contains(value)) _format = value;
                }),
          compact: true,
          expand: true,
        ),
        const SizedBox(height: 7),
        Text(
          description,
          style: TextStyle(fontSize: 11.5, height: 1.5, color: palette.inkSoft),
        ),
        const SizedBox(height: 5),
        Text(
          formatNote,
          style: TextStyle(fontSize: 11, color: palette.inkFaint),
        ),
      ],
    );
    final destinationSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeskSectionTitle('保存到', compact: true),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('export-directory'),
          controller: _outputDirectory,
          style: const TextStyle(fontSize: 11.5, fontFamily: DeskType.sans),
          decoration: const InputDecoration(
            hintText: '选择输出文件夹',
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          ),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 7,
          runSpacing: 6,
          children: [
            OutlinedButton(
              onPressed: _pickOutputDirectory,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
              ),
              child: const Text('选择文件夹'),
            ),
            TextButton(
              onPressed: () => setState(
                () => _outputDirectory.text =
                    widget.preferences.effectiveOutputDirectory,
              ),
              child: const Text('恢复默认'),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          output.isEmpty ? '将导出：$fileName' : '将导出：$fileName（目标已存在时引擎会拒绝覆盖）',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, height: 1.5, color: palette.inkFaint),
        ),
        if (!widget.embedded) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.save_alt_rounded, size: 17),
              label: const Text('开始导出'),
            ),
          ),
        ] else ...[
          const SizedBox(height: 7),
          Text(
            '确认后点击右下角「导出并完成」。',
            style: TextStyle(fontSize: 11, color: palette.inkFaint),
          ),
        ],
      ],
    );
    if (!fillHeight) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskCard(
            key: const ValueKey('export-details-card'),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
            child: summarySection,
          ),
          const SizedBox(height: 9),
          DeskCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
            child: formatSection,
          ),
          const SizedBox(height: 9),
          DeskCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
            child: destinationSection,
          ),
        ],
      );
    }
    return DeskCard(
      key: const ValueKey('export-details-card'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: LayoutBuilder(
        builder: (context, box) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  summarySection,
                  Divider(height: 1, color: palette.lineSoft),
                  formatSection,
                  Divider(height: 1, color: palette.lineSoft),
                  destinationSection,
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _exportInfoLine(BuildContext context, String label, String value) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: palette.inkSoft,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CleanSectionButton extends StatelessWidget {
  const _CleanSectionButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.warning = false,
    this.badge,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool warning;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = warning ? palette.warning : palette.cinnabar;
    return Material(
      color: warning
          ? palette.warningWash
          : selected
          ? palette.cinnabarWash
          : palette.cardRaised,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: warning
                  ? color
                  : selected
                  ? color
                  : palette.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (warning) ...[
                Icon(Icons.priority_high_rounded, color: color, size: 16),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected || warning
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: warning
                      ? color
                      : selected
                      ? palette.cinnabar
                      : palette.inkSoft,
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$badge',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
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

class _ReviewChoice extends StatelessWidget {
  const _ReviewChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(4);
    return Material(
      color: selected ? color.withValues(alpha: .14) : palette.cardRaised,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: selected ? color : palette.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? color : palette.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewNavItem extends StatelessWidget {
  const _ReviewNavItem({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.expanded,
    required this.expandKey,
    required this.expandTooltip,
    required this.dotColor,
    required this.onTap,
    required this.onToggleExpand,
  });

  final String label;
  final int count;
  final bool selected;
  final bool expanded;
  final Key expandKey;
  final String expandTooltip;
  final Color dotColor;
  final VoidCallback onTap;
  final VoidCallback onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(5);
    return Material(
      color: selected ? palette.cinnabarWash : Colors.transparent,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(5, 4, 2, 4),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(
              color: selected
                  ? palette.cinnabar.withValues(alpha: .35)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? palette.cinnabar : palette.inkSoft,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'Consolas',
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: selected ? palette.cinnabar : palette.inkFaint,
                ),
              ),
              Tooltip(
                message: expandTooltip,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: expandKey,
                    borderRadius: BorderRadius.circular(4),
                    onTap: onToggleExpand,
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: Icon(
                        expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 15,
                        color: selected ? palette.cinnabar : palette.inkFaint,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewCategoryItem extends StatelessWidget {
  const _ReviewCategoryItem({
    super.key,
    required this.line,
    required this.reason,
    required this.selected,
    required this.onTap,
  });

  final int line;
  final String reason;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(4);
    final label = reason.trim().isEmpty ? '清理建议' : reason.trim();
    return Tooltip(
      message: '第 $line 行 · $label',
      child: Material(
        color: selected ? palette.cinnabarWash : Colors.transparent,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 23,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Text(
              '行 $line · $label',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                height: 1.15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? palette.cinnabar : palette.inkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewPagerButton extends StatelessWidget {
  const _ReviewPagerButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 18,
            height: 18,
            child: Icon(
              icon,
              size: 14,
              color: enabled
                  ? palette.inkSoft
                  : palette.inkFaint.withValues(alpha: .35),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewFootButton extends StatelessWidget {
  const _ReviewFootButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(5);
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Material(
        color: palette.cardRaised,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Container(
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(color: palette.line),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: palette.inkSoft),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewLineToggle extends StatelessWidget {
  const _ReviewLineToggle({
    super.key,
    required this.label,
    required this.clean,
    required this.onTap,
  });

  final String label;
  final bool clean;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = clean ? palette.cinnabar : palette.jade;
    final shape = BorderRadius.circular(4);
    return Material(
      color: clean ? palette.cinnabarWash : palette.jadeWash,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: color.withValues(alpha: .6)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniChoice extends StatelessWidget {
  const _MiniChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(4);
    return Material(
      color: selected ? palette.cinnabarWash : palette.cardRaised,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(
              color: selected ? palette.cinnabar : palette.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? palette.cinnabar : palette.inkSoft,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }
}

String _safeFileBase(String input) {
  var value = input
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  value = value.replaceFirst(RegExp(r'[. ]+$'), '');
  if (value.isEmpty) return '未命名';
  if (RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
    caseSensitive: false,
  ).hasMatch(value)) {
    return '净书阁-$value';
  }
  return value;
}

class _SplitDialog extends StatefulWidget {
  const _SplitDialog({
    required this.chapter,
    required this.loadLines,
    required this.loadPlan,
    required this.preview,
  });

  final _LargeChapter chapter;
  final Future<bridge.BodyRange> Function(int startLine, int count) loadLines;
  final Future<bridge.SplitPlan> Function() loadPlan;
  final Future<bridge.SplitPreview> Function(int line, String heading) preview;

  @override
  State<_SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<_SplitDialog> {
  static const _pageSize = 120;
  final _line = TextEditingController();
  final _heading = TextEditingController();
  final _body = <String>[];
  bridge.SplitPlan? _plan;
  String? _planError;
  int _bodyStart = 0;
  int _lineValue = 0;
  int _bodyRequest = 0;
  bool _planLoading = true;
  bool _bodyLoading = false;
  bool _more = false;
  bool _applying = false;
  String? _error;
  String? _bodyError;

  int get _start => widget.chapter.startLine;
  int get _end => widget.chapter.endLineInclusive;

  @override
  void initState() {
    super.initState();
    _heading.text = _defaultSplitHeading(
      widget.chapter.chapter,
      widget.chapter.chapterIndex,
    );
    _lineValue = _start + 1;
    _line.text = '$_lineValue';
    unawaited(_loadPlan());
    unawaited(_loadBody(_lineValue));
  }

  @override
  void dispose() {
    _line.dispose();
    _heading.dispose();
    super.dispose();
  }

  Future<void> _loadPlan() async {
    try {
      final plan = await widget.loadPlan();
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _planLoading = false;
        _planError = null;
      });
      final cuts = plan.cuts;
      if (cuts.isNotEmpty && _lineValue == _start + 1) {
        _selectCut(cuts.first);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _planLoading = false;
          _planError = error is String ? error : '未能获取切分方案。';
        });
      }
    }
  }

  Future<void> _loadBody(int start, {bool append = false}) async {
    if (start > _end) {
      if (mounted) setState(() => _more = false);
      return;
    }
    final request = ++_bodyRequest;
    final count = math.min(_pageSize, _end - start + 1);
    setState(() {
      _bodyLoading = true;
      if (!append) _bodyError = null;
    });
    try {
      final range = await widget.loadLines(start, count);
      if (!mounted || request != _bodyRequest) return;
      setState(() {
        if (!append) {
          _bodyStart = start;
          _body.clear();
        }
        _body.addAll(range.lines);
        _more = _body.isEmpty ? false : _bodyStart + _body.length - 1 < _end;
        _bodyLoading = false;
      });
    } on Object catch (error) {
      if (!mounted || request != _bodyRequest) return;
      setState(() {
        _bodyLoading = false;
        _bodyError = error is String ? error : '正文读取失败。';
      });
    }
  }

  bridge.SplitCut? _plannedCut(int line) {
    for (final cut in _plan?.cuts ?? const <bridge.SplitCut>[]) {
      if (cut.line == line) return cut;
    }
    return null;
  }

  void _selectCut(bridge.SplitCut cut) {
    if (cut.line <= _start || cut.line > _end) {
      setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}–$_end 行）。');
      return;
    }
    setState(() {
      _lineValue = cut.line;
      _line.text = '${cut.line}';
      _heading.text = cut.heading;
      _error = null;
    });
    unawaited(_loadBody(math.max(_start + 1, cut.line - 40)));
  }

  void _selectLine(int line, {bool loadBody = true}) {
    if (line <= _start || line > _end) {
      setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}–$_end 行）。');
      return;
    }
    final planned = _plannedCut(line);
    setState(() {
      _lineValue = line;
      _line.text = '$line';
      if (planned != null) _heading.text = planned.heading;
      _error = null;
    });
    if (loadBody) {
      unawaited(_loadBody(math.max(_start + 1, line - 40)));
    }
  }

  void _jumpToLine() {
    final line = int.tryParse(_line.text.trim());
    if (line == null) {
      setState(() => _error = '请输入从 1 开始的原稿行号。');
      return;
    }
    _selectLine(line);
  }

  String? get _selectedPreview {
    final cut = _plannedCut(_lineValue);
    if (cut != null) return cut.preview;
    final index = _lineValue - _bodyStart;
    if (index >= 0 && index < _body.length) {
      final preview = _body[index].trim();
      return preview.isEmpty ? null : preview;
    }
    return null;
  }

  void _applyMany(List<bridge.SplitCut> cuts) {
    if (cuts.isEmpty) {
      setState(() => _error = '没有可应用的切分点。');
      return;
    }
    final entries = <_SplitEntry>[];
    for (final cut in cuts) {
      if (cut.line <= _start || cut.line > _end) {
        setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}–$_end 行）。');
        return;
      }
      if (cut.heading.trim().isEmpty || cut.replacement.isEmpty) {
        setState(() => _error = '建议切分方案缺少标题行，请手动选行并校验。');
        return;
      }
      entries.add(
        _SplitEntry(
          line: cut.line,
          chapterIndex: widget.chapter.chapterIndex,
          heading: cut.heading,
          replacement: cut.replacement,
          secondUnits: cut.units,
          natural: cut.natural,
        ),
      );
    }
    Navigator.of(context).pop(entries);
  }

  Future<void> _apply() async {
    final line = int.tryParse(_line.text.trim());
    if (line == null || line <= _start || line > _end) {
      setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}–$_end 行）。');
      return;
    }
    final heading = _heading.text.trim();
    if (heading.isEmpty) {
      setState(() => _error = '请填写新章节标题行。');
      return;
    }
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final result = await widget.preview(line, heading);
      if (!mounted) return;
      final planned = _plannedCut(line);
      Navigator.of(context).pop([
        _SplitEntry(
          line: result.line,
          chapterIndex: widget.chapter.chapterIndex,
          heading: result.heading,
          replacement: result.replacement,
          firstUnits: result.firstUnits,
          secondUnits: result.secondUnits,
          natural: planned != null && planned.heading == heading
              ? planned.natural
              : false,
        ),
      ]);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _applying = false;
          _error = error is String ? error : '切分未能通过校验，请换一行或调整标题。';
        });
      }
    }
  }

  Widget _planWidget() {
    final palette = context.palette;
    final plan = _plan;
    if (_planLoading) {
      return Text(
        '正在生成建议方案（自然边界优先、最少刀数）…',
        style: TextStyle(fontSize: 12, color: palette.inkSoft),
      );
    }
    if (plan == null) {
      return Text(
        '${_planError ?? '未能获取切分方案。'}仍可在下方点选正文行并手工填写标题后校验。',
        style: TextStyle(fontSize: 12, color: palette.warning),
      );
    }
    final accent = plan.mode == 'suggest' ? palette.jade : palette.warning;
    final label = switch (plan.mode) {
      'keep' => '建议确认保留',
      'both' => '可切，但建议保留',
      _ => '建议切分',
    };
    final cuts = plan.cuts;
    final maxSegment = plan.segments.fold<int>(0, math.max);
    final residual = plan.segments.where((units) => units > 20000).length;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  plan.reason,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: palette.ink,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
            ],
          ),
          if (cuts.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              '建议方案：共 ${cuts.length} 刀 → ${plan.segments.length} 段；最大约 ${_formatCount(maxSegment)} 字；自然切点 ${plan.naturalCuts} 处、段落补齐 ${plan.paragraphCuts} 处。',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            if (residual > 0) ...[
              const SizedBox(height: 3),
              Text(
                '预计仍有 $residual 段超过 2 万字：可应用后继续切分，或直接确认保留。',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.warning,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ],
          ] else ...[
            const SizedBox(height: 5),
            Text(
              plan.mode == 'keep'
                  ? '此章暂无批量切点（默认保留）。如确需切分，请在下方点选正文行、填写标题并校验。'
                  : '未找到可直接批量应用的切点，或插入新章会影响后续目录。请确认保留，或在下方手动选行切分。',
              style: TextStyle(
                fontSize: 12,
                color: palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
          ],
          if (cuts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final cut in cuts)
                  OutlinedButton(
                    key: ValueKey('split-suggestion-${cut.line}'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                      backgroundColor: _lineValue == cut.line
                          ? palette.cinnabarWash
                          : null,
                      textStyle: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () => _selectCut(cut),
                    child: Text(
                      '第 ${cut.line} 行 · ${cut.natural ? '自然' : '段落'} · 新章约 ${_formatCount(cut.units)} 字',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '“自然”优先按卷、部、篇、章、节等标题分组；“段落”仅在长段内部补齐。“仅应用自然切点”可只采用自然边界。',
              style: TextStyle(
                fontSize: 11.5,
                color: palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bodyView() {
    final palette = context.palette;
    if (_bodyLoading && _body.isEmpty) {
      return const SizedBox(
        height: 220,
        child: Center(
          child: DeskLoadingIndicator(title: '正在读取正文', detail: '请稍候。'),
        ),
      );
    }
    if (_bodyError != null && _body.isEmpty) {
      return SizedBox(
        height: 220,
        child: Center(
          child: Text(
            '正文暂不可读：$_bodyError',
            style: TextStyle(color: palette.warning),
          ),
        ),
      );
    }
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: palette.cardSoft,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListView.builder(
        itemCount: _body.length + (_more ? 1 : 0),
        itemBuilder: (_, index) {
          if (index == _body.length) {
            return Center(
              child: TextButton(
                onPressed: _bodyLoading
                    ? null
                    : () => _loadBody(_bodyStart + _body.length, append: true),
                child: Text(_bodyLoading ? '正在读取…' : '加载更多正文'),
              ),
            );
          }
          final line = _bodyStart + index;
          final text = _body[index];
          final selectable = text.trim().isNotEmpty;
          final selected = line == _lineValue;
          final planned = _plannedCut(line);
          return InkWell(
            key: ValueKey('split-body-$line'),
            onTap: selectable ? () => _selectLine(line, loadBody: false) : null,
            child: Container(
              color: selected ? palette.cinnabarWash : null,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      '$line',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: selected ? palette.cinnabar : palette.inkFaint,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: selectable ? palette.ink : palette.inkFaint,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  if (planned != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        planned.natural ? '自然切点' : '段落切点',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: planned.natural
                              ? palette.jade
                              : palette.warning,
                          fontFamily: DeskType.sans,
                          fontFamilyFallback: DeskType.fallback,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final preview = _selectedPreview;
    final plan = _plan;
    final cuts = plan?.cuts ?? const <bridge.SplitCut>[];
    final natural = cuts.where((cut) => cut.natural).toList();
    final showNatural = natural.isNotEmpty && natural.length < cuts.length;
    return AlertDialog(
      scrollable: true,
      title: Text('人工切分 · ${widget.chapter.position}'),
      content: SizedBox(
        width: 640,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.chapter.displayTitle} · 约 ${_formatCount(widget.chapter.units)} 字 · 第 $_start–$_end 行',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '切分会在所选行之前插入一个“新章节标题行”，原章与后续章顺序保持不变。可先应用上面的最少刀方案，也可在下方手动选行；应用后仍可继续切分或取消后确认保留。',
              style: TextStyle(
                fontSize: 12,
                color: palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '建议方案（自然边界优先、最少刀数）',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            _planWidget(),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('split-line'),
                    controller: _line,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '切分行（原稿行号）',
                      helperText: '只接受该章正文内的非空行；新标题行会插入到它前面。',
                    ),
                    onChanged: (value) {
                      final line = int.tryParse(value.trim());
                      if (line != null && line != _lineValue) {
                        setState(() => _lineValue = line);
                      }
                    },
                    onSubmitted: (_) => _jumpToLine(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _bodyLoading ? null : _jumpToLine,
                  child: const Text('定位正文'),
                ),
              ],
            ),
            if (preview != null) ...[
              const SizedBox(height: 3),
              Text(
                '切分点预览：$preview',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: palette.inkSoft,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '正文（点选一行作为切分点）',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            _bodyView(),
            if (_bodyError != null && _body.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _bodyError!,
                style: TextStyle(fontSize: 12, color: palette.warning),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '新章节标题行',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            TextField(
              key: const ValueKey('split-heading'),
              controller: _heading,
              maxLength: 120,
              decoration: const InputDecoration(
                helperText: '默认按原标题或原章号生成；点选建议切点时自动带入；若无法识别，可改为“第X章 标题”等本书格式。',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                key: const ValueKey('split-error'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.cinnabar,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (showNatural)
          OutlinedButton(
            key: const ValueKey('split-apply-natural'),
            onPressed: _applying ? null : () => _applyMany(natural),
            child: Text('仅应用自然切点（${natural.length} 处）'),
          ),
        if (cuts.isNotEmpty)
          FilledButton(
            key: const ValueKey('split-apply-all'),
            onPressed: _applying ? null : () => _applyMany(cuts),
            child: Text(
              plan!.mode == 'both'
                  ? '仍要切分：应用全部（${cuts.length} 处）'
                  : '应用全部建议（${cuts.length} 处）',
            ),
          ),
        if (cuts.isEmpty)
          FilledButton(
            key: const ValueKey('split-apply'),
            onPressed: _applying ? null : _apply,
            child: Text(_applying ? '校验中…' : '校验并应用切分'),
          )
        else
          OutlinedButton(
            key: const ValueKey('split-apply'),
            onPressed: _applying ? null : _apply,
            child: Text(_applying ? '校验中…' : '校验并应用切分'),
          ),
      ],
    );
  }
}

class _LineDialog extends StatefulWidget {
  const _LineDialog({
    required this.line,
    required this.original,
    required this.next,
    this.canRemove = false,
    this.initialReplacement,
  });
  final int line;
  final String original;
  final String? next;
  final bool canRemove;
  final String? initialReplacement;
  @override
  State<_LineDialog> createState() => _LineDialogState();
}

({int width, int height})? _pngDimensions(Uint8List bytes) {
  if (bytes.length < 45) return null;
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  int? width;
  int? height;
  var sawIdat = false;
  var sawIend = false;
  while (offset + 12 <= bytes.length) {
    final length = data.getUint32(offset, Endian.big);
    final end = offset + 12 + length;
    if (end > bytes.length) return null;
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    if (offset == 8) {
      if (type != 'IHDR' || length != 13) return null;
      width = data.getUint32(offset + 8, Endian.big);
      height = data.getUint32(offset + 12, Endian.big);
      if (width == 0 ||
          height == 0 ||
          width > 16384 ||
          height > 16384 ||
          width * height > 64000000) {
        return null;
      }
    } else if (type == 'IHDR') {
      return null;
    } else if (type == 'IDAT') {
      sawIdat = true;
    } else if (type == 'IEND') {
      if (length != 0) return null;
      sawIend = true;
      offset = end;
      break;
    }
    offset = end;
  }
  if (width == null ||
      height == null ||
      !sawIdat ||
      !sawIend ||
      offset != bytes.length) {
    return null;
  }
  return (width: width, height: height);
}

bool _validBodyEdit(String value) {
  if (value.isEmpty) return true;
  if (value.contains('\r') ||
      value.contains('\x00') ||
      utf8.encode(value).length > 256 * 1024) {
    return false;
  }
  final lines = value.split('\n');
  return lines.length <= 64 &&
      lines.every((s) => s.trim().isNotEmpty && utf8.encode(s).length <= 16384);
}

class _LineDialogState extends State<_LineDialog> {
  String? _invalid;
  void _submit() {
    final value = _replacement.text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final replacement = value.endsWith('\n')
        ? value.substring(0, value.length - 1)
        : value;
    if (value == '\n' || !_validBodyEdit(replacement)) {
      setState(() => _invalid = '最多 64 个非空行，每行 16 KiB，合计 256 KiB。');
      return;
    }
    Navigator.pop(context, (replacement: replacement, remove: false));
  }

  late final TextEditingController _replacement = TextEditingController(
    text: widget.initialReplacement ?? widget.original,
  );
  @override
  void dispose() {
    _replacement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('原稿第 ${widget.line} 行'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('指纹核对后的原文'),
            const SizedBox(height: 6),
            SelectableText(widget.original),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('body-replacement'),
              controller: _replacement,
              minLines: 3,
              maxLines: 8,
              decoration: InputDecoration(
                errorText: _invalid,
                errorMaxLines: 3,
                labelText: '修订内容（可多行；留空删除此行；最多 64 行）',
                helperText: '每行需为正文，原稿章节标题和分隔线不可编辑。',
              ),
            ),
            if (widget.next != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  '下一行：${widget.next}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      if (widget.canRemove)
        OutlinedButton(
          key: const ValueKey('body-remove-manual'),
          onPressed: () =>
              Navigator.pop(context, (replacement: null, remove: true)),
          child: const Text('撤销该行修订'),
        ),
      if (widget.next != null)
        OutlinedButton(
          onPressed: () =>
              Navigator.pop(context, (replacement: null, remove: false)),
          child: const Text('与下一行接句'),
        ),
      FilledButton(onPressed: _submit, child: const Text('加入修订')),
    ],
  );
}
