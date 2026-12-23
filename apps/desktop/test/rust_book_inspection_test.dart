import 'package:flutter_test/flutter_test.dart';

import 'dart:typed_data';

import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/src/rust/txt_inspection.dart' as rust;
import 'package:jingshuge_desktop/workspace/rust_book_inspection.dart';

rust.TxtInspection _inspection({
  rust.TxtEncoding encoding = rust.TxtEncoding.utf8,
  bool previewTruncated = true,
  List<rust.CandidatePreview> preview = const <rust.CandidatePreview>[],
}) => rust.TxtInspection(
  schemaVersion: 1,
  stage: rust.InspectionStage.lineCandidatesOnly,
  encoding: encoding,
  inputBytes: 98304,
  decodedCharacters: 42000,
  nulCharacterCount: 2,
  totalLines: 3200,
  strictCandidateCount: 300,
  looseCandidateCount: 317,
  looseOnlyCandidateCount: 17,
  previewLimit: 200,
  previewTruncated: previewTruncated,
  preview: preview,
);

rust.CandidatePreview _candidate({
  int lineNumber = 4,
  int? number = 1,
  String title = '合成候选',
  rust.TxtCandidateKind kind = rust.TxtCandidateKind.numbered,
  rust.TxtCandidateRule rule = rust.TxtCandidateRule.chineseChapterUnit,
  rust.PreviewMode mode = rust.PreviewMode.strict,
}) => rust.CandidatePreview(
  lineNumber: lineNumber,
  number: number,
  title: title,
  rule: rule,
  kind: kind,
  mode: mode,
);

