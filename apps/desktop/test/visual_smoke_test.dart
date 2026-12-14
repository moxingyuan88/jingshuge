import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/book_inspection_panel.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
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
  tester.view.physicalSize = const Size(1440, 1100);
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

const _syntheticInspection = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 128640,
  characterCount: 42000,
  nulCharacterCount: 2,
  lineCount: 2500,
  strictCandidateCount: 48,
  looseOnlyCandidateCount: 6,
  previewTruncated: true,
  candidates: <HeadingCandidatePreview>[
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
                  '合成测试 · 书名、统计与候选均为人工构造，未读取真实语料',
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
    await tester.ensureVisible(find.byType(BookInspectionPanel));
    await tester.pumpAndSettle();

    expect(inspectedPath, file.path);
    expect(find.text('预览前 4 条候选'), findsOneWidget);
    expect(find.text('48'), findsOneWidget);
    expect(find.textContaining('发现 2 个空字符，已计入字符数'), findsOneWidget);
    expect(find.text('合成示例 · 山雨初晴'), findsOneWidget);
    expect(find.text('合成示例 · 尾声'), findsOneWidget);
    for (final finder in <Finder>[
      find.text('48'),
      find.textContaining('发现 2 个空字符，已计入字符数'),
      find.text('预览前 4 条候选'),
      find.text('合成示例 · 山雨初晴'),
      find.text('合成示例 · 尾声'),
    ]) {
      final rect = tester.getRect(finder);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(1100));
    }
    expect(tester.takeException(), isNull);
    await _saveScreenshot(tester, boundaryKey, diagnosticOutput!);
  }, skip: diagnosticOutput == null || !Platform.isWindows);
}
