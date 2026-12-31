import 'dart:async';

import 'package:jingshuge_reader_profile/paragraph_preview.dart';
import 'package:jingshuge_cover_art/reader_preview_body.dart';

import 'package:jingshuge_cover_art/export_preflight.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:jingshuge_cover_art/review_issue_navigation.dart';
import 'package:jingshuge_cover_art/review_batch_actions.dart';
import 'package:jingshuge_cleanup_review/cleanup_review.dart';

import 'package:file_selector/file_selector.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/reader_profile_picker.dart';
import 'package:jingshuge_cover_art/review_hit_text.dart';
import 'package:jingshuge_cover_art/review_category_badge.dart';
import 'package:jingshuge_cover_art/body_paragraph_picker.dart';
import 'package:jingshuge_cover_art/workflow_module.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api.dart' as bridge;
import 'book_inspection.dart';
import 'rust_book_inspection.dart' show engineFailure;
import 'cover_art.dart';
import 'desk_chrome.dart';
import 'desk_theme.dart';
import 'paged_rows.dart';
import 'desktop_data.dart';

part 'review_flow_widgets.dart';
part 'review_flow_split_dialog.dart';
part 'review_flow_line_dialog.dart';
part 'review_flow_session.dart';
part 'review_flow_review.dart';
part 'review_flow_export.dart';
part 'review_flow_presentation.dart';
part 'review_flow_cleanup_page.dart';
part 'review_flow_review_window.dart';
part 'review_flow_review_page.dart';
part 'review_flow_book_info.dart';
part 'review_flow_layout_page.dart';
part 'review_flow_export_page.dart';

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
    this.structureWorkspace = false,
    this.onReturnToOutline,
    this.onOpenStructureWorkspace,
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
    this.onPreferencesChanged,
    this.onStepChanged,
    this.onExportComplete,
    this.onExportLocation,
  });

  final String path;
  final String fingerprint;
  final BookInspection? inspection;
  final bool structureWorkspace;
  final VoidCallback? onReturnToOutline;
  final VoidCallback? onOpenStructureWorkspace;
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
  final ValueChanged<DesktopPreferences>? onPreferencesChanged;
  bool get embedded => onStepChanged != null;
  final ValueChanged<int>? onStepChanged;
  final ValueChanged<String>? onExportComplete;
  final ValueChanged<String>? onExportLocation;

  @override
  State<ReviewFlow> createState() => ReviewFlowState();
}

const desktopReviewWindowSpan = 200;

enum _Tab { cleanup, info, layout, save }

enum _CleanTab { review, large, protect, manual }

const _layoutPresets =
    <String, ({int fontSize, int lineHeight, int margin, int indent})>{
      '标准': (fontSize: 100, lineHeight: 180, margin: 11, indent: 20),
      '舒朗': (fontSize: 105, lineHeight: 165, margin: 13, indent: 20),
      '紧凑': (fontSize: 100, lineHeight: 150, margin: 8, indent: 20),
    };

const _largeChapterThreshold = oversizedChapterUnits;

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

class _ReviewDecisionSnapshot {
  const _ReviewDecisionSnapshot({
    required this.kept,
    required this.decision,
    required this.hasManual,
    required this.manual,
    required this.hasPreviousManual,
    required this.previousManual,
    required this.split,
  });

  final bool kept;
  final String? decision;
  final bool hasManual;
  final String? manual;
  final bool hasPreviousManual;
  final String? previousManual;
  final _SplitEntry? split;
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
  List<int>? _sourceCoverSource;
  Uint8List? _sourceCoverImageBytes;
  final _word = TextEditingController();
  final _line = TextEditingController();
  final _edit = TextEditingController();
  final ValueNotifier<int> _bookMetadataRevision = ValueNotifier<int>(0);
  final _decisions = <int, String>{};
  final _manual = <int, String?>{};
  final _splits = <int, _SplitEntry>{};
  Map<int, _ReviewDecisionSnapshot>? _lastReviewUndo;
  final Set<int> _reviewedLines = {};
  Set<int>? _lastReviewedUndo;
  final _largeConfirmed = <int>{};
  late List<_LargeChapter> _large;
  int get _count =>
      _decisions.length + _manual.length + _keptLines.length + _splits.length;
  int get _automatic =>
      _page == null ? 0 : _cleanupReviewState(_page!).progress.acceptedCleanup;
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
  bool _phonePreview = false;
  String _readerLayout = 'standard';
  late ReaderProfile _readerProfile = widget.preferences.readerProfile;
  bool _mergeLines = false;
  bool _preserveSourceCss = false;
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
  static const _reviewSpan = desktopReviewWindowSpan;
  static const _reviewCategories = CleanupReviewCategory.values;
  static final _illustrationPattern = RegExp(r'^\uE100[0-9]+\uE101$');
  String _reviewCategory = '全部';
  List<bridge.ReviewRow> _reviewInventory = const [];
  bool _inventoryComplete = false;
  bool _inventoryAttempted = false;
  bool _inventoryLoading = false;
  String? _inventoryError;
  int _inventoryRequest = 0;
  int _inventoryReadCount = 0;
  bool _reviewCollapsed = true;
  bool _categoryFocusInitialized = false;
  bool _categoryFocusScheduled = false;
  Map<String, int> _lastCategoryPending = {};

