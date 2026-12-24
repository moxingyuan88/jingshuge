import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/jingshuge_app.dart';
import 'package:jingshuge_android/core/settings/app_settings.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  testWidgets(
    'Android theme switch crossfades old screen over coherent dark theme',
    (tester) async {
      await tester.pumpWidget(
        JingShuGeApp(
          platform: FakePlatform(),
          engine: FakeEngine(),
          initialSettings: const AppSettings(themeMode: ThemeMode.light),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('settings-page')));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('界面主题'))).brightness,
        Brightness.light,
      );

      await tester.tap(find.byKey(const ValueKey('theme-mode-dark')));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      // Underlying app is already fully in dark theme.
      expect(
        Theme.of(tester.element(find.text('界面主题'))).brightness,
        Brightness.dark,
      );

      // Old light screenshot is crossfading out above it (soft, not a hard cut).
      final rawImages = find.byType(RawImage);
      expect(rawImages, findsWidgets);
      final opacities = tester
          .widgetList<Opacity>(
            find.ancestor(of: rawImages, matching: find.byType(Opacity)),
          )
          .map((w) => w.opacity)
          .where((value) => value > 0.001 && value < 0.999);
      expect(opacities, isNotEmpty);

      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsNothing);
      expect(
        Theme.of(tester.element(find.text('界面主题'))).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
