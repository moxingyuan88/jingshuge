import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../src/rust/api.dart' as rust_api;
import '../src/rust/txt_inspection.dart' as rust;
import 'book_inspection.dart';

/// Keeps bridge-generated data and errors outside the presentation widgets.
Future<BookInspection> inspectBookWithRust(String path) async {
  try {
    final result = await rust_api.inspectTxtBook(path: path, maxPreview: 200);
    return mapTxtInspection(result);
  } on String catch (message) {
    // Result<T, String> is decoded by flutter_rust_bridge as a thrown String.
    throw BookInspectionException(message);
  } on AnyhowException catch (error) {
    throw BookInspectionException(error.message);
  } on Object {
    throw const BookInspectionException('诊断暂时未能完成，请重新选择书稿后再试。');
  }
}

BookInspection mapTxtInspection(rust.TxtInspection result) => BookInspection(
  encoding: switch (result.encoding) {
    rust.TxtEncoding.utf8 => 'UTF-8',
    rust.TxtEncoding.utf8Bom => 'UTF-8 BOM',
    rust.TxtEncoding.utf16LeBom => 'UTF-16 LE BOM',
    rust.TxtEncoding.utf16BeBom => 'UTF-16 BE BOM',
    rust.TxtEncoding.gb18030 => 'GB18030',
  },
  inputBytes: result.inputBytes,
  characterCount: result.decodedCharacters,
  nulCharacterCount: result.nulCharacterCount,
  lineCount: result.totalLines,
  strictCandidateCount: result.strictCandidateCount,
  looseOnlyCandidateCount: result.looseOnlyCandidateCount,
  previewTruncated: result.previewTruncated,
  candidates: result.preview
      .map(
        (candidate) => HeadingCandidatePreview(
          lineNumber: candidate.lineNumber,
          title: candidate.title,
          number: candidate.number,
          kindLabel: switch (candidate.kind) {
            rust.TxtCandidateKind.bareNumber => '纯数字',
            rust.TxtCandidateKind.numbered => '编号标题',
            rust.TxtCandidateKind.special => '特殊标题',
            rust.TxtCandidateKind.ancient => '古籍篇名',
          },
          ruleLabel: _ruleLabel(candidate.rule),
          isStrict: candidate.mode == rust.PreviewMode.strict,
        ),
      )
      .toList(growable: false),
);

String _ruleLabel(rust.TxtCandidateRule rule) => switch (rule) {
  rust.TxtCandidateRule.bareArabic => '阿拉伯数字',
  rust.TxtCandidateRule.chineseChapterUnit => '中文章节单位',
  rust.TxtCandidateRule.ancientClassicalInline => '古籍篇名编号',
  rust.TxtCandidateRule.rareChapterUnit => '扩展章节单位',
  rust.TxtCandidateRule.episodeUnitLoose => '集数标题',
  rust.TxtCandidateRule.englishChapter => '英文 Chapter',
  rust.TxtCandidateRule.specialTitle => '特殊篇名',
  rust.TxtCandidateRule.finalSpecialTitle => '终篇标题',
  rust.TxtCandidateRule.bracketedChapter => '括号章节',
  rust.TxtCandidateRule.bracketedNumber => '括号数字',
  rust.TxtCandidateRule.squareBracketNumber => '方括号数字',
  rust.TxtCandidateRule.specialNumberSuffix => '篇名后缀编号',
  rust.TxtCandidateRule.looseUnitFirst => '单位前置',
  rust.TxtCandidateRule.looseChineseSeparator => '中文数字分隔',
  rust.TxtCandidateRule.looseFinancialNumber => '大写中文数字',
  rust.TxtCandidateRule.looseChineseSpace => '中文数字空格',
  rust.TxtCandidateRule.looseBareChineseNumber => '纯中文数字',
  rust.TxtCandidateRule.looseDayUnit => '日次标题',
  rust.TxtCandidateRule.looseInterpunctPart => '间隔号篇名',
  rust.TxtCandidateRule.looseEnglishPart => '英文 Part',
};
