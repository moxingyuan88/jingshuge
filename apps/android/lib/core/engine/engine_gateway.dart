import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../../src/rust/api.dart' as rust_api;
import '../../src/rust/frb_generated.dart';
import '../platform/app_platform.dart';
import 'book_probe.dart';
import 'engine_failure.dart';
import 'export_options.dart';
import 'manual_revision.dart';

/// Contract used by features to talk to the shared Rust engine.
abstract interface class EngineGateway {
  /// Engine library name shown in diagnostics.
  String get libraryName;

  /// Loads the native library and verifies the bridge is responsive.
  Future<String> connect();

  /// Parses one manuscript path through the shared API.
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  });

  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  });

  /// Reads one editable body line plus its successor for manual revision.
  Future<BodyLinePreview> previewLine(BookProbeResult book, int line);

  Future<EpubExportReceipt> exportEpub(ExportRequest request);
}

class ReviewSuggestionsPage {
  const ReviewSuggestionsPage({required this.total, required this.rows});

  final int total;
  final List<CleanupSuggestion> rows;
}

/// One body line and the line after it, when it is editable.
class BodyLinePreview {
  const BodyLinePreview({
    required this.line,
    required this.original,
    this.next,
  });

  final int line;
  final String original;
  final String? next;
}

/// Default gateway backed by flutter_rust_bridge and the generated shared API.
abstract interface class SourceContextReader {
  Future<List<String>> readSourceLines(
    BookProbeResult book,
    int start,
    int count,
  );
}

class RustEngineGateway implements EngineGateway, SourceContextReader {
  RustEngineGateway(this._platform);

  final AppPlatform _platform;

  @override
  String get libraryName => _platform.engineLibraryLocation();

  @override
  Future<String> connect() async {
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(_platform.engineLibraryLocation()),
    );
    return rust_api.greeting(name: '安卓');
  }

  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) => probeBookFile(name: name, path: path);

  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async {
    try {
      final page = await rust_api.reviewBook(
        path: book.path,
        fingerprint: book.fingerprint,
        allowlist: const [],
        offset: offset,
      );
      return ReviewSuggestionsPage(
        total: page.total,
        rows: page.rows
            .map(
              (row) => CleanupSuggestion(
                line: row.line,
                reason: row.reason,
                categoryCode: row.categoryCode,
                categoryLabel: row.categoryLabel,
                original: row.original,
                replacement: row.replacement,
                deleteLine: row.deleteLine,
              ),
            )
            .toList(growable: false),
      );
    } on Object catch (error) {
      throw mapEngineFailure(error, fallback: '清理建议暂时无法载入。');
    }
  }

  @override
  Future<List<String>> readSourceLines(
    BookProbeResult book,
    int start,
    int count,
  ) async {
    final range = await rust_api.previewLargeLines(
      path: book.path,
      fingerprint: book.fingerprint,
      startLine: start,
      count: count,
    );
    return range.lines;
  }

  @override
  Future<BodyLinePreview> previewLine(BookProbeResult book, int line) async {
    try {
      final row = await rust_api.previewBodyLine(
        path: book.path,
        fingerprint: book.fingerprint,
        allowlist: const [],
        line: line,
      );
      return BodyLinePreview(
        line: line,
        original: row.original,
        next: row.next,
      );
    } on Object catch (error) {
      throw mapEngineFailure(error, fallback: '无法读取该行内容。');
    }
  }

  @override
  Future<EpubExportReceipt> exportEpub(ExportRequest request) async {
    final options = request.options;
    final directory = await _platform.dataDirectory();
    if (directory == null) throw StateError('应用数据目录暂不可用。');
    final exportDirectory = Directory('${directory.path}/exports');
    await exportDirectory.create(recursive: true);
    final format = normalizeExportFormat(options.format);
    final output =
        '${exportDirectory.path}/${_safeName(options.title)}-${DateTime.now().microsecondsSinceEpoch}.$format';
    final metadata = options.metadata;
    final layout = options.layout;
    final volumeStarts = <rust_api.VolumeStart>[];
    var chapterIndex = 0;
    for (final volume in request.book.volumes) {
      final name = volume.name.trim();
      if (name.isNotEmpty) {
        volumeStarts.add(
          rust_api.VolumeStart(chapterIndex: chapterIndex, name: name),
        );
      }
      chapterIndex += volume.chapters.length;
    }
    final plan = rust_api.DesktopPlan(
      keepLines: request.keptLines,
      author: options.author.trim(),
      coverPng: options.coverPng ?? Uint8List(0),
      volumeStarts: volumeStarts,
      metadata: rust_api.BookMetadata(
        translator: metadata.translator.trim(),
        publisher: metadata.publisher.trim(),
        isbn: metadata.isbn.trim(),
        language: request.book.sourceFormat.toLowerCase() == 'epub'
            ? metadata.language.trim()
            : _languageOrFallback(metadata.language),
        subjects: metadata.subjects,
        description: metadata.description.trim(),
      ),
      layout: rust_api.LayoutPlan(
        fontSizePercent: layout.fontSizePercent,
        lineHeightPercent: layout.lineHeightPercent,
        pageMarginTenths: layout.pageMarginTenths,
        firstLineIndentTenths: layout.firstLineIndentTenths,
        fontName: '',
        fontBytes: Uint8List(0),
        fontExtension: '',
        tocPage: layout.tocPage,
        customCss: layout.readerProfile.css,
        readerLayout: layout.readerLayout,
        mergeLines: layout.mergeLines,
        refreshIdentifier: layout.refreshIdentifier,
        preserveSourceCss: layout.preserveSourceCss,
      ),
    );
    late rust_api.ExportReceipt receipt;
    try {
      receipt = await rust_api.createExportTask().run(
        path: request.book.path,
        fingerprint: request.book.fingerprint,
        output: output,
        title: options.title.trim(),
        allowlist: const [],
        edits: [
          for (final item in request.accepted)
            rust_api.ReviewEdit(line: item.line, replacement: item.replacement),
        ],
        manualEdits: [
          for (final revision in options.manualRevisions)
            if (revision.kind == ManualRevisionKind.replace ||
                revision.kind == ManualRevisionKind.deleteLine)
              rust_api.ReviewEdit(
                line: revision.line,
                replacement: revision.replacement,
              ),
        ],
        joins: [
          for (final revision in options.manualRevisions)
            if (revision.kind == ManualRevisionKind.join) revision.line,
        ],
        plan: plan,
      );
    } on Object catch (error, stack) {
      Error.throwWithStackTrace(
        mapEngineFailure(error, fallback: '导出失败，请重试。'),
        stack,
      );
    }
    return EpubExportReceipt(
      outputPath: output,
      outputBytes: receipt.outputBytes,
      applied: receipt.applied,
    );
  }
}

String _languageOrFallback(String value) {
  final trimmed = value.trim();
  return trimmed.isEmpty ? 'zh-CN' : trimmed;
}

String _safeName(String value) {
  final clean = value.trim().replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
  final normalized = clean.replaceAll(RegExp(r'[. ]+$'), '');
  return normalized.isEmpty ? '净书阁导出' : normalized;
}
