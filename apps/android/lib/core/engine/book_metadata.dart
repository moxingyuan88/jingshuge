/// Bibliographic fields the reader can edit before exporting EPUB.
///
/// Mirrors the desktop export metadata so both platforms write the same OPF
/// entries. Empty values mean "leave the engine default".
class BookMetadataInput {
  const BookMetadataInput({
    this.translator = '',
    this.publisher = '',
    this.isbn = '',
    this.language = 'zh-CN',
    this.subjects = const [],
    this.description = '',
  });

  final String translator;
  final String publisher;
  final String isbn;
  final String language;
  final List<String> subjects;
  final String description;

  /// Splits a reader-typed subject line into separate entries.
  static List<String> splitSubjects(String raw) => [
    for (final part in raw.split(RegExp(r'[,，、;；]')))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}
