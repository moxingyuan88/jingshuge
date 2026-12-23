import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:jingshuge_cover_art/book_arrival.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/main.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/cover_art.dart';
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
    expect(find.text('点击框内任意位置选书 · 仅在本机处理'), findsOneWidget);
    expect(find.text('选择书稿'), findsNothing);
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
    final drop = tester.getRect(
      find.widgetWithText(InkWell, '把 TXT、EPUB 或 DOCX 拖到这里'),
    );
    await tester.tapAt(drop.bottomRight - const Offset(45, 25));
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

  testWidgets('arrival starts at the current click or drop, not a stale tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var cancel = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: DeskHome(
          preferences: const DesktopPreferences(simpleMode: true),
          bookPicker: () async => cancel ? null : XFile('sample.txt'),
          inspectionService: (_) async => _simpleInspection(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    BookArrival arrival() =>
        tester.widget<BookArrival>(find.byType(BookArrival));
    const first = Offset(235, 311);
    await tester.tapAt(first);
    await tester.pumpAndSettle();
    expect(arrival().origin, first);

    final swap = tester.getCenter(find.text('换一本书')) + const Offset(5, 0);
    await tester.tapAt(swap);
    await tester.pumpAndSettle();
    expect(arrival().origin, swap);
    final previous = arrival().request;
    cancel = true;
    await tester.tap(find.text('换一本书'));
    await tester.pumpAndSettle();
    expect(arrival().request, previous);
    cancel = false;
    Focus.of(tester.element(find.text('换一本书'))).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(arrival().request, previous + 1);
    expect(arrival().origin, isNull);

    const drop = Offset(998, 72);
    tester.widget<DropTarget>(find.byType(DropTarget)).onDragDone!(
      DropDoneDetails(
        files: [DropItemFile('dropped.epub')],
        localPosition: drop,
        globalPosition: drop,
      ),
    );
    await tester.pumpAndSettle();
    expect(arrival().origin, drop);
  });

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
    expect(find.text('拖入书稿或点击选择'), findsOneWidget);

    await tester.tap(find.text('拖入书稿或点击选择'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byKey(const ValueKey('book-arrival')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('book-arrival'))),
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('book-arrival')), findsNothing);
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

  testWidgets(
    'simple export resets the desk and animates a single dismissible notice',
    (tester) async {
      tester.view.physicalSize = const Size(1166, 810);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: DeskHome(
            preferences: const DesktopPreferences(
              simpleMode: true,
              defaultFormat: 'txt',
              outputDirectory: 'synthetic',
            ),
            bookPicker: () async => XFile('sample.txt'),
            inspectionService: (_) async => _simpleInspection(),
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
                }) async => const api.ExportReceipt(
                  outputBytes: 10,
                  applied: 0,
                  volumes: 1,
                  chapters: 2,
                  sourceHash: 'simple-fingerprint',
                  outputHash: 'sample-output',
                ),
          ),
        ),
      );
      final home = find.text('拖入书稿或点击选择');
      final notice = find.text('导出完成 · 1 卷 · 2 章');
      await tester.tap(home);
      await tester.pumpAndSettle();
      await tester.tap(find.text('导出 TXT'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final entering = tester.getCenter(notice);
      await tester.pumpAndSettle();
      expect(home.hitTestable(), findsOneWidget);
      expect(find.text('回到首页'), findsNothing);
      expect(find.text('打开位置').hitTestable(), findsOneWidget);
      final settled = tester.getCenter(notice);
      expect(settled.dx, greaterThan(1166 / 2));
      expect(settled.dy, lessThan(160));
      expect(entering.dy, lessThan(settled.dy));
      await tester.tap(find.byTooltip('关闭提示'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(notice, findsOneWidget);
      expect(find.text('打开位置').hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'simple mode fits the standard window and updates cover and file name',
    (tester) async {
      tester.view.physicalSize = const Size(1166, 810);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.dark,
          home: DeskHome(
            preferences: const DesktopPreferences(simpleMode: true),
            bookPicker: () async => XFile('sample.txt'),
            inspectionService: (_) async => _simpleInspection(),
          ),
        ),
      );
      await tester.tap(find.text('拖入书稿或点击选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('微信读书'));
      await tester.pumpAndSettle();
      final preview = find.byType(CoverPreview);
      final cover = tester.getRect(preview);
      expect(cover.width, greaterThan(210));
      expect(cover.width / cover.height, closeTo(.75, .001));
      expect(cover.left, greaterThan(tester.getRect(find.text('目标阅读器')).right));
      for (final label in ['选择文件夹', '导出 EPUB']) {
        final button = find.text(label);
        expect(tester.getTopLeft(button).dy, greaterThan(cover.bottom));
        expect(tester.getTopLeft(button).dx, greaterThan(580));
        expect(button.hitTestable(), findsOneWidget);
      }
      final scroll = Scrollable.of(tester.element(preview));
      expect(scroll.position.maxScrollExtent, 0);
      await tester.enterText(find.widgetWithText(TextField, '合成书稿'), '云山小记');
      await tester.enterText(find.widgetWithText(TextField, '合成作者'), '青禾');
      await tester.pump();
      expect(tester.widget<CoverPreview>(preview).title, '云山小记');
      expect(tester.widget<CoverPreview>(preview).author, '青禾');
      expect(find.textContaining('云山小记.epub'), findsOneWidget);
      await tester.tap(find.text('AZW3'));
      await tester.pumpAndSettle();
      expect(find.textContaining('云山小记.azw3'), findsOneWidget);
      expect(find.text('导出 AZW3').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('simple mode keeps export reachable when resized and scaled', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final (size, scale) in const [
      (Size(940, 640), 1.3),
      (Size(620, 960), 1.0),
      (Size(1166, 810), .85),
      (Size(1166, 810), 1.3),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: DeskTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: DeskHome(
            preferences: const DesktopPreferences(simpleMode: true),
            bookPicker: () async => XFile('${'绵延的山川' * 12}.txt'),
            inspectionService: (_) async => _simpleInspection(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('拖入书稿或点击选择'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '合成书稿'),
        '云山小记' * 30,
      );
      await tester.pumpAndSettle();
      final export = find.text('导出 EPUB');
      await tester.ensureVisible(export);
      await tester.pumpAndSettle();
      expect(export.hitTestable(), findsOneWidget);
      expect(
        find.text('选择文件夹').hitTestable(),
        findsOneWidget,
        reason: '$size $scale',
      );
    }
  });

  testWidgets('both modes keep the entire drop frame and glyph aligned', (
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
      final rect = tester.getRect(detailedDrop);
      final glyph = tester.getCenter(find.text('卷'));

      await tester.tap(find.byKey(const ValueKey('mode-simple')));
      await tester.pumpAndSettle();
      final simpleDrop = find.widgetWithText(InkWell, '拖入书稿或点击选择');
      expect(tester.getRect(simpleDrop), rect, reason: '简详选书框应重合 $size');
      expect(
        tester.getCenter(find.text('卷')),
        glyph,
        reason: '切换时卷字不应跳动 $size',
      );
      expect(tester.takeException(), isNull);
    }
  });
}
