import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/reader_preview_body.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_chrome.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:material_ui/material_ui.dart';

const _inspection = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 6000,
  characterCount: 2400,
  lineCount: 150,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
  fingerprint: 'preset-hash',
  suggestedTitle: '合成书稿',
  suggestedAuthor: '合成作者',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 2,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: <OutlineVolume>[
      OutlineVolume(
        name: '第一卷',
        startLine: 1,
        chapterCount: 2,
        chapters: <OutlineChapter>[
          OutlineChapter(
            index: 0,
            title: '第一章 风起',
            number: 1,
            startLine: 2,
            endLineInclusive: 80,
            characterCount: 1200,
          ),
          OutlineChapter(
            index: 1,
            title: '第二章 云住',
            number: 2,
            startLine: 81,
            endLineInclusive: 150,
            characterCount: 1200,
          ),
        ],
      ),
    ],
  ),
);

Future<api.ReviewPage> _load({
  required String path,
  required String fingerprint,
  required List<String> allowlist,
  required int offset,
}) async => const api.ReviewPage(
  total: 1,
  offset: 0,
  rows: <api.ReviewRow>[
    api.ReviewRow(
      categoryCode: 'advertising',
      categoryLabel: '广告推广',
      line: 5,
      reason: '网址',
      deleteLine: true,
      original: 'https://example.com',
      replacement: '',
    ),
  ],
);

Future<api.BodyLine> _preview({
  required String path,
  required String fingerprint,
  required List<String> allowlist,
  required int line,
}) async => api.BodyLine(original: '合成正文$line', next: '下一行正文');

Future<api.BodyRange> _loadLines({
  required String path,
  required String fingerprint,
  required int startLine,
  required int count,
}) async => api.BodyRange(
  startLine: startLine,
  lines: <String>[
    '　　山间的雾气慢慢散开，远处的灯火一盏一盏亮了起来。',
    '风从山谷里吹过来，带着草木清甜的气息，也带着雨后的凉意。',
    '他沿着石阶慢慢往前走',
    '脚下落叶发出细碎的声响。',
    '',
    '　　第二段另起一行。',
  ],
);

Widget _embeddedFlow({
  required Key key,
  Map<String, dynamic>? initialSession,
  DesktopPreferences preferences = const DesktopPreferences(
    outputDirectory: 'synthetic-out',
  ),
}) {
  return MaterialApp(
    theme: DeskTheme.light,
    home: Scaffold(
      body: Column(
        children: [
          const SizedBox(height: 60),
          const SizedBox(height: 46),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
              child: ReviewFlow(
                key: key,
                path: 'synthetic.txt',
                fingerprint: 'preset-hash',
                inspection: _inspection,
                initialTitle: '合成书稿',
                initialTabIndex: 2,
                initialSession: initialSession,
                onStepChanged: (_) {},
                preferences: preferences,
                load: _load,
                preview: _preview,
                loadLargeLines: _loadLines,
                write:
                    ({
                      required path,
                      required fingerprint,
                      required output,
                      required title,
                      required allowlist,
                      required edits,
                      required manualEdits,
                      required joins,
                      plan,
                    }) async {
                      return const api.ExportReceipt(
                        outputBytes: 100,
                        applied: 0,
                        volumes: 1,
                        chapters: 2,
                        sourceHash: 'preset-hash',
                        outputHash: 'out',
                      );
                    },
              ),
            ),
          ),
          const SizedBox(height: 58),
        ],
      ),
    ),
  );
}

