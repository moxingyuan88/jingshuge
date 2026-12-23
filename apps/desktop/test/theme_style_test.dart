import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/desk_chrome.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  final lighter = first > second ? first : second;
  final darker = first > second ? second : first;
  return (lighter + .05) / (darker + .05);
}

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

  test('theme styles are distinct and both apps share the same colors', () {
    expect(DeskThemeStyle.values.map((style) => style.label).toSet(), {
      '丹霞',
      '竹影',
      '海上月',
      '花信',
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

  test('all theme text and primary actions meet contrast targets', () {
    for (final style in DeskThemeStyle.values) {
      for (final brightness in Brightness.values) {
        final palette = style.palette(brightness);
        final shared = AppThemeStyle.fromKey(style.name).colorsFor(brightness);
        expect(palette.paper, shared.paper);
        expect(palette.cinnabar, shared.primary);
        expect(palette.jade, shared.secondary);
        expect(
          _contrast(palette.ink, palette.card),
          greaterThanOrEqualTo(7),
          reason: '${style.name} $brightness 主文字',
        );
        expect(
          _contrast(palette.inkSoft, palette.card),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} $brightness 次级文字',
        );
        expect(
          _contrast(palette.inkFaint, palette.card),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} $brightness 辅助文字',
        );
        expect(
          _contrast(
            palette.cinnabar,
            Color.alphaBlend(palette.cinnabarWash, palette.card),
          ),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} $brightness 选中项',
        );
        expect(
          _contrast(palette.inkFaint, palette.cardRaised),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} $brightness 输入框提示',
        );
        expect(
          _contrast(palette.onAccent, palette.cinnabar),
          greaterThanOrEqualTo(4.5),
          reason: '${style.name} $brightness 主按钮',
        );
      }
    }
  });

  testWidgets('notices stay readable on light and dark surfaces', (
    tester,
  ) async {
    for (final style in DeskThemeStyle.values) {
      for (final theme in [
        DeskTheme.lightFor(style: style),
        DeskTheme.darkFor(style: style),
      ]) {
        final palette = theme.extension<DeskPalette>()!;
        await tester.pumpWidget(
          Theme(
            data: theme,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Column(
                children: [
                  for (final kind in DeskNoticeKind.values)
                    DeskNotice(kind.name, kind: kind),
                ],
              ),
            ),
          ),
        );
        for (final kind in DeskNoticeKind.values) {
          final message = find.text(kind.name);
          final text = tester.widget<Text>(message).style!.color!;
          final box = tester.widget<Container>(
            find.ancestor(of: message, matching: find.byType(Container)),
          );
          final fill = (box.decoration! as BoxDecoration).color!;
          for (final surface in [
            palette.paper,
            palette.card,
            palette.cardRaised,
          ]) {
            expect(
              _contrast(text, Color.alphaBlend(fill, surface)),
              greaterThanOrEqualTo(4.5),
              reason: '${style.name} ${theme.brightness} ${kind.name} 提示',
            );
          }
        }
      }
    }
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
