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
import 'package:jingshuge_desktop/workspace/desk_chrome.dart';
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
    final brand = find
        .ancestor(of: find.text('净书阁'), matching: find.byType(InkWell))
        .first;
    expect(brand, findsOneWidget);
    expect(find.text('書'), findsNothing);
    expect(
      find.descendant(of: brand, matching: find.byType(Image)),
      findsNothing,
    );
    expect(
      find.descendant(of: brand, matching: find.text('净书阁')),
      findsOneWidget,
    );
    expect(find.text('去芜存菁，净字成书'), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-pick-button')), findsOneWidget);
    expect(find.text('TXT'), findsOneWidget);
    expect(find.text('EPUB'), findsOneWidget);
    expect(find.text('DOCX'), findsOneWidget);
    expect(find.text('提取文字'), findsNothing);
    expect(find.text('第 1 步 / 共 6 步'), findsNothing);
    expect(find.byKey(const ValueKey('workflow-step-1')), findsNothing);
    // Empty import page hides workflow bars in both modes; keep subtrees mounted.
    for (final label in ['选择文件', '章节分卷', '清理正文', '书籍信息', '排版', '导出']) {
      expect(find.text(label), findsNothing);
    }
    for (var step = 1; step <= 6; step++) {
      expect(
        find.byKey(ValueKey('workflow-step-$step'), skipOffstage: false),
        findsOneWidget,
      );
    }
    expect(find.text('Hello World!'), findsNothing);
  });

  testWidgets(
    'loading indicator uses the current app icon instead of old seal',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: DeskLoadingIndicator(title: '正在读取正文')),
        ),
      );
      expect(
        find.image(const AssetImage('assets/app_icon.png')),
        findsOneWidget,
      );
      expect(find.text('書'), findsNothing);
      await tester.pump();
    },
  );

  testWidgets('keeps the import workspace usable at a narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(620, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const JingShuGeApp());

    expect(find.byKey(const ValueKey('welcome-pick-button')), findsOneWidget);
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
      find.byKey(const ValueKey('welcome-drop-area')),
    );
    await tester.tapAt(drop.bottomRight - const Offset(45, 25));
    await tester.pumpAndSettle();
    expect(find.text('打开文件时遇到问题，请稍后重试。'), findsOneWidget);
    expect(
      find.textContaining('synthetic internal picker detail'),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'about is only in settings and closing it preserves the workspace',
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

      expect(find.text('关于'), findsNothing);
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('关于与致谢'));
      await tester.pumpAndSettle();
      expect(
        find.text('整理本地书稿，校对章节与清理建议，再保存为适合阅读的文件；附对 AI 友好的命令行工具。'),
        findsOneWidget,
      );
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
      expect(
        find.byKey(const ValueKey('settings-about-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('settings-about-close')));
      await tester.pumpAndSettle();
      expect(find.text('设置'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭设置'));
      await tester.pumpAndSettle();
      expect(find.text('还没有转换记录'), findsOneWidget);

      await tester.tap(find.text('转换').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('welcome-pick-button')), findsOneWidget);
      expect(find.text('第 1 步 / 共 6 步'), findsNothing);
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
    expect(find.byKey(const ValueKey('welcome-pick-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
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
      final home = find.byKey(const ValueKey('welcome-pick-button'));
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
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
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
      await tester.pump(const Duration(milliseconds: 200));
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
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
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

  testWidgets('drop frame keeps identical size across modes on import page', (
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
      final detailedDrop = find.byKey(const ValueKey('welcome-drop-area'));
      final detailRect = tester.getRect(detailedDrop);
      final glyphDx = tester
          .getCenter(find.byKey(const ValueKey('welcome-pick-card')))
          .dx;

      await tester.tap(find.byKey(const ValueKey('mode-simple')));
      await tester.pumpAndSettle();
      final fastDrop = find.byKey(const ValueKey('welcome-drop-area'));
      final fastRect = tester.getRect(fastDrop);
      expect(fastRect.left, detailRect.left);
      expect(fastRect.right, detailRect.right);
      expect(
        fastRect.height,
        closeTo(detailRect.height, .01),
        reason: '空导入页快速与详细隐藏上下栏后框高应一致 $size',
      );
      expect(
        tester.getCenter(find.byKey(const ValueKey('welcome-pick-card'))).dx,
        closeTo(glyphDx, .01),
        reason: '切换时选书卡水平中心不应偏移 $size',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('top mode slider shows 快速 and 详细 and switches by dragging', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: const DeskHome(preferences: DesktopPreferences(simpleMode: true)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('快速'), findsOneWidget);
    expect(find.text('详细'), findsOneWidget);
    expect(find.text('简单'), findsNothing);

    final fastOption = find.byKey(const ValueKey('mode-simple'));
    final detailOption = find.byKey(const ValueKey('mode-detailed'));
    final thumb = find.byKey(const ValueKey('mode-thumb'));
    expect(
      tester.getCenter(thumb).dx,
      closeTo(tester.getCenter(fastOption).dx, 1),
    );

    await tester.drag(fastOption, const Offset(78, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('welcome-pick-button')), findsOneWidget);
    expect(
      tester.getCenter(thumb).dx,
      closeTo(tester.getCenter(detailOption).dx, 1),
    );

    await tester.drag(detailOption, const Offset(-78, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('welcome-pick-button')), findsOneWidget);
    expect(
      tester.getCenter(thumb).dx,
      closeTo(tester.getCenter(fastOption).dx, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty picker switch settles immediately without page fade', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: const DeskHome(preferences: DesktopPreferences(simpleMode: true)),
      ),
    );
    await tester.pumpAndSettle();

    final bodyKey = find.byKey(const ValueKey('desk-body-indexed-stack'));
    final fastHeight = tester.getRect(bodyKey).height;
    final glyphDx = tester
        .getCenter(find.byKey(const ValueKey('welcome-pick-card')))
        .dx;

    await tester.tap(find.byKey(const ValueKey('mode-detailed')));
    await tester.pump();

    final detailInkWell = find.byKey(const ValueKey('welcome-drop-area'));
    // Text swaps immediately with no page crossfade.
    expect(detailInkWell, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 120));
    final midHeight = tester.getRect(bodyKey).height;
    await tester.pumpAndSettle();
    final detailHeight = tester.getRect(bodyKey).height;
    expect(detailHeight, closeTo(midHeight, .01));
    expect(midHeight, closeTo(fastHeight, .01));
    expect(find.byKey(const ValueKey('workflow-step-1')), findsNothing);
    expect(
      tester.getCenter(find.byKey(const ValueKey('welcome-pick-card'))).dx,
      closeTo(glyphDx, .01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('loaded mode fades out then floats in while keeping state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      JingShuGeApp(
        bookPicker: () async => XFile('fast.txt', name: 'fast.txt'),
        inspectionService: (_) async => _simpleInspection(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await tester.pumpAndSettle();

    expect(find.text('导出 EPUB'), findsOneWidget);
    final fastState = tester.state(find.byType(SimpleModeWorkspace));
    final bodyKey = find.byKey(const ValueKey('desk-body-indexed-stack'));
    final fastHeight = tester.getRect(bodyKey).height;
    const fastOpacity = ValueKey('desk-mode-fade-fast');
    const detailOpacity = ValueKey('desk-mode-fade-detail');

    await tester.tap(find.byKey(const ValueKey('mode-detailed')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    // Phase 1: outgoing fast page fades out first while incoming detail has
    // not started floating in yet.
    final earlyFast = tester
        .widget<Opacity>(find.byKey(fastOpacity, skipOffstage: false))
        .opacity;
    final earlyDetail = tester
        .widget<Opacity>(find.byKey(detailOpacity, skipOffstage: false))
        .opacity;
    expect(earlyFast, inExclusiveRange(0.0, 1.0));
    expect(earlyDetail, 0);

    await tester.pump(const Duration(milliseconds: 80));
    double alpha(Key key) =>
        tester.widget<Opacity>(find.byKey(key, skipOffstage: false)).opacity;
    expect(alpha(fastOpacity), greaterThan(.2));
    expect(alpha(detailOpacity), greaterThan(.2));
    expect(alpha(fastOpacity) + alpha(detailOpacity), greaterThan(.5));
    await tester.pump(const Duration(milliseconds: 80));

    // Phase 2: fast page is gone, bars are returning and detail floats in.
    final midFast = tester
        .widget<Opacity>(find.byKey(fastOpacity, skipOffstage: false))
        .opacity;
    final midDetail = tester
        .widget<Opacity>(find.byKey(detailOpacity, skipOffstage: false))
        .opacity;
    expect(midFast, 0);
    expect(midDetail, inExclusiveRange(0.0, 1.0));
    expect(find.text('第 1 步 / 共 6 步'), findsOneWidget);
    final midHeight = tester.getRect(bodyKey).height;

    await tester.pumpAndSettle();
    final detailHeight = tester.getRect(bodyKey).height;
    expect(detailHeight, lessThan(midHeight));
    expect(midHeight, lessThan(fastHeight));
    expect(find.text('检查完成，可以进入章节分卷。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pumpAndSettle();
    final fastStateAfter = tester.state(find.byType(SimpleModeWorkspace));
    expect(identical(fastState, fastStateAfter), isTrue);
    expect(find.text('合成书稿'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('book info mode transition paints only one workspace surface', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: DeskHome(
          bookPicker: () async =>
              XFile('single-surface.txt', name: 'single-surface.txt'),
          inspectionService: (_) async => _simpleInspection(),
          // This is a paint/state test, not a request to an uninitialized native engine.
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
    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('welcome-drop-area')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mode-detailed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workflow-step-4')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('epub-title')), '切换书名');
    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.text('书目信息'), findsNothing);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('simple-title'), skipOffstage: false),
          )
          .controller
          ?.text,
      '切换书名',
      reason: 'caching the fast subtree must not drop detailed metadata edits',
    );
    final fastOpacity = tester.widget<Opacity>(
      find.byKey(const ValueKey('desk-mode-fade-fast'), skipOffstage: false),
    );
    expect(fastOpacity.opacity, 1);
    final fastTransform = tester.widget<Transform>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('desk-mode-fade-fast')),
            matching: find.byType(Transform),
          )
          .first,
    );
    expect(fastTransform.transform.getTranslation().y, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('slider drag scrubs bars live and reverses immediately', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      JingShuGeApp(
        bookPicker: () async => XFile('fast.txt', name: 'fast.txt'),
        inspectionService: (_) async => _simpleInspection(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await tester.pumpAndSettle();

    final bodyKey = find.byKey(const ValueKey('desk-body-indexed-stack'));
    final thumb = find.byKey(const ValueKey('mode-thumb'));
    final fastHeight = tester.getRect(bodyKey).height;
    final origin = tester.getCenter(thumb);

    final gesture = await tester.startGesture(origin);
    await gesture.moveBy(const Offset(34, 0));
    await tester.pump();
    final h34 = tester.getRect(bodyKey).height;
    expect(h34, lessThan(fastHeight));
    expect(h34, greaterThan(fastHeight - 65));

    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    final h58 = tester.getRect(bodyKey).height;
    expect(h58, lessThan(h34));

    // Pull back to the start before releasing: expands straight back with
    // zero timer lag and restores fast mode.
    await gesture.moveTo(origin);
    await tester.pump();
    expect(tester.getRect(bodyKey).height, closeTo(fastHeight, 1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(bodyKey).height, closeTo(fastHeight, 1));
    expect(find.text('导出 EPUB'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'light and dark switch updates input fill atomically in one frame',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final notifier = ValueNotifier<DesktopPreferences>(
        const DesktopPreferences(
          simpleMode: true,
          themeMode: DeskThemeMode.light,
        ),
      );
      addTearDown(notifier.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<DesktopPreferences>(
          valueListenable: notifier,
          builder: (context, prefs, _) {
            return MaterialApp(
              theme: DeskTheme.light,
              darkTheme: DeskTheme.dark,
              themeMode: prefs.themeMode == DeskThemeMode.dark
                  ? ThemeMode.dark
                  : ThemeMode.light,
              themeAnimationDuration: Duration.zero,
              home: DeskHome(
                preferences: prefs,
                onPreferencesChanged: (next) => notifier.value = next,
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      Color inputFill() =>
          Theme.of(tester.element(find.byType(DeskHome)))
              .inputDecorationTheme
              .fillColor!;

      final lightFill = inputFill();
      notifier.value = notifier.value.copyWith(themeMode: DeskThemeMode.dark);
      await tester.pump();

      final darkFill = inputFill();
      expect(
        Theme.of(tester.element(find.byType(DeskHome))).brightness,
        Brightness.dark,
      );
      expect(darkFill, isNot(lightFill));
      expect(darkFill, DeskPalette.dark.cardRaised);

      notifier.value = notifier.value.copyWith(themeMode: DeskThemeMode.light);
      await tester.pump();
      expect(inputFill(), lightFill);
      expect(
        Theme.of(tester.element(find.byType(DeskHome))).brightness,
        Brightness.light,
      );
    },
  );
}
