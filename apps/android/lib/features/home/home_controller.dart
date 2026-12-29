import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:jingshuge_cleanup_review/cleanup_review.dart';
import 'package:jingshuge_cleanup_review/review_page_cache.dart';
import 'package:flutter/services.dart';

import '../../core/engine/book_probe.dart';
import '../../core/engine/engine_failure.dart';
import '../../core/engine/engine_gateway.dart';
import '../../core/engine/export_options.dart';
import '../../core/engine/manual_revision.dart';
import '../../core/files/book_picker.dart';
import '../../core/library/book_library.dart';
import '../../core/platform/app_platform.dart';

/// UI-free state controller for the Android framework home page.
///
/// Host services are injected so tests can run without native libraries or
/// platform plugins.
class HomeController extends ChangeNotifier {
  HomeController({
    required AppPlatform platform,
    EngineGateway? engine,
    BookPicker? pickBook,
  }) : _platform = platform,
       _engine = engine ?? RustEngineGateway(platform),
       _pickBook = pickBook ?? pickBookDraft;

  final AppPlatform _platform;
  final EngineGateway _engine;
  final BookPicker _pickBook;
  bool _disposed = false;
  BookProbeResult? _cacheBook;
  ReviewPageCache<ReviewSuggestionsPage, CleanupSuggestion>? _reviewCache;
  int get reviewPreparedCount => _reviewCache?.loadedCount ?? 0;
  int? get reviewPreparedTotal => _reviewCache?.total;

  Future<ReviewSuggestionsPage> _readReview(
    BookProbeResult book, {
    int offset = 0,
  }) {
    if (!identical(_cacheBook, book)) {
      _clearReviewCache();
      _cacheBook = book;
      _reviewCache = ReviewPageCache(
        read: (offset) => _engine.reviewBook(book, offset: offset),
        rowsOf: (page) => page.rows,
        totalOf: (page) => page.total,
        lineOf: (row) => row.line,
        onProgress: _notify,
      );
    }
    return _reviewCache!.load(offset);
  }

  void _clearReviewCache() {
    _reviewCache?.dispose();
    _reviewCache = null;
    _cacheBook = null;
  }

  bool engineReady = false;
  String engineMessage = '正在连接 Rust 引擎…';
  String storageMessage = '正在准备应用数据目录…';
  bool probing = false;
  int importRequest = 0;
  BookProbeResult? probe;
  String? probeError;
  bool reviewing = false;
  bool exporting = false;
  bool reviewLoaded = false;
  int reviewTotal = 0;
  List<CleanupSuggestion> reviewRows = const [];
  final Set<int> acceptedLines = {};
  final Set<int> reviewedLines = {};
  final Set<int> _seenSuggestions = {};
  final Set<int> _keptSuggestions = {};
  bool _restoredSelection = false;
  Map<int, ({bool accepted, bool kept, bool reviewed})>? _batchUndo;
  bool get canUndoBatch => _batchUndo != null;

  Set<int> get keptLines => Set.unmodifiable(_keptSuggestions);

  void _applyReviewDefaults(List<CleanupSuggestion> rows) {
    for (final row in rows) {
      if (_restoredSelection && !acceptedLines.contains(row.line)) {
        _keptSuggestions.add(row.line);
      }
      if (_seenSuggestions.add(row.line) &&
          !_restoredSelection &&
          !_keptSuggestions.contains(row.line) &&
          CleanupReviewCategory.defaultDecisionForReason(
                row.reason,
                categoryCode: row.categoryCode,
              ) ==
              CleanupReviewDecision.acceptCleanup) {
        acceptedLines.add(row.line);
      }
    }
  }

  Future<List<String>> sourceContext(int start, int count) async {
    final book = probe;
    if (book == null) throw StateError('请先载入书稿。');
    final engine = _engine;
    if (engine is SourceContextReader) {
      return (engine as SourceContextReader).readSourceLines(
        book,
        start,
        count,
      );
    }
    return [
      for (var line = start; line < start + count; line++)
        (await engine.previewLine(book, line)).original,
    ];
  }