void main() {
  test('outline maps accepted boundaries separately from line candidates', () {
    final mapped = mapTxtWorkspace(
      api.TxtWorkspace(
        inspection: _inspection(),
        sourceFormat: 'epub',
        fingerprint: 'snapshot',
        metadata: const api.BookMetadata(
          translator: '合成译者',
          publisher: '合成出版社',
          isbn: '9787115428028',
          language: 'zh-CN',
          subjects: <String>['合成主题'],
          description: '合成简介',
        ),
        coverBytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]),
        suggestedTitle: '合成书名',
        suggestedAuthor: '合成作者',
        volumeCount: 2,
        chapterCount: 40,
        loose: true,
        repeatedHeaders: 3,
        recoveredNumbers: 1,
        volumes: const [
          api.VolumePreview(
            name: '上卷',
            startLine: 4,
            chapterCount: 25,
            chapters: [
              api.ChapterPreview(
                title: '序章',
                heading: '序章',
                startLine: 5,
                endLineInclusive: 40,
                characterCount: 700,
                bodyUnits: 650,
                oversizedMode: '',
                oversizedReason: '',
              ),
              api.ChapterPreview(
                title: '晨起',
                heading: '第1章 晨起',
                number: 1,
                startLine: 41,
                endLineInclusive: 99,
                characterCount: 1200,
                bodyUnits: 1100,
                oversizedMode: 'suggest',
                oversizedReason: '按自然边界或段落补齐切分。',
              ),
            ],
          ),
        ],
      ),
    );
    final outline = mapped.outline!;
    expect(mapped.strictCandidateCount, 300);
    expect(mapped.encoding, 'EPUB 文本提取');
    expect(mapped.fingerprint, 'snapshot');
    expect(mapped.sourceFormat, 'epub');
    expect(mapped.isEpubSource, isTrue);
    expect(mapped.suggestedTranslator, '合成译者');
    expect(mapped.suggestedPublisher, '合成出版社');
    expect(mapped.suggestedIsbn, '9787115428028');
    expect(mapped.suggestedLanguage, 'zh-CN');
    expect(mapped.suggestedSubjects, <String>['合成主题']);
    expect(mapped.suggestedDescription, '合成简介');
    expect(mapped.sourceCoverBytes, <int>[0xFF, 0xD8, 0xFF, 0xD9]);
    expect(outline.chapterCount, 40);
    expect(outline.volumeCount, 2);
    expect(outline.loose, isTrue);
    expect(outline.repeatedHeaders, 3);
    expect(outline.recoveredNumbers, 1);
    final volume = outline.volumes.single;
    expect(volume.name, '上卷');
    expect(volume.startLine, 4);
    expect(volume.chapterCount, 25);
    expect(volume.chapters.first.number, isNull);
    expect(volume.chapters.first.title, '序章');
    expect(volume.chapters.first.heading, '序章');
    expect(volume.chapters.last.heading, '第1章 晨起');
    expect(volume.chapters.last.number, 1);
    expect(volume.chapters.last.startLine, 41);
    expect(volume.chapters.last.endLineInclusive, 99);
    expect(volume.chapters.first.characterCount, 700);
    expect(volume.chapters.first.bodyUnits, 650);
    expect(volume.chapters.last.bodyUnits, 1100);
    expect(volume.chapters.last.oversizedMode, 'suggest');
    expect(volume.chapters.last.oversizedReason, '按自然边界或段落补齐切分。');
  });

  test(
    'preserves aggregate statistics, preview order and nullable numbers',
    () {
      final mapped = mapTxtInspection(
        _inspection(
          preview: <rust.CandidatePreview>[
            _candidate(lineNumber: 14, number: 8, title: '合成首项'),
            _candidate(lineNumber: 64, number: null, title: '合成末项'),
          ],
        ),
      );

      expect(mapped.inputBytes, 98304);
      expect(mapped.characterCount, 42000);
      expect(mapped.nulCharacterCount, 2);
      expect(mapped.lineCount, 3200);
      expect(mapped.strictCandidateCount, 300);
      expect(mapped.looseOnlyCandidateCount, 17);
      expect(mapped.previewTruncated, isTrue);
      expect(mapped.candidates, hasLength(2));
      expect(mapped.candidates.map((item) => item.lineNumber), <int>[14, 64]);
      expect(mapped.candidates.map((item) => item.number), <int?>[8, null]);
      expect(mapped.candidates.map((item) => item.title), <String>[
        '合成首项',
        '合成末项',
      ]);
    },
  );

  test('maps every generated encoding to its display name', () {
    const expected = <rust.TxtEncoding, String>{
      rust.TxtEncoding.utf8: 'UTF-8',
      rust.TxtEncoding.utf8Bom: 'UTF-8 BOM',
      rust.TxtEncoding.utf16LeBom: 'UTF-16 LE BOM',
      rust.TxtEncoding.utf16BeBom: 'UTF-16 BE BOM',
      rust.TxtEncoding.gb18030: 'GB18030',
    };
    expect(expected.keys.toSet(), rust.TxtEncoding.values.toSet());

    for (final entry in expected.entries) {
      final mapped = mapTxtInspection(_inspection(encoding: entry.key));
      expect(mapped.encoding, entry.value, reason: entry.key.name);
    }
  });

  test('preserves an empty preview without claiming it was truncated', () {
    final mapped = mapTxtInspection(_inspection(previewTruncated: false));
    expect(mapped.candidates, isEmpty);
    expect(mapped.previewTruncated, isFalse);
  });

  test('maps every generated candidate kind to its display name', () {
    const expected = <rust.TxtCandidateKind, String>{
      rust.TxtCandidateKind.bareNumber: '纯数字',
      rust.TxtCandidateKind.numbered: '编号标题',
      rust.TxtCandidateKind.special: '特殊标题',
      rust.TxtCandidateKind.ancient: '古籍篇名',
    };
    expect(expected.keys.toSet(), rust.TxtCandidateKind.values.toSet());

    for (final entry in expected.entries) {
      final mapped = mapTxtInspection(
        _inspection(
          preview: <rust.CandidatePreview>[_candidate(kind: entry.key)],
        ),
      );
      expect(mapped.candidates.single.kindLabel, entry.value);
    }
  });

  test('distinguishes strict candidates from loose-only candidates', () {
    const expected = <rust.PreviewMode, bool>{
      rust.PreviewMode.strict: true,
      rust.PreviewMode.looseOnly: false,
    };
    expect(expected.keys.toSet(), rust.PreviewMode.values.toSet());

    for (final entry in expected.entries) {
      final mapped = mapTxtInspection(
        _inspection(
          preview: <rust.CandidatePreview>[_candidate(mode: entry.key)],
        ),
      );
      expect(mapped.candidates.single.isStrict, entry.value);
    }
  });

  test('maps all 20 generated candidate rules to nonempty display names', () {
    const expected = <rust.TxtCandidateRule, String>{
      rust.TxtCandidateRule.bareArabic: '阿拉伯数字',
      rust.TxtCandidateRule.chineseChapterUnit: '中文章节单位',
      rust.TxtCandidateRule.ancientClassicalInline: '古籍篇名编号',
      rust.TxtCandidateRule.rareChapterUnit: '扩展章节单位',
      rust.TxtCandidateRule.episodeUnitLoose: '集数标题',
      rust.TxtCandidateRule.englishChapter: '英文 Chapter',
      rust.TxtCandidateRule.specialTitle: '特殊篇名',
      rust.TxtCandidateRule.finalSpecialTitle: '终篇标题',
      rust.TxtCandidateRule.bracketedChapter: '括号章节',
      rust.TxtCandidateRule.bracketedNumber: '括号数字',
      rust.TxtCandidateRule.squareBracketNumber: '方括号数字',
      rust.TxtCandidateRule.specialNumberSuffix: '篇名后缀编号',
      rust.TxtCandidateRule.looseUnitFirst: '单位前置',
      rust.TxtCandidateRule.looseChineseSeparator: '中文数字分隔',
      rust.TxtCandidateRule.looseFinancialNumber: '大写中文数字',
      rust.TxtCandidateRule.looseChineseSpace: '中文数字空格',
      rust.TxtCandidateRule.looseBareChineseNumber: '纯中文数字',
      rust.TxtCandidateRule.looseDayUnit: '日次标题',
      rust.TxtCandidateRule.looseInterpunctPart: '间隔号篇名',
      rust.TxtCandidateRule.looseEnglishPart: '英文 Part',
    };
    expect(expected, hasLength(20));
    expect(expected.keys.toSet(), rust.TxtCandidateRule.values.toSet());

    for (final entry in expected.entries) {
      final mapped = mapTxtInspection(
        _inspection(
          preview: <rust.CandidatePreview>[_candidate(rule: entry.key)],
        ),
      );
      expect(mapped.candidates.single.ruleLabel.trim(), isNotEmpty);
      expect(mapped.candidates.single.ruleLabel, entry.value);
    }
  });
}
