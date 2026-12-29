import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_reader_profile/reader_profile.dart';
import 'package:jingshuge_reader_profile/paragraph_preview.dart';

void main() {
  const source =
      '　　首段已经结束。\n第二段也已经结束！\n这里是段内断\n行的后半句。\nEnglish hard\nwrapped words.\n　　缩进另起一段\n续行文字。\n\n最后一段。';
  test(
    'reader recommendations preserve real paragraphs while joining soft wraps',
    () {
      for (final profile in ReaderProfile.values.skip(1)) {
        final rows = readerPreviewParagraphs(
          source,
          mergeLines: profile.mergeLines,
          readerLayout: profile.readerLayout,
        );
        expect(rows, [
          '首段已经结束。',
          '第二段也已经结束！',
          '这里是段内断行的后半句。',
          'English hard wrapped words.',
          '缩进另起一段续行文字。',
          '最后一段。',
        ]);
      }
      expect(
        readerPreviewParagraphs(
          source,
          mergeLines: false,
          readerLayout: 'standard',
        ),
        hasLength(9),
      );
    },
  );
  test('indentation follows paragraph mode instead of an inactive slider', () {
    expect(readerPreviewIndent('indent-css', 40), 2);
    expect(readerPreviewIndent('no-indent', 40), 0);
    expect(readerPreviewIndent('standard', 0), 2);
    expect(readerPreviewIndent('standard', 25), 3);
    expect(readerPreviewIndent('preserve', 15), 1.5);
    expect(
      readerPreviewParagraphs(
        '　　原样正文。',
        mergeLines: false,
        readerLayout: 'preserve',
      ),
      ['　　原样正文。'],
    );
  });
  test('blank lines, image anchors and explicit breaks stop merging', () {
    expect(
      readerPreviewParagraphs(
        '上段未完\n\n下段另起\n\u0000\uFFFC\n后段\u2028换行\n尾句',
        mergeLines: true,
        readerLayout: 'standard',
      ),
      ['上段未完', '下段另起', '〔插图〕', '后段\u2028换行', '尾句'],
    );
  });
}