  String? reviewError;
  String? exportMessage;
  String privateCopyMessage = '选择书稿后会复制到应用私有目录。';

  String get platformId => _platform.id;
  String get engineLibrary => _engine.libraryName;

  Future<void> start() async {
    await Future.wait([_connectEngine(), _prepareStorage()]);
  }

  Future<void> _connectEngine() async {
    try {
      engineMessage = await _engine.connect();
      engineReady = true;
    } on Object catch (error) {
      debugPrint('Android engine connection failed: $error');
      engineReady = false;
      engineMessage = 'Rust 引擎尚未连接，请先同步共享引擎库后重试。';
    }
    _notify();
  }

  Future<void> _prepareStorage() async {
    try {
      final directory = await _platform.dataDirectory();
      storageMessage = directory?.path ?? '未取得应用私有目录。';
    } on Object catch (error) {
      debugPrint('Android storage probe failed: $error');
      storageMessage = '应用私有目录暂不可用。';
    }
    _notify();
  }

  Future<void> pickAndProbe({BookPicker? incoming, String? sourceName}) async {
    if (probing) return;
    probing = true;
    probeError = null;
    _notify();
    try {
      final file = await (incoming ?? _pickBook)();
      if (file == null) return;
      importRequest++;
      _notify();
      // 分享副本临时名形如 incoming-xxx.ext；有原始文件名时优先用原名推导书名与导出文件名。
      final cleanSourceName = sourceName?.trim();
      final probeName = cleanSourceName != null && cleanSourceName.isNotEmpty
          ? cleanSourceName
          : file.name;
      final parsed = await _engine.probeBook(name: probeName, path: file.path);
      _clearReviewCache();
      reviewing = false;
      probe = await _keepPrivateCopy(parsed, probeName);
      reviewRows = const [];
      acceptedLines.clear();
      reviewedLines.clear();
      _seenSuggestions.clear();
      _batchUndo = null;
      _keptSuggestions.clear();
      _restoredSelection = false;
      reviewLoaded = false;
      reviewTotal = 0;
      reviewError = null;
      exportMessage = null;
    } on BookProbeFailure catch (error) {
      if (incoming == null) probe = null;
      probeError = error.message;
    } on EngineFailure catch (error) {
      if (incoming == null) probe = null;
      probeError = error.message;
    } on Object catch (error) {
      debugPrint('Android book probe failed: $error');
      if (incoming == null) probe = null;
      probeError = '读取书稿时遇到问题，请稍后重试。';
    } finally {
      probing = false;
      _notify();
    }
  }

  /// Copies the picked draft into the private library so review, export and
  /// session restore keep working after the system clears the app cache.
  Future<BookProbeResult> _keepPrivateCopy(
    BookProbeResult book,
    String sourceName,
  ) async {
    try {
      final directory = await _platform.dataDirectory();
      if (directory == null) {
        privateCopyMessage = '应用私有目录不可用，本次会话不会自动恢复。';
        return book;
      }
      final copy = await BookLibrary(directory).store(
        sourcePath: book.path,
        fingerprint: book.fingerprint,
        sourceName: sourceName,
      );
      if (copy == null) {
        privateCopyMessage = '未能保存私有副本，本次会话不会自动恢复。';
        return book;
      }
      privateCopyMessage = '已保存私有副本，清理缓存后仍可继续编辑。';
      return book.withPath(copy);
    } on Object catch (error) {
      debugPrint('Android private copy failed: $error');
      privateCopyMessage = '未能保存私有副本，本次会话不会自动恢复。';
      return book;
    }
  }

