import 'package:file_selector/file_selector.dart';

typedef BookPicker = Future<XFile?> Function();
typedef BookInspectionService = Future<BookInspection> Function(String path);

/// UI data for a read-only scan of heading candidates in a TXT manuscript.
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
  });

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

/// A service failure with a message that can safely be shown to the reader.
class BookInspectionException implements Exception {
  const BookInspectionException(this.message);

  final String message;

  @override
  String toString() => message;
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