void main() {
  test('reader profile snapshot helpers describe and compare fields', () {
    expect(readerLayoutModes, hasLength(4));
    expect(ReaderProfile.wechat.readerLayout, 'no-indent');
    expect(ReaderProfile.wechat.previewParagraphGapEm, .2);
    expect(ReaderProfile.qqreader.readerLayout, 'standard');
    expect(ReaderProfile.kobo.previewParagraphGapEm, .2);
    for (final profile in ReaderProfile.values) {
      expect(
        profile.matchesSnapshot(
          readerLayout: profile.readerLayout,
          mergeLines: profile.mergeLines,
          tocPage: profile.tocPage,
          fontSizePercent: profile.fontSizePercent,
          lineHeightPercent: profile.lineHeightPercent,
          pageMarginTenths: profile.pageMarginTenths,
          firstLineIndentTenths: profile.firstLineIndentTenths,
        ),
        isTrue,
      );
      expect(profile.effectSummary(), contains('无目录页'));
    }
    expect(
      ReaderProfile.zhangyue.matchesSnapshot(
        readerLayout: 'no-indent',
        mergeLines: false,
        tocPage: false,
      ),
      isFalse,
    );
    expect(
      ReaderProfile.kobo.effectSummary(
        readerLayout: 'standard',
        mergeLines: true,
        tocPage: false,
      ),
      contains('全角空格缩进'),
    );
  });

  testWidgets(
    'detail layout applies every preset to preview and restores after tweak',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey<ReviewFlowState>();
      await tester.pumpWidget(_embeddedFlow(key: key));
      await tester.pumpAndSettle();

      for (final profile in ReaderProfile.values) {
        final button = find.byKey(ValueKey('layout-reader-${profile.name}'));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();

        final state = tester.state<ReviewFlowState>(find.byType(ReviewFlow));
        final layout = state.exportSession()!['layout'] as Map<String, Object?>;
        expect(layout['readerProfile'], profile.id);
        expect(layout['readerLayout'], profile.readerLayout);
        expect(layout['mergeLines'], profile.mergeLines);
        expect(layout['tocPage'], profile.tocPage);
        expect(layout['margin'], profile.pageMarginTenths);
        expect(layout['fontSize'], profile.fontSizePercent);
        expect(layout['lineHeight'], profile.lineHeightPercent);

        final preview = tester.widget<ReaderPreviewBody>(
          find.byType(ReaderPreviewBody),
        );
        final expectedIndent = switch (profile.readerLayout) {
          'indent-css' => 2.0,
          'no-indent' => 0.0,
          _ => 2.0,
        };
        expect(preview.indentEm, expectedIndent, reason: profile.id);
        expect(preview.paragraphGapEm, profile.previewParagraphGapEm);
        expect(
          find.byKey(const ValueKey('reader-profile-modified')),
          findsNothing,
          reason: profile.id,
        );
      }

      // Manual tweak keeps the preset stylesheet attached but shows status.
      final mergeCheck = find.widgetWithText(DeskCheck, '合并软换行');
      await tester.ensureVisible(mergeCheck);
      await tester.tap(mergeCheck);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader-profile-modified')),
        findsOneWidget,
      );
      final state = tester.state<ReviewFlowState>(find.byType(ReviewFlow));
      expect((state.exportSession()!['layout'] as Map)['mergeLines'], isFalse);
      expect(
        (state.exportSession()!['layout'] as Map)['readerProfile'],
        ReaderProfile.kobo.id,
      );

      await tester.tap(find.byKey(const ValueKey('layout-reader-kobo')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader-profile-modified')),
        findsNothing,
      );

      // Spacing segmented exposes an explicit selected "预设" chip and can
      // restore preset metrics after picking a named spacing preset.
      expect(find.widgetWithText(ChoiceButton, '预设'), findsOneWidget);
      final spacingCompact = find.widgetWithText(ChoiceButton, '紧凑');
      await tester.ensureVisible(spacingCompact);
      await tester.tap(spacingCompact);
      await tester.pumpAndSettle();
      expect(
        (tester
                .state<ReviewFlowState>(find.byType(ReviewFlow))
                .exportSession()!['layout']
            as Map)['lineHeight'],
        isNot(ReaderProfile.kobo.lineHeightPercent),
      );
      await tester.tap(find.widgetWithText(ChoiceButton, '预设'));
      await tester.pumpAndSettle();
      final restoredLayout =
          tester
                  .state<ReviewFlowState>(find.byType(ReviewFlow))
                  .exportSession()!['layout']
              as Map<String, Object?>;
      expect(
        restoredLayout['lineHeight'],
        ReaderProfile.kobo.lineHeightPercent,
      );
      expect(restoredLayout['margin'], 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'session restore keeps zero margin, indent-css and manual tweaks',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final firstKey = GlobalKey<ReviewFlowState>();
      await tester.pumpWidget(_embeddedFlow(key: firstKey));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('layout-reader-wechat')),
      );
      await tester.tap(find.byKey(const ValueKey('layout-reader-wechat')));
      await tester.pumpAndSettle();
      final presetSession = tester
          .state<ReviewFlowState>(find.byType(ReviewFlow))
          .exportSession()!;
      expect(
        (presetSession['layout'] as Map)['readerLayout'],
        'no-indent',
      );

      // Also cover manual indent-css + zero margin session restore.
      final indentCssChoice = find.text('书内缩进').first;
      await tester.ensureVisible(indentCssChoice);
      await tester.tap(indentCssChoice);
      await tester.pumpAndSettle();
      final session = tester
          .state<ReviewFlowState>(find.byType(ReviewFlow))
          .exportSession()!;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _embeddedFlow(key: GlobalKey(), initialSession: session),
      );
      await tester.pumpAndSettle();
      final restored = tester
          .state<ReviewFlowState>(find.byType(ReviewFlow))
          .exportSession()!;
      final restoredLayout = restored['layout'] as Map<String, Object?>;
      expect(restoredLayout['readerProfile'], 'wechat');
      expect(restoredLayout['readerLayout'], 'indent-css');
      expect(restoredLayout['margin'], 0);
      expect(restoredLayout['mergeLines'], isTrue);

      // A manual mergeLines=false override must survive restore too.
      final mergeCheck = find.widgetWithText(DeskCheck, '合并软换行');
      await tester.ensureVisible(mergeCheck);
      await tester.tap(mergeCheck);
      await tester.pumpAndSettle();
      final tweaked = tester
          .state<ReviewFlowState>(find.byType(ReviewFlow))
          .exportSession()!;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _embeddedFlow(key: GlobalKey(), initialSession: tweaked),
      );
      await tester.pumpAndSettle();
      final twice = tester
          .state<ReviewFlowState>(find.byType(ReviewFlow))
          .exportSession()!;
      expect((twice['layout'] as Map)['mergeLines'], isFalse);
      expect((twice['layout'] as Map)['readerLayout'], 'indent-css');
      expect((twice['layout'] as Map)['margin'], 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final profile in [
    ReaderProfile.zhangyue,
    ReaderProfile.qqreader,
    ReaderProfile.migu,
    ReaderProfile.kobo,
  ]) {
    testWidgets('simple mode exports ${profile.id} preset layout parameters', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1166, 810);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      DesktopExportPlan? captured;
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: DeskHome(
            preferences: const DesktopPreferences(simpleMode: true),
            bookPicker: () async => XFile('sample.txt'),
            inspectionService: (_) async => _inspection,
            reviewWriter:
                ({
                  required path,
                  required fingerprint,
                  required output,
                  required title,
                  required allowlist,
                  required edits,
                  required manualEdits,
                  required joins,
                  plan,
                }) async {
                  captured = plan;
                  return const api.ExportReceipt(
                    outputBytes: 10,
                    applied: 0,
                    volumes: 1,
                    chapters: 2,
                    sourceHash: 'preset-hash',
                    outputHash: 'simple-out',
                  );
                },
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
      await tester.pumpAndSettle();

      Rect rect(String name) =>
          tester.getRect(find.byKey(ValueKey('simple-reader-$name')));
      expect(rect('wechat').top, closeTo(rect('generic').top, 0.5));
      expect(rect('qqreader').top, closeTo(rect('generic').top, 0.5));
      expect(rect('duokan').top, greaterThan(rect('generic').bottom));
      expect(rect('kobo').top, closeTo(rect('duokan').top, 0.5));
      expect(rect('generic').width, greaterThan(50));

      final target = find.byKey(ValueKey('simple-reader-${profile.name}'));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();

      await tester.tap(find.text('导出 EPUB'));
      for (var i = 0; i < 30 && captured == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 100));

      final layout = captured?.layout;
      expect(layout, isNotNull);
      expect(layout!.readerLayout, profile.readerLayout);
      expect(layout.mergeLines, isTrue);
      expect(layout.tocPage, isFalse);
      expect(layout.pageMarginTenths, 0);
      expect(layout.customCss, contains('margin:0'));
      if (profile == ReaderProfile.kobo) {
        expect(layout.firstLineIndentTenths, 20);
        expect(layout.customCss, contains('font-size:inherit'));
        expect(layout.customCss, contains('line-height:inherit'));
      } else {
        expect(layout.customCss, 'body{margin:0;padding:0}');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
