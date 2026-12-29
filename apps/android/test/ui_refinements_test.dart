import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/outline_folding.dart';
import 'package:jingshuge_reader_profile/reader_profile.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_layout.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';
import 'package:jingshuge_android/features/home/pages/outline_page.dart';
import 'package:jingshuge_android/features/home/settings_page.dart';
import 'package:jingshuge_android/features/home/widgets/layout_card.dart';
import 'package:jingshuge_android/features/home/widgets/workflow_dock.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + .05) / (math.min(la, lb) + .05);
}

Color? _choiceBackground(WidgetTester tester, String label) {
  final button = find.widgetWithText(ChoiceButton, label).first;
  final container = find.descendant(
    of: button,
    matching: find.byType(AnimatedContainer),
  );
  final widget = tester.widget<AnimatedContainer>(container.first);
  return (widget.decoration as BoxDecoration?)?.color;
}

BookProbeResult _bookWithVolumes(
  List<BookVolume> volumes, {
  String name = '合成样书.txt',
}) => BookProbeResult(
  name: name,
  path: 'synthetic.txt',
  fingerprint: 'synthetic-fold',
  sourceFormat: 'txt',
  encoding: 'UTF-8',
  inputBytes: 10000,
  lineCount: 5000,
  volumeCount: volumes.length,
  chapterCount: volumes.fold(0, (sum, v) => sum + v.chapters.length),
  candidateCount: 0,
  volumes: volumes,
);

List<BookChapter> _chapters(int count, [int start = 1]) => [
  for (var i = start; i < start + count; i++)
    BookChapter(
      title: '第 $i 章 青溪拾光',
      startLine: i * 20,
      characterCount: 2000 + i,
    ),
];

