import '../../src/rust/api.dart' as rust_api;
import '../../src/rust/txt_inspection.dart' as rust_inspection;
import 'book_metadata.dart';
import 'engine_failure.dart';

/// Summary returned after the shared Rust engine parses a selected draft.
class BookProbeResult {
  const BookProbeResult({
    required this.name,
    required this.path,
    required this.fingerprint,
    required this.sourceFormat,
    required this.encoding,
    required this.inputBytes,
    required this.lineCount,
    required this.volumeCount,
    required this.chapterCount,
    required this.candidateCount,
    required this.volumes,
    this.characterCount = 0,
    this.suggestedTitle,
    this.suggestedAuthor,
    this.metadata = const BookMetadataInput(),
    this.coverBytes = const <int>[],
  });

  final String name;
  final String path;
  final String fingerprint;
  final String sourceFormat;
  final String encoding;
  final int inputBytes;
  final int lineCount;
  final int volumeCount;
  final int chapterCount;
  final int candidateCount;
  final int characterCount;
  final List<BookVolume> volumes;
  final String? suggestedTitle;
  final String? suggestedAuthor;
  final BookMetadataInput metadata;
  final List<int> coverBytes;

  bool get hasSourceCover => coverBytes.isNotEmpty;

  /// Points the same parsed book at another file with identical bytes.
  BookProbeResult withPath(String path) => BookProbeResult(
    name: name,
    path: path,
    fingerprint: fingerprint,
    sourceFormat: sourceFormat,
    encoding: encoding,
    inputBytes: inputBytes,
    lineCount: lineCount,
    volumeCount: volumeCount,
    chapterCount: chapterCount,
    candidateCount: candidateCount,
    characterCount: characterCount,
    volumes: volumes,
    suggestedTitle: suggestedTitle,
    suggestedAuthor: suggestedAuthor,
    metadata: metadata,
    coverBytes: coverBytes,
  );
}

class BookVolume {
  const BookVolume({required this.name, required this.chapters});

  final String name;
  final List<BookChapter> chapters;
}

/// 字数统一按千位精度展示：一万以上折算为「万字」一位小数。
String formatWordCount(int value) {
  if (value <= 0) return '0字';
  if (value >= 10000) {
    final wan = (value / 1000).round() / 10;
    final text = wan.toStringAsFixed(1);
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}万字';
  }
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return '$buffer字';
}

class BookChapter {
  const BookChapter({
    required this.title,
    this.heading = '',
    this.bodyUnits,
    required this.startLine,
    required this.characterCount,
  });

  final String title;

  /// Original heading line trimmed as written in the source, when available.
  final String heading;
  final int? bodyUnits;
  int get effectiveBodyUnits => bodyUnits ?? characterCount;
  final int startLine;
  final int characterCount;

  String get displayTitle => heading.trim().isEmpty ? title : heading.trim();
}

class CleanupSuggestion {
  const CleanupSuggestion({
    this.categoryCode = '',
    this.categoryLabel = '',
    required this.line,
    required this.reason,
    required this.original,
    required this.replacement,
    required this.deleteLine,
  });

  final int line;
  final String reason;
  final String original;
  final String replacement;
  final bool deleteLine;
  final String categoryCode;
  final String categoryLabel;
}

class EpubExportReceipt {
  const EpubExportReceipt({
    required this.outputPath,
    required this.outputBytes,
    required this.applied,
  });

  final String outputPath;
  final int outputBytes;
  final int applied;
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
      path: path,
      fingerprint: workspace.fingerprint,
      sourceFormat: workspace.sourceFormat,
      encoding: _encodingLabel(workspace.sourceFormat, inspection.encoding),
      inputBytes: inspection.inputBytes,
      lineCount: inspection.totalLines,
      volumeCount: workspace.volumeCount,
      chapterCount: workspace.chapterCount,
      candidateCount:
          inspection.strictCandidateCount + inspection.looseOnlyCandidateCount,
      characterCount: inspection.decodedCharacters,
      volumes: [
        for (final volume in workspace.volumes)
          BookVolume(
            name: volume.name,
            chapters: [
              for (final chapter in volume.chapters)
                BookChapter(
                  title: chapter.title,
                  heading: chapter.heading,
                  bodyUnits: chapter.bodyUnits,
                  startLine: chapter.startLine,
                  characterCount: chapter.characterCount,
                ),
            ],
          ),
      ],
      suggestedTitle: workspace.suggestedTitle,
      suggestedAuthor: workspace.suggestedAuthor,
      metadata: BookMetadataInput(
        translator: workspace.metadata.translator,
        publisher: workspace.metadata.publisher,
        isbn: workspace.metadata.isbn,
        language: workspace.metadata.language.isNotEmpty
            ? workspace.metadata.language
            : 'zh-CN',
        subjects: workspace.metadata.subjects,
        description: workspace.metadata.description,
      ),
      coverBytes: workspace.coverBytes,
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
