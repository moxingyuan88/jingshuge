import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:jingshuge_desktop/workspace/outline_workspace.dart';
import 'package:jingshuge_desktop/workspace/update_check.dart';
import 'package:material_ui/material_ui.dart';

const _inspection = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 124000,
  characterCount: 42000,
  nulCharacterCount: 2,
  lineCount: 2500,
  strictCandidateCount: 8,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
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

final _shotInspection = BookInspection(
  encoding: _inspection.encoding,
  inputBytes: _inspection.inputBytes,
  characterCount: _inspection.characterCount,
  nulCharacterCount: _inspection.nulCharacterCount,
  lineCount: _inspection.lineCount,
  strictCandidateCount: _inspection.strictCandidateCount,
  looseOnlyCandidateCount: _inspection.looseOnlyCandidateCount,
  previewTruncated: _inspection.previewTruncated,
  candidates: _inspection.candidates,
  fingerprint: _inspection.fingerprint,
  suggestedTitle: '灯影渡',
  suggestedAuthor: '示例作者',
  outline: _inspection.outline,
);

class _LatestUpdateChecker extends UpdateChecker {
  const _LatestUpdateChecker();

  @override
  Future<UpdateCheckResult> check() async => const UpdateCheckResult(
    state: UpdateCheckState.latest,
    current: '2.7.1',
    latest: '2.7.1',
  );
}

String _syntheticLine(int line) {
  const lines = <String>[
    '山雨初晴，檐下滴水，青石阶上泛起一层薄光。',
    '他推开木门，远山在雾里若隐若现，像一幅未干的水墨。',
    '灯影摇动，案上的书页被风轻轻翻过，露出半行旧字。',
    '荷塘边有人撑伞走过，脚步声落在石桥上，清脆而短。',
    '松风入墨，砚台里映出一小片天光。',
  ];
  return '${lines[(line - 1) % lines.length]}（第 $line 行）';
}

Future<void> _pumpUntilInspectionReady(WidgetTester tester) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.text('检查完成，可以进入章节分卷。').evaluate().isNotEmpty) return;
  }
  fail('Book inspection did not finish within 30 seconds.');
}

Future<void> _pumpUntilReviewReady(WidgetTester tester) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.text('正在本机检查书稿…').evaluate().isEmpty) return;
  }
  fail('Review loading did not finish within 30 seconds.');
}

Future<void> _loadFonts(WidgetTester tester) => tester.runAsync(() async {
  for (final (family, file) in <(String, String)>[
    ('净书阁宋体', 'assets/fonts/songti.otf'),
    ('净书阁黑体', 'assets/fonts/heiti.otf'),
    ('净书阁楷体', 'assets/fonts/kaiti.ttf'),
    ('净书阁仿宋', 'assets/fonts/fangsong.ttf'),
    ('净书阁圆体', 'assets/fonts/yuanti.ttf'),
    ('Ahem', 'assets/fonts/heiti.otf'),
    ('Roboto', 'assets/fonts/heiti.otf'),
  ]) {
    final bytes = await File(file).readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
  final consolas = File(r'C:\Windows\Fonts\consola.ttf');
  if (Platform.isWindows && consolas.existsSync()) {
    final bytes = await consolas.readAsBytes();
    final loader = FontLoader('Consolas')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
  for (final path in <String>[
    r'C:\Windows\Fonts\simsun.ttc',
    r'C:\Windows\Fonts\simsunb.ttf',
  ]) {
    final file = File(path);
    if (Platform.isWindows && file.existsSync()) {
      final bytes = await file.readAsBytes();
      final loader = FontLoader('SimSun')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final icons = await File(
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ).readAsBytes();
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons)));
    await loader.load();
  }
});

Future<void> _saveScreenshot(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String output,
) => tester.runAsync(() async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final rendered = await boundary.toImage();
  try {
    final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
    final destination = File(output);
    await destination.parent.create(recursive: true);
    await destination.writeAsBytes(bytes!.buffer.asUint8List());
  } finally {
    rendered.dispose();
  }
});

