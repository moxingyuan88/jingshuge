import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/engine/book_probe.dart';
import '../../core/engine/engine_failure.dart';
import '../../core/engine/engine_gateway.dart';
import '../../core/engine/export_options.dart';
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
      probe = await _keepPrivateCopy(parsed, probeName);
      reviewRows = const [];
      acceptedLines.clear();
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
  void adoptProbe(BookProbeResult book, {Iterable<int> accepted = const []}) {
    probe = book;
    probeError = null;
    reviewRows = const [];
    reviewLoaded = false;
    reviewTotal = 0;
    reviewError = null;
    exportMessage = null;
    acceptedLines
      ..clear()
      ..addAll(accepted.where((line) => line > 0));
    _notify();
  }

  Future<void> loadReview() async {
    final book = probe;
    if (book == null || reviewing) return;
    reviewing = true;
    reviewError = null;
    _notify();
    try {
      final page = await _engine.reviewBook(book);
      reviewRows = page.rows;
      reviewLoaded = true;
      reviewTotal = page.total;
    } on Object catch (error) {
      debugPrint('Android review failed: $error');
      reviewError = '清理建议暂时无法载入，请重试。';
    } finally {
      reviewing = false;
      _notify();
    }
  }

  Future<void> loadMoreReview() async {
    final book = probe;
    if (book == null || reviewing || reviewRows.length >= reviewTotal) return;
    reviewing = true;
    _notify();
    try {
      final next = await _engine.reviewBook(book, offset: reviewRows.length);
      reviewRows = [...reviewRows, ...next.rows];
      reviewTotal = next.total;
    } on Object catch (error) {
      debugPrint('Android review page failed: $error');
      reviewError = '更多清理建议暂时无法载入。';
    } finally {
      reviewing = false;
      _notify();
    }
  }

  void setSuggestionAccepted(int line, bool accepted) {
    if (accepted) {
      acceptedLines.add(line);
    } else {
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
          accepted: autoClean
              ? const []
              : [
                  for (final row in reviewRows)
                    if (acceptedLines.contains(row.line)) row,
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
    probe = null;
    probeError = null;
    reviewRows = const [];
    acceptedLines.clear();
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
    super.dispose();
  }
}

String _safeName(String value) {
  final clean = value.trim().replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
  final normalized = clean.replaceAll(RegExp(r'[. ]+$'), '');
  return normalized.isEmpty ? '净书阁导出' : normalized;
}
