import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:material_ui/material_ui.dart';

ThemeData _visualTheme() {
  final theme = DeskTheme.light;

  // Widget tests use Ahem when a style has no explicit font family. Keep the
  // production styles while assigning the Chinese font loaded by this test.
  ButtonStyle withLoadedFont(ButtonStyle style) => style.copyWith(
    textStyle: WidgetStateProperty.resolveWith((states) {
      final textStyle = style.textStyle?.resolve(states) ?? const TextStyle();
      return textStyle.copyWith(fontFamily: 'Microsoft YaHei UI');
    }),
  );

  return theme.copyWith(
    filledButtonTheme: FilledButtonThemeData(
      style: withLoadedFont(theme.filledButtonTheme.style!),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: withLoadedFont(theme.outlinedButtonTheme.style!),
    ),
  );
}

void _setWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _loadFonts(WidgetTester tester) => tester.runAsync(() async {
  final windows = Platform.environment['WINDIR'] ?? r'C:\Windows';
  for (final font in <(String, String)>[
    ('Microsoft YaHei UI', 'msyh.ttc'),
    ('KaiTi', 'simkai.ttf'),
    ('Roboto', 'msyh.ttc'),
    ('Ahem', 'msyh.ttc'),
  ]) {
    final bytes = await File('$windows/Fonts/${font.$2}').readAsBytes();
    final loader = FontLoader(font.$1)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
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

OutlineVolume _season(String name, int first, int last, List<String> titles) {
  final step = (last - first) ~/ titles.length;
  return OutlineVolume(
    name: name,
    startLine: first,
    chapterCount: titles.length,
    chapters: [
      for (final (i, title) in titles.indexed)
        OutlineChapter(
          title: title,
          number: i + 1,
          startLine: first + i * step + 1,
          endLineInclusive: i + 1 == titles.length
              ? last
              : first + (i + 1) * step,
        ),
    ],
  );
}

final _syntheticInspection = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 128640,
  characterCount: 42000,
  nulCharacterCount: 2,
  lineCount: 2500,
  strictCandidateCount: 48,
  looseOnlyCandidateCount: 6,
  previewTruncated: true,
  outline: BookOutline(
    volumeCount: 4,
    chapterCount: 32,
    loose: false,
    repeatedHeaders: 3,
    recoveredNumbers: 1,
    volumes: <OutlineVolume>[
      const OutlineVolume(
        name: '第一卷　春山初霁',
        startLine: 2,
        chapterCount: 8,
        chapters: <OutlineChapter>[
          OutlineChapter(
            title: '山雨初晴',
            number: 1,
            startLine: 4,
            endLineInclusive: 67,
          ),
          OutlineChapter(
            title: '灯下归人',
            number: 2,
            startLine: 68,
            endLineInclusive: 128,
          ),
          OutlineChapter(
            title: '松风入墨',
            number: 3,
            startLine: 129,
            endLineInclusive: 202,
          ),
          OutlineChapter(
            title: '渡口闻笛',
            number: 4,
            startLine: 203,
            endLineInclusive: 287,
          ),
          OutlineChapter(
            title: '故纸藏春',
            number: 5,
            startLine: 288,
            endLineInclusive: 361,
          ),
          OutlineChapter(
            title: '檐下一局棋',
            number: 6,
            startLine: 362,
            endLineInclusive: 453,
          ),
          OutlineChapter(
            title: '重访旧书铺',
            number: 7,
            startLine: 454,
            endLineInclusive: 531,
          ),
          OutlineChapter(
            title: '柳岸送行',
            number: 8,
            startLine: 532,
            endLineInclusive: 600,
          ),
        ],
      ),
      _season('第二卷　荷塘听雨', 601, 1200, [
        '荷风',
        '过桥',
        '夜泊',
        '回声',
        '水巷',
        '晨露',
        '新茶',
        '乘凉',
      ]),
      _season('第三卷　秋水长天', 1201, 1800, [
        '故里',
        '来信',
        '江上',
        '秋灯',
        '暮色',
        '拾叶',
        '苇岸',
        '寒露',
      ]),
      _season('第四卷　围炉候雪', 1801, 2500, [
        '初雪',
        '小院',
        '访友',
        '温酒',
        '旧曲',
        '望春',
        '归家',
        '尾声',
      ]),
    ],
  ),
  candidates: const <HeadingCandidatePreview>[
    HeadingCandidatePreview(
      lineNumber: 4,
      title: '合成示例 · 山雨初晴',
      number: 1,
      kindLabel: '编号标题',
      ruleLabel: '中文章节单位',
      isStrict: true,
    ),
    HeadingCandidatePreview(
      lineNumber: 68,
      title: '合成示例 · 灯下归人',
      number: 2,
      kindLabel: '编号标题',
      ruleLabel: '中文章节单位',
      isStrict: true,
    ),
    HeadingCandidatePreview(
      lineNumber: 129,
      title: '合成示例 · 松风入墨',
      number: 3,
      kindLabel: '编号标题',
      ruleLabel: '中文数字分隔',
      isStrict: false,
    ),
    HeadingCandidatePreview(
      lineNumber: 203,
      title: '合成示例 · 尾声',
      number: null,
      kindLabel: '特殊标题',
      ruleLabel: '终篇标题',
      isStrict: true,
    ),
  ],
);

void main() {
  final output = Platform.environment['JINGSHUGE_VISUAL_OUTPUT'];
  final diagnosticOutput =
      Platform.environment['JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT'];

  testWidgets('renders the desktop workspace with local Windows fonts', (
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
          theme: _visualTheme(),
          home: const DeskHome(engineConnected: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _saveScreenshot(tester, boundaryKey, output!);
  }, skip: output == null || !Platform.isWindows);

  testWidgets('renders synthetic diagnostics without reading any manuscript', (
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
          theme: _visualTheme(),
          home: Column(
            children: <Widget>[
              Container(
                width: double.infinity,
                color: const Color(0xFFECE2C9),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 10,
                ),
                child: const Text(
                  '合成测试 · 书名、卷章目录、统计与候选均为人工构造，未读取真实语料',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Microsoft YaHei UI',
                    color: DeskColors.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              Expanded(
                child: DeskHome(
                  engineConnected: true,
                  bookPicker: () async => file,
                  inspectionService: (path) async {
                    inspectedPath = path;
                    return _syntheticInspection;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书籍文件'));
    await tester.pumpAndSettle();

    expect(inspectedPath, file.path);
    expect(find.text('卷章目录'), findsOneWidget);
    expect(find.text('全书 4 卷   ·   32 章'), findsOneWidget);
    expect(find.textContaining('发现 2 个空字符，已计入字符数'), findsOneWidget);
    expect(find.text('山雨初晴'), findsOneWidget);
    expect(find.text('渡口闻笛'), findsOneWidget);
    for (final finder in <Finder>[
      find.text('全书 4 卷   ·   32 章'),
      find.textContaining('发现 2 个空字符，已计入字符数'),
      find.text('卷章目录'),
      find.text('山雨初晴'),
      find.text('渡口闻笛'),
    ]) {
      final rect = tester.getRect(finder);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(720));
    }
    expect(tester.takeException(), isNull);
    await _saveScreenshot(tester, boundaryKey, diagnosticOutput!);
  }, skip: diagnosticOutput == null || !Platform.isWindows);

  final reviewOutput = Platform.environment['JINGSHUGE_REVIEW_VISUAL_OUTPUT'];
  testWidgets('renders paged approval with artificial content', (tester) async {
    _setWindow(tester);
    await _loadFonts(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _visualTheme(),
          home: Scaffold(
            body: ReviewFlow(
              path: '合成书稿-清理与导出.txt',
              fingerprint: 'test',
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
                        line: 4,
                        reason: '整行网址',
                        deleteLine: true,
                        original: 'https://example.com',
                        replacement: '',
                      ),
                      api.ReviewRow(
                        line: 11,
                        reason: '独立分隔线',
                        deleteLine: true,
                        original: '--------------------',
                        replacement: '',
                      ),
                      api.ReviewRow(
                        line: 19,
                        reason: '段尾推广水印',
                        deleteLine: false,
                        original:
                            '　　墨迹在指尖晕开，窗外却已放晴。请记住本书首发域名：https://example.com',
                        replacement: '　　墨迹在指尖晕开，窗外却已放晴。',
                      ),
                      api.ReviewRow(
                        line: 31,
                        reason: '翻页提示',
                        deleteLine: true,
                        original: '本章未完，请点击下一页继续阅读！',
                        replacement: '',
                      ),
                    ],
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('采纳修订'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('第 19 行    '));
    await tester.pumpAndSettle();
    expect(find.text('已采纳 1 / 4 条'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _saveScreenshot(tester, key, reviewOutput!);
  }, skip: reviewOutput == null || !Platform.isWindows);
}
