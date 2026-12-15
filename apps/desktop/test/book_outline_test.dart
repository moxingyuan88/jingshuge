import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/book_inspection_panel.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:material_ui/material_ui.dart';

const _first = OutlineVolume(
  name: '第一卷 春雨',
  startLine: 1,
  chapterCount: 4,
  chapters: [
    OutlineChapter(title: '微雨', number: 1, startLine: 3, endLineInclusive: 6),
    OutlineChapter(title: '第二章', number: 2, startLine: 7, endLineInclusive: 8),
    OutlineChapter(
      title: 'Chapter 3',
      number: 3,
      startLine: 9,
      endLineInclusive: 11,
    ),
    OutlineChapter(
      title: '序言',
      number: null,
      startLine: 12,
      endLineInclusive: 12,
    ),
  ],
);
const _second = OutlineVolume(
  name: '第二卷 夏风',
  startLine: 13,
  chapterCount: 1,
  chapters: [
    OutlineChapter(title: '荷叶', number: 1, startLine: 14, endLineInclusive: 18),
  ],
);
const _empty = OutlineVolume(
  name: '',
  startLine: 19,
  chapterCount: 0,
  chapters: [],
);

BookInspection _report({
  List<OutlineVolume> volumes = const [_first, _second, _empty],
  int? volumeCount,
  int? chapterCount,
  int nulCount = 0,
  List<HeadingCandidatePreview>? candidates,
}) => BookInspection(
  nulCharacterCount: nulCount,
  encoding: 'UTF-8',
  inputBytes: 4096,
  characterCount: 1600,
  lineCount: 30000,
  strictCandidateCount: 7,
  looseOnlyCandidateCount: 1,
  previewTruncated: true,
  candidates:
      candidates ??
      const [
        HeadingCandidatePreview(
          lineNumber: 20,
          title: '仅供诊断的标题',
          number: 91,
          kindLabel: '纯数字',
          ruleLabel: '阿拉伯数字',
          isStrict: true,
        ),
      ],
  outline: BookOutline(
    volumeCount: volumeCount ?? volumes.length,
    chapterCount:
        chapterCount ?? volumes.fold(0, (sum, v) => sum + v.chapterCount),
    loose: true,
    repeatedHeaders: 2,
    recoveredNumbers: 1,
    volumes: volumes,
  ),
);

