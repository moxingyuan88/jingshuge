import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/settings/app_settings.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('theme styles keep distinct accents in light and dark', () {
    final lightPrimaries = <int>{};
    for (final style in AppThemeStyle.values) {
      final light = buildAppTheme(Brightness.light, style: style);
      final dark = buildAppTheme(Brightness.dark, style: style);
      expect(light.brightness, Brightness.light, reason: style.name);
      expect(dark.brightness, Brightness.dark, reason: style.name);
      lightPrimaries.add(light.colorScheme.primary.toARGB32());
    }
    expect(lightPrimaries.length, AppThemeStyle.values.length);
    expect(AppThemeStyle.values.map((style) => style.name).toSet(), {
      'ochre',
      'jade',
      'indigo',
      'plum',
    });
  });

  test('theme keys decode with a safe fallback', () {
    expect(AppThemeStyle.fromKey('jade'), AppThemeStyle.jade);
    expect(AppThemeStyle.fromKey('missing'), AppThemeStyle.ochre);
    expect(AppThemeStyle.fromKey(null), AppThemeStyle.ochre);
    expect(
      AppThemeStyle.fromKey('bad', fallback: AppThemeStyle.plum),
      AppThemeStyle.plum,
    );
  });

  test('settings store round trips the selected theme style', () async {
    final directory = await Directory.systemTemp.createTemp(
      'jingshuge-settings',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = AppSettingsStore(directory);

    expect((await store.read()).themeStyle, AppThemeStyle.ochre);
    await store.write(const AppSettings(themeStyle: AppThemeStyle.indigo));
    expect((await store.read()).themeStyle, AppThemeStyle.indigo);
    await store.write(const AppSettings(themeStyle: AppThemeStyle.plum));
    expect((await store.read()).themeStyle, AppThemeStyle.plum);
    // 覆盖写直接替换原文件，不残留临时文件。
    final leftovers = directory
        .listSync()
        .map((entity) => entity.path)
        .where((path) => path.endsWith('.tmp'));
    expect(leftovers, isEmpty);
  });

  test('unreadable settings fall back to the default theme', () async {
    final directory = await Directory.systemTemp.createTemp(
      'jingshuge-settings',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File(
      '${directory.path}${Platform.pathSeparator}settings.json',
    );

    await file.writeAsString('{"version": 9, "themeStyle": "plum"}');
    expect(
      (await AppSettingsStore(directory).read()).themeStyle,
      AppThemeStyle.ochre,
    );

    await file.writeAsString('{"version": 1, "themeStyle": "neon"}');
    expect(
      (await AppSettingsStore(directory).read()).themeStyle,
      AppThemeStyle.ochre,
    );

    await file.writeAsString('not json');
    expect(
      (await AppSettingsStore(directory).read()).themeStyle,
      AppThemeStyle.ochre,
    );
  });

  test('settings JSON keeps only the supported keys', () {
    final encoded = jsonDecode(
      jsonEncode(const AppSettings(themeStyle: AppThemeStyle.jade).toJson()),
    );
    expect(encoded, {
      'version': 2,
      'themeStyle': 'jade',
      'autoCheckUpdates': true,
      'lastUpdateCheckAt': '',
      'simpleMode': true,
      'fontKey': 'round',
    });
  });

  test('interface font setting round trips and maps to font families', () {
    for (final key in ['round', 'kai', 'sans', 'serif']) {
      final encoded = const AppSettings().copyWith(fontKey: key).toJson();
      expect(AppSettings.fromJson(encoded).fontKey, key);
    }
    expect(AppSettings.fromJson(const {'fontKey': 'neon'}).fontKey, 'round');
    expect(AppSettings.fromJson(const {}).fontKey, 'round');
    expect(
      buildAppTheme(Brightness.light).textTheme.bodyMedium?.fontFamily,
      'JingShuGeRound',
    );
    expect(
      buildAppTheme(
        Brightness.light,
        fontKey: 'kai',
      ).textTheme.bodyMedium?.fontFamily,
      '净书阁楷体',
    );
    expect(
      buildAppTheme(
        Brightness.dark,
        fontKey: 'sans',
      ).textTheme.bodyMedium?.fontFamily,
      'sans-serif',
    );
    expect(
      buildAppTheme(
        Brightness.dark,
        fontKey: 'serif',
      ).textTheme.bodyMedium?.fontFamily,
      'serif',
    );
  });

  test('update check settings round trip and fall back safely', () async {
    final directory = await Directory.systemTemp.createTemp(
      'jingshuge-settings-update',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = AppSettingsStore(directory);

    await store.write(
      const AppSettings(
        themeStyle: AppThemeStyle.jade,
        autoCheckUpdates: false,
        lastUpdateCheckAt: '2026-12-21T10:00:00.000Z',
      ),
    );
    final restored = await store.read();
    expect(restored.themeStyle, AppThemeStyle.jade);
    expect(restored.autoCheckUpdates, isFalse);
    expect(restored.lastUpdateCheckAt, '2026-12-21T10:00:00.000Z');

    // 旧版 settings.json 只有主题字段时，更新检查保持默认开启。
    final file = File(
      '${directory.path}${Platform.pathSeparator}settings.json',
    );
    await file.writeAsString('{"version": 1, "themeStyle": "indigo"}');
    final legacy = await store.read();
    expect(legacy.themeStyle, AppThemeStyle.indigo);
    expect(legacy.autoCheckUpdates, isTrue);
    expect(legacy.lastUpdateCheckAt, '');
    expect(legacy.simpleMode, isTrue);

    await file.writeAsString(
      '{"version": 1, "autoCheckUpdates": "yes", "lastUpdateCheckAt": 42}',
    );
    final malformed = await store.read();
    expect(malformed.autoCheckUpdates, isTrue);
    expect(malformed.lastUpdateCheckAt, '');
  });
}
