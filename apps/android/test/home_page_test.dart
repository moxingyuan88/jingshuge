import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('shows parsed draft summary across all five steps', (
    tester,
  ) async {
    final engine = FakeEngine(
      message: '净书阁 Rust 引擎已就绪，安卓',
      probeResult: const BookProbeResult(
        name: '样书.txt',
        path: '/cache/sample.txt',
        fingerprint: 'sample-fingerprint',
        sourceFormat: 'txt',
        encoding: 'UTF-8',
        inputBytes: 2048,
        lineCount: 120,
        volumeCount: 1,
        chapterCount: 2,
        candidateCount: 12,
        volumes: [],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: engine,
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('选择文件'), findsOneWidget);
    expect(find.byKey(const ValueKey('module-manuscript')), findsOneWidget);
    expect(find.text('选择书稿'), findsOneWidget);

    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('workflow-book-summary')), findsOneWidget);
    expect(find.text('清理正文'), findsOneWidget);
    expect(find.byKey(const ValueKey('module-cleanup-review')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-cleanup-manual')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-0')));
    await tester.pumpAndSettle();
    expect(find.text('12 条'), findsOneWidget);
    expect(find.text('更换书稿'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-2')));
    await tester.pumpAndSettle();
    expect(find.text('书籍信息'), findsOneWidget);
    expect(find.byKey(const ValueKey('module-title-author')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-book-metadata')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-book-cover')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('module-layout')), findsOneWidget);
    expect(find.text('目标阅读器'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('module-export')), findsOneWidget);
    expect(find.text('导出 EPUB'), findsWidgets);
  });

  testWidgets('layout controls are usable without expanding a tile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(),
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('选择书稿'));
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('workflow-dock-3')));
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsNothing);

    await tester.tap(find.text('通用').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('微信读书').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('微信读书会重排正文'), findsOneWidget);
  });

  testWidgets('wide screen switches to two panes after a book is loaded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(
            probeResult: const BookProbeResult(
              name: '样书.txt',
              path: '/cache/sample.txt',
              fingerprint: 'sample-fingerprint',
              sourceFormat: 'txt',
              encoding: 'UTF-8',
              inputBytes: 2048,
              lineCount: 120,
              volumeCount: 1,
              chapterCount: 2,
              candidateCount: 12,
              volumes: [],
            ),
          ),
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-pager')), findsOneWidget);

    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-two-pane')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-pager')), findsNothing);
    expect(find.text('更换书稿'), findsOneWidget);
    expect(find.byKey(const ValueKey('module-cleanup-review')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-book-cover')), findsOneWidget);
  });

  testWidgets('phone workflow swipes pages and the dock pill follows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(
            probeResult: const BookProbeResult(
              name: '合成样书.txt',
              path: '/cache/synthetic.txt',
              fingerprint: 'synthetic-fingerprint',
              sourceFormat: 'txt',
              encoding: 'UTF-8',
              inputBytes: 512,
              lineCount: 32,
              volumeCount: 1,
              chapterCount: 1,
              candidateCount: 2,
              volumes: [],
            ),
          ),
          pickBook: () async => XFile('cache/synthetic.txt', name: '合成样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    expect(find.text('清理正文'), findsOneWidget);
    expect(find.byKey(const ValueKey('workflow-dock-1')), findsOneWidget);
    final floatingBar = find.byKey(const ValueKey('workflow-floating-bar'));
    expect(floatingBar, findsOneWidget);
    expect(tester.getBottomLeft(floatingBar).dy, greaterThan(500));
    for (final label in ['文件', '清理', '书籍', '排版', '导出']) {
      expect(find.text(label), findsWidgets);
    }
    final indicator = find.byKey(const ValueKey('workflow-dock-indicator'));
    final before = tester.getTopLeft(indicator).dx;

    await tester.drag(
      find.byKey(const ValueKey('home-pages')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('书籍信息'), findsOneWidget);
    expect(find.byKey(const ValueKey('workflow-dock-2')), findsOneWidget);
    expect(tester.getTopLeft(indicator).dx, greaterThan(before));

    await tester.tap(find.byKey(const ValueKey('workflow-dock-0')));
    await tester.pumpAndSettle();
    expect(find.text('选择文件'), findsOneWidget);
    expect(tester.getTopLeft(indicator).dx, lessThan(before));

    for (var round = 0; round < 2; round++) {
      for (final index in [1, 2, 3, 4, 0]) {
        await tester.tap(find.byKey(ValueKey('workflow-dock-$index')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('dragging the dock scrubs pages and snaps to the nearest tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(
            probeResult: const BookProbeResult(
              name: '合成样书.txt',
              path: '/cache/synthetic.txt',
              fingerprint: 'synthetic-fingerprint',
              sourceFormat: 'txt',
              encoding: 'UTF-8',
              inputBytes: 512,
              lineCount: 32,
              volumeCount: 1,
              chapterCount: 1,
              candidateCount: 2,
              volumes: [],
            ),
          ),
          pickBook: () async => XFile('cache/synthetic.txt', name: '合成样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    final indicator = find.byKey(const ValueKey('workflow-dock-indicator'));
    final rest = tester.getTopLeft(indicator).dx;
    final controller = tester
        .widget<PageView>(find.byKey(const ValueKey('home-pages')))
        .controller!;

    // 未松手时页面就应跟手停在两页之间，而不是被 PageScrollPhysics 吸附回整页。
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('workflow-dock-2'))),
    );
    await gesture.moveBy(const Offset(-150, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(controller.page, closeTo(1 + 150 / 420, .05));
    expect(tester.getTopLeft(indicator).dx, greaterThan(rest + 12));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('清理正文'), findsOneWidget);
    expect(controller.page, closeTo(1, .01));
    expect(tester.getTopLeft(indicator).dx, closeTo(rest, .5));

    await tester.drag(
      find.byKey(const ValueKey('workflow-dock-1')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('书籍信息'), findsOneWidget);
    expect(tester.getTopLeft(indicator).dx, greaterThan(rest));

    await tester.drag(
      find.byKey(const ValueKey('workflow-dock-2')),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('清理正文'), findsOneWidget);
    expect(tester.getTopLeft(indicator).dx, closeTo(rest, .5));
  });

  testWidgets('tabs are reachable before importing and offer direct import', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(),
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
    await tester.pumpAndSettle();
    expect(find.text('清理正文'), findsOneWidget);
    expect(find.text('还没有载入书稿'), findsOneWidget);
    expect(find.text('选择书稿'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
    await tester.pumpAndSettle();
    expect(find.text('导出'), findsWidgets);
    expect(find.text('还没有载入书稿'), findsOneWidget);

    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('module-cleanup-review')), findsOneWidget);
  });

  testWidgets('module entries open their pages directly', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(),
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    expect(find.byType(ExpansionTile), findsNothing);

    await tester.tap(find.byKey(const ValueKey('module-cleanup-review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('review-page')), findsOneWidget);
    expect(find.text('没有发现可复核的清理建议。'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('module-cleanup-manual')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('manual-revision-page')), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '3');
    await tester.tap(find.text('读取该行'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 行原文'), findsOneWidget);
    expect(find.text('第一段原文'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('workflow-dock-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('module-title-author')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('title-author-page')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('title-field')), '新书名');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('新书名'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('module-book-metadata')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('metadata-page')), findsOneWidget);
    expect(find.text('译者（可选）'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('module-book-cover')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cover-page')), findsOneWidget);
    expect(find.text('选择封面图片'), findsOneWidget);
    await tester.tap(find.text('模板生成'));
    await tester.pumpAndSettle();
    expect(find.text('生成模板封面'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('workflow-dock-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('module-outline')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('outline-page')), findsOneWidget);
    expect(find.text('暂未识别到章节标题。'), findsOneWidget);
  });

  testWidgets('export tab summarizes choices and exports the draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final engine = FakeEngine();
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: engine,
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
    await tester.pumpAndSettle();
    expect(find.text('已采纳 0 条'), findsOneWidget);
    expect(find.textContaining('标准段落 · 默认字号'), findsWidgets);

    await tester.tap(find.text('导出并打开应用'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(engine.lastRequest, isNotNull);
    expect(engine.lastRequest!.options.title, '样书');
    expect(find.textContaining('EPUB 已保存'), findsOneWidget);
  });

  testWidgets('settings page reports the selected interface style', (
    tester,
  ) async {
    AppThemeStyle? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(),
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
          themeStyle: AppThemeStyle.ochre,
          onThemeStyleChanged: (style) => selected = style,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('settings-page')));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('界面主题'), findsOneWidget);
    expect(find.text('主题名称与桌面一致；每套配色均有浅色和深色版本。'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Rust 引擎'),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Rust 引擎'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('会话恢复'),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('会话恢复'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('theme-style-jade')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-style-jade')));
    await tester.pumpAndSettle();
    expect(selected, AppThemeStyle.jade);
    expect(find.text('设置'), findsOneWidget);
  });
}
