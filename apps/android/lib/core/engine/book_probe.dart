import '../../src/rust/api.dart' as rust_api;
import '../../src/rust/txt_inspection.dart' as rust_inspection;
import 'engine_failure.dart';

/// Summary returned after the shared Rust engine parses a selected draft.
class BookProbeResult {
  const BookProbeResult({
    required this.name,
    required this.sourceFormat,
    required this.encoding,
    required this.inputBytes,
    required this.lineCount,
    required this.volumeCount,
    required this.chapterCount,
    required this.candidateCount,
  });

  final String name;
  final String sourceFormat;
  final String encoding;
  final int inputBytes;
  final int lineCount;
  final int volumeCount;
  final int chapterCount;
  final int candidateCount;
}

/// Reader-facing failure raised by [probeBookFile].
class BookProbeFailure implements Exception {
  const BookProbeFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Parses one selected draft through the same engine API used by the desktop app.
Future<BookProbeResult> probeBookFile({
  required String name,
  required String path,
}) async {
  try {
    final workspace = await rust_api.analyzeTxtBook(path: path);
    final inspection = workspace.inspection;
    return BookProbeResult(
      name: name,
      sourceFormat: workspace.sourceFormat,
      encoding: _encodingLabel(workspace.sourceFormat, inspection.encoding),
      inputBytes: inspection.inputBytes,
      lineCount: inspection.totalLines,
      volumeCount: workspace.volumeCount,
      chapterCount: workspace.chapterCount,
      candidateCount:
          inspection.strictCandidateCount + inspection.looseOnlyCandidateCount,
    );
  } on Object catch (error) {
    final failure = mapEngineFailure(error, fallback: '书稿解析暂时未能完成，请重试。');
    throw BookProbeFailure(failure.message);
  }
}

String _encodingLabel(
  String sourceFormat,
  rust_inspection.TxtEncoding encoding,
) {
  if (sourceFormat != 'txt') {
    return '${sourceFormat.toUpperCase()} 文本提取';
  }
  return switch (encoding) {
    rust_inspection.TxtEncoding.utf8 => 'UTF-8',
    rust_inspection.TxtEncoding.utf8Bom => 'UTF-8 BOM',
    rust_inspection.TxtEncoding.utf16LeBom => 'UTF-16 LE BOM',
    rust_inspection.TxtEncoding.utf16BeBom => 'UTF-16 BE BOM',
    rust_inspection.TxtEncoding.gb18030 => 'GB18030',
  };
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kib = bytes / 1024;
  if (kib < 1024) return '${kib.toStringAsFixed(1)} KiB';
  return '${(kib / 1024).toStringAsFixed(1)} MiB';
}
