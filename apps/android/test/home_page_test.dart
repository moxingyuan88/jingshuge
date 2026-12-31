import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/update/update_check.dart';
import 'package:jingshuge_android/features/home/home_page.dart';
import 'package:jingshuge_cover_art/book_arrival.dart';

import 'support/fakes.dart';

/// 以 16ms 一帧推进测试时钟，让底栏的固定步长弹簧真正跑起来。
Future<void> _pumpFor(WidgetTester tester, int milliseconds) async {
  for (var elapsed = 0; elapsed < milliseconds; elapsed += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets(
    'picker stays centered and dock rises and sinks on mode changes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final engine = FakeEngine();
      final platform = FakePlatform();
      var simple = true;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, update) => HomePage(
              platform: platform,
              engine: engine,
              simpleMode: simple,
              onSimpleModeChanged: (value) => update(() => simple = value),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('simple-pick-card'));
      final mediaPad = MediaQuery.of(tester.element(card)).padding.bottom;
      final logicalH =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(
        tester.getCenter(card).dy,
        closeTo((logicalH + 72 - mediaPad - 40) / 2, 2),
      );
      final before = tester.getRect(card);
      final button = tester.getRect(
        find.byKey(const ValueKey('simple-pick-book')),
      );
      final detailedCard = find.byKey(const ValueKey('module-manuscript'));
      final detailedButton = find.byKey(const ValueKey('detail-pick-book'));
      final dock = find.byKey(const ValueKey('workflow-floating-bar'));
      expect(find.text('快速成书'), findsOneWidget);
      expect(dock, findsNothing, reason: 'import page hides dock in fast mode');
      await tester.tap(find.byKey(const ValueKey('android-mode-detailed')));
      await tester.pump();
      expect(tester.getRect(detailedCard), before);
      expect(find.text('核对目录与删改，自定义排版'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(
        dock,
        findsNothing,
        reason: 'import page hides dock in detailed mode too',
      );
      expect(tester.getRect(detailedCard), before);
      expect(tester.getRect(detailedButton), button);
      await tester.tap(find.byKey(const ValueKey('android-mode-simple')));
      await tester.pumpAndSettle();
      expect(dock, findsNothing);
      expect(tester.getRect(card), before);
      tester.view.physicalSize = const Size(320, 600);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final narrow = tester.getRect(card);
      await tester.tap(find.byKey(const ValueKey('android-mode-detailed')));
      await tester.pumpAndSettle();
      expect(tester.getRect(detailedCard), narrow);
      tester.view.physicalSize = const Size(640, 320);
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('workflow-scroll-0')),
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      expect(detailedButton.hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('android-mode-simple')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('simple-pick-book')),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancelled picker leaves no origin for non-pointer activation', (
    tester,
  ) async {
    var picks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(),
          simpleMode: true,
          pickBook: () async => ++picks == 1 ? null : XFile('cache/sample.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pick = find.byKey(const ValueKey('simple-pick-book'));
    final arrival = find.byType(BookArrival);
    await tester.tap(pick);
    await tester.pumpAndSettle();
    expect(tester.widget<BookArrival>(arrival).request, 0);
    expect(tester.widget<BookArrival>(arrival).origin, isNull);
    // Activate via the button callback without sending any pointer events.
    tester.widget<FilledButton>(pick).onPressed!();
    await tester.pumpAndSettle();
    expect(tester.widget<BookArrival>(arrival).request, 1);
    expect(tester.widget<BookArrival>(arrival).origin, isNull);
    final replace = tester.getCenter(find.text('换一本'));
    await tester.tapAt(replace);
    await tester.pumpAndSettle();
    expect(tester.widget<BookArrival>(arrival).request, 2);
    expect(tester.widget<BookArrival>(arrival).origin, replace);
  });

  testWidgets('simple mode keeps the whole workflow on one screen', (
    tester,
  ) async {
    final engine = FakeEngine(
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
        characterCount: 4321,
        volumes: [],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: engine,
          simpleMode: true,
          onSimpleModeChanged: (_) {},
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('simple-empty')), findsOneWidget);
    expect(find.byKey(const ValueKey('workflow-dock-0')), findsNothing);
    expect(find.byKey(const ValueKey('android-mode-simple')), findsOneWidget);

    final start = tester.getCenter(
      find.byKey(const ValueKey('simple-pick-book')),
    );
    final release = start + const Offset(6, 3);
    final gesture = await tester.startGesture(start);
    await gesture.moveTo(release);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(
      tester.widget<BookArrival>(find.byType(BookArrival)).origin,
      release,
    );
    expect(find.byKey(const ValueKey('book-arrival')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('book-arrival'))),
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('book-arrival')), findsNothing);
    expect(find.byKey(const ValueKey('simple-workspace')), findsOneWidget);
    expect(find.byKey(const ValueKey('simple-title-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('simple-cover-card')), findsOneWidget);
    expect(find.text('1 卷 · 2 章 · 4,321字'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('simple-workspace')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('simple-export-button')), findsOneWidget);
    expect(find.text('目标阅读器'), findsOneWidget);
    expect(find.byKey(const ValueKey('workflow-dock-0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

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

    expect(find.text('精细整理'), findsOneWidget);
    expect(find.byKey(const ValueKey('module-manuscript')), findsOneWidget);
    expect(find.text('选择书稿'), findsOneWidget);

    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('workflow-book-summary')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-manuscript')), findsOneWidget);
    expect(find.text('更换书稿'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
    await tester.pumpAndSettle();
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
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('module-title-author')),
        matching: find.textContaining('《'),
      ),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('module-book-metadata')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('module-layout')), findsOneWidget);
    expect(find.text('目标阅读器'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('module-export')), findsOneWidget);
    expect(find.text('导出电子书'), findsWidgets);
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

    expect(find.textContaining('首行缩进在微信读书里切换'), findsOneWidget);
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
    expect(find.text('选择文件'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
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

    final pageView = find.byKey(const ValueKey('home-pages'));
    await tester.dragFrom(
      tester.getTopLeft(pageView) + const Offset(200, 40),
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

  testWidgets('swiping pages lifts the glass pill and settles it back', (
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
    expect(find.text('选择文件'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
    await tester.pumpAndSettle();

    final indicator = find.byKey(const ValueKey('workflow-dock-indicator'));
    final rest = tester.getTopLeft(indicator).dx;
    final restSize = tester.getSize(indicator);
    final controller = tester
        .widget<PageView>(find.byKey(const ValueKey('home-pages')))
        .controller!;

    final pageView = find.byKey(const ValueKey('home-pages'));
    final swipe = await tester.startGesture(
      tester.getTopLeft(pageView) + const Offset(200, 40),
    );
    await swipe.moveBy(const Offset(-60, 0));
    await _pumpFor(tester, 32);
    await swipe.moveBy(const Offset(-200, 0));
    await _pumpFor(tester, 120);
    // 手指滑页时玻璃块抬起、跟着页面移动并带形变。
    expect(controller.page, greaterThan(1.1));
    expect(tester.getSize(indicator).width, greaterThan(restSize.width + 15));
    expect(tester.getTopLeft(indicator).dx, greaterThan(rest + 5));

    await swipe.up();
    await tester.pumpAndSettle();
    final page = controller.page!.round();
    final slot = (420 - 24) / 5;
    expect(tester.getTopLeft(indicator).dx, closeTo(12 + page * slot + 5, 1));
    expect(tester.getSize(indicator).height, closeTo(restSize.height, .5));
    expect(tester.getSize(indicator).width, closeTo(restSize.width, .5));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'long press lifts the glass pill and dragging follows the finger',
    (tester) async {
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
            pickBook: () async =>
                XFile('cache/synthetic.txt', name: '合成样书.txt'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择书稿'));
      await tester.pumpAndSettle();

      final indicator = find.byKey(const ValueKey('workflow-dock-indicator'));
      final rest = tester.getTopLeft(indicator).dx;
      final restSize = tester.getSize(indicator);
      expect(restSize.height, closeTo(58, .01));
      expect(restSize.width, closeTo((420 - 24) / 5 - 10, .01));

      // 长按：玻璃块抬起、变宽变高，松手后沉回底栏。
      final hold = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('workflow-dock-1'))),
      );
      await _pumpFor(tester, 520);
      final lifted = tester.getSize(indicator);
      expect(lifted.height, greaterThan(restSize.height + 12));
      expect(lifted.width, greaterThan(restSize.width + 10));
      await hold.up();
      await tester.pumpAndSettle();
      expect(tester.getSize(indicator).height, closeTo(restSize.height, .5));
      expect(tester.getSize(indicator).width, closeTo(restSize.width, .5));

      // 按住拖动：手指往右，玻璃块就往右，经过的步骤随之切换。
      final drag = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('workflow-dock-1'))),
      );
      await _pumpFor(tester, 160);
      await drag.moveBy(const Offset(30, 0));
      await _pumpFor(tester, 16);
      await drag.moveBy(const Offset(70, 0));
      await _pumpFor(tester, 64);
      expect(tester.getTopLeft(indicator).dx, greaterThan(rest + 12));

      await _pumpFor(tester, 260);
      expect(find.text('书籍信息'), findsOneWidget);
      expect(tester.getTopLeft(indicator).dx, greaterThan(rest + 40));

      await drag.moveBy(const Offset(60, 0));
      await _pumpFor(tester, 300);
      expect(find.byKey(const ValueKey('module-layout')), findsOneWidget);

      await drag.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('module-layout')), findsOneWidget);
      final slot = (420 - 24) / 5;
      expect(tester.getTopLeft(indicator).dx, closeTo(12 + 3 * slot + 5, 1));
      expect(tester.getSize(indicator).height, closeTo(restSize.height, .5));

      // 再按住往左拖回去。
      final back = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('workflow-dock-3'))),
      );
      await _pumpFor(tester, 160);
      await back.moveBy(const Offset(-30, 0));
      await _pumpFor(tester, 16);
      await back.moveBy(const Offset(-100, 0));
      await _pumpFor(tester, 320);
      await back.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('module-title-author')), findsOneWidget);
      expect(tester.getTopLeft(indicator).dx, closeTo(12 + 2 * slot + 5, 1));
    },
  );

  testWidgets('pill stays in sync when a page swipe interrupts tab landing', (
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
    await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
    await _pumpFor(tester, 64);
    // 从页首说明处滑动，避免命中途经页面中间的排版滑块。
    await tester.dragFrom(
      tester.getTopLeft(find.byKey(const ValueKey('home-pages'))) +
          const Offset(60, 28),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();

    final controller = tester
        .widget<PageView>(find.byKey(const ValueKey('home-pages')))
        .controller!;
    final page = controller.page!.round();
    final slot = (420 - 24) / 5;
    expect(page, isNot(4));
    expect(tester.getTopLeft(indicator).dx, closeTo(12 + page * slot + 5, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'import page hides dock in detailed mode, plays arrival ink and floats dock in',
    (tester) async {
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

      final dock = find.byKey(const ValueKey('workflow-floating-bar'));
      expect(
        dock,
        findsNothing,
        reason: 'detailed import page hides bottom dock',
      );
      expect(find.byKey(const ValueKey('detail-pick-book')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('detail-pick-book')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(
        find.byKey(const ValueKey('book-arrival')),
        findsOneWidget,
        reason: 'detailed import now plays the same ink arrival animation',
      );
      expect(
        dock,
        findsNothing,
        reason: 'dock stays hidden while ink animation plays',
      );

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('book-arrival')), findsNothing);
      expect(
        dock,
        findsOneWidget,
        reason: 'dock floats in after import animation ends',
      );
      expect(find.text('选择文件'), findsOneWidget);
      expect(
        tester
            .widget<PageView>(find.byKey(const ValueKey('home-pages')))
            .controller!
            .page,
        0,
      );
    },
  );

  testWidgets('cleanup review and line edits stay inside their modules', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final engine = FakeEngine(
      reviewRows: const [
        CleanupSuggestion(
          line: 11,
          reason: '合成测试建议',
          original: '可复核的测试原文',
          replacement: '',
          deleteLine: true,
        ),
      ],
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
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cleanup-inline-review')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-structure-check')), findsNothing);
    expect(find.text('查看完整复核'), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('review-keep-original')),
    );
    await tester.tap(find.byKey(const ValueKey('review-keep-original')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('review-page')), findsNothing);
    expect(
      find.byKey(const ValueKey('cleanup-completed-collapsed')),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('cleanup-category-全部')),
    );
    await tester.tap(find.byKey(const ValueKey('cleanup-category-全部')));
    await tester.pumpAndSettle();
    expect(find.text('实际采用结果'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('manual-advanced')));
    await tester.tap(find.text('高级：按原稿行号定位'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('manual-inline-line')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-inline-line')),
      '3',
    );
    await tester.tap(find.text('读取原文'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 行'), findsOneWidget);
    expect(find.text('第一段原文'), findsWidgets);
    expect(find.byKey(const ValueKey('manual-revision-page')), findsNothing);

    final replacementField = find.byKey(
      const ValueKey('manual-inline-replacement'),
    );
    await tester.enterText(replacementField, '合成候选修订');
    await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(replacementField);
    expect(
      tester.widget<TextField>(replacementField).controller!.text,
      '合成候选修订',
    );

    expect(find.byKey(const ValueKey('cleanup-inline-review')), findsOneWidget);
    expect(find.byKey(const ValueKey('review-page')), findsNothing);
  });

  testWidgets('book metadata and cover controls are directly available', (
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
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workflow-dock-2')));
    await tester.pumpAndSettle();

    final title = find.byKey(const ValueKey('book-title-field'));
    expect(title, findsOneWidget);
    await tester.enterText(title, '合成书名');
    expect(find.byKey(const ValueKey('title-author-page')), findsNothing);

    final translator = find.byKey(const ValueKey('metadata-translator-field'));
    await tester.ensureVisible(translator);
    await tester.enterText(translator, '合成译者');
    expect(find.byKey(const ValueKey('metadata-page')), findsNothing);

    await tester.ensureVisible(find.text('生成模板封面'));
    expect(find.text('选择图片'), findsOneWidget);
    expect(find.text('生成模板封面'), findsOneWidget);
    expect(find.byKey(const ValueKey('cover-template-style')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('cover-template-palette')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('cover-page')), findsNothing);
    expect(find.byType(ExpansionTile), findsNothing);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-0')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('展开目录与结构'));
    await tester.tap(find.text('展开目录与结构'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inline-outline')), findsOneWidget);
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

    await tester.tap(find.text('导出 EPUB 并打开应用'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(engine.lastRequest, isNotNull);
    expect(engine.lastRequest!.options.title, '样书');
    expect(engine.lastRequest!.options.format, 'epub');
    expect(find.textContaining('EPUB 已保存'), findsOneWidget);
    expect(find.text('选择书稿'), findsOneWidget);
    expect(find.textContaining('1 卷'), findsNothing);
  });

  testWidgets('export format selection reaches the engine and the picker', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final engine = FakeEngine();
    final platform = FakePlatform();
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: platform,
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

    expect(find.text('AZW3 和 KFX 均未加密。KFX 为实验格式。'), findsOneWidget);
    await tester.ensureVisible(find.text('KFX'));
    await tester.tap(find.text('KFX'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('导出 KFX 并打开应用'));
    await tester.tap(find.text('导出 KFX 并打开应用'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(engine.lastRequest!.options.format, 'kfx');
    expect(platform.savedNames.single, '样书.kfx');
    expect(platform.savedMimeTypes.single, 'application/x-kfx');
    expect(find.textContaining('KFX 已保存'), findsOneWidget);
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
    expect(find.text('跟随系统 · 浅色'), findsOneWidget);
    expect(find.text('Rust 引擎'), findsNothing);
    final details = find.byKey(const ValueKey('runtime-details'));
    await tester.scrollUntilVisible(
      details,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pumpAndSettle();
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

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('theme-style-jade')),
      -180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('theme-style-jade')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-style-jade')));
    await tester.pumpAndSettle();
    expect(selected, AppThemeStyle.jade);
    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('settings page checks updates and opens the download page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final platform = FakePlatform();
    var checked = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: HomePage(
          platform: platform,
          engine: FakeEngine(),
          updateChecker: _CallbackChecker(
            () async => const UpdateCheckResult(
              state: UpdateCheckState.newer,
              current: kAndroidAppVersion,
              latest: '1.2.0',
              url: 'https://example.test/android-1.2.0',
              notes: '这一版修复了若干问题。',
            ),
          ),
          onUpdateChecked: () => checked++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-page')));
    await tester.pumpAndSettle();
    expect(find.text('版本与更新'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('check-update')),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('当前版本 v$kAndroidAppVersion'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('check-update')));
    await tester.pumpAndSettle();
    expect(checked, 1);
    expect(find.text('有新版本 v1.2.0。'), findsOneWidget);
    expect(find.text('这一版修复了若干问题。'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('update-download')));
    await tester.tap(find.byKey(const ValueKey('update-download')));
    await tester.pumpAndSettle();
    expect(platform.openedUrls, ['https://example.test/android-1.2.0']);
    expect(find.text('已在浏览器里打开下载页。'), findsOneWidget);
  });

  testWidgets('settings page reports checking, latest and failed updates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final completer = Completer<UpdateCheckResult>();
    final pending = _PendingChecker(completer.future);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(),
          updateChecker: pending,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-page')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('check-update')),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('check-update')));
    await tester.pump();
    expect(find.text('检查中…'), findsOneWidget);
    expect(find.text('正在检查…'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('check-update')))
          .onPressed,
      isNull,
    );
    completer.complete(
      const UpdateCheckResult(
        state: UpdateCheckState.latest,
        current: kAndroidAppVersion,
        latest: kAndroidAppVersion,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已是最新版 v$kAndroidAppVersion。'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-download')), findsNothing);

    pending.next = () async => const UpdateCheckResult(
      state: UpdateCheckState.error,
      current: kAndroidAppVersion,
      reason: 'network',
    );
    await tester.tap(find.byKey(const ValueKey('check-update')));
    await tester.pumpAndSettle();
    expect(find.text('检查失败，稍后再试。'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-download')), findsNothing);
  });

  testWidgets('settings toggles weekly update check and opens about page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final platform = FakePlatform();
    bool? autoCheck;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: HomePage(
          platform: platform,
          engine: FakeEngine(),
          autoCheckUpdates: true,
          onAutoCheckUpdatesChanged: (value) => autoCheck = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-page')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('auto-check-updates')),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('每周自动检查更新'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('auto-check-updates')));
    await tester.pumpAndSettle();
    expect(autoCheck, isFalse);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('open-about')),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('open-about')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('about-page')), findsOneWidget);
    expect(find.text('v$kAndroidAppVersion · 去芜存菁，净字成书'), findsOneWidget);
    expect(find.textContaining('GPL-3.0-or-later'), findsWidgets);

    // 离线许可文档直接读取 APK 内置资产，不依赖网络。
    await tester.ensureVisible(
      find.byKey(const ValueKey('about-offline-license')),
    );
    await tester.tap(find.byKey(const ValueKey('about-offline-license')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('license-document-page')), findsOneWidget);
    expect(find.textContaining('GNU GENERAL PUBLIC LICENSE'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('about-page')), findsOneWidget);

    await tester.ensureVisible(find.text('项目仓库'));
    await tester.tap(find.text('项目仓库'));
    await tester.pumpAndSettle();
    expect(platform.openedUrls, ['https://github.com/moxingyuan88/jingshuge']);

    await tester.ensureVisible(find.text('隐私说明'));
    await tester.tap(find.text('隐私说明'));
    await tester.pumpAndSettle();
    expect(platform.openedUrls.last, endsWith('/apps/android/docs/PRIVACY.md'));

    await tester.scrollUntilVisible(
      find.text('Flutter / Dart SDK'),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Flutter / Dart SDK'), findsOneWidget);
    expect(find.text('flutter_rust_bridge'), findsOneWidget);
    expect(find.text('material_ui / cupertino_ui'), findsOneWidget);
    expect(find.text('boko 0.6.0'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('about-open-licenses')),
      -180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('about-open-licenses')),
    );
    await tester.tap(find.byKey(const ValueKey('about-open-licenses')));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });
}

class _CallbackChecker extends UpdateChecker {
  _CallbackChecker(this.callback) : super(currentVersion: kAndroidAppVersion);

  final Future<UpdateCheckResult> Function() callback;

  @override
  Future<UpdateCheckResult> check() => callback();
}

class _PendingChecker extends UpdateChecker {
  _PendingChecker(this.pending) : super(currentVersion: kAndroidAppVersion);

  Future<UpdateCheckResult> pending;
  Future<UpdateCheckResult> Function()? next;

  @override
  Future<UpdateCheckResult> check() async {
    final followUp = next;
    if (followUp != null) return followUp();
    return pending;
  }
}
