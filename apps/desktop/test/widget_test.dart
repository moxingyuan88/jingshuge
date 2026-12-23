import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/main.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';

BookInspection _simpleInspection() => const BookInspection(
  encoding: 'UTF-8',
  inputBytes: 4096,
  characterCount: 4321,
  lineCount: 120,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
  fingerprint: 'simple-fingerprint',
  suggestedTitle: '合成书稿',
  suggestedAuthor: '合成作者',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 2,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: <OutlineVolume>[],
  ),
);

void main() {
  testWidgets('shows the six-step single-book desktop workspace', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const JingShuGeApp());

    expect(find.text('净书阁'), findsOneWidget);
    expect(find.text('去芜存菁，净字成书'), findsOneWidget);
    expect(find.text('把 TXT、EPUB 或 DOCX 拖到这里'), findsOneWidget);
    expect(find.text('点这里选文件 · 只在本机处理'), findsOneWidget);
    expect(find.text('第 1 步 / 共 6 步'), findsOneWidget);
    for (final label in ['选择文件', '章节分卷', '清理正文', '书籍信息', '排版', '导出']) {
      expect(find.text(label), findsOneWidget);
    }
    for (var step = 1; step <= 6; step++) {
      expect(find.byKey(ValueKey('workflow-step-$step')), findsOneWidget);
    }
    expect(find.text('Hello World!'), findsNothing);
  });

  testWidgets('keeps the import workspace usable at a narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(620, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const JingShuGeApp());

    expect(find.text('把 TXT、EPUB 或 DOCX 拖到这里'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps file selection usable after a picker error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0;
    await tester.pumpWidget(
      JingShuGeApp(
        bookPicker: () async {
          attempts++;
          throw Exception('synthetic internal picker detail');
        },
      ),
    );
    await tester.tap(find.text('把 TXT、EPUB 或 DOCX 拖到这里'));
    await tester.pumpAndSettle();
    expect(find.text('打开文件时遇到问题，请稍后重试。'), findsOneWidget);
    expect(
      find.textContaining('synthetic internal picker detail'),
      findsNothing,
    );
    await tester.tap(find.text('把 TXT、EPUB 或 DOCX 拖到这里'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'top navigation reaches history and about without losing convert',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const JingShuGeApp());
      await tester.tap(find.text('历史记录').first);
      await tester.pumpAndSettle();
      expect(find.text('还没有转换记录'), findsOneWidget);
      expect(find.text('第 1 步 / 共 6 步'), findsNothing);

      await tester.tap(find.text('关于').first);
      await tester.pumpAndSettle();
      expect(find.text('整理本地书稿，校对章节与清理建议，再保存为适合阅读的文件。'), findsOneWidget);
      expect(
        find.text('GNU General Public License v3.0 或更高版本（GPL-3.0-or-later）'),
        findsOneWidget,
      );
      expect(
        find.text('Copyright (C) 2026 JingShuGe contributors'),
        findsOneWidget,
      );
      expect(find.text('宋体、黑体、楷体、仿宋、圆体'), findsOneWidget);
      expect(find.text('查看应用内开源许可'), findsOneWidget);

      await tester.tap(find.text('转换').first);
      await tester.pumpAndSettle();
      expect(find.text('把 TXT、EPUB 或 DOCX 拖到这里'), findsOneWidget);
      expect(find.text('第 1 步 / 共 6 步'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('simple mode hides the steps and keeps the loaded book', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      JingShuGeApp(
        bookPicker: () async => XFile('simple.txt', name: 'simple.txt'),
        inspectionService: (_) async => _simpleInspection(),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pumpAndSettle();

    expect(find.text('第 1 步 / 共 6 步'), findsNothing);
    expect(find.byKey(const ValueKey('workflow-step-1')), findsNothing);
    expect(find.text('把书稿放进来，剩下的交给净书阁'), findsOneWidget);

    await tester.tap(find.text('把书稿放进来，剩下的交给净书阁'));
    await tester.pumpAndSettle();
    expect(find.text('合成书稿'), findsWidgets);
    expect(find.text('4,321字'), findsOneWidget);
    expect(find.text('导出 EPUB'), findsOneWidget);
    expect(find.text('目标阅读器'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('mode-detailed')));
    await tester.pumpAndSettle();
    expect(find.text('第 1 步 / 共 6 步'), findsOneWidget);
    expect(find.text('检查完成，可以进入章节分卷。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('simple mode drop target fills the same width as detailed mode', (
    tester,
  ) async {
    for (final size in const [
      Size(1440, 1000),
      Size(900, 700),
      Size(620, 960),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: DeskTheme.light,
          home: const DeskHome(
            preferences: DesktopPreferences(simpleMode: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final detailedDrop = find.widgetWithText(
        InkWell,
        '把 TXT、EPUB 或 DOCX 拖到这里',
      );
      final detailedSize = tester.getSize(detailedDrop);

      await tester.tap(find.byKey(const ValueKey('mode-simple')));
      await tester.pumpAndSettle();
      final simpleDrop = find.widgetWithText(InkWell, '把书稿放进来，剩下的交给净书阁');
      final simpleSize = tester.getSize(simpleDrop);

      expect(
        simpleSize.width,
        closeTo(detailedSize.width, 1),
        reason: '简单模式拖放区宽度应与详细模式一致（视口 $size）',
      );
      expect(
        simpleSize.height,
        greaterThanOrEqualTo(detailedSize.height),
        reason: '简单模式拖放区高度不应小于详细模式（视口 $size）',
      );
      expect(tester.takeException(), isNull);
    }
  });
}
