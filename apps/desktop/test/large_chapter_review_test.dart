import 'package:file_selector/file_selector.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:material_ui/material_ui.dart';

class _PlanStore extends DesktopStore {
  _PlanStore() : super(Directory.systemTemp);
  final entries = <Map<String, dynamic>>[];

  @override
  Future<List<Map<String, dynamic>>> plans() async => entries;

  @override
  Future<void> savePlan(Map<String, Object?> plan) async => entries.add(plan);

  @override
  Future<void> deletePlan(String name) async =>
      entries.removeWhere((plan) => plan['name'] == name);

  @override
  Future<void> addHistory(Map<String, Object?> entry) async {}
}

BookInspection _inspection() => const BookInspection(
  encoding: 'UTF-8',
  inputBytes: 40000,
  characterCount: 30000,
  lineCount: 25,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: [],
  fingerprint: 'fixed-hash',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 2,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: [
      OutlineVolume(
        name: '',
        startLine: 1,
        chapterCount: 2,
        chapters: [
          OutlineChapter(
            index: 0,
            title: '长章',
            number: 1,
            startLine: 1,
            endLineInclusive: 20,
            characterCount: 29000,
            bodyUnits: 30000,
          ),
          OutlineChapter(
            index: 1,
            title: '短章',
            number: 2,
            startLine: 21,
            endLineInclusive: 25,
            characterCount: 1000,
            bodyUnits: 1000,
          ),
        ],
      ),
    ],
  ),
);

BookInspection _twoLargeInspection() => const BookInspection(
  encoding: 'UTF-8',
  inputBytes: 60000,
  characterCount: 55000,
  lineCount: 40,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: [],
  fingerprint: 'fixed-hash',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 2,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: [
      OutlineVolume(
        name: '',
        startLine: 1,
        chapterCount: 2,
        chapters: [
          OutlineChapter(
            index: 0,
            title: '长章',
            number: 1,
            startLine: 1,
            endLineInclusive: 20,
            characterCount: 29000,
            bodyUnits: 30000,
          ),
          OutlineChapter(
            index: 1,
            title: '长章二',
            number: 2,
            startLine: 21,
            endLineInclusive: 40,
            characterCount: 24000,
            bodyUnits: 25000,
          ),
        ],
      ),
    ],
  ),
);

BookInspection _batchInspection({String mode = 'suggest'}) => BookInspection(
  encoding: 'UTF-8',
  inputBytes: 60000,
  characterCount: 59000,
  lineCount: 22,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: const [],
  fingerprint: 'fixed-hash',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 2,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: [
      OutlineVolume(
        name: '',
        startLine: 1,
        chapterCount: 2,
        chapters: [
          OutlineChapter(
            index: 0,
            title: '长章',
            number: 1,
            startLine: 1,
            endLineInclusive: 20,
            characterCount: 59000,
            bodyUnits: 60000,
            oversizedMode: mode,
            oversizedReason: mode == 'keep'
                ? '终章、合定或合集类章节且无内部标题；建议确认保留原文。'
                : '按自然边界或段落补齐切分；请复核。',
          ),
          const OutlineChapter(
            index: 1,
            title: '短章',
            number: 2,
            startLine: 21,
            endLineInclusive: 22,
            characterCount: 500,
            bodyUnits: 500,
          ),
        ],
      ),
    ],
  ),
);

api.SplitPlan _twoCutPlan({String mode = 'suggest'}) => api.SplitPlan(
  mode: mode,
  reason: mode == 'both'
      ? '语义或结构上建议保留；如确需切分，已给出自然边界或段落补齐方案，请复核。'
      : '按自然边界分组，必要时按段落补齐；请复核切点。',
  cuts: const [
    api.SplitCut(
      line: 6,
      heading: '第1章 长章（续）',
      replacement: '第1章 长章（续）\n原稿正文6',
      preview: '原稿正文6',
      natural: true,
      units: 18000,
    ),
    api.SplitCut(
      line: 13,
      heading: '第1章 长章（续二）',
      replacement: '第1章 长章（续二）\n原稿正文13',
      preview: '原稿正文13',
      natural: false,
      units: 18000,
    ),
  ],
  segments: const [18000, 18000, 18000],
  naturalCandidates: 4,
  naturalResidualOver20K: 0,
  naturalCuts: 1,
  paragraphCuts: 1,
  batchValid: true,
);

api.SplitPlan _keepPlan() => const api.SplitPlan(
  mode: 'keep',
  reason: '终章、合定或合集类章节且无内部标题；建议确认保留原文。',
  cuts: [],
  segments: [30000],
  naturalCandidates: 0,
  naturalResidualOver20K: 0,
  naturalCuts: 0,
  paragraphCuts: 0,
  batchValid: true,
);