  /// Restores a parsed book saved by an earlier session.
  void adoptProbe(
    BookProbeResult book, {
    Iterable<int>? accepted,
    Iterable<int>? kept,
  }) {
    _clearReviewCache();
    reviewing = false;
    probe = book;
    probeError = null;
    reviewRows = const [];
    reviewLoaded = false;
    reviewTotal = 0;
    reviewError = null;
    exportMessage = null;
    reviewedLines.clear();
    _seenSuggestions.clear();
    _batchUndo = null;
    _keptSuggestions.clear();
    _restoredSelection = accepted != null && kept == null;
    _keptSuggestions.addAll(kept ?? const []);
    acceptedLines
      ..clear()
      ..addAll((accepted ?? const <int>[]).where((line) => line > 0));
    _notify();
  }

  Future<void> loadReview() async {
    final book = probe;
    if (book == null || reviewing) return;
    reviewing = true;
    reviewError = null;
    _notify();
    try {
      final page = await _readReview(book);
      if (!identical(book, probe) || _disposed) return;
      reviewRows = page.rows;
      _applyReviewDefaults(page.rows);
      reviewLoaded = true;
      reviewTotal = page.total;
    } on Object catch (error) {
      debugPrint('Android review failed: $error');
      if (identical(book, probe)) reviewError = '清理建议暂时无法载入，请重试。';
    } finally {
      if (identical(book, probe)) reviewing = false;
      _notify();
    }
  }

  Future<void> loadMoreReview() async {
    final book = probe;
    if (book == null || reviewing || reviewRows.length >= reviewTotal) return;
    reviewing = true;
    reviewError = null;
    _notify();
    try {
      final next = await _readReview(book, offset: reviewRows.length);
      if (!identical(book, probe) || _disposed) return;
      reviewRows = [...reviewRows, ...next.rows];
      _applyReviewDefaults(next.rows);
      reviewTotal = next.total;
    } on Object catch (error) {
      debugPrint('Android review page failed: $error');
      if (identical(book, probe)) reviewError = '更多清理建议暂时无法载入。';
    } finally {
      if (identical(book, probe)) reviewing = false;
      _notify();
    }
  }

  Future<bool> loadCompleteReview() async {
    final book = probe;
    if (book == null || reviewing) return false;
    reviewing = true;
    reviewError = null;
    _notify();
    try {
      final rows = <CleanupSuggestion>[];
      final seen = <int>{};
      var total = 0;
      do {
        final page = await _readReview(book, offset: rows.length);
        if (!identical(book, probe) || _disposed) return false;
        total = page.total;
        if ((page.rows.isEmpty && rows.length < total) ||
            page.rows.any((row) => !seen.add(row.line))) {
          throw StateError('Incomplete review page');
        }
        rows.addAll(page.rows);
      } while (rows.length < total);
      _applyReviewDefaults(rows);
      reviewRows = rows;
      reviewTotal = total;
      reviewLoaded = true;
      return true;
    } on Object catch (error) {
      debugPrint('Full cleanup check failed: $error');
      if (identical(book, probe)) reviewError = '未能检查全部清理建议，请重试。';
      return false;
    } finally {
      if (identical(book, probe)) reviewing = false;
      _notify();
    }
  }

  int pendingConfirmations(Iterable<ManualRevision> manual) {
    final occupied = {
      for (final edit in manual) ...[
        edit.line,
        if (edit.kind == ManualRevisionKind.join) edit.line + 1,
      ],
    };
    return reviewRows
        .where(
          (row) =>
              !acceptedLines.contains(row.line) &&
              !_keptSuggestions.contains(row.line) &&
              !occupied.contains(row.line),
        )
        .length;
  }

  void resolvePendingForExport(
    Iterable<ManualRevision> manual, {
    required bool keep,
  }) {
    if (!reviewLoaded || reviewRows.length != reviewTotal) {
      throw StateError('清理建议尚未完整载入');
    }
    final occupied = {
      for (final edit in manual) ...[
        edit.line,
        if (edit.kind == ManualRevisionKind.join) edit.line + 1,
      ],
    };
    final targets = reviewRows
        .where(
          (row) =>
              !acceptedLines.contains(row.line) &&
              !_keptSuggestions.contains(row.line) &&
              !occupied.contains(row.line),
        )
        .toList();
    _batchUndo = {
      for (final row in targets)
        row.line: (
          accepted: false,
          kept: false,
          reviewed: reviewedLines.contains(row.line),
        ),
    };
    for (final row in targets) {
      reviewedLines.add(row.line);
      if (keep) {
        _keptSuggestions.add(row.line);
      } else {
        acceptedLines.add(row.line);
      }
    }
    _notify();
  }

