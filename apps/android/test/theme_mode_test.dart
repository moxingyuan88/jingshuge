import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/app/jingshuge_app.dart';
import 'package:jingshuge_android/core/settings/app_settings.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  test('legacy settings and invalid modes follow the system', () {
    for (final mode in [null, 1, 'unknown', 'system']) {
      final prefs = AppSettings.fromJson({
        'version': 2,
        'themeStyle': 'indigo',
        'themeMode': ?mode,
      });
      expect(prefs.themeMode, ThemeMode.system);
      expect(prefs.themeStyle, AppThemeStyle.indigo);
    }
  });

  test(
    'brightness persists independently from palette and workspace',
    () async {
      final dir = await Directory.systemTemp.createTemp('jsg-brightness');
      addTearDown(() => dir.delete(recursive: true));
      final store = AppSettingsStore(dir);
      for (final mode in [ThemeMode.light, ThemeMode.dark, ThemeMode.system]) {
        final settings = (await store.read()).copyWith(themeMode: mode);
        await store.write(
          settings.copyWith(themeStyle: AppThemeStyle.jade, simpleMode: false),
        );
        final saved = await store.read();
        expect(saved.themeMode, mode);
        expect(saved.themeStyle, AppThemeStyle.jade);
        expect(saved.simpleMode, isFalse);
      }
    },
  );

  testWidgets(
    'brightness updates immediately and survives reopening settings',
    (tester) async {
      final platform = tester.platformDispatcher;
      platform.platformBrightnessTestValue = Brightness.dark;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        JingShuGeApp(
          platform: FakePlatform(),
          engine: FakeEngine(),
          initialSettings: const AppSettings(),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tapKey(String key) async {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }

      Brightness brightness() =>
          Theme.of(tester.element(find.text('界面主题'))).brightness;
      await tapKey('settings-page');
      expect(brightness(), Brightness.dark);
      await tapKey('theme-mode-light');
      expect(brightness(), Brightness.light);
      await tapKey('theme-style-jade');
      expect(brightness(), Brightness.light);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey('settings-page');
      expect(brightness(), Brightness.light);
      expect(
        tester
            .widget<SegmentedButton<ThemeMode>>(
              find.byType(SegmentedButton<ThemeMode>),
            )
            .selected,
        {ThemeMode.light},
      );
      platform.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      await tapKey('theme-mode-dark');
      expect(brightness(), Brightness.dark);
      await tapKey('theme-mode-system');
      expect(brightness(), Brightness.light);
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.dark);
    },
  );
}