class _Fake {
  int saves = 0;
  bool failSplit = false;
  List<api.ReviewEdit> lastManualEdits = [];
  DesktopExportPlan? lastPlan;
  int loadBodies = 0;
  api.SplitPlan? planOverride;

  Future<api.ReviewPage> load({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int offset,
  }) async => const api.ReviewPage(total: 0, offset: 0, rows: []);

  Future<api.BodyLine> preview({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int line,
  }) async => api.BodyLine(original: '原稿正文$line', next: '原稿正文${line + 1}');

  Future<api.BodyRange> loadLines({
    required String path,
    required String fingerprint,
    required int startLine,
    required int count,
  }) async {
    loadBodies++;
    if (startLine < 1 || startLine > 25) throw '行号超出书稿范围。';
    final lines = [
      for (var line = startLine; line < startLine + count && line <= 25; line++)
        '正文第$line行',
    ];
    return api.BodyRange(startLine: startLine, lines: lines);
  }

  Future<api.SplitPlan> loadPlan({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int chapterIndex,
  }) async =>
      planOverride ??
      const api.SplitPlan(
        mode: 'suggest',
        reason: '按段落边界给出最少切分方案；请复核切点。',
        cuts: [
          api.SplitCut(
            line: 10,
            heading: '第1章 长章（续）',
            replacement: '第1章 长章（续）\n原稿正文10',
            preview: '中段正文',
            natural: false,
            units: 15100,
          ),
        ],
        segments: [15000, 15100],
        naturalCandidates: 0,
        naturalResidualOver20K: 0,
        naturalCuts: 0,
        paragraphCuts: 1,
        batchValid: true,
      );

  Future<api.SplitPreview> previewSplit({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int chapterIndex,
    required int line,
    required String heading,
  }) async {
    if (failSplit || heading == '新标题') {
      throw '新章节标题行未被识别为章节标题，请改用“第X章 标题”等本书可识别的格式。';
    }
    return api.SplitPreview(
      line: line,
      heading: heading,
      replacement: '$heading\n原稿正文$line',
      firstUnits: 15000,
      secondUnits: 15100,
    );
  }

  Future<api.ExportReceipt> write({
    required String path,
    required String fingerprint,
    required String output,
    required String title,
    required List<String> allowlist,
    required List<api.ReviewEdit> edits,
    required List<api.ReviewEdit> manualEdits,
    required List<int> joins,
    DesktopExportPlan? plan,
  }) async {
    saves++;
    lastManualEdits = manualEdits;
    lastPlan = plan;
    return api.ExportReceipt(
      outputBytes: 432,
      applied: edits.length + manualEdits.length + joins.length,
      volumes: 1,
      chapters:
          2 +
          manualEdits.where((edit) => edit.replacement.contains('\n')).length,
      sourceHash: 'fixed-hash',
      outputHash: 'new',
    );
  }
}

