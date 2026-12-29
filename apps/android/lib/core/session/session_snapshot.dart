import 'package:jingshuge_reader_profile/reader_profile.dart';

import '../engine/book_layout.dart';
import '../engine/book_metadata.dart';
import '../engine/cover_image.dart';
import '../engine/cover_template.dart';
import '../engine/manual_revision.dart';

/// Everything needed to reopen the last editing session.
///
/// Only reader-facing state is stored; the manuscript itself lives in the
/// private library and is referenced by fingerprint plus file name.
class SessionSnapshot {
  const SessionSnapshot({
    required this.fingerprint,
    required this.fileName,
    required this.sourceName,
    required this.title,
    required this.author,
    this.appVersion = '',
    this.metadata = const BookMetadataInput(),
    this.layout = const BookLayoutInput(),
    this.template = const CoverTemplate(),
    this.cover,
    this.accepted = const <int>{},
    this.kept,
    this.revisions = const <ManualRevision>[],
  });

  static const int schemaVersion = 1;

  final String fingerprint;
  final String fileName;
  final String sourceName;
  final String title;
  final String author;
  final String appVersion;
  final BookMetadataInput metadata;
  final BookLayoutInput layout;
  final CoverTemplate template;
  final CoverImage? cover;
  final Set<int> accepted;
  final Set<int>? kept;
  final List<ManualRevision> revisions;

  Map<String, Object?> encode() {
    final image = cover;
    return {
      'schemaVersion': schemaVersion,
      'book': {
        'fingerprint': fingerprint,
        'fileName': fileName,
        'sourceName': sourceName,
      },
      'title': title,
      'author': author,
      'appVersion': appVersion,
      'metadata': {
        'translator': metadata.translator,
        'publisher': metadata.publisher,
        'isbn': metadata.isbn,
        'language': metadata.language,
        'subjects': metadata.subjects,
        'description': metadata.description,
      },
      'layout': {
        'fontSizePercent': layout.fontSizePercent,
        'lineHeightPercent': layout.lineHeightPercent,
        'pageMarginTenths': layout.pageMarginTenths,
        'firstLineIndentTenths': layout.firstLineIndentTenths,
        'readerLayout': layout.readerLayout,
        'readerProfile': layout.readerProfile.id,
        'tocPage': layout.tocPage,
        'mergeLines': layout.mergeLines,
        'preserveSourceCss': layout.preserveSourceCss,
        'refreshIdentifier': layout.refreshIdentifier,
      },
      'template': {
        'styleKey': template.styleKey,
        'paletteKey': template.paletteKey,
      },
      if (image != null)
        'cover': {
          'name': image.name,
          'width': image.width,
          'height': image.height,
        },
      'accepted': accepted.toList()..sort(),
      if (kept != null) 'kept': kept!.toList()..sort(),
      'revisions': [
        for (final revision in revisions)
          {
            'line': revision.line,
            'kind': revision.kind.name,
            'replacement': revision.replacement,
          },
      ],
    };
  }

  /// Decodes [json]; [cover] carries the PNG bytes stored beside the snapshot.
  ///
  /// Throws [FormatException] when the record is unusable so the store can move
  /// it aside instead of restoring half a session.
  static SessionSnapshot decode(
    Map<String, dynamic> json, {
    CoverImage? cover,
  }) {
    if (json['schemaVersion'] != schemaVersion) {
      throw const FormatException('会话版本不支持。');
    }
    final book = _map(json['book']);
    final fingerprint = _string(book['fingerprint']);
    final fileName = _string(book['fileName']);
    if (fingerprint.isEmpty || fileName.isEmpty) {
      throw const FormatException('会话缺少书稿记录。');
    }
    if (fileName.contains('/') || fileName.contains('\\')) {
      throw const FormatException('会话书稿文件名不合法。');
    }
    final coverJson = json['cover'];
    if (coverJson != null && cover == null) {
      throw const FormatException('会话封面缺失。');
    }

    final metadataJson = json['metadata'];
    final layoutJson = json['layout'];
    final templateJson = json['template'];
    final acceptedJson = json['accepted'];
    final revisionsJson = json['revisions'];

    return SessionSnapshot(
      fingerprint: fingerprint,
      fileName: fileName,
      sourceName: _string(book['sourceName']),
      title: _string(json['title']),
      author: _string(json['author']),
      appVersion: _string(json['appVersion']),
      metadata: _metadata(metadataJson is Map ? metadataJson : const {}),
      layout: _layout(layoutJson is Map ? layoutJson : const {}),
      template: _template(templateJson is Map ? templateJson : const {}),
      cover: cover,
      accepted: _accepted(acceptedJson),
      kept: json.containsKey('kept') ? _accepted(json['kept']) : null,
      revisions: _revisions(revisionsJson),
    );
  }

