import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_chrome.dart';
import 'package:jingshuge_desktop/workspace/desk_drawer.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desk_workflow_chrome.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/outline_workspace.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + .05) / (math.min(la, lb) + .05);
}

Color? _choiceBackground(WidgetTester tester, Finder button) {
  final container = find.descendant(
    of: button,
    matching: find.byType(AnimatedContainer),
  );
  final widget = tester.widget<AnimatedContainer>(container.first);
  return (widget.decoration as BoxDecoration?)?.color;
}

const _book = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 1200,
  characterCount: 400,
  lineCount: 30,
  strictCandidateCount: 4,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: [],
  fingerprint: 'synthetic-ui',
  suggestedTitle: '合成书稿',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 4,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: [
      OutlineVolume(
        name: '全书',
        startLine: 1,
        chapterCount: 4,
        chapters: [
          OutlineChapter(
            index: 0,
            title: '第一章 青溪',
            number: 1,
            startLine: 1,
            endLineInclusive: 8,
            characterCount: 100,
          ),
          OutlineChapter(
            index: 1,
            title: '第二章 松风',
            number: 2,
            startLine: 9,
            endLineInclusive: 16,
            characterCount: 100,
          ),
          OutlineChapter(
            index: 2,
            title: '第三章 竹影',
            number: 3,
            startLine: 17,
            endLineInclusive: 24,
            characterCount: 100,
          ),
          OutlineChapter(
            index: 3,
            title: '第四章 月白',
            number: 4,
            startLine: 25,
            endLineInclusive: 32,
            characterCount: 100,
          ),
        ],
      ),
    ],
  ),
);

BookInspection _largeOutline({required bool singleVolume}) {
  final volumes = singleVolume
      ? [
          OutlineVolume(
            name: '',
            startLine: 1,
            chapterCount: 120,
            chapters: [
              for (var i = 0; i < 120; i++)
                OutlineChapter(
                  index: i,
                  title: '第 ${i + 1} 章 青溪拾光',
                  number: i + 1,
                  startLine: i * 20 + 1,
                  endLineInclusive: (i + 1) * 20,
                  characterCount: 3000,
                ),
            ],
          ),
        ]
      : [
          OutlineVolume(
            name: '第一卷 春山',
            startLine: 1,
            chapterCount: 60,
            chapters: [
              for (var i = 0; i < 60; i++)
                OutlineChapter(
                  index: i,
                  title: '第 ${i + 1} 章 青溪拾光',
                  number: i + 1,
                  startLine: i * 20 + 1,
                  endLineInclusive: (i + 1) * 20,
                  characterCount: 3000,
                ),
            ],
          ),
          OutlineVolume(
            name: '第二卷 秋水',
            startLine: 1201,
            chapterCount: 30,
            chapters: [
              for (var i = 60; i < 90; i++)
                OutlineChapter(
                  index: i,
                  title: '第 ${i + 1} 章 江上明月',
                  number: i + 1,
                  startLine: i * 20 + 1,
                  endLineInclusive: (i + 1) * 20,
                  characterCount: 3000,
                ),
            ],
          ),
        ];
  return BookInspection(
    encoding: 'UTF-8',
    inputBytes: 100000,
    characterCount: 300000,
    lineCount: 5000,
    strictCandidateCount: 90,
    looseOnlyCandidateCount: 0,
    previewTruncated: false,
    candidates: const [],
    fingerprint: 'synthetic-large',
    outline: BookOutline(
      volumeCount: volumes.length,
      chapterCount: singleVolume ? 120 : 90,
      loose: false,
      repeatedHeaders: 0,
      recoveredNumbers: 0,
      volumes: volumes,
    ),
  );
}