void main() {
  test('chapterFoldPlan keeps head 20 and tail 20 thresholds exact', () {
    expect(chapterFoldPlan(50, threshold: 50), (head: 50, tail: 0, hidden: 0));
    expect(chapterFoldPlan(51, threshold: 50), (
      head: 20,
      tail: 20,
      hidden: 11,
    ));
    expect(chapterFoldPlan(40), (head: 40, tail: 0, hidden: 0));
    expect(chapterFoldPlan(41), (head: 20, tail: 20, hidden: 1));
  });

  testWidgets('choice buttons use solid primary with strong contrast', (
    tester,
  ) async {
    for (final style in AppThemeStyle.values) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final theme = buildAppTheme(brightness, style: style);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: ChoiceButtonGroup<String>(
                value: 'epub',
                options: const [
                  ChoiceOption(value: 'epub', label: 'EPUB'),
                  ChoiceOption(value: 'azw3', label: 'AZW3'),
                ],
                onChanged: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scheme = theme.colorScheme;
        final selectedBg = _choiceBackground(tester, 'EPUB');
        final unselectedBg = _choiceBackground(tester, 'AZW3');
        expect(selectedBg, scheme.primary);
        expect(unselectedBg, isNot(scheme.primary));
        final text = tester.widget<Text>(find.text('EPUB'));
        expect(text.style?.color, scheme.onPrimary);
        expect(
          _contrast(selectedBg!, text.style!.color!),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} $brightness',
        );
      }
    }
  });

  testWidgets('detail step survives switching to simple and back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var simple = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: StatefulBuilder(
          builder: (context, setState) => HomePage(
            simpleMode: simple,
            onSimpleModeChanged: (value) => setState(() => simple = value),
            platform: FakePlatform(),
            engine: FakeEngine(),
            pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('workflow-dock-3')));
    await tester.pumpAndSettle();
    expect(find.text('目标阅读器'), findsOneWidget);
    expect(
      tester.widget<WorkflowDock>(find.byType(WorkflowDock)).currentIndex,
      3,
    );

    await tester.tap(find.byKey(const ValueKey('android-mode-simple')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('simple-workspace')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('android-mode-detailed')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-pages')), findsOneWidget);
    final pageView = tester.widget<PageView>(
      find.byKey(const ValueKey('home-pages')),
    );
    expect(pageView.controller!.initialPage, 3);
    expect(
      tester.widget<WorkflowDock>(find.byType(WorkflowDock)).currentIndex,
      3,
    );
    expect(find.byKey(const ValueKey('module-layout')), findsOneWidget);
    expect(find.text('目标阅读器'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('simple export floats in a capsule only at list bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: HomePage(
          simpleMode: true,
          platform: FakePlatform(),
          engine: FakeEngine(),
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('simple-pick-book')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('simple-export-button')),
      findsNothing,
      reason: '未滑到底部时不显示常驻导出按钮',
    );
    final list = find.byKey(const ValueKey('simple-workspace'));
    for (var i = 0; i < 6; i++) {
      await tester.drag(list, const Offset(0, -1200));
      await tester.pumpAndSettle();
      if (find
          .byKey(const ValueKey('simple-export-button'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }
    final button = find.byKey(const ValueKey('simple-export-button'));
    expect(button, findsOneWidget);
    expect(tester.getBottomLeft(button).dy, lessThanOrEqualTo(780));

    final kfx = find.descendant(
      of: find.byKey(const ValueKey('simple-export-format')),
      matching: find.text('KFX'),
    );
    await tester.ensureVisible(kfx);
    await tester.pumpAndSettle();
    await tester.tap(kfx);
    await tester.pumpAndSettle();
    expect(find.text('导出 KFX 并保存'), findsOneWidget);

    await tester.drag(list, const Offset(0, 1800));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('simple-export-button')),
      findsNothing,
      reason: '滑回上方后胶囊收起',
    );
  });

  testWidgets('cover expandable select opens smoothly and selects style', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: HomePage(
          simpleMode: true,
          platform: FakePlatform(),
          engine: FakeEngine(
            probeResult: _bookWithVolumes(const [], name: '样书.txt'),
          ),
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('simple-pick-book')));
    await tester.pumpAndSettle();
    final selector = find.byKey(const ValueKey('simple-cover-style'));
    await tester.ensureVisible(selector);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: selector, matching: find.byType(ChoiceButton)),
      findsNothing,
    );
    await tester.tap(selector);
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    final options = find.descendant(
      of: selector,
      matching: find.byType(ChoiceButton),
    );
    expect(options, findsWidgets);
    await tester.tap(options.at(1));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: selector, matching: find.byType(ChoiceButton)),
      findsNothing,
    );
  });

  testWidgets('layout card uses radio buttons and folds default metrics', (
    tester,
  ) async {
    BookLayoutInput? latest;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LayoutCard(onChanged: (value) => latest = value),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DropdownButtonFormField), findsNothing);
    expect(find.text('目标阅读器'), findsOneWidget);
    expect(find.text('段落样式'), findsOneWidget);
    expect(find.textContaining('正文字号：'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('layout-reader-wechat')));
    await tester.pumpAndSettle();
    expect(latest?.readerProfile, ReaderProfile.wechat);
    expect(latest?.mergeLines, isTrue);
    expect(latest?.readerLayout, 'indent-css');

    await tester.tap(find.byKey(const ValueKey('layout-paragraph-preserve')));
    await tester.pumpAndSettle();
    expect(latest?.readerLayout, 'preserve');

    await tester.tap(find.byKey(const ValueKey('layout-metrics-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('正文字号：'), findsOneWidget);

    final defaultSwitch = find.widgetWithText(SwitchListTile, '使用默认字号与间距');
    await tester.tap(defaultSwitch);
    await tester.pumpAndSettle();
    expect(latest?.fontSizePercent, isNonZero);
    expect(find.textContaining('正文字号：'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('layout-metrics-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('正文字号：'), findsNothing);

    await tester.tap(defaultSwitch);
    await tester.pumpAndSettle();
    expect(latest?.fontSizePercent, 0);
    expect(find.textContaining('正文字号：'), findsNothing);

    await tester.tap(defaultSwitch);
    await tester.pumpAndSettle();
    expect(find.textContaining('正文字号：'), findsOneWidget);
  });

  testWidgets('layout card order and reader presets reset deterministically', (
    tester,
  ) async {
    BookLayoutInput? latest;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LayoutCard(onChanged: (value) => latest = value),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('关闭后自动展开数值调整'), findsNothing);
    final targetY = tester.getTopLeft(find.text('目标阅读器')).dy;
    final paragraphY = tester.getTopLeft(find.text('段落样式')).dy;
    final defaultSwitchY = tester.getTopLeft(find.text('使用默认字号与间距')).dy;
    final metricsY = tester.getTopLeft(find.text('字号与间距微调')).dy;
    expect(paragraphY, greaterThan(targetY));
    expect(paragraphY, lessThan(defaultSwitchY));
    expect(defaultSwitchY, lessThan(metricsY));

    Future<BookLayoutInput> tapProfile(ReaderProfile profile) async {
      await tester.ensureVisible(
        find.byKey(ValueKey('layout-reader-${profile.name}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('layout-reader-${profile.name}')));
      await tester.pumpAndSettle();
      return latest!;
    }

    final wechat = await tapProfile(ReaderProfile.wechat);
    expect(wechat.readerLayout, 'indent-css');
    expect(wechat.mergeLines, isTrue);
    expect(wechat.tocPage, isFalse);
    expect(wechat.usesDefaultMetrics, isTrue);

    // Turn off default metrics manually; re-tapping restores preset defaults.
    await tester.ensureVisible(find.text('使用默认字号与间距'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, '使用默认字号与间距'));
    await tester.pumpAndSettle();
    expect(latest!.usesDefaultMetrics, isFalse);
    final wechatAgain = await tapProfile(ReaderProfile.wechat);
    expect(wechatAgain.usesDefaultMetrics, isTrue);
    expect(wechatAgain.readerLayout, 'indent-css');

    for (final via in [ReaderProfile.wechat, ReaderProfile.duokan]) {
      await tapProfile(via);
      final generic = await tapProfile(ReaderProfile.generic);
      expect(generic.readerLayout, 'standard');
      expect(generic.mergeLines, isFalse);
      expect(generic.tocPage, isFalse);
      expect(generic.usesDefaultMetrics, isTrue);
      expect(generic.fontSizePercent, 0);
    }
  });

  testWidgets('settings font selector updates fontKey and preview', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: AppSettingsPage(
          themeStyle: AppThemeStyle.ochre,
          onThemeStyleChanged: (_) {},
          engineReady: true,
          engineMessage: '已连接',
          engineLibrary: 'lib',
          platformId: 'android',
          storageMessage: 'ok',
          privateCopyMessage: 'ok',
          sessionRestoring: false,
          sessionNotice: null,
          sessionError: null,
          fontKey: 'round',
          onFontKeyChanged: (key) => selected = key,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final serifButton = find.byKey(const ValueKey('settings-font-serif'));
    await tester.scrollUntilVisible(
      serifButton,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(serifButton);
    await tester.pumpAndSettle();
    expect(selected, 'serif');
    final preview = tester.widget<Text>(find.text('清风明月，字见本心'));
    expect(preview.style?.fontFamily, 'serif');
  });

  testWidgets('multi-volume outline folds into volumes and middles', (
    tester,
  ) async {
    final groups = [
      OutlineGroup<String>(
        name: '第一卷 青溪',
        displayName: '第一卷 青溪',
        chapters: [for (var i = 1; i <= 60; i++) '第 $i 章 青溪拾光'],
      ),
      OutlineGroup<String>(
        name: '第二卷 松风',
        displayName: '第二卷 松风',
        chapters: [for (var i = 61; i <= 65; i++) '第 $i 章 青溪拾光'],
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: ListView(
            children: [
              CollapsibleOutline<String>(groups: groups, titleOf: (c) => c),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第一卷 青溪'), findsOneWidget);
    expect(find.text('第二卷 松风'), findsOneWidget);
    expect(find.text('第 1 章 青溪拾光'), findsNothing);

    await tester.tap(find.text('第一卷 青溪'));
    await tester.pumpAndSettle();
    expect(find.text('第 1 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 20 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 21 章 青溪拾光'), findsNothing);
    expect(find.text('第 41 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 60 章 青溪拾光'), findsOneWidget);

    final middleToggle = find.byKey(const ValueKey('outline-middle-toggle-0'));
    await tester.ensureVisible(middleToggle);
    await tester.pumpAndSettle();
    await tester.tap(middleToggle);
    await tester.pumpAndSettle();
    expect(find.text('第 21 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 30 章 青溪拾光'), findsOneWidget);

    await tester.ensureVisible(middleToggle);
    await tester.pumpAndSettle();
    await tester.tap(middleToggle);
    await tester.pumpAndSettle();
    expect(find.text('第 21 章 青溪拾光'), findsNothing);
  });

  testWidgets(
    'unnamed volumes stay separate and search reveal opens the correct folded middle',
    (tester) async {
      final controller = CollapsibleOutlineController();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: ListView(
              children: [
                CollapsibleOutline<String>(
                  controller: controller,
                  groups: [
                    OutlineGroup(
                      name: '',
                      displayName: '',
                      chapters: [for (var i = 1; i <= 60; i++) '首卷章 $i'],
                    ),
                    OutlineGroup(
                      name: '  ',
                      displayName: '  ',
                      chapters: [for (var i = 1; i <= 60; i++) '次卷章 $i'],
                    ),
                  ],
                  titleOf: (c) => c,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('第 1 卷'), findsOneWidget);
      expect(find.text('第 2 卷'), findsOneWidget);
      expect(find.text('首卷章 1'), findsNothing);
      expect(find.text('次卷章 30'), findsNothing);
      controller.revealWhere((item) => item == '次卷章 30');
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('次卷章 30'), findsOneWidget);
      expect(find.text('首卷章 1'), findsNothing);
      expect(
        find.byKey(const ValueKey('outline-middle-toggle-1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Android outline page displays unnamed multi-volume boundaries', (
    tester,
  ) async {
    final book = _bookWithVolumes([
      BookVolume(name: '', chapters: _chapters(2)),
      BookVolume(name: '  ', chapters: _chapters(2, 3)),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: OutlinePage(book: book),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第 1 卷'), findsOneWidget);
    expect(find.text('第 2 卷'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('outline-group-1')));
    await tester.pumpAndSettle();
    expect(find.text('第 3 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 1 章 青溪拾光'), findsNothing);
    expect(book.volumes.first.name, '');
    expect(tester.takeException(), isNull);
  });

  testWidgets('single unnamed volume shows head and tail 20 chapters', (
    tester,
  ) async {
    final book = _bookWithVolumes([
      BookVolume(name: '', chapters: _chapters(120)),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: OutlinePage(book: book),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('outline-group-0')), findsNothing);
    expect(find.text('第 1 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 20 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 21 章 青溪拾光'), findsNothing);
    expect(find.text('第 101 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 120 章 青溪拾光'), findsOneWidget);

    final toggle = find.byKey(const ValueKey('outline-middle-toggle--1'));
    await tester.scrollUntilVisible(
      toggle,
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('第 21 章 青溪拾光'), findsOneWidget);
    expect(find.text('第 60 章 青溪拾光'), findsOneWidget);
    expect(find.text('收起中间章节'), findsOneWidget);
  });
}