  static BookMetadataInput _metadata(Map<dynamic, dynamic> json) {
    final subjects = json['subjects'];
    return BookMetadataInput(
      translator: _string(json['translator']),
      publisher: _string(json['publisher']),
      isbn: _string(json['isbn']),
      language: () {
        final value = _string(json['language']);
        return value.isEmpty ? 'zh-CN' : value;
      }(),
      subjects: subjects is List
          ? [
              for (final item in subjects)
                if (item is String) item,
            ]
          : const [],
      description: _string(json['description']),
    );
  }

  static BookLayoutInput _layout(Map<dynamic, dynamic> json) {
    final readerLayout = _string(json['readerLayout']);
    return BookLayoutInput(
      fontSizePercent: _metric(
        json['fontSizePercent'],
        BookLayoutInput.minFontSizePercent,
        BookLayoutInput.maxFontSizePercent,
      ),
      lineHeightPercent: _metric(
        json['lineHeightPercent'],
        BookLayoutInput.minLineHeightPercent,
        BookLayoutInput.maxLineHeightPercent,
      ),
      pageMarginTenths: _metric(
        json['pageMarginTenths'],
        BookLayoutInput.minPageMarginTenths,
        BookLayoutInput.maxPageMarginTenths,
      ),
      firstLineIndentTenths: _metric(
        json['firstLineIndentTenths'],
        BookLayoutInput.minIndentTenths,
        BookLayoutInput.maxIndentTenths,
      ),
      readerLayout: BookLayoutInput.readerLayoutLabels.containsKey(readerLayout)
          ? readerLayout
          : BookLayoutInput.standard,
      readerProfile: ReaderProfile.fromId(json['readerProfile']),
      tocPage: _flag(json['tocPage'], fallback: true),
      mergeLines: _flag(json['mergeLines'], fallback: false),
      preserveSourceCss: _flag(json['preserveSourceCss'], fallback: false),
      refreshIdentifier: _flag(json['refreshIdentifier'], fallback: true),
    );
  }

  static CoverTemplate _template(Map<dynamic, dynamic> json) {
    const fallback = CoverTemplate();
    final styleKey = _string(json['styleKey']);
    final paletteKey = _string(json['paletteKey']);
    return CoverTemplate(
      styleKey: styleKey.isEmpty ? fallback.styleKey : styleKey,
      paletteKey: paletteKey.isEmpty ? fallback.paletteKey : paletteKey,
    );
  }

  static Set<int> _accepted(Object? value) => {
    if (value is List)
      for (final item in value)
        if (item is num && item >= 1) item.toInt(),
  };

  static List<ManualRevision> _revisions(Object? value) {
    if (value is! List) return const [];
    final byLine = <int, ManualRevision>{};
    for (final item in value) {
      if (item is! Map) continue;
      final line = item['line'];
      final kind = item['kind'];
      if (line is! num || line < 1) continue;
      final revision = kind == ManualRevisionKind.join.name
          ? ManualRevision(line: line.toInt(), kind: ManualRevisionKind.join)
          : kind == ManualRevisionKind.deleteLine.name
          ? ManualRevision(
              line: line.toInt(),
              kind: ManualRevisionKind.deleteLine,
            )
          : kind == ManualRevisionKind.replace.name
          ? ManualRevision(
              line: line.toInt(),
              kind: ManualRevisionKind.replace,
              replacement: _string(item['replacement']),
            )
          : null;
      if (revision != null) byLine.putIfAbsent(revision.line, () => revision);
    }
    final lines = byLine.keys.toList()..sort();
    return [for (final line in lines) byLine[line]!];
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map) throw const FormatException('会话结构不完整。');
    return {for (final entry in value.entries) '${entry.key}': entry.value};
  }

  static String _string(Object? value) => value is String ? value : '';

  static bool _flag(Object? value, {required bool fallback}) =>
      value is bool ? value : fallback;

  static int _metric(Object? value, int min, int max) {
    if (value is! num) return 0;
    final raw = value.toInt();
    // 0 表示沿用引擎默认值，不能按最小值抬高，否则恢复后字号会变成 50%。
    if (raw <= 0) return 0;
    return raw.clamp(min, max).toInt();
  }
}
