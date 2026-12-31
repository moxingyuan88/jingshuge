import 'dart:io';
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/mode_switch_slider.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_chrome.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desk_workflow_chrome.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpUntilReviewReady(WidgetTester tester) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.text('正在本机检查书稿…').evaluate().isEmpty) return;
  }
  fail('Review loading did not finish within 30 seconds.');
}

Future<void> _pumpUntilInspectionReady(WidgetTester tester) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.text('检查完成，可以进入章节分卷。').evaluate().isNotEmpty &&
        find.byKey(const ValueKey('book-arrival')).evaluate().isEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('Book inspection did not finish within 30 seconds.');
}

const _inspection = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 124000,
  characterCount: 42000,
  lineCount: 2500,
  strictCandidateCount: 5,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
  fingerprint: 'flow-hash',
  suggestedTitle: '合成书稿',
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
            characterCount: 3680,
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

void main() {
  testWidgets(
    'import preloads every review page before step three and reuses in-flight work',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final later = Completer<void>();
      final offsets = <int>[];
      final sourceStarts = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: DeskHome(
            engineConnected: true,
            bookPicker: () async => XFile('synthetic.txt'),
            inspectionService: (_) async => _inspection,
            reviewLargeLinesLoader:
                ({
                  required path,
                  required fingerprint,
                  required startLine,
                  required count,
                }) async {
                  sourceStarts.add(startLine);
                  return api.BodyRange(
                    startLine: startLine,
                    lines: List.filled(count, '合成正文'),
                  );
                },
            reviewLoader:
                ({
                  required path,
                  required fingerprint,
                  required allowlist,
                  required offset,
                }) async {
                  offsets.add(offset);
                  if (offset == 128) await later.future;
                  return api.ReviewPage(
                    total: 287,
                    offset: offset,
                    rows: [
                      for (var i = offset; i < offset + 128 && i < 287; i++)
                        api.ReviewRow(
                          categoryCode: '',
                          categoryLabel: '',
                          line: i + 4,
                          reason: '广告',
                          deleteLine: true,
                          original: '合成建议',
                          replacement: '',
                        ),
                    ],
                  );
                },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
      await _pumpUntilInspectionReady(tester);
      expect(offsets, [0, 128]);
      expect(find.text('第 1 步 / 共 6 步'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await tester.pumpAndSettle();
      expect(find.text('第 3 步 / 共 6 步'), findsOneWidget);
      expect(offsets, [0, 128]);
      later.complete();
      await tester.pumpAndSettle();
      expect(offsets, [0, 128, 256]);
      expect(sourceStarts.where((start) => start == 1), hasLength(1));
      expect(
        find.byKey(const ValueKey('review-completed-collapsed')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('review-category-广告类')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下一组'));
      await tester.pumpAndSettle();
      expect(offsets, [0, 128, 256]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('large synthetic outline can open the cleanup step', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final chapters = List<OutlineChapter>.generate(
      10000,
      (index) => OutlineChapter(
        index: index,
        title: 'Synthetic chapter ${index + 1}',
        number: index + 1,
        startLine: index * 3 + 2,
        endLineInclusive: index * 3 + 4,
        characterCount: 120,
      ),
    );
    final inspection = BookInspection(
      encoding: 'UTF-8',
      inputBytes: 2 * 1024 * 1024,
      characterCount: 1200000,
      lineCount: 30002,
      strictCandidateCount: 10000,
      looseOnlyCandidateCount: 0,
      previewTruncated: false,
      candidates: const <HeadingCandidatePreview>[],
      fingerprint: 'synthetic-hash',
      suggestedTitle: 'Synthetic manuscript',
      outline: BookOutline(
        volumeCount: 1,
        chapterCount: chapters.length,
        loose: false,
        repeatedHeaders: 0,
        recoveredNumbers: 0,
        volumes: [
          OutlineVolume(
            name: 'Synthetic volume',
            startLine: 1,
            chapterCount: chapters.length,
            chapters: chapters,
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: DeskHome(
          engineConnected: true,
          bookPicker: () async => XFile('synthetic.txt'),
          inspectionService: (_) async => inspection,
          preferences: DesktopPreferences(outputDirectory: 'synthetic-output'),
          reviewLoader:
              ({
                required path,
                required fingerprint,
                required allowlist,
                required offset,
              }) async => const api.ReviewPage(
                total: 1,
                offset: 0,
                rows: [
                  api.ReviewRow(
                    categoryCode: '',
                    categoryLabel: '',
                    line: 1,
                    reason: 'synthetic review row',
                    deleteLine: true,
                    original: 'synthetic line',
                    replacement: '',
                  ),
                ],
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await _pumpUntilInspectionReady(tester);
    await tester.tap(find.widgetWithText(FilledButton, '下一步'));
    await _pumpUntilReviewReady(tester);
    await tester.tap(find.widgetWithText(FilledButton, '下一步'));
    await _pumpUntilReviewReady(tester);
    expect(find.text('第 3 步 / 共 6 步'), findsOneWidget);
    expect(find.text('正在本机检查书稿…'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the six-step shell carries a book through to export', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final outputDirectory = Directory.systemTemp.path;
    DesktopExportPlan? lastPlan;
    String? destination;
    String? savedTitle;
    var loads = 0;
    Future<api.ReviewPage> load({
      required String path,
      required String fingerprint,
      required List<String> allowlist,
      required int offset,
    }) async {
      loads++;
      return const api.ReviewPage(
        total: 1,
        offset: 0,
        rows: [
          api.ReviewRow(
            categoryCode: '',
            categoryLabel: '',
            line: 11,
            reason: '独立分隔线',
            deleteLine: true,
            original: '--------------------',
            replacement: '',
          ),
        ],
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
      lastPlan = plan;
      destination = output;
      savedTitle = title;
      return const api.ExportReceipt(
        outputBytes: 1234,
        applied: 0,
        volumes: 2,
        chapters: 5,
        sourceHash: 'flow-hash',
        outputHash: 'flow-output',
      );
    }

    final file = XFile(
      <String>['synthetic', '合成书稿.txt'].join(Platform.pathSeparator),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: DeskHome(
          engineConnected: true,
          bookPicker: () async => file,
          inspectionService: (_) async => _inspection,
          preferences: DesktopPreferences(outputDirectory: outputDirectory),
          reviewLoader: load,
          reviewWriter: write,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await _pumpUntilInspectionReady(tester);

    Future<void> nextStep(int number) async {
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      if (number >= 3) {
        await _pumpUntilReviewReady(tester);
      } else {
        await tester.pumpAndSettle();
      }
      expect(find.text('第 $number 步 / 共 6 步'), findsOneWidget);
    }

    await nextStep(2);
    await nextStep(3);
    expect(loads, 1);
    await nextStep(4);
    await tester.enterText(find.byKey(const ValueKey('epub-title')), '山河');
    await tester.enterText(find.byKey(const ValueKey('epub-author')), '佚名');
    await tester.enterText(find.byKey(const ValueKey('book-translator')), '译者');
    await nextStep(5);
    await tester.tap(find.text('楷体'));
    await tester.pumpAndSettle();
    await nextStep(6);
    expect(find.text('导出格式'), findsOneWidget);
    await tester.ensureVisible(find.text('KFX'));
    await tester.tap(find.text('KFX'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '导出并完成'));
    for (var frame = 0; frame < 300; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.textContaining('导出完成').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('导出完成'), findsOneWidget);
    expect(find.text('第 1 步 / 共 6 步'), findsOneWidget);
    expect(destination, '$outputDirectory${Platform.pathSeparator}山河.kfx');
    expect(savedTitle, '山河');
    expect(lastPlan!.metadata!.translator, '译者');
    expect(lastPlan!.layout!.tocPage, isFalse);
    expect(lastPlan!.layout!.fontName, '净书阁楷体');
    expect(lastPlan!.layout!.fontBytes.length, greaterThan(1000000));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'step 5 reader presets stay in detailed mode and apply idempotent snapshots',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: _PrefsHost(
            child: (prefs, onPrefs) => DeskHome(
              engineConnected: true,
              bookPicker: () async => XFile('synthetic.txt'),
              inspectionService: (_) async => _inspection,
              preferences: prefs,
              onPreferencesChanged: onPrefs,
              reviewLoader: ({
                required path,
                required fingerprint,
                required allowlist,
                required offset,
              }) async => const api.ReviewPage(total: 0, offset: 0, rows: []),
              reviewLargeLinesLoader:
                  ({
                    required path,
                    required fingerprint,
                    required startLine,
                    required count,
                  }) async => api.BodyRange(
                    startLine: startLine,
                    lines: [
                      for (var i = 0; i < count; i++) '合成正文第${startLine + i}行',
                    ],
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
      await _pumpUntilInspectionReady(tester);
      for (var step = 2; step <= 5; step++) {
        await tester.tap(find.widgetWithText(FilledButton, '下一步'));
        if (step >= 3) {
          await _pumpUntilReviewReady(tester);
        } else {
          await tester.pumpAndSettle();
        }
      }
      expect(find.text('第 5 步 / 共 6 步'), findsOneWidget);

      bool choiceSelected(String label) => tester
          .widget<ChoiceButton>(find.widgetWithText(ChoiceButton, label).first)
          .selected;

      bool checkValue(String label) =>
          tester.widget<DeskCheck>(find.widgetWithText(DeskCheck, label)).value;

      void expectDetailedLayoutVisible() {
        final slider = tester.widget<ModeSwitchSlider>(
          find.byType(ModeSwitchSlider).first,
        );
        expect(slider.simple, isFalse);
        expect(find.text('第 5 步 / 共 6 步'), findsOneWidget);
        expect(find.text('字号间距'), findsOneWidget);
        expect(
          tester
              .widgetList<DeskSlideBar>(find.byType(DeskSlideBar))
              .every((bar) => bar.visible),
          isTrue,
        );
        expect(
          tester.getCenter(find.byKey(const ValueKey('mode-thumb'))).dx,
          closeTo(
            tester.getCenter(find.byKey(const ValueKey('mode-detailed'))).dx,
            1,
          ),
        );
        expect(tester.takeException(), isNull);
      }

      Future<void> pickProfile(String label) async {
        await tester.tap(find.text(label).first);
        await tester.pumpAndSettle();
        expectDetailedLayoutVisible();
      }

      void expectGeneric() {
        expect(choiceSelected('标准段落'), isTrue);
        expect(choiceSelected('书内缩进'), isFalse);
        expect(checkValue('合并软换行'), isFalse);
        expect(checkValue('正文目录页'), isFalse);
        expect(find.text('1.1em'), findsOneWidget);
      }

      void expectWechat() {
        expect(choiceSelected('不缩进'), isTrue);
        expect(checkValue('合并软换行'), isTrue);
        expect(checkValue('正文目录页'), isFalse);
        expect(find.text('0.0em'), findsNWidgets(2));
      }

      // Different previous readers returning to 通用 must yield one state.
      await pickProfile('微信读书');
      expectWechat();
      // Flip switches manually so returning to 通用 proves they are reset.
      await tester.tap(find.text('正文目录页'));
      await tester.pumpAndSettle();
      expect(checkValue('正文目录页'), isTrue);
      await pickProfile('通用');
      expectGeneric();
      await pickProfile('多看阅读');
      expect(choiceSelected('不缩进'), isTrue);
      await pickProfile('通用');
      expectGeneric();
      await pickProfile('Readest');
      expect(choiceSelected('不缩进'), isTrue);
      await pickProfile('微信读书');
      expectWechat();
      await pickProfile('通用');
      expectGeneric();

      // Re-tapping the active preset restores it after manual tweaks.
      await pickProfile('微信读书');
      await tester.tap(find.text('书内缩进').first);
      await tester.pumpAndSettle();
      expect(choiceSelected('书内缩进'), isTrue);
      await pickProfile('微信读书');
      expectWechat();

      // Interrupt a mode transition mid-flight and tap a preset immediately.
      await tester.tap(find.byKey(const ValueKey('mode-simple')));
      await tester.pump(const Duration(milliseconds: 45));
      await tester.tap(find.byKey(const ValueKey('mode-detailed')));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.tap(find.text('微信读书').first);
      await tester.pumpAndSettle();
      expectDetailedLayoutVisible();
      expectWechat();
    },
  );
}

class _PrefsHost extends StatefulWidget {
  const _PrefsHost({required this.child});

  final Widget Function(
    DesktopPreferences preferences,
    ValueChanged<DesktopPreferences> onChanged,
  )
  child;

  @override
  State<_PrefsHost> createState() => _PrefsHostState();
}

class _PrefsHostState extends State<_PrefsHost> {
  DesktopPreferences _prefs = const DesktopPreferences(
    simpleMode: false,
    outputDirectory: 'synthetic-output',
  );

  @override
  Widget build(BuildContext context) {
    return widget.child(_prefs, (next) => setState(() => _prefs = next));
  }
}