void _window(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _panel(
  WidgetTester tester,
  BookInspection report, {
  double width = 1100,
}) async {
  _window(tester, width);
  await tester.pumpWidget(
    MaterialApp(
      theme: DeskTheme.light,
      home: Scaffold(
        body: BookInspectionPanel(state: BookInspectionState.ready(report)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

BookInspection _largeReport({int nulCount = 0}) => _report(
  nulCount: nulCount,
  volumes: List.generate(
    60,
    (v) => OutlineVolume(
      name: '长篇卷次 $v',
      startLine: 1 + v * 1000,
      chapterCount: 100,
      chapters: List.generate(
        100,
        (c) => OutlineChapter(
          title: '卷 $v 篇目 $c',
          number: c + 1,
          startLine: 2 + v * 1000 + c * 10,
          endLineInclusive: 10 + v * 1000 + c * 10,
        ),
      ),
    ),
  ),
  candidates: List.generate(
    100,
    (i) => HeadingCandidatePreview(
      lineNumber: 1 + i * 8,
      title: '测试候选 $i',
      number: i + 1,
      kindLabel: '编号标题',
      ruleLabel: '中文章节单位',
      isStrict: true,
    ),
  ),
);

void _expectFixedPane() {
  expect(find.byType(ListView), findsNothing);
  expect(find.byType(SingleChildScrollView), findsNothing);
  expect(find.byType(PageView), findsNothing);
}

Future<void> _checkWheelAndDrag(WidgetTester tester, String text) async {
  final item = find.text(text);
  final before = tester.getRect(item);
  tester.binding.handlePointerEvent(
    PointerScrollEvent(
      kind: PointerDeviceKind.mouse,
      position: before.center,
      scrollDelta: const Offset(0, 370),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.getRect(item), before);
  await tester.drag(item, const Offset(0, -200));
  await tester.pumpAndSettle();
  expect(tester.getRect(item), before);
}

void main() {
  testWidgets(
    'chapters, volumes and diagnostics only flip on explicit page actions',
    (tester) async {
      await _panel(tester, _largeReport());
      _expectFixedPane();
      await _checkWheelAndDrag(tester, '卷 0 篇目 0');
      await _checkWheelAndDrag(tester, '长篇卷次 1');
      await _tap(tester, find.byTooltip('卷次末页'));
      expect(find.text('长篇卷次 59').hitTestable(), findsOneWidget);
      await _tap(tester, find.text('长篇卷次 59'));
      await _tap(tester, find.byTooltip('章节下一页'));
      expect(find.text('卷 59 篇目 0'), findsNothing);
      await _tap(tester, find.byTooltip('章节上一页'));
      expect(find.text('卷 59 篇目 0'), findsOneWidget);
      await _tap(tester, find.byTooltip('章节末页'));
      expect(find.text('卷 59 篇目 99').hitTestable(), findsOneWidget);
      await _tap(tester, find.text('候选诊断'));
      _expectFixedPane();
      await _checkWheelAndDrag(tester, '测试候选 0');
      await _tap(tester, find.byTooltip('候选末页'));
      expect(find.text('测试候选 99').hitTestable(), findsOneWidget);
      await _tap(tester, find.text('卷章目录'));
      expect(find.text('卷 59 篇目 99'), findsOneWidget);
      await _tap(tester, find.text('候选诊断'));
      expect(find.text('测试候选 99'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'jump accepts only page numbers in range and keeps selected chapter after resize',
    (tester) async {
      await _panel(tester, _largeReport());
      await _tap(tester, find.byTooltip('章节跳页'));
      final input = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      final submit = find.widgetWithText(FilledButton, '跳转');
      for (final invalid in ['0', '-1', '9999', '无效']) {
        await tester.enterText(input, invalid);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      }
      await tester.enterText(input, '2');
      await tester.pumpAndSettle();
      await _tap(tester, submit);
      expect(find.text('卷 0 篇目 0'), findsNothing);
      await tester.enterText(find.byType(TextField), '卷 57 篇目 91');
      await tester.pumpAndSettle();
      await _tap(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('outline-chapters')),
          matching: find.text('卷 57 篇目 91'),
        ),
      );
      for (final size in const [
        Size(620, 720),
        Size(360, 600),
        Size(1280, 720),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.text('卷 57 篇目 91').hitTestable(), findsOneWidget);
        _expectFixedPane();
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in const [Size(360, 600), Size(620, 720), Size(1280, 720)]) {
    testWidgets(
      'full fixed workspace survives long titles, alerts and large books at $size',
      (tester) async {
        _window(tester, size.width);
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            theme: DeskTheme.light,
            home: DeskHome(
              engineConnected: true,
              bookPicker: () async => XFile('合成书稿${'长书名' * 30}.docx'),
              inspectionService: (_) async => _largeReport(nulCount: 9),
            ),
          ),
        );
        _expectFixedPane();
        expect(find.text('去芜存菁，净字成书'), findsOneWidget);
        await _tap(tester, find.text('选择书籍文件'));
        _expectFixedPane();
        expect(find.text('清理与导出').hitTestable(), findsOneWidget);
        expect(find.text('卷 0 篇目 0').hitTestable(), findsOneWidget);
        if (size.width < 800) {
          await _tap(tester, find.byTooltip('选择卷次'));
          _expectFixedPane();
          await _tap(tester, find.byTooltip('卷次末页'));
          await _tap(tester, find.text('长篇卷次 59  ·  100 章'));
          expect(find.text('卷 59 篇目 0').hitTestable(), findsOneWidget);
        }
        await _tap(tester, find.text('候选诊断'));
        expect(find.text('测试候选 0').hitTestable(), findsOneWidget);
        await _tap(tester, find.byTooltip('候选下一页'));
        expect(find.text('测试候选 0'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'default outline keeps inclusive line numbers and avoids duplicate labels',
    (tester) async {
      await _panel(tester, _report());
      expect(find.text('全书 3 卷   ·   5 章'), findsOneWidget);
      expect(find.textContaining('宽松识别'), findsOneWidget);
      expect(find.textContaining('重复页眉 2 处'), findsOneWidget);
      expect(find.textContaining('漏号恢复 1 处'), findsOneWidget);
      expect(find.text('微雨'), findsOneWidget);
      expect(find.text('第 1 章'), findsOneWidget);
      expect(find.text('第二章'), findsOneWidget);
      expect(find.text('第 2 章'), findsNothing);
      expect(find.text('Chapter 3'), findsOneWidget);
      expect(find.text('第 3 章'), findsNothing);
      expect(find.text('第 3–6 行'), findsOneWidget);
      expect(find.text('第 12 行'), findsOneWidget);
      expect(find.text('仅供诊断的标题'), findsNothing);
      expect(find.textContaining('已截断'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('switching to candidates preserves the current volume', (
    tester,
  ) async {
    await _panel(tester, _report());
    await _tap(tester, find.text('第二卷 夏风'));
    expect(find.text('荷叶'), findsOneWidget);
    await _tap(tester, find.text('候选诊断'));
    expect(find.text('荷叶'), findsNothing);
    expect(find.text('仅供诊断的标题'), findsOneWidget);
    expect(find.text('严格候选'), findsOneWidget);
    expect(find.text('预览前 1 条候选'), findsOneWidget);
    await _tap(tester, find.text('卷章目录'));
    expect(find.text('荷叶'), findsOneWidget);
    await _tap(tester, find.text('第 3 卷'));
    expect(find.text('本卷未识别出章节。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a narrow viewport offers previous, next and arbitrary volume jumps',
    (tester) async {
      await _panel(tester, _report(), width: 360);
      await _tap(tester, find.byTooltip('下一卷'));
      expect(find.text('荷叶'), findsOneWidget);
      await _tap(tester, find.byTooltip('上一卷'));
      expect(find.text('微雨'), findsOneWidget);
      await _tap(tester, find.byTooltip('选择卷次'));
      await _tap(tester, find.text('第 3 卷  ·  0 章'));
      expect(find.text('本卷未识别出章节。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty books request human review and still offer candidate diagnostics',
    (tester) async {
      await _panel(tester, _report(volumes: const []));
      expect(find.textContaining('请人工复核'), findsOneWidget);
      await _tap(tester, find.text('候选诊断'));
      expect(find.text('仅供诊断的标题'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('truncated previews distinguish unavailable and empty chapters', (
    tester,
  ) async {
    await _panel(
      tester,
      _report(
        volumeCount: 513,
        chapterCount: 12000,
        volumes: const [
          OutlineVolume(
            name: '长卷',
            startLine: 1,
            chapterCount: 9920,
            chapters: [
              OutlineChapter(
                title: '灯下',
                startLine: 2,
                endLineInclusive: 5,
                number: 1,
              ),
            ],
          ),
          OutlineVolume(
            name: '未加载卷',
            startLine: 10000,
            chapterCount: 90,
            chapters: [],
          ),
        ],
      ),
    );
    expect(find.textContaining('2 / 513 卷、1 / 12000 章'), findsOneWidget);
    expect(find.textContaining('512 卷、10000 章'), findsOneWidget);
    expect(find.text('本卷仅预览前 1 章。'), findsOneWidget);
    await _tap(tester, find.text('未加载卷'));
    expect(find.text('本卷章节超出预览范围。'), findsOneWidget);
    expect(find.text('本卷未识别出章节。'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'search filters across volumes and locates a distant chapter on the matching page',
    (tester) async {
      final long = OutlineVolume(
        name: '漫长一卷',
        startLine: 20,
        chapterCount: 9996,
        chapters: List.generate(
          9996,
          (i) => OutlineChapter(
            title: i == 9500 ? '远处的灯火' : '成组条目 $i',
            number: i + 1,
            startLine: 21 + i * 2,
            endLineInclusive: 22 + i * 2,
          ),
        ),
      );
      await _panel(tester, _report(volumes: [_first, long]));
      final input = find.byType(TextField);
      await tester.enterText(input, '9501');
      await tester.pumpAndSettle();
      expect(find.text('远处的灯火'), findsOneWidget);
      await tester.enterText(input, '不存在的章节');
      await tester.pumpAndSettle();
      expect(find.text('预览目录中没有匹配的章节。'), findsOneWidget);
      await tester.enterText(input, '远处');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('远处的灯火'));
      expect(find.text('远处的灯火').hitTestable(), findsOneWidget);
      expect(find.text('成组条目 0'), findsNothing);
      expect(find.textContaining('成组条目').evaluate().length, lessThan(30));
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.enterText(input, '微雨');
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('清除搜索'));
      expect(find.text('成组条目 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rereading the same path resets filtering, volume and candidate state',
    (tester) async {
      _window(tester, 1200);
      final report = _report();
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: DeskHome(
            engineConnected: true,
            bookPicker: () async => XFile('重读测试.txt'),
            inspectionService: (_) async => report,
          ),
        ),
      );
      await _tap(tester, find.text('选择书籍文件'));
      await _tap(tester, find.text('第二卷 夏风'));
      await tester.enterText(find.byType(TextField), '荷叶');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('候选诊断'));
      await _tap(tester, find.text('更换书稿'));
      expect(find.text('微雨'), findsOneWidget);
      expect(find.text('仅供诊断的标题'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
