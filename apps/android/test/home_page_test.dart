import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('shows engine, storage and parsed draft summary', (tester) async {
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

    await tester.ensureVisible(find.text('选择书稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('workflow-book-summary')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workflow-book-summary')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-cleanup-review')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-cleanup-manual')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-0')));
    await tester.pumpAndSettle();
    expect(find.text('12 条'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workflow-dock-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('module-book-metadata')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-book-cover')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-book-cover')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workflow-dock-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('module-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-export')), findsOneWidget);
    expect(find.text('导出 EPUB'), findsWidgets);
  });

  testWidgets('reader preset applies its recommended layout values', (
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
    await tester.tap(find.byKey(const ValueKey('module-layout')));
    await tester.pumpAndSettle();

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
    expect(find.text('选择书稿'), findsOneWidget);
  });

  testWidgets('phone workflow switches pages with a horizontal swipe', (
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

    await tester.drag(
      find.byKey(const ValueKey('home-pages')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('书籍信息'), findsOneWidget);
    expect(find.byKey(const ValueKey('workflow-dock-2')), findsOneWidget);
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