void _setWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1180, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  final output = Platform.environment['JINGSHUGE_VISUAL_OUTPUT'];
  final gallery = Platform.environment['JINGSHUGE_THEME_OUTPUT'];
  testWidgets('desktop theme gallery in light and dark mode', (tester) async {
    _setWindow(tester);
    await _loadFonts(tester);
    for (final dark in [false, true]) {
      final key = GlobalKey();
      final style = dark ? DeskThemeStyle.indigo : DeskThemeStyle.jade;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark
                ? DeskTheme.darkFor(style: style)
                : DeskTheme.lightFor(style: style),
            home: DeskHome(
              engineConnected: true,
              preferences: DesktopPreferences(
                simpleMode: true,
                themeStyle: style,
                themeMode: dark ? DeskThemeMode.dark : DeskThemeMode.light,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.text(style.label), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _saveScreenshot(tester, key, '$gallery/desktop-${style.name}.png');
    }
  }, skip: gallery == null || !Platform.isWindows);
  final diagnosticOutput =
      Platform.environment['JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT'];

  testWidgets('renders the paper-ink workspace at the old window size', (
    tester,
  ) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: const DeskHome(engineConnected: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('welcome-pick-button')), findsOneWidget);
    expect(find.text('第 1 步 / 共 6 步'), findsNothing);
    expect(tester.takeException(), isNull);
    await _saveScreenshot(tester, boundaryKey, output!);
  }, skip: output == null || !Platform.isWindows);

  testWidgets('renders synthetic chapter statistics without real manuscripts', (
    tester,
  ) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final boundaryKey = GlobalKey();
    final file = XFile(
      <String>['synthetic', '合成书稿-界面验证.txt'].join(Platform.pathSeparator),
    );
    String? inspectedPath;
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: DeskHome(
            engineConnected: true,
            bookPicker: () async => file,
            inspectionService: (path) async {
              inspectedPath = path;
              return _inspection;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await tester.pumpAndSettle();
    expect(inspectedPath, file.path);
    expect(find.text('已载入'), findsOneWidget);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('章节结构'), findsOneWidget);
    expect(find.text('共 2 卷 5 章 · 点击章节可定位'), findsOneWidget);
    await tester.tap(find.text('第一卷　春山初霁').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('发现 2 个空字符'), findsOneWidget);
    expect(find.text('山雨初晴'), findsOneWidget);
    await tester.enterText(find.byType(TextField).hitTestable(), '山雨初晴');
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    expect(find.text('设为卷首'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _saveScreenshot(tester, boundaryKey, diagnosticOutput!);
  }, skip: diagnosticOutput == null || !Platform.isWindows);

  final reviewOutput = Platform.environment['JINGSHUGE_REVIEW_VISUAL_OUTPUT'];
  testWidgets('renders paged cleanup with artificial content', (tester) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(18),
              child: ReviewFlow(
                path: '合成书稿-清理与导出.txt',
                fingerprint: 'test',
                inspection: _inspection,
                onStepChanged: (_) {},
                loadLargeLines:
                    ({
                      required path,
                      required fingerprint,
                      required startLine,
                      required count,
                    }) async => api.BodyRange(
                      startLine: startLine,
                      lines: [
                        for (var offset = 0; offset < count; offset++)
                          switch (startLine + offset) {
                            19 => '山雨初晴，檐下滴水。请记住本书首发域名：https://example.com',
                            final line => '合成正文第$line行',
                          },
                      ],
                    ),
                load:
                    ({
                      required path,
                      required fingerprint,
                      required allowlist,
                      required offset,
                    }) async => const api.ReviewPage(
                      total: 4,
                      offset: 0,
                      rows: [
                        api.ReviewRow(
                          categoryCode: 'chapter_end',
                          categoryLabel: '章尾与网页提示',
                          line: 4,
                          reason: '翻页提示',
                          deleteLine: true,
                          original: '本章未完，请点击下一页继续阅读！',
                          replacement: '',
                        ),
                        api.ReviewRow(
                          categoryCode: '',
                          categoryLabel: '',
                          line: 11,
                          reason: '独立分隔线',
                          deleteLine: true,
                          original: '--------------------',
                          replacement: '',
                        ),
                        api.ReviewRow(
                          categoryCode: '',
                          categoryLabel: '',
                          line: 19,
                          reason: '段尾推广水印',
                          deleteLine: false,
                          original: '山雨初晴，檐下滴水。请记住本书首发域名：https://example.com',
                          replacement: '山雨初晴，檐下滴水。',
                        ),
                        api.ReviewRow(
                          categoryCode: 'custom',
                          categoryLabel: '自定义规则',
                          line: 31,
                          reason: '自定义规则',
                          deleteLine: true,
                          original: '请收藏本站：example.com',
                          replacement: '',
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
    final outputDir = File(reviewOutput!).parent.path;
    await _saveScreenshot(tester, key, '$outputDir/desktop-pending.png');
    await tester.tap(find.text('保留原文'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('review-category-自定义规则')),
      findsOneWidget,
    );
    await tester.tap(find.text('保留原文'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('review-completed-collapsed')),
      findsOneWidget,
    );
    await _saveScreenshot(tester, key, '$outputDir/desktop-folded.png');
    await tester.tap(
      find.byKey(const ValueKey('review-category-章尾与网页提示')),
    );
    await tester.pumpAndSettle();
    expect(find.text('已保留原文'), findsOneWidget);
    expect(find.text('采纳清理 0 · 保留原文 1'), findsOneWidget);
    await tester.tap(find.text('广告类'));
    await tester.pumpAndSettle();
    expect(find.textContaining('定位 19'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-toggle-inline-editor')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('revision')),
      '山雨初晴，檐下已放晴。',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存修订'));
    await tester.pumpAndSettle();
    expect(find.text('已自定义修订'), findsOneWidget);
    expect(find.textContaining('未加载分组暂按原文显示'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _saveScreenshot(tester, key, reviewOutput);
  }, skip: reviewOutput == null || !Platform.isWindows);

  testWidgets('renders all five cross-group issues expanded', (tester) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(18),
              child: ReviewFlow(
                path: 'synthetic-five.txt',
                fingerprint: 'test',
                inspection: _inspection,
                onStepChanged: (_) {},
                loadLargeLines:
                    ({
                      required path,
                      required fingerprint,
                      required startLine,
                      required count,
                    }) async => api.BodyRange(
                      startLine: startLine,
                      lines: [
                        for (var i = 0; i < count; i++)
                          '合成正文第 ${startLine + i} 行',
                      ],
                    ),
                load:
                    ({
                      required path,
                      required fingerprint,
                      required allowlist,
                      required offset,
                    }) async => api.ReviewPage(
                      total: 287,
                      offset: offset,
                      rows: [
                        for (var i = offset; i < offset + 128 && i < 287; i++)
                          api.ReviewRow(
                            categoryCode: '',
                            categoryLabel: '',
                            line: i + 10,
                            reason: const [0, 128, 129, 256, 286].contains(i)
                                ? '多余话术排行'
                                : '广告',
                            deleteLine: true,
                            original: '合成建议 ${i + 1}',
                            replacement: '',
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
    for (final line in [10, 138, 139, 266, 296]) {
      expect(
        find.byKey(ValueKey('review-category-item-$line')),
        findsOneWidget,
      );
    }
    expect(find.text('待确认 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _saveScreenshot(
      tester,
      key,
      '${File(reviewOutput!).parent.path}/desktop-five-issues.png',
    );
  }, skip: reviewOutput == null || !Platform.isWindows);

  testWidgets('renders about inside settings with no home about entry', (
    tester,
  ) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: const DeskHome(
            preferences: DesktopPreferences(autoCheckUpdates: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('关于'), findsNothing);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关于与致谢'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-about-dialog')), findsOneWidget);
    expect(find.text('查看应用内开源许可'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _saveScreenshot(
      tester,
      key,
      '${File(reviewOutput!).parent.path}/desktop-settings-about.png',
    );
  }, skip: reviewOutput == null || !Platform.isWindows);

  testWidgets('renders eight unnamed volumes with matching chapter groups', (
    tester,
  ) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final key = GlobalKey();
    final inspection = BookInspection(
      encoding: 'UTF-8',
      inputBytes: 24000,
      characterCount: 48000,
      lineCount: 480,
      strictCandidateCount: 24,
      looseOnlyCandidateCount: 0,
      previewTruncated: false,
      candidates: const [],
      fingerprint: 'synthetic-unnamed-volumes',
      outline: BookOutline(
        volumeCount: 8,
        chapterCount: 24,
        loose: false,
        repeatedHeaders: 0,
        recoveredNumbers: 0,
        volumes: [
          for (var v = 0; v < 8; v++)
            OutlineVolume(
              name: '',
              startLine: v * 60 + 1,
              chapterCount: 3,
              chapters: [
                for (var c = 0; c < 3; c++)
                  OutlineChapter(
                    index: v * 3 + c,
                    title: '合成章节 ${v * 3 + c + 1}',
                    number: c + 1,
                    startLine: v * 60 + c * 20 + 1,
                    endLineInclusive: v * 60 + c * 20 + 20,
                    characterCount: 2000,
                  ),
              ],
            ),
        ],
      ),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(18),
              child: OutlineWorkspace(inspection: inspection),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var v = 0; v < 8; v++) {
      expect(find.byKey(ValueKey('outline-group-$v')), findsOneWidget);
    }
    await _saveScreenshot(
      tester,
      key,
      '${File(reviewOutput!).parent.path}/desktop-unnamed-volumes.png',
    );
    await tester.tap(find.byKey(const ValueKey('outline-group-0')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('第 1 卷 · 合成章节 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _saveScreenshot(
      tester,
      key,
      '${File(reviewOutput).parent.path}/desktop-first-volume.png',
    );
  }, skip: reviewOutput == null || !Platform.isWindows);

  final docsDir = Platform.environment['JINGSHUGE_DOCS_SHOTS_DIR'];
  testWidgets('renders README screenshots from synthetic data', (tester) async {
    tester.view.physicalSize = const Size(2360, 1720);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _loadFonts(tester);
    Directory(docsDir!).createSync(recursive: true);

    Future<void> save(GlobalKey key, String name) =>
        _saveScreenshot(tester, key, '$docsDir${Platform.pathSeparator}$name');

    Future<api.BodyRange> loadLines({
      required String path,
      required String fingerprint,
      required int startLine,
      required int count,
    }) async => api.BodyRange(
      startLine: startLine,
      lines: <String>[
        for (var offset = 0; offset < count; offset++)
          switch (startLine + offset) {
            4 => 'https://example.com',
            11 => '--------------------',
            19 => '山雨初晴，檐下滴水。请记住本书首发域名：https://example.com',
            31 => '本章未完，请点击下一页继续阅读！',
            final line => _syntheticLine(line),
          },
      ],
    );

    Future<api.ReviewPage> loadReview({
      required String path,
      required String fingerprint,
      required List<String> allowlist,
      required int offset,
    }) async => const api.ReviewPage(
      total: 4,
      offset: 0,
      rows: <api.ReviewRow>[
        api.ReviewRow(
          categoryCode: '',
          categoryLabel: '',
          line: 4,
          reason: '整行网址',
          deleteLine: true,
          original: 'https://example.com',
          replacement: '',
        ),
        api.ReviewRow(
          categoryCode: '',
          categoryLabel: '',
          line: 11,
          reason: '独立分隔线',
          deleteLine: true,
          original: '--------------------',
          replacement: '',
        ),
        api.ReviewRow(
          categoryCode: '',
          categoryLabel: '',
          line: 19,
          reason: '段尾推广水印',
          deleteLine: false,
          original: '山雨初晴，檐下滴水。请记住本书首发域名：https://example.com',
          replacement: '山雨初晴，檐下滴水。',
        ),
        api.ReviewRow(
          categoryCode: '',
          categoryLabel: '',
          line: 31,
          reason: '翻页提示',
          deleteLine: true,
          original: '本章未完，请点击下一页继续阅读！',
          replacement: '',
        ),
      ],
    );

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
    }) async => const api.ExportReceipt(
      outputBytes: 1234,
      applied: 0,
      volumes: 2,
      chapters: 5,
      sourceHash: 'flow-hash',
      outputHash: 'flow-output',
    );

    Future<void> pumpDesk(ThemeData theme, GlobalKey key) async {
      final file = XFile(
        <String>['synthetic', '灯影渡-合成书稿.txt'].join(Platform.pathSeparator),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: DeskHome(
              engineConnected: true,
              bookPicker: () async => file,
              inspectionService: (_) async => _shotInspection,
              preferences: const DesktopPreferences(
                outputDirectory: r'<output directory>',
                coverStyle: 'qinglv',
                coverPalette: 'dai',
              ),
              reviewLoader: loadReview,
              reviewLargeLinesLoader: loadLines,
              reviewWriter: write,
              updateChecker: const _LatestUpdateChecker(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> settleImages() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    Future<void> nextStep(int number) async {
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      if (number >= 3) {
        await _pumpUntilReviewReady(tester);
      } else {
        await tester.pumpAndSettle();
      }
      expect(find.text('第 $number 步 / 共 6 步'), findsOneWidget);
      await tester.pumpAndSettle();
    }

    final lightKey = GlobalKey();
    await pumpDesk(DeskTheme.light, lightKey);
    await save(lightKey, '01-home.png');
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await _pumpUntilInspectionReady(tester);
    await tester.pumpAndSettle();
    await nextStep(2);
    await save(lightKey, '02-outline.png');
    await nextStep(3);
    await save(lightKey, '03-cleanup.png');
    await nextStep(4);
    await tester.ensureVisible(find.text('生成并使用此封面'));
    await tester.tap(find.text('生成并使用此封面'));
    await tester.pump();
    for (
      var i = 0;
      i < 100 && find.byKey(const ValueKey('cover-preview')).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('cover-preview')), findsOneWidget);
    await settleImages();
    await save(lightKey, '04-book-info.png');
    await nextStep(5);
    await save(lightKey, '05-layout.png');
    await nextStep(6);
    await settleImages();
    await save(lightKey, '06-export.png');

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据与更新'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('check-update')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('check-update')));
    await tester.pumpAndSettle();
    expect(find.text('已是最新版 v2.7.1。'), findsOneWidget);
    await save(lightKey, '07-settings-update.png');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final darkKey = GlobalKey();
    await pumpDesk(DeskTheme.dark, darkKey);
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await _pumpUntilInspectionReady(tester);
    await tester.pumpAndSettle();
    await nextStep(2);
    await nextStep(3);
    await save(darkKey, '08-dark-cleanup.png');
    expect(tester.takeException(), isNull);
  }, skip: docsDir == null || !Platform.isWindows);
  testWidgets('renders export preflight and structure entry preview', (
    tester,
  ) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final boundary = GlobalKey();
    final flow = GlobalKey<ReviewFlowState>();
    final folder = File(reviewOutput!).parent.path;
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: Scaffold(
            body: ReviewFlow(
              key: flow,
              path: 'synthetic.txt',
              fingerprint: 'preview',
              onStepChanged: (_) {},
              initialTitle: '灯影渡',
              initialAuthor: '示例作者',
              inspection: _shotInspection,
              startOnExport: true,
              preferences: const DesktopPreferences(outputDirectory: 'preview'),
              load:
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
                        line: 31,
                        reason: '翻页提示',
                        categoryCode: 'chapter_end',
                        categoryLabel: '章尾与网页提示',
                        original: '本章未完，请点击下一页继续阅读！',
                        replacement: '',
                        deleteLine: true,
                      ),
                    ],
                  ),
              loadLargeLines:
                  ({
                    required path,
                    required fingerprint,
                    required startLine,
                    required count,
                  }) async => api.BodyRange(
                    startLine: startLine,
                    lines: List.filled(count, '合成正文。'),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('export-preflight')), findsOneWidget);
    await _saveScreenshot(
      tester,
      boundary,
      '$folder/desktop-export-preflight.png',
    );
    flow.currentState!.exportNow();
    await tester.pumpAndSettle();
    expect(find.text('导出前确认'), findsOneWidget);
    await _saveScreenshot(
      tester,
      boundary,
      '$folder/desktop-export-confirmation.png',
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    flow.currentState!.selectWorkflowStep(4);
    await tester.pumpAndSettle();
    for (final item in [
      ('通用', 'generic'),
      ('微信读书', 'wechat'),
      ('多看阅读', 'duokan'),
      ('Readest', 'readest'),
    ]) {
      await tester.ensureVisible(find.text(item.$1));
      await tester.tap(find.text(item.$1));
      await tester.pumpAndSettle();
      await _saveScreenshot(
        tester,
        boundary,
        '$folder/desktop-reader-${item.$2}.png',
      );
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(18),
              child: OutlineWorkspace(
                inspection: _shotInspection,
                onStructureCheck: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('outline-structure-check')),
      findsOneWidget,
    );
    await _saveScreenshot(
      tester,
      boundary,
      '$folder/desktop-structure-entry.png',
    );
    expect(tester.takeException(), isNull);
  }, skip: reviewOutput == null || !Platform.isWindows);
}
