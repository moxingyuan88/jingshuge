import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('every theme style pairs a readable light and dark palette', () {
    for (final style in DeskThemeStyle.values) {
      final light = style.palette(Brightness.light);
      final dark = style.palette(Brightness.dark);
      expect(light.brightness, Brightness.light, reason: style.name);
      expect(dark.brightness, Brightness.dark, reason: style.name);
      expect(light.paper, isNot(dark.paper), reason: style.name);
      expect(
        light.cinnabar,
        isNot(dark.cinnabar),
        reason: '${style.name} 的明暗主色应各自适配',
      );
      expect(
        (light.cinnabar.computeLuminance() - light.paper.computeLuminance())
            .abs(),
        greaterThan(.2),
        reason: '${style.name} 浅色主色与纸面需有明显亮度差',
      );
      expect(
        (dark.cinnabar.computeLuminance() - dark.paper.computeLuminance())
            .abs(),
        greaterThan(.2),
        reason: '${style.name} 深色主色与纸面需有明显亮度差',
      );
    }
  });

  test('theme styles are distinct and the default keeps the old palette', () {
    expect(DeskThemeStyle.values.map((style) => style.label).toSet(), {
      '赭石',
      '松绿',
      '墨蓝',
      '灰紫',
    });
    expect(
      DeskThemeStyle.ochre.palette(Brightness.light),
      same(DeskPalette.light),
    );
    expect(
      DeskThemeStyle.ochre.palette(Brightness.dark),
      same(DeskPalette.dark),
    );

    final accents = {
      for (final style in DeskThemeStyle.values)
        style.palette(Brightness.light).cinnabar,
    };
    expect(accents.length, DeskThemeStyle.values.length);
  });

  test('theme builders expose the selected palette to widgets', () {
    final theme = DeskTheme.lightFor(style: DeskThemeStyle.indigo);
    expect(
      theme.extension<DeskPalette>()!.cinnabar,
      DeskPalette.indigoLight.cinnabar,
    );
    expect(
      DeskTheme.darkFor(style: DeskThemeStyle.plum)
          .extension<DeskPalette>()!
          .cinnabar,
      DeskPalette.plumDark.cinnabar,
    );
  });

  test('theme keys decode with a safe fallback', () {
    expect(DeskThemeStyle.fromKey('jade'), DeskThemeStyle.jade);
    expect(DeskThemeStyle.fromKey('missing'), DeskThemeStyle.ochre);
    expect(DeskThemeStyle.fromKey(null), DeskThemeStyle.ochre);
    expect(
      DeskThemeStyle.fromKey('bad', fallback: DeskThemeStyle.plum),
      DeskThemeStyle.plum,
    );
  });
}
