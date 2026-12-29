import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/outline_workspace.dart';
import 'package:material_ui/material_ui.dart';

BookInspection _inspection({
  int nulCount = 0,
  int largeChapterCharacters = 0,
  int largeChapterBodyUnits = 0,
}) => BookInspection(
  encoding: 'UTF-8',
  inputBytes: 124000,
  characterCount: 42000,
  nulCharacterCount: nulCount,
  lineCount: 2500,
  strictCandidateCount: 5,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: const <HeadingCandidatePreview>[],
  fingerprint: 'preview',
  outline: BookOutline(
    volumeCount: 2,
    chapterCount: 5,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: <OutlineVolume>[
      OutlineVolume(
        name: '第一卷　春山初霁',
        startLine: 2,
        chapterCount: 3,
        chapters: <OutlineChapter>[
          OutlineChapter(
            index: 0,
            title: '山雨初晴',
            number: 1,
            startLine: 4,
            endLineInclusive: 680,
            characterCount: largeChapterCharacters > 0
                ? largeChapterCharacters
                : 3680,
            bodyUnits: largeChapterBodyUnits,
          ),
          OutlineChapter(
            index: 1,
            title: '灯下归人',
            number: 2,
            startLine: 681,
            endLineInclusive: 1280,
            characterCount: 3702,
          ),
          OutlineChapter(
            index: 2,
            title: '松风入墨',
            number: 3,
            startLine: 1281,
            endLineInclusive: 1820,
            characterCount: 3821,
          ),
        ],
      ),
      OutlineVolume(
        name: '第二卷　荷塘听雨',
        startLine: 1821,
        chapterCount: 2,
        chapters: <OutlineChapter>[
          OutlineChapter(
            index: 3,
            title: '荷风',
            number: 4,
            startLine: 1821,
            endLineInclusive: 2100,
            characterCount: 5324,
          ),
          OutlineChapter(
            index: 4,
            title: '过桥',
            number: 5,
            startLine: 2101,
            endLineInclusive: 2500,
            characterCount: 4207,
          ),
        ],
      ),
    ],
  ),
);

Future<void> _show(
  WidgetTester tester, {
  int nulCount = 0,
  int largeChapterCharacters = 0,
  int largeChapterBodyUnits = 0,
  Map<int, String> starts = const <int, String>{},
  ValueChanged<Map<int, String>>? onChanged,
}) async {
  tester.view.physicalSize = const Size(1180, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: DeskTheme.light,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(18),
          child: OutlineWorkspace(
            inspection: _inspection(
              nulCount: nulCount,
              largeChapterCharacters: largeChapterCharacters,
              largeChapterBodyUnits: largeChapterBodyUnits,
            ),
            volumeStarts: starts,
            onVolumeStartsChanged: onChanged,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('structure entry uses shared pending state after returning', (
    tester,
  ) async {
    var opened = false;
    var pending = 1;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) {
              update = set;
              return OutlineWorkspace(
                inspection: _inspection(largeChapterBodyUnits: 30000),
                pendingLargeCount: pending,
                onStructureCheck: () => opened = true,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('超大章未确认 1 个'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('outline-open-structure')));
    expect(opened, isTrue);
    update(() => pending = 0);
    await tester.pumpAndSettle();
    expect(find.text('超大章未确认 0 个'), findsOneWidget);
  });
  testWidgets('shows chapters, word counts and zero-chapter diagnostics', (
    tester,
  ) async {
    await _show(tester, nulCount: 2);
    expect(find.text('章节结构'), findsOneWidget);
    expect(find.text('共 2 卷 5 章 · 点击章节可定位'), findsOneWidget);
    await tester.tap(find.text('第一卷　春山初霁').first);
    await tester.pumpAndSettle();
    expect(find.text('山雨初晴'), findsOneWidget);
    expect(find.text('3,680字'), findsOneWidget);
    expect(find.textContaining('发现 2 个空字符'), findsOneWidget);
    expect(find.text('4.2万字'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('warns about oversized chapters', (tester) async {
    await _show(tester, largeChapterCharacters: 20001);
    expect(find.text('超大章未确认 1 个'), findsOneWidget);
    expect(find.textContaining('最长约 2万字'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses engine body units for the oversized warning', (
    tester,
  ) async {
    await _show(
      tester,
      largeChapterCharacters: 3680,
      largeChapterBodyUnits: 20001,
    );
    expect(find.text('超大章未确认 1 个'), findsOneWidget);
    expect(find.textContaining('最长约 2万字'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows original headings and searches chapter prefixes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(18),
            child: OutlineWorkspace(
              inspection: BookInspection(
                encoding: 'UTF-8',
                inputBytes: 124000,
                characterCount: 42000,
                lineCount: 2500,
                strictCandidateCount: 2,
                looseOnlyCandidateCount: 0,
                previewTruncated: false,
                candidates: const <HeadingCandidatePreview>[],
                outline: const BookOutline(
                  volumeCount: 1,
                  chapterCount: 2,
                  loose: false,
                  repeatedHeaders: 0,
                  recoveredNumbers: 0,
                  volumes: <OutlineVolume>[
                    OutlineVolume(
                      name: '全书',
                      startLine: 1,
                      chapterCount: 2,
                      chapters: <OutlineChapter>[
                        OutlineChapter(
                          index: 0,
                          title: '山雨初晴',
                          heading: '第28章 山雨初晴',
                          number: 28,
                          startLine: 8,
                          endLineInclusive: 177,
                          characterCount: 3048,
                        ),
                        OutlineChapter(
                          index: 1,
                          title: '灯下归人',
                          heading: '第46章灯下归人',
                          number: 46,
                          startLine: 2866,
                          endLineInclusive: 3043,
                          characterCount: 3322,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第28章 山雨初晴'), findsOneWidget);
    expect(find.text('第46章灯下归人'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '第46章');
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    expect(find.text('设为卷首'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('searching a chapter sets a new volume start', (tester) async {
    Map<int, String>? changed;
    await _show(tester, onChanged: (value) => changed = value);
    await tester.enterText(find.byType(TextField), '灯下归人');
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    expect(find.text('设为卷首'), findsOneWidget);
    await tester.tap(find.text('设为卷首'));
    await tester.pumpAndSettle();
    expect(find.text('设为卷首'), findsWidgets);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '插卷',
    );
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(changed, {1: '插卷'});
    expect(find.text('插卷'), findsWidgets);
    expect(find.text('3 卷'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing and resetting volume names keeps callbacks exact', (
    tester,
  ) async {
    Map<int, String>? changed;
    await _show(
      tester,
      starts: const <int, String>{1: '插卷'},
      onChanged: (value) => changed = value,
    );
    await tester.tap(find.byTooltip('调整卷名').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '新卷名',
    );
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(changed, {1: '插卷', 0: '新卷名'});
    expect(find.text('新卷名'), findsWidgets);

    await tester.tap(find.byTooltip('重置分卷'));
    await tester.pumpAndSettle();
    expect(changed, isEmpty);
    expect(find.text('第一卷　春山初霁'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
