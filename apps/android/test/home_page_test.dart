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

    expect(find.text('净书阁手机版'), findsOneWidget);
    expect(find.text('净书阁 Rust 引擎已就绪，安卓'), findsOneWidget);
    expect(find.textContaining('libjingshuge_engine.so'), findsOneWidget);
    expect(find.text('未取得应用私有目录。'), findsOneWidget);
    expect(find.text('会话恢复'), findsOneWidget);

    await tester.ensureVisible(find.text('选择书稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('样书.txt'));
    await tester.pumpAndSettle();
    expect(find.text('样书.txt'), findsOneWidget);
    expect(find.text('1 卷，2 章'), findsOneWidget);
    expect(find.text('12 条'), findsOneWidget);

    for (final title in ['手工修订', '排版设置', '封面', '书目信息', '导出 EPUB']) {
      await tester.scrollUntilVisible(
        find.text(title),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget);
    }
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

    await tester.scrollUntilVisible(
      find.text('排版设置'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('排版设置'));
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
    expect(find.byKey(const ValueKey('home-single')), findsOneWidget);

    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-two-pane')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-single')), findsNothing);
    expect(find.text('Rust 引擎'), findsOneWidget);
  });

  testWidgets('theme sheet reports the selected interface style', (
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

    await tester.tap(find.byKey(const ValueKey('theme-settings')));
    await tester.pumpAndSettle();
    expect(find.text('界面主题'), findsOneWidget);
    expect(find.text('明暗跟随系统；主题名称与桌面端一致。更多细节后续再精修。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('theme-style-jade')));
    await tester.pumpAndSettle();
    expect(selected, AppThemeStyle.jade);
    expect(find.text('界面主题'), findsNothing);
  });
}