  /// Read all pages before publishing a batch; failed/stale requests leave
  /// existing decisions intact. Skipped manual/kept lines are never overwritten.
  Future<int?> acceptCategory(
    String category, {
    required Set<int> Function() protectedLines,
  }) async {
    final book = probe;
    if (book == null || reviewing || exporting) return null;
    reviewing = true;
    reviewError = null;
    _notify();
    try {
      final loaded = <CleanupSuggestion>[];
      var total = 0;
      do {
        final page = await _readReview(book, offset: loaded.length);
        if (!identical(book, probe) || _disposed) return null;
        total = page.total;
        if (page.rows.isEmpty && loaded.length < total) {
          throw StateError('Incomplete review pagination');
        }
        final known = loaded.map((row) => row.line).toSet();
        if (page.rows.any((row) => !known.add(row.line))) {
          throw StateError('Duplicate review page');
        }
        loaded.addAll(page.rows);
      } while (loaded.length < total);
      _applyReviewDefaults(loaded);
      final protected = protectedLines();
      final queue = CleanupReviewState<CleanupSuggestion>(
        items: [
          for (final row in loaded)
            CleanupReviewItem(
              line: row.line,
              reason: row.reason,
              categoryCode: row.categoryCode,
              value: row,
            ),
        ],
        decisions: {
          for (final line in _keptSuggestions)
            line: CleanupReviewDecision.keepOriginal,
          for (final line in protected) line: CleanupReviewDecision.edited,
        },
        defaultDecisionFor: (item) =>
            CleanupReviewCategory.defaultDecisionForReason(
              item.reason,
              categoryCode: item.categoryCode,
            ),
      );
      final targets = queue.cleanupCandidates(category);
      reviewRows = loaded;
      reviewTotal = total;
      reviewLoaded = true;
      if (targets.isNotEmpty) {
        _batchUndo = {
          for (final item in targets)
            item.line: (
              accepted: acceptedLines.contains(item.line),
              kept: _keptSuggestions.contains(item.line),
              reviewed: reviewedLines.contains(item.line),
            ),
        };
        for (final item in targets) {
          acceptedLines.add(item.line);
          reviewedLines.add(item.line);
        }
      }
      exportMessage = null;
      return targets.length;
    } on Object catch (error) {
      debugPrint('Category cleanup failed: $error');
      if (identical(book, probe)) reviewError = '未能完整载入，批量决定尚未应用。请重试。';
      return null;
    } finally {
      if (identical(book, probe)) reviewing = false;
      _notify();
    }
  }

  void undoCategory() {
    final undo = _batchUndo;
    if (undo == null || reviewing) return;
    for (final entry in undo.entries) {
      final before = entry.value;
      before.accepted
          ? acceptedLines.add(entry.key)
          : acceptedLines.remove(entry.key);
      before.kept
          ? _keptSuggestions.add(entry.key)
          : _keptSuggestions.remove(entry.key);
      before.reviewed
          ? reviewedLines.add(entry.key)
          : reviewedLines.remove(entry.key);
    }
    _batchUndo = null;
    exportMessage = null;
    _notify();
  }

  /// Reads the source line and its successor for the detailed review card.
  Future<BodyLinePreview> previewSuggestionLine(int line) async {
    final book = probe;
    if (book == null) throw StateError('请先载入书稿。');
    return _engine.previewLine(book, line);
  }

  void setSuggestionAccepted(int line, bool accepted) {
    _batchUndo = null;
    reviewedLines.add(line);
    if (accepted) {
      _keptSuggestions.remove(line);
      acceptedLines.add(line);
    } else {
      _keptSuggestions.add(line);
      acceptedLines.remove(line);
    }
    exportMessage = null;
    _notify();
  }

