import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('detailed steps share a centred column and clear the dock', (
    tester,
  ) async {
    final dir = Platform.environment['JSG_DETAIL_SHOTS'];
    if (dir != null) {
      for (final (name, file) in [
        ('JingShuGeRound', 'assets/fonts/yuanti.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(name)..addFont(rootBundle.load(file))).load();
      }
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    Future<void> shot(int page) async {
      if (dir == null) return;
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await box.toImage(pixelRatio: 2);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$dir/step-$page.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    final engine = FakeEngine(
      probeResult: const BookProbeResult(
        name: '山中小记.txt',
        path: 'cache/sample.txt',
        fingerprint: 'sample',
        sourceFormat: 'txt',
        encoding: 'UTF-8',
        inputBytes: 14248,
        lineCount: 124,
        volumeCount: 1,
        chapterCount: 2,
        candidateCount: 2,
        characterCount: 4250,
        suggestedTitle: '山中小记',
        suggestedAuthor: '示例作者',
        volumes: [
          BookVolume(
            name: '上卷',
            chapters: [
              BookChapter(title: '第一章 山色', startLine: 1, characterCount: 2250),
              BookChapter(title: '第二章 雨声', startLine: 67, characterCount: 2000),
            ],
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(Brightness.light, style: AppThemeStyle.jade),
          home: HomePage(
            themeStyle: AppThemeStyle.jade,
            platform: FakePlatform(),
            engine: engine,
            pickBook: () async => XFile('cache/sample.txt', name: '山中小记.txt'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择书稿'));
    await tester.pumpAndSettle();
    const modules = [
      'manuscript',
      'cleanup-review',
      'title-author',
      'layout',
      'export',
    ];
    for (final (index, name) in modules.indexed) {
      await tester.tap(find.byKey(ValueKey('workflow-dock-$index')));
      await tester.pumpAndSettle();
      final card = find.byKey(ValueKey('module-$name'));
      expect(tester.getRect(card).left, closeTo(16, .1));
      expect(tester.getRect(card).right, closeTo(374, .1));
      await shot(index + 1);
      expect(tester.takeException(), isNull);
    }
    final export = find.byKey(const ValueKey('module-export'));
    await tester.drag(
      find.byKey(const ValueKey('workflow-scroll-4')),
      const Offset(0, -720),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(export).bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('workflow-floating-bar'))).top,
      ),
    );
    tester.view.physicalSize = const Size(800, 1150);
    await tester.pumpAndSettle();
    expect(tester.getSize(export).width, 608);
    tester.view.physicalSize = const Size(1600, 1100);
    await tester.pumpAndSettle();
    for (final name in modules.take(2)) {
      expect(tester.getSize(find.byKey(ValueKey('module-$name'))).width, 608);
    }
    expect(tester.takeException(), isNull);
  });
}
