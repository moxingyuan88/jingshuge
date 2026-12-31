import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/cover_image.dart';
import 'package:jingshuge_android/core/engine/cover_template.dart';
import 'package:jingshuge_android/features/home/home_page.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('cover fields and actions fit phones and large text', (
    tester,
  ) async {
    final output = Platform.environment['JSG_ANDROID_COVER_PREVIEW'];
    if (output != null) {
      for (final (name, file) in [
        ('JingShuGeRound', 'assets/fonts/yuanti.ttf'),
        ('净书阁楷体', 'assets/fonts/kaiti.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(name)..addFont(rootBundle.load(file))).load();
      }
    }
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final key = GlobalKey();
    final png = output == null
        ? base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEUlEQVR4nGNwaDjwH4QZYAwAVPQJ/Q4itk8AAAAASUVORK5CYII=',
          )
        : await tester.runAsync(
            () => renderTemplateCover(
              title: '巷陌春深',
              author: '林舟',
              styleKey: 'bind',
              paletteKey: 'xuan',
            ),
          );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(Brightness.light, style: AppThemeStyle.jade),
          home: HomePage(
            simpleMode: true,
            themeStyle: AppThemeStyle.jade,
            platform: FakePlatform(),
            engine: FakeEngine(
              probeResult: const BookProbeResult(
                name: '巷陌春深.txt',
                path: 'sample.txt',
                fingerprint: 'sample',
                sourceFormat: 'txt',
                encoding: 'UTF-8',
                inputBytes: 1024,
                lineCount: 120,
                volumeCount: 1,
                chapterCount: 3,
                candidateCount: 3,
                volumes: [],
                suggestedTitle: '巷陌春深',
                suggestedAuthor: '林舟',
              ),
            ),
            pickBook: () async => XFile('sample.txt', name: '巷陌春深.txt'),
            pickCover: () async => CoverImage(
              name: 'sample.png',
              bytes: png!,
              width: 900,
              height: 1200,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('simple-pick-book')));
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('simple-cover-preview'));
    final style = find.byKey(const ValueKey('simple-cover-style'));
    final palette = find.byKey(const ValueKey('simple-cover-palette'));
    final pick = find.byKey(const ValueKey('simple-cover-pick'));
    final generate = find.text('生成封面');
    void checkLayout(String state) {
      final image = tester.getRect(preview);
      final styleBox = tester.getRect(style);
      final paletteBox = tester.getRect(palette);
      final left = tester.getRect(
        find.byKey(const ValueKey('simple-cover-pick')),
      );
      final right = tester.getRect(
        find.byKey(const ValueKey('simple-cover-generate')),
      );
      expect(styleBox.left, paletteBox.left);
      expect(styleBox.right, paletteBox.right);
      expect(left.width, right.width);
      expect(right.right, paletteBox.right);
      expect(
        tester.getTopLeft(palette).dy,
        greaterThanOrEqualTo(styleBox.bottom),
      );
      expect(left.top, greaterThanOrEqualTo(paletteBox.bottom));
      if (styleBox.left > image.left) {
        expect(image.top, styleBox.top);
        expect(left.left, image.left);
        expect(left.top, right.top);
        expect(left.bottom, right.bottom);
      } else {
        expect(left.left, styleBox.left);
        expect(left.left, right.left);
        expect(left.bottom, lessThan(right.top));
      }
      final label = find.descendant(
        of: find.byKey(const ValueKey('simple-cover-card')),
        matching: find.text(state),
      );
      expect(
        tester.getCenter(label).dx,
        closeTo(tester.getCenter(preview).dx, 1),
      );
      expect(
        tester.getTopLeft(label).dy,
        greaterThan(tester.getBottomLeft(preview).dy),
      );
      for (final action in [pick, generate]) {
        expect(
          tester.getTopLeft(action).dy,
          greaterThan(tester.getBottomLeft(palette).dy),
        );
        expect(
          tester.getTopLeft(action).dy,
          greaterThan(tester.getBottomLeft(label).dy),
        );
      }
      expect(tester.takeException(), isNull);
    }

    await tester.ensureVisible(pick);
    await tester.pumpAndSettle();
    checkLayout('默认封面');
    await tester.tap(pick);
    await tester.pumpAndSettle();
    checkLayout('移除');
    if (output != null) {
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('simple-cover-card'))),
        alignment: .5,
      );
      await tester.runAsync(
        () => precacheImage(MemoryImage(png!), tester.element(preview)),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(output).writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
    tester.view.physicalSize = const Size(320, 600);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    await tester.pumpAndSettle();
    await tester.ensureVisible(style);
    await tester.pumpAndSettle();
    checkLayout('移除');
    expect(
      tester.getTopLeft(style).dy,
      greaterThan(tester.getBottomLeft(preview).dy),
    );
    await tester.tap(style);
    await tester.pumpAndSettle();
    final expandedOptions = find.descendant(
      of: style,
      matching: find.byType(ChoiceButton),
    );
    expect(expandedOptions, findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(expandedOptions.at(1));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: style, matching: find.byType(ChoiceButton)),
      findsNothing,
    );
    await tester.ensureVisible(pick);
    await tester.pumpAndSettle();
    checkLayout('移除');
    await tester.ensureVisible(find.text('移除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    checkLayout('默认封面');
  });
}
