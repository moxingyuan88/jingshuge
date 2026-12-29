/// Bounded plain-text presentation preview shared by both clients.
/// Paragraph boundaries mirror the exporter and are checked against real EPUB
/// output. Rich blocks, reader-owned styles and arbitrary CSS are not simulated.
library;

const readerPreviewLineLimit = 80;
const readerPreviewMaxRunes = 9000;
const readerPreviewParagraphLimit = 28;

const _paragraphEndings = '。！？!?…”’」』】）).';
final _edgeWhitespace = RegExp(r'^[ \t　]+|[ \t　]+$');
final _asciiWord = RegExp(r'[A-Za-z0-9]');

List<String> readerPreviewParagraphs(
  String source, {
  required bool mergeLines,
  required String readerLayout,
  int limit = readerPreviewParagraphLimit,
}) {
  final result = <String>[];
  var paragraph = '';
  void flush() {
    if (paragraph.isNotEmpty) result.add(paragraph);
    paragraph = '';
  }

  for (final raw in source.split(RegExp(r'\r\n|\r|\n'))) {
    final content = readerLayout == 'preserve'
        ? raw
        : raw.replaceAll(_edgeWhitespace, '');
    if (content.trim().isEmpty) {
      flush();
    } else if (!mergeLines ||
        raw.contains('\u2028') ||
        raw.contains('\uFFFC') ||
        raw.contains('\u0000')) {
      flush();
      result.add(content.replaceAll('\u0000\uFFFC', '〔插图〕'));
    } else {
      final startsParagraph =
          raw.startsWith('　') || raw.startsWith('  ') || raw.startsWith('\t');
      if (paragraph.isNotEmpty &&
          (startsParagraph ||
              _paragraphEndings.contains(
                paragraph.substring(paragraph.length - 1),
              )))
        flush();
      if (paragraph.isNotEmpty &&
          _asciiWord.hasMatch(paragraph.substring(paragraph.length - 1)) &&
          _asciiWord.hasMatch(content.substring(0, 1)))
        paragraph += ' ';
      paragraph += content;
    }
    if (result.length >= limit)
      return result.take(limit).toList(growable: false);
  }
  flush();
  return result.take(limit).toList(growable: false);
}

double readerPreviewIndent(String readerLayout, int indentTenths) =>
    switch (readerLayout) {
      'indent-css' => 2,
      'standard' => indentTenths == 0 ? 2 : (indentTenths / 10).ceilToDouble(),
      'preserve' => indentTenths / 10,
      _ => 0,
    };
