import 'dart:typed_data';

import 'book_layout.dart';
import 'book_metadata.dart';
import 'book_probe.dart';
import 'manual_revision.dart';

/// Everything the reader can adjust before an EPUB export.
class ExportOptions {
  const ExportOptions({
    required this.title,
    required this.author,
    this.metadata = const BookMetadataInput(),
    this.layout = const BookLayoutInput(),
    this.coverPng,
    this.manualRevisions = const [],
  });

  final String title;
  final String author;
  final BookMetadataInput metadata;
  final BookLayoutInput layout;
  final Uint8List? coverPng;
  final List<ManualRevision> manualRevisions;
}

/// A fully resolved export call handed to [EngineGateway.exportEpub].
class ExportRequest {
  const ExportRequest({
    required this.book,
    required this.options,
    required this.accepted,
  });

  final BookProbeResult book;
  final ExportOptions options;
  final List<CleanupSuggestion> accepted;
}