void main() {
  testWidgets('DeskSegmented selected fill has high contrast in all themes', (
    tester,
  ) async {
    for (final style in DeskThemeStyle.values) {
      for (final dark in [false, true]) {
        final theme = dark
            ? DeskTheme.darkFor(style: style)
            : DeskTheme.lightFor(style: style);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: DeskSegmented<String>(
                value: 'epub',
                options: const [('epub', 'EPUB 3'), ('azw3', 'AZW3')],
                onChanged: (_) {},
                compact: true,
                expand: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final selectedButton = find.widgetWithText(ChoiceButton, 'EPUB 3');
        final bg = _choiceBackground(tester, selectedButton);
        expect(bg, theme.colorScheme.primary);
        final text = tester.widget<Text>(
          find.descendant(of: selectedButton, matching: find.text('EPUB 3')),
        );
        expect(text.style?.color, theme.colorScheme.onPrimary);
        expect(
          _contrast(bg!, text.style!.color!),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} dark=$dark',
        );
      }
    }
  });

  testWidgets('desktop keeps fourth step and action bar across mode switch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: DeskHome(
          engineConnected: true,
          preferences: const DesktopPreferences(simpleMode: false),
          bookPicker: () async => XFile('synthetic.txt'),
          inspectionService: (_) async => _book,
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
    await tester.pumpAndSettle();

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await tester.pumpAndSettle();
    }
    expect(find.text('第 4 步 / 共 6 步'), findsOneWidget);
    expect(tester.widget<DeskActionBar>(find.byType(DeskActionBar)).step, 3);

    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pumpAndSettle();
    expect(find.text('第 4 步 / 共 6 步'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('mode-detailed')));
    await tester.pumpAndSettle();
    expect(find.text('第 4 步 / 共 6 步'), findsOneWidget);
    expect(tester.widget<DeskActionBar>(find.byType(DeskActionBar)).step, 3);
    expect(find.text('书目信息'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop settings font expandable select changes font', (
    tester,
  ) async {
    var prefs = const DesktopPreferences();
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SizedBox(
              width: 420,
              child: DeskSettingsDrawer(
                preferences: prefs,
                onChanged: (next) => setState(() => prefs = next),
                onClose: () {},
                onAbout: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final selector = find.byKey(const ValueKey('settings-font-family'));
    await tester.ensureVisible(selector);
    await tester.pumpAndSettle();

    await tester.tap(selector);
    await tester.pumpAndSettle();
    final kaiOption = find.descendant(
      of: selector,
      matching: find.widgetWithText(ChoiceButton, '楷体'),
    );
    expect(kaiOption, findsOneWidget);
    await tester.tap(kaiOption);
    await tester.pumpAndSettle();
    expect(prefs.fontFamily, isNotEmpty);
    expect(prefs.fontFamily, contains('楷体'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'eight unnamed volumes stay separated and first-volume tooltip is correct',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final inspection = BookInspection(
        encoding: 'UTF-8',
        inputBytes: 4000,
        characterCount: 1600,
        lineCount: 160,
        strictCandidateCount: 16,
        looseOnlyCandidateCount: 0,
        previewTruncated: false,
        candidates: const [],
        fingerprint: 'unnamed-volumes',
        outline: BookOutline(
          volumeCount: 8,
          chapterCount: 16,
          loose: false,
          repeatedHeaders: 0,
          recoveredNumbers: 0,
          volumes: [
            for (var v = 0; v < 8; v++)
              OutlineVolume(
                name: v.isEven ? '' : '  ',
                startLine: v * 20 + 1,
                chapterCount: 2,
                chapters: [
                  for (var c = 0; c < 2; c++)
                    OutlineChapter(
                      index: v * 2 + c,
                      title: '合成章节 ${v * 2 + c + 1}',
                      number: c + 1,
                      startLine: v * 20 + c * 10 + 1,
                      endLineInclusive: v * 20 + c * 10 + 10,
                      characterCount: 100,
                    ),
                ],
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: Scaffold(body: OutlineWorkspace(inspection: inspection)),
        ),
      );
      await tester.pumpAndSettle();
      for (var v = 0; v < 8; v++) {
        expect(find.byKey(ValueKey('outline-group-$v')), findsOneWidget);
        expect(find.text('第 ${v + 1} 卷'), findsWidgets);
      }
      expect(find.text('合成章节 1'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('outline-group-0')));
      await tester.pumpAndSettle();
      expect(find.text('合成章节 1'), findsOneWidget);
      expect(find.text('合成章节 3'), findsNothing);
      expect(find.byTooltip('第 1 卷 · 合成章节 1'), findsOneWidget);
      expect(find.byTooltip('全书 · 合成章节 1'), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('outline-group-1')));
      await tester.tap(find.byKey(const ValueKey('outline-group-1')));
      await tester.pumpAndSettle();
      expect(find.text('合成章节 3'), findsOneWidget);
      expect(find.byTooltip('第 2 卷 · 合成章节 3'), findsOneWidget);
      expect(inspection.outline!.volumes.first.name, '');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('desktop outline folds named volumes and large chapters', (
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
          body: OutlineWorkspace(
            inspection: _largeOutline(singleVolume: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('第一卷 春山'), findsWidgets);
    expect(find.text('第二卷 秋水'), findsWidgets);
    expect(find.text('第 1 章 青溪拾光'), findsNothing);

    await tester.tap(find.text('第一卷 春山').first);
    await tester.pumpAndSettle();
    expect(find.text('第 1 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 20 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 21 章 青溪拾光'), findsNothing);
    expect(find.text('第 41 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 60 章 青溪拾光'), findsOneWidget);

    final middleToggle = find.byKey(const ValueKey('outline-middle-toggle-0'));
    await tester.ensureVisible(middleToggle);
    await tester.pumpAndSettle();
    await tester.tap(middleToggle);
    await tester.pumpAndSettle();
    expect(find.text('第 25 章 青溪拾光'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: OutlineWorkspace(inspection: _largeOutline(singleVolume: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第 1 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 20 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 50 章 青溪拾光'), findsNothing);
    expect(find.text('第 101 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 120 章 青溪拾光'), findsOneWidget);

    final flatToggle = find.byKey(const ValueKey('outline-middle-toggle--1'));
    await tester.ensureVisible(flatToggle);
    await tester.pumpAndSettle();
    await tester.tap(flatToggle);
    await tester.pumpAndSettle();
    expect(find.text('第 50 章 青溪拾光'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
