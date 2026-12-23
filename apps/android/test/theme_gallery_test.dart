import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('settings adapt to narrow screens and switch themes', (
    tester,
  ) async {
    final dir = Platform.environment['JSG_THEME_SHOTS'];
    if (dir != null) {
      for (final (name, file) in [
        ('JingShuGeRound', 'assets/fonts/yuanti.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(name)..addFont(rootBundle.load(file))).load();
      }
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    final engine = FakeEngine();
    final platform = FakePlatform();
    var style = AppThemeStyle.ochre;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: StatefulBuilder(
          builder: (context, update) => MaterialApp(
            theme: buildAppTheme(
              style == AppThemeStyle.indigo
                  ? Brightness.dark
                  : Brightness.light,
              style: style,
            ),
            home: HomePage(
              platform: platform,
              engine: engine,
              simpleMode: true,
              themeStyle: style,
              onThemeStyleChanged: (value) => update(() => style = value),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-page')));
    await tester.pumpAndSettle();
    for (final option in AppThemeStyle.values) {
      await tester.tap(find.byKey(ValueKey('theme-style-${option.name}')));
      await tester.pumpAndSettle();
      expect(style, option);
      expect(tester.takeException(), isNull);
      if (dir != null) {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await box.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$dir/${option.name}.png')
              .writeAsBytesSync(data!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
    tester.view.physicalSize = const Size(320, 600);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('runtime-details')),
      180,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
