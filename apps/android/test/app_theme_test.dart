import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  final lighter = first > second ? first : second;
  final darker = first > second ? second : first;
  return (lighter + .05) / (darker + .05);
}

void main() {
  test(
    'theme styles keep paired light and dark tones with readable controls',
    () {
      final lightPrimaries = <Color>{};
      for (final style in AppThemeStyle.values) {
        final light = buildAppTheme(Brightness.light, style: style).colorScheme;
        final dark = buildAppTheme(Brightness.dark, style: style).colorScheme;
        lightPrimaries.add(light.primary);
        for (final scheme in [light, dark]) {
          expect(
            _contrast(scheme.primary, scheme.surface),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            _contrast(scheme.onSecondary, scheme.secondary),
            greaterThanOrEqualTo(4.5),
          );
        }

        expect(light.primary, isNot(dark.primary), reason: style.name);
        expect(light.surface, isNot(dark.surface), reason: style.name);
        expect(
          _contrast(light.onSurface, light.surface),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} 浅色正文',
        );
        expect(
          _contrast(dark.onSurface, dark.surface),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} 深色正文',
        );
        expect(
          _contrast(light.onPrimary, light.primary),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} 浅色主按钮',
        );
        expect(
          _contrast(dark.onPrimary, dark.primary),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} 深色主按钮',
        );
        expect(
          light.surface,
          buildAppTheme(Brightness.light, style: style).scaffoldBackgroundColor,
        );
      }
      expect(lightPrimaries.length, AppThemeStyle.values.length);
      expect(AppThemeStyle.values.map((style) => style.label).toSet(), {
        '丹霞',
        '竹影',
        '海上月',
        '花信',
      });
    },
  );

  test('theme keys still decode with a safe fallback', () {
    expect(AppThemeStyle.fromKey('jade'), AppThemeStyle.jade);
    expect(AppThemeStyle.fromKey('missing'), AppThemeStyle.ochre);
    expect(AppThemeStyle.fromKey(null), AppThemeStyle.ochre);
  });
}
