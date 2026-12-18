import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/main.dart';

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
      expect(find.text('Copyright (C) 2026 JingShuGe contributors'), findsOneWidget);
      expect(find.text('宋体、黑体、楷体、仿宋、圆体'), findsOneWidget);
      expect(find.text('查看应用内开源许可'), findsOneWidget);

      await tester.tap(find.text('转换').first);
      await tester.pumpAndSettle();
      expect(find.text('把 TXT、EPUB 或 DOCX 拖到这里'), findsOneWidget);
      expect(find.text('第 1 步 / 共 6 步'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