  String? _expandedReviewCategory;
  static const _categoryItemPageSize = 24;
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
  bool _waitingExportConfirmation = false;
  bool _stopping = false;
  String _chapterPreview = '';
  bool _chapterPreviewLoading = false;
  int _chapterPreviewRequest = 0;
  late String _format = normalizeDeskFormat(widget.preferences.defaultFormat);
  ({String title, String author, String format}) get simpleDraft =>
      (title: _title.text, author: _author.text, format: _format);
  Uint8List _cachedSourceCoverBytes(List<int> source) {
    if (!identical(source, _sourceCoverSource)) {
      _sourceCoverSource = source;
      _sourceCoverImageBytes = source is Uint8List
          ? source
          : Uint8List.fromList(source);
    }
    return _sourceCoverImageBytes!;
  }

  String? _error;
  String? _saved;
  bool _confirm = false;
  bool _confirmExit = false;
  VoidCallback? _pendingNavigation;
  Uint8List? _coverSessionSource;
  String _coverSessionBase64 = '';
  int? _draftLine;
  bool _inlineRevisionOpen = false;

  @override
  void initState() {
    super.initState();
    final inspectedLines = widget.inspection?.lineCount ?? 0;
    _reviewTotalLines = inspectedLines > 0 ? inspectedLines : null;
    _protected.addAll(widget.preferences.protectedWords);
    _draft.addAll(widget.preferences.protectedWords);
    _customEntries = List.unmodifiable(widget.preferences.customCleanupEntries);
    final profile = widget.preferences.readerProfile;
    if (profile != ReaderProfile.generic) {
      _applyProfileFields(profile);
    } else {
      _layoutPreset = _matchingLayoutPreset();
    }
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
    _title.addListener(_onBookMetadataChanged);
    _author.addListener(_onBookMetadataChanged);
    final restored = widget.initialSession;
    if (restored != null) {
      unawaited(_restoreSession(restored, showTab));
    } else {
      _applySourceMetadataFromInspection();
      _load(0, showTab: showTab);
      if (showTab == _Tab.layout) unawaited(_loadChapterPreview());
    }
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    widget.onStateChanged?.call();
  }

  void _applySourceMetadataFromInspection() {
    final info = widget.inspection;
    if (info == null) return;
    _translator.text = info.suggestedTranslator;
    _publisher.text = info.suggestedPublisher;
    _isbn.text = info.suggestedIsbn;
    _language.text = info.suggestedLanguage.isNotEmpty
        ? info.suggestedLanguage
        : 'zh-CN';
    _subjects.text = info.suggestedSubjects.join('、');
    _description.text = info.suggestedDescription;
  }

  void _onBookMetadataChanged() => _bookMetadataRevision.value++;

  void _applyProfileFields(ReaderProfile profile) {
    _readerProfile = profile;
    _mergeLines = profile.mergeLines;
    _readerLayout = profile.readerLayout;
    _tocPage = profile.tocPage;
    _fontSize = profile.fontSizePercent;
    _lineHeight = profile.lineHeightPercent;
    _margin = profile.pageMarginTenths;
    _indent = profile.firstLineIndentTenths;
    _layoutPreset = _matchingLayoutPreset();
  }

  bool usesReaderProfile(ReaderProfile profile) => _readerProfile == profile;

  /// Applies the complete preset snapshot so switching presets never leaves
  /// values behind from the previously selected reader.
  void applyReaderProfile(ReaderProfile profile) {
    setState(() => _applyProfileFields(profile));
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
    if (widget.path != oldWidget.path && widget.initialSession == null) {
      _applySourceMetadataFromInspection();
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

  bool _openStructureAfterLoad = false;
  int get pendingLargeCount => _pendingLarge.length;
  void openStructureCheck() {
    if (_saving) return;
    if (_busy) {
      _openStructureAfterLoad = true;
      return;
    }
    _openStructureAfterLoad = false;
    _beforeLeaving(() {
      setState(() {
        _tab = _Tab.cleanup;
        _cleanTab = _CleanTab.large;
      });
      widget.onStepChanged?.call(2);
    });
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
        content: const Text('可在「超大章」中切分或确认保留原文。若跳过，导出前仍需确认。'),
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
    _bookMetadataRevision.dispose();
    _goLine.dispose();
    _reviewWindowScroll.dispose();
    _reviewOutputScroll.dispose();
    super.dispose();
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
        readerPreviewLineLimit,
      );
      final range = await widget.loadLargeLines(
        path: widget.path,
        fingerprint: widget.fingerprint,
        startLine: chapter.startLine,
        count: count,
      );
      if (!mounted || request != _chapterPreviewRequest) return;
      final text = range.lines.skip(1).join('\n');
      setState(
        () => _chapterPreview = text.length > readerPreviewMaxRunes
            ? String.fromCharCodes(text.runes.take(readerPreviewMaxRunes))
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
}
