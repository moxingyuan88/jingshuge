import 'dart:io';

import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/core/engine/export_options.dart';
import 'package:jingshuge_android/core/platform/app_platform.dart';

/// In-memory platform used by unit and widget tests.
class FakePlatform implements AppPlatform {
  FakePlatform({this.directory});

  final Directory? directory;

  @override
  String get id => 'android';

  @override
  String engineLibraryLocation() => 'libjingshuge_engine.so';

  @override
  Future<Directory?> dataDirectory() async => directory;

  @override
  Future<bool> saveAndOpenBook({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    savedNames.add(suggestedName);
    savedMimeTypes.add(mimeType);
    return true;
  }

  /// Suggested file names handed to the document picker, in call order.
  final List<String> savedNames = <String>[];

  /// MIME types handed to the document picker, in call order.
  final List<String> savedMimeTypes = <String>[];

  /// Links opened through [openUrl], in call order.
  final List<String> openedUrls = <String>[];

  @override
  Future<bool> openUrl(String url) async {
    openedUrls.add(url);
    return true;
  }
}

/// In-memory engine gateway with configurable responses.
class FakeEngine implements EngineGateway, SourceContextReader {
  FakeEngine({
    this.message = '净书阁 Rust 引擎已就绪，安卓',
    this.probeResult = const BookProbeResult(
      name: '样书.txt',
      path: '/cache/sample.txt',
      fingerprint: 'sample-fingerprint',
      sourceFormat: 'txt',
      encoding: 'UTF-8',
      inputBytes: 2048,
      lineCount: 120,
      volumeCount: 1,
      chapterCount: 2,
      candidateCount: 12,
      volumes: [],
    ),
    this.linePreview = const BodyLinePreview(
      line: 3,
      original: '第一段原文',
      next: '第二段原文',
    ),
    this.reviewRows = const [],
  });

  final String message;
  final BookProbeResult probeResult;
  final BodyLinePreview linePreview;
  final List<CleanupSuggestion> reviewRows;

  /// Records the most recent export request.
  ExportRequest? lastRequest;

  @override
  String get libraryName => 'libjingshuge_engine.so';

  @override
  Future<String> connect() async => message;

  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) async => probeResult.withPath(path);

  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async => ReviewSuggestionsPage(
    total: reviewRows.length,
    rows: reviewRows.skip(offset).toList(),
  );

  @override
  Future<List<String>> readSourceLines(
    BookProbeResult book,
    int start,
    int count,
  ) async => [
    for (var i = 0; i < count; i++)
      i == count - 1 ? (linePreview.next ?? '') : linePreview.original,
  ];

  @override
  Future<BodyLinePreview> previewLine(BookProbeResult book, int line) async =>
      BodyLinePreview(
        line: line,
        original: linePreview.original,
        next: linePreview.next,
      );

  @override
  Future<EpubExportReceipt> exportEpub(ExportRequest request) async {
    lastRequest = request;
    return const EpubExportReceipt(
      outputPath: '/cache/export.epub',
      outputBytes: 0,
      applied: 0,
    );
  }
}
