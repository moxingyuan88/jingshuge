import 'package:file_selector/file_selector.dart';

typedef BookPicker = Future<XFile?> Function();
typedef BookInspectionService = Future<BookInspection> Function(String path);

/// Read-only TXT statistics, optional accepted outline, and candidate preview.
class BookInspection {
  const BookInspection({
    required this.encoding,
    required this.inputBytes,
    required this.characterCount,
    required this.lineCount,
    required this.strictCandidateCount,
    required this.looseOnlyCandidateCount,
    required this.previewTruncated,
    required this.candidates,
    this.nulCharacterCount = 0,
    this.fingerprint = '',
    this.outline,
    this.suggestedTitle,
    this.suggestedAuthor,
  });

  final String fingerprint;
  final String? suggestedTitle;
  final String? suggestedAuthor;
  final String encoding;
  final int inputBytes;
  final int characterCount;

  /// Included in [characterCount]. Diagnostics leave these characters intact.
  final int nulCharacterCount;
  final int lineCount;
  final int strictCandidateCount;
  final int looseOnlyCandidateCount;
  final bool previewTruncated;
  final List<HeadingCandidatePreview> candidates;
  final BookOutline? outline;
}

/// The counts cover the whole book. The lists are bounded by the Rust API.
class BookOutline {
  const BookOutline({
    required this.volumeCount,
    required this.chapterCount,
    required this.loose,
    required this.repeatedHeaders,
    required this.recoveredNumbers,
    required this.volumes,
  });

  final int volumeCount;
  final int chapterCount;
  final bool loose;
  final int repeatedHeaders;
  final int recoveredNumbers;
  final List<OutlineVolume> volumes;
}

class OutlineVolume {
  const OutlineVolume({
    required this.name,
    required this.startLine,
    required this.chapterCount,
    required this.chapters,
  });

  final String name;
  final int startLine;
  final int chapterCount;
  final List<OutlineChapter> chapters;
}

class OutlineChapter {
  const OutlineChapter({
    this.index = 0,
    required this.title,
    this.heading = '',
    required this.startLine,
    required this.endLineInclusive,
    required this.number,
    this.characterCount = 0,
    this.bodyUnits = 0,
    this.oversizedMode = '',
    this.oversizedReason = '',
  });

  /// Zero-based index in the complete chapter sequence.
  final int index;
  final String title;

  /// Original heading line trimmed as written in the source, when available.
  final String heading;
  final int startLine;
  final int endLineInclusive;
  final int? number;
  final int characterCount;
  final int bodyUnits;

  /// Advisory oversized handling: suggest / both / keep. Empty when unknown.
  final String oversizedMode;

  /// Short reader-facing reason for [oversizedMode].
  final String oversizedReason;

  /// Engine working length when available; falls back for synthetic outlines.
  int get effectiveBodyUnits => bodyUnits > 0 ? bodyUnits : characterCount;
}

class HeadingCandidatePreview {
  const HeadingCandidatePreview({
    required this.lineNumber,
    required this.title,
    required this.number,
    required this.kindLabel,
    required this.ruleLabel,
    required this.isStrict,
  });

  final int lineNumber;
  final String title;
  final int? number;
  final String kindLabel;
  final String ruleLabel;
  final bool isStrict;
}

/// A stable error envelope at the Flutter boundary.
///
class EngineFailure implements Exception {
  const EngineFailure({required this.code, required this.message});

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// A service failure with a message that can safely be shown to the reader.
class BookInspectionException extends EngineFailure {
  const BookInspectionException(
    String message, {
    String failureCode = 'inspection.failed',
  }) : super(code: failureCode, message: message);
}

enum BookInspectionStatus {
  idle,
  loading,
  ready,
  unsupported,
  unavailable,
  failed,
}

class BookInspectionState {
  const BookInspectionState.idle()
    : status = BookInspectionStatus.idle,
      inspection = null,
      message = null;

  const BookInspectionState.loading()
    : status = BookInspectionStatus.loading,
      inspection = null,
      message = null;

  const BookInspectionState.ready(BookInspection result)
    : status = BookInspectionStatus.ready,
      inspection = result,
      message = null;

  const BookInspectionState.notice(this.status, this.message)
    : assert(
        status == BookInspectionStatus.unsupported ||
            status == BookInspectionStatus.unavailable,
      ),
      inspection = null;

  const BookInspectionState.failed(this.message)
    : status = BookInspectionStatus.failed,
      inspection = null;

  final BookInspectionStatus status;
  final BookInspection? inspection;
  final String? message;
}
