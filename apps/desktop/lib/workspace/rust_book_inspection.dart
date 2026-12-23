import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../src/rust/api.dart' as rust_api;
import '../src/rust/txt_inspection.dart' as rust;
import 'book_inspection.dart';

/// Keep decision keys independent of translated messages. Local validation may
/// also throw a reader-facing string. Never show raw runtime exceptions.
EngineFailure engineFailure(Object error, [String fallback = '引擎操作暂时未能完成。']) {
  return switch (error) {
    EngineFailure failure => failure,
    rust_api.EngineError(:final code, :final message) => EngineFailure(
      code: code,
      message: message.isEmpty ? fallback : message,
    ),
    String message when message.isNotEmpty => EngineFailure(
      code: 'engine.failed',
      message: message,
    ),
    AnyhowException() => EngineFailure(
      code: 'engine.failed',
      message: fallback,
    ),
    _ => EngineFailure(code: 'engine.unavailable', message: fallback),
  };
}

/// Keeps bridge-generated data and errors outside the presentation widgets.
Future<BookInspection> inspectBookWithRust(String path) async {
  try {
    return mapTxtWorkspace(await rust_api.analyzeTxtBook(path: path));
  } on Object catch (error) {
    final failure = engineFailure(error, '诊断暂时未能完成，请重新选择书稿后再试。');
    throw BookInspectionException(failure.message, failureCode: failure.code);
  }
}

BookInspection mapTxtWorkspace(rust_api.TxtWorkspace data) {
  var chapterOffset = 0;
  final volumes = <OutlineVolume>[];
  for (final volume in data.volumes) {
    final chapters = <OutlineChapter>[];
    for (final (chapterIndex, chapter) in volume.chapters.indexed) {
      chapters.add(
        OutlineChapter(
          index: chapterOffset + chapterIndex,
          title: chapter.title,
          heading: chapter.heading,
          number: chapter.number,
          startLine: chapter.startLine,
          endLineInclusive: chapter.endLineInclusive,
          characterCount: chapter.characterCount,
          bodyUnits: chapter.bodyUnits,
          oversizedMode: chapter.oversizedMode,
          oversizedReason: chapter.oversizedReason,
        ),
      );
    }
    chapterOffset += volume.chapters.length;
    volumes.add(
      OutlineVolume(
        name: volume.name,
        startLine: volume.startLine,
        chapterCount: volume.chapterCount,
        chapters: chapters,
      ),
    );
  }
  return mapTxtInspection(
    data.inspection,
    fingerprint: data.fingerprint,
    sourceFormat: data.sourceFormat,
    suggestedTitle: data.suggestedTitle,
    suggestedAuthor: data.suggestedAuthor,
    suggestedTranslator: data.metadata.translator,
    suggestedPublisher: data.metadata.publisher,
    suggestedIsbn: data.metadata.isbn,
    suggestedLanguage: data.metadata.language,
    suggestedSubjects: data.metadata.subjects,
    suggestedDescription: data.metadata.description,
    sourceCoverBytes: data.coverBytes,
    outline: BookOutline(
      volumeCount: data.volumeCount,
      chapterCount: data.chapterCount,
      loose: data.loose,
      repeatedHeaders: data.repeatedHeaders,
      recoveredNumbers: data.recoveredNumbers,
      volumes: volumes,
    ),
  );
}

BookInspection mapTxtInspection(
  rust.TxtInspection result, {
  BookOutline? outline,
  String fingerprint = '',
  String sourceFormat = 'txt',
  String? suggestedTitle,
  String? suggestedAuthor,
  String suggestedTranslator = '',
  String suggestedPublisher = '',
  String suggestedIsbn = '',
  String suggestedLanguage = '',
  List<String> suggestedSubjects = const <String>[],
  String suggestedDescription = '',
  List<int> sourceCoverBytes = const <int>[],
}) => BookInspection(
  outline: outline,
  fingerprint: fingerprint,
  suggestedTitle: suggestedTitle,
  suggestedAuthor: suggestedAuthor,
  sourceFormat: sourceFormat,
  suggestedTranslator: suggestedTranslator,
  suggestedPublisher: suggestedPublisher,
  suggestedIsbn: suggestedIsbn,
  suggestedLanguage: suggestedLanguage,
  suggestedSubjects: suggestedSubjects,
  suggestedDescription: suggestedDescription,
  sourceCoverBytes: sourceCoverBytes,
  encoding: sourceFormat == 'txt'
      ? switch (result.encoding) {
          rust.TxtEncoding.utf8 => 'UTF-8',
          rust.TxtEncoding.utf8Bom => 'UTF-8 BOM',
          rust.TxtEncoding.utf16LeBom => 'UTF-16 LE BOM',
          rust.TxtEncoding.utf16BeBom => 'UTF-16 BE BOM',
          rust.TxtEncoding.gb18030 => 'GB18030',
        }
      : '${sourceFormat.toUpperCase()} 文本提取',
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