Future<void> _open(
  WidgetTester tester,
  _Fake fake, {
  Size size = const Size(1280, 800),
  DesktopStore? store,
  BookInspection? inspection,
  int? volumeCount,
  int? chapterCount,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: DeskTheme.light,
      home: Scaffold(
        body: ReviewFlow(
          path: r'C:\示例\合成.txt',
          fingerprint: 'fixed-hash',
          inspection: inspection ?? _inspection(),
          initialTitle: '新稿',
          volumeCount: volumeCount,
          chapterCount: chapterCount,
          store: store,
          preferences: const DesktopPreferences(outputDirectory: r'C:\示例'),
          load: fake.load,
          preview: fake.preview,
          loadLargeLines: fake.loadLines,
          loadSplitPlan: fake.loadPlan,
          previewSplit: fake.previewSplit,
          write: fake.write,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  if (find
      .ancestor(of: finder, matching: find.byType(Scrollable))
      .evaluate()
      .isNotEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets(
    'step two opens structure check on first review load and shares confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: DeskHome(
            engineConnected: true,
            bookPicker: () async => XFile('synthetic.txt'),
            inspectionService: (_) async => _inspection(),
            preferences: const DesktopPreferences(autoCheckUpdates: false),
            reviewLoader: ({
              required path,
              required fingerprint,
              required allowlist,
              required offset,
            }) async => const api.ReviewPage(total: 0, offset: 0, rows: []),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
      for (var frame = 0; frame < 80; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await tester.pumpAndSettle();
      expect(find.text('超大章未确认 1 个'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('outline-open-structure')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('structure-workspace')), findsOneWidget);
      expect(find.text('第 2 步 / 共 6 步'), findsOneWidget);
      expect(find.text('确认保留原文'), findsOneWidget);
      await tester.tap(find.text('确认保留原文'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('structure-return-outline')));
      await tester.pumpAndSettle();
      expect(find.text('超大章未确认 0 个'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await tester.pumpAndSettle();
      expect(find.text('第 3 步 / 共 6 步'), findsOneWidget);
    },
  );
  testWidgets('oversized chapters appear in cleanup and gate export', (
    tester,
  ) async {
    final fake = _Fake();
    await _open(tester, fake);
    expect(find.byKey(const ValueKey('cleanup-large-section')), findsOneWidget);
    await _tap(tester, '结构检查');
    expect(find.textContaining('卷 1 · 第 1 章 · 长章'), findsOneWidget);
    expect(find.text('待确认'), findsOneWidget);
    expect(find.text('约 3万字 · 第 1-20 行'), findsOneWidget);

    await _tap(tester, '导出');
    await _tap(tester, '开始导出');
    expect(find.text('导出前确认'), findsOneWidget);
    await _tap(tester, '去检查超大章');
    expect(find.text('待确认'), findsOneWidget);
    await _tap(tester, '确认保留原文');
    expect(find.text('已确认保留'), findsOneWidget);

    await _tap(tester, '导出');
    await _tap(tester, '开始导出');
    expect(fake.saves, 1);
    expect(find.textContaining('已另存'), findsOneWidget);
  });

  testWidgets('bulk confirmation in the export prompt also unlocks export', (
    tester,
  ) async {
    final fake = _Fake();
    await _open(tester, fake);
    await _tap(tester, '导出');
    await _tap(tester, '开始导出');
    expect(find.text('导出前确认'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('preflight-confirm-large')));
    await tester.pumpAndSettle();
    await _tap(tester, '确认并导出');
    expect(fake.saves, 1);
    expect(find.textContaining('已另存'), findsOneWidget);
  });

  testWidgets('manual split validates, records and exports a heading', (
    tester,
  ) async {
    final fake = _Fake();
    await _open(tester, fake);
    await _tap(tester, '结构检查');
    await _tap(tester, '人工切分');
    expect(find.textContaining('人工切分 · 卷 1 · 第 1 章'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('split-suggestion-10')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('split-suggestion-10')));
    await tester.pumpAndSettle();
    expect(find.textContaining('切分点预览：中段正文'), findsOneWidget);
    await _tap(tester, '校验并应用切分');
    expect(find.textContaining('已人工切分 1 处'), findsOneWidget);
    expect(find.textContaining('第 10 行前插入「第1章 长章（续）」'), findsOneWidget);

    await _tap(tester, '导出');
    await _tap(tester, '开始导出');
    expect(find.text('导出前确认'), findsNothing);
    expect(fake.saves, 1);
    expect(fake.lastManualEdits.single.line, 10);
    expect(fake.lastManualEdits.single.replacement, startsWith('第1章 长章（续）\n'));
    expect(find.textContaining('已另存 · 1 卷 3 章'), findsOneWidget);
  });

  testWidgets(
    'invalid split heading stays in the dialog with a readable error',
    (tester) async {
      final fake = _Fake();
      await _open(tester, fake);
      await _tap(tester, '结构检查');
      await _tap(tester, '人工切分');
      await tester.pumpAndSettle();
      final heading = find.byKey(const ValueKey('split-heading'));
      await tester.ensureVisible(heading);
      await tester.pumpAndSettle();
      await tester.enterText(heading, '新标题');
      await _tap(tester, '校验并应用切分');
      expect(find.byKey(const ValueKey('split-error')), findsOneWidget);
      expect(find.textContaining('未被识别'), findsOneWidget);
      expect(find.textContaining('人工切分 · 卷 1 · 第 1 章'), findsOneWidget);
      await _tap(tester, '取消');
      expect(find.text('待确认'), findsOneWidget);
    },
  );

  testWidgets('oversized tab stays usable at the narrow review width', (
    tester,
  ) async {
    final fake = _Fake();
    await _open(tester, fake, size: const Size(940, 640));
    await _tap(tester, '结构检查');
    expect(find.textContaining('卷 1 · 第 1 章 · 长章'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('split and confirmation choices round-trip in a review plan', (
    tester,
  ) async {
    final store = _PlanStore();
    final fake = _Fake();
    await _open(tester, fake, store: store, inspection: _twoLargeInspection());
    await _tap(tester, '结构检查');
    await tester.ensureVisible(find.byKey(const ValueKey('large-confirm-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('large-confirm-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('large-split-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('split-suggestion-10')));
    await tester.pumpAndSettle();
    await _tap(tester, '校验并应用切分');
    expect(find.textContaining('已人工切分 1 处'), findsOneWidget);

    await _tap(tester, '保存当前复核方案');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '切分方案',
    );
    await _tap(tester, '保存');
    final saved = store.entries.single;
    expect(saved['version'], 4);
    expect((saved['splits'] as List).length, 1);
    expect((saved['splits'] as List).single['line'], 10);
    expect(saved['largeConfirmed'], [1]);

    await _tap(tester, '移除切分');
    expect(find.text('已确认保留'), findsOneWidget);
    await _tap(tester, '载入方案');
    await _tap(tester, '切分方案');
    await _tap(tester, '应用方案');
    expect(find.textContaining('已人工切分 1 处'), findsOneWidget);
    expect(find.textContaining('第 10 行前插入'), findsOneWidget);
    expect(find.text('已确认保留'), findsOneWidget);
  });

  testWidgets('batch plan previews all cuts and applies them in one action', (
    tester,
  ) async {
    final fake = _Fake()..planOverride = _twoCutPlan();
    await _open(
      tester,
      fake,
      inspection: _batchInspection(),
      volumeCount: 1,
      chapterCount: 2,
    );
    await _tap(tester, '结构检查');
    expect(find.text('建议切分'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('large-split-0')));
    await tester.pumpAndSettle();
    expect(find.textContaining('建议切分 2 处，共 3 段，最长约 1.8万字'), findsOneWidget);
    expect(find.byKey(const ValueKey('split-suggestion-6')), findsOneWidget);
    expect(find.byKey(const ValueKey('split-suggestion-13')), findsOneWidget);
    await _tap(tester, '应用全部建议（2 处）');
    expect(find.textContaining('已人工切分 2 处'), findsOneWidget);
    expect(find.textContaining('第 6 行前插入「第1章 长章（续）」'), findsOneWidget);
    expect(find.textContaining('第 13 行前插入「第1章 长章（续二）」'), findsOneWidget);

    await _tap(tester, '导出');
    expect(find.textContaining('1 卷 4 章（含人工切分 2 处）'), findsOneWidget);
    expect(find.textContaining('人工切分 2 处'), findsWidgets);
    await _tap(tester, '开始导出');
    expect(fake.saves, 1);
    expect(fake.lastManualEdits.map((edit) => edit.line), [6, 13]);
    expect(fake.lastManualEdits.first.replacement, contains('\n'));
    expect(find.textContaining('已另存 · 1 卷 4 章'), findsOneWidget);
  });

  testWidgets('both-mode plan warns, and natural cuts can be applied alone', (
    tester,
  ) async {
    final fake = _Fake()..planOverride = _twoCutPlan(mode: 'both');
    await _open(tester, fake, inspection: _batchInspection(mode: 'both'));
    await _tap(tester, '结构检查');
    expect(find.text('可切，建议保留'), findsOneWidget);
    expect(find.text('确认保留原文'), findsOneWidget);
    await _tap(tester, '查看切分方案');
    expect(find.text('可切，但建议保留'), findsOneWidget);
    expect(find.text('仍要切分：应用全部（2 处）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('split-apply-natural')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已人工切分 1 处'), findsOneWidget);
    expect(find.textContaining('自然边界，新章约'), findsOneWidget);
    expect(find.textContaining('第 6 行前插入「第1章 长章（续）」'), findsOneWidget);
    expect(find.textContaining('第 13 行前插入'), findsNothing);
  });

  testWidgets(
    'keep recommendation makes confirming the default and explains why',
    (tester) async {
      final fake = _Fake()..planOverride = _keepPlan();
      await _open(tester, fake, inspection: _batchInspection(mode: 'keep'));
      await _tap(tester, '结构检查');
      expect(find.text('建议确认保留'), findsOneWidget);
      expect(find.textContaining('终章、合定或合集类章节'), findsOneWidget);
      expect(find.text('仍要人工切分'), findsOneWidget);
      expect(find.text('确认保留原文'), findsOneWidget);

      await _tap(tester, '仍要人工切分');
      expect(find.textContaining('人工切分 · 卷 1 · 第 1 章'), findsOneWidget);
      expect(find.text('建议确认保留'), findsWidgets);
      expect(find.textContaining('本章没有建议切点，默认保留'), findsOneWidget);
      expect(find.byKey(const ValueKey('split-apply-all')), findsNothing);
      expect(find.byKey(const ValueKey('split-apply')), findsOneWidget);
      await _tap(tester, '取消');

      await _tap(tester, '确认保留原文');
      expect(find.text('已确认保留'), findsOneWidget);
      await _tap(tester, '导出');
      await _tap(tester, '开始导出');
      expect(fake.saves, 1);
      expect(fake.lastManualEdits, isEmpty);
    },
  );
}