  /// Exports the loaded book.
  ///
  /// [autoClean] is used by the simple workspace: the engine's default desktop
  /// selection applies every cleanup suggestion, so no manual review is needed.
  Future<bool> exportEpub(
    ExportOptions options, {
    bool autoClean = false,
  }) async {
    final book = probe;
    if (book == null || exporting) return false;
    if (!autoClean && !reviewLoaded) {
      exportMessage = '请先载入清理建议并复核。';
      _notify();
      return false;
    }
    if (options.title.trim().isEmpty) {
      exportMessage = '请填写书名。';
      _notify();
      return false;
    }
    if (!autoClean) {
      if (!await loadCompleteReview() || !identical(book, probe)) {
        exportMessage = '请先完整载入并确认清理建议。';
        _notify();
        return false;
      }
      final pending = pendingConfirmations(options.manualRevisions);
      if (pending > 0) {
        exportMessage = '还有 $pending 条清理建议待确认，请选择采纳清理或保留原文后再导出。';
        _notify();
        return false;
      }
    }
    final format = normalizeExportFormat(options.format);
    final label = format.toUpperCase();
    exporting = true;
    exportMessage = null;
    _notify();
    String? generatedPath;
    var succeeded = false;
    try {
      final receipt = await _engine.exportEpub(
        ExportRequest(
          book: book,
          options: options,
          keptLines: autoClean
              ? const []
              : [
                  for (final line in keptLines)
                    if (!options.manualRevisions.any(
                      (revision) =>
                          revision.line == line ||
                          (revision.kind == ManualRevisionKind.join &&
                              revision.line + 1 == line),
                    ))
                      line,
                ],
          accepted: autoClean
              ? const []
              : [
                  for (final row in reviewRows)
                    if (acceptedLines.contains(row.line) &&
                        !options.manualRevisions.any(
                          (revision) =>
                              revision.line == row.line ||
                              (revision.kind == ManualRevisionKind.join &&
                                  revision.line + 1 == row.line),
                        ))
                      row,
                ],
        ),
      );
      generatedPath = receipt.outputPath;
      final opened = await _platform.saveAndOpenBook(
        sourcePath: receipt.outputPath,
        suggestedName: '${_safeName(options.title)}.$format',
        mimeType: exportMimeType(format),
      );
      exportMessage = opened
          ? '$label 已保存，可从系统应用列表中选择阅读器打开。'
          : '你取消了保存，没有导出文件。';
      succeeded = opened;
    } on PlatformException catch (error) {
      exportMessage = error.message ?? '$label 已生成，但保存或打开失败。';
    } on EngineFailure catch (error) {
      exportMessage = error.message;
    } on Object catch (error) {
      debugPrint('Android $label export failed: $error');
      exportMessage = '$label 导出失败，请检查空间后重试。';
    } finally {
      if (generatedPath != null) {
        try {
          final generated = File(generatedPath);
          if (await generated.exists()) await generated.delete();
        } on FileSystemException {
          // The SAF copy remains available if this private cleanup fails.
        }
      }
      exporting = false;
      _notify();
    }
    return succeeded;
  }

  /// Clears the current workbench after a finished export.
  void clearWorkbench() {
    _clearReviewCache();
    reviewing = false;
    probe = null;
    probeError = null;
    reviewRows = const [];
    acceptedLines.clear();
    reviewedLines.clear();
    _seenSuggestions.clear();
    _batchUndo = null;
    _keptSuggestions.clear();
    _restoredSelection = false;
    reviewLoaded = false;
    reviewTotal = 0;
    reviewError = null;
    exportMessage = null;
    privateCopyMessage = '选择书稿后会复制到应用私有目录。';
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _clearReviewCache();
    super.dispose();
  }
}

String _safeName(String value) {
  final clean = value.trim().replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
  final normalized = clean.replaceAll(RegExp(r'[. ]+$'), '');
  return normalized.isEmpty ? '净书阁导出' : normalized;
}
