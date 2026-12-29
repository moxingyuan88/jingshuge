import 'dart:typed_data';

import 'book_layout.dart';
import 'book_metadata.dart';
import 'book_probe.dart';
import 'manual_revision.dart';

/// Everything the reader can adjust before an export.
class ExportOptions {
  const ExportOptions({
    required this.title,
    required this.author,
    this.metadata = const BookMetadataInput(),
    this.layout = const BookLayoutInput(),
    this.coverPng,
    this.manualRevisions = const [],
    this.format = 'epub',
  });

  final String title;
  final String author;
  final BookMetadataInput metadata;
  final BookLayoutInput layout;
  final Uint8List? coverPng;
  final List<ManualRevision> manualRevisions;

  /// One of [androidExportFormats]; AZW3/KFX are converted by the boko library
  /// compiled into the shared engine.
  final String format;
}

/// Export formats offered on Android, in display order.
const androidExportFormats = <String>['epub', 'azw3', 'kfx'];

String normalizeExportFormat(Object? value) =>
    value is String && androidExportFormats.contains(value) ? value : 'epub';

/// MIME type used for the document picker and the reader chooser.
String exportMimeType(String format) => switch (format) {
  'azw3' => 'application/vnd.amazon.ebook',
  'kfx' => 'application/x-kfx',
  _ => 'application/epub+zip',
};

/// A fully resolved export call handed to [EngineGateway.exportEpub].
class ExportRequest {
  const ExportRequest({
    required this.book,
    required this.options,
    required this.accepted,
    this.keptLines = const [],
  });

  final BookProbeResult book;
  final ExportOptions options;
  final List<CleanupSuggestion> accepted;
  final List<int> keptLines;
}
