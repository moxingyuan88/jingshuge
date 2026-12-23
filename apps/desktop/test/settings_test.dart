import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(
  ValueNotifier<DesktopPreferences> preferences, {
  DesktopStore? store,
  Future<String?> Function(DesktopPreferences preferences)? validator,
}) => ValueListenableBuilder<DesktopPreferences>(
  valueListenable: preferences,
  builder: (context, value, _) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: DeskTheme.lightFor(
      fontFamily: value.fontFamily,
      style: value.themeStyle,
    ),
    darkTheme: DeskTheme.darkFor(
      fontFamily: value.fontFamily,
      style: value.themeStyle,
    ),
    themeMode: switch (value.themeMode) {
      DeskThemeMode.system => ThemeMode.system,
      DeskThemeMode.light => ThemeMode.light,
      DeskThemeMode.dark => ThemeMode.dark,
    },
    home: DeskHome(
      engineConnected: true,
      preferences: value,
      onPreferencesChanged: (next) => preferences.value = next,
      store: store,
      customCleanupValidator: validator,
    ),
  ),
);

void main() {
  testWidgets('settings drawer changes theme, output, layout and words', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final preferences = ValueNotifier<DesktopPreferences>(
      const DesktopPreferences(
        outputDirectory: r'C:\示例\输出',
        themeMode: DeskThemeMode.light,
      ),
    );
    addTearDown(preferences.dispose);
    await tester.pumpWidget(_host(preferences));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);

    await tester.tap(find.text('KFX'));
    await tester.pumpAndSettle();
    expect(preferences.value.defaultFormat, 'kfx');

    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(preferences.value.themeMode, DeskThemeMode.dark);
    expect(
      Theme.of(tester.element(find.text('设置'))).brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('竹影'));
    await tester.pumpAndSettle();
    expect(preferences.value.themeStyle, DeskThemeStyle.jade);
    expect(
      Theme.of(tester.element(find.text('设置')))
          .extension<DeskPalette>()!
          .cinnabar,
      DeskPalette.jadeDark.cinnabar,
    );

    await tester.enterText(
      find.byKey(const ValueKey('settings-output')),
      r'C:\示例\新目录',
    );
    await tester.pumpAndSettle();
    expect(preferences.value.outputDirectory, r'C:\示例\新目录');
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(preferences.value.outputDirectory, '');

    await tester.tap(find.text('排版与目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认加入正文目录页'));
    await tester.pumpAndSettle();
    expect(preferences.value.tocPage, isTrue);

    await tester.tap(find.text('正文清理'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('settings-words')),
      '保护一\n保护二',
    );
    await tester.tap(find.text('保存词表'));
    await tester.pumpAndSettle();
    expect(preferences.value.protectedWords, ['保护一', '保护二']);

    await tester.ensureVisible(find.byKey(const ValueKey('settings-ad-words')));
    await tester.enterText(
      find.byKey(const ValueKey('settings-ad-words')),
      '广告词一\n广告词二',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-allow-lines')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('settings-allow-lines')),
      '整行白名单',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-cleanup-rules')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('settings-cleanup-rules')),
      '广告 => 推广\n/测试\\d+/ => 内容\$1',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-save-custom')),
    );
    await tester.tap(find.byKey(const ValueKey('settings-save-custom')));
    await tester.pumpAndSettle();
    expect(preferences.value.customAdWords, ['广告词一', '广告词二']);
    expect(preferences.value.customAllowLines, ['整行白名单']);
    expect(preferences.value.customRules, ['广告 => 推广', r'/测试\d+/ => 内容$1']);

    await tester.tap(find.byTooltip('关闭设置'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid custom rules are rejected before preferences change', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final preferences = ValueNotifier<DesktopPreferences>(
      const DesktopPreferences(),
    );
    addTearDown(preferences.dispose);
    await tester.pumpWidget(_host(preferences));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('正文清理'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-cleanup-rules')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('settings-cleanup-rules')),
      '/[/ => 修复',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-save-custom')),
    );
    await tester.tap(find.byKey(const ValueKey('settings-save-custom')));
    await tester.pumpAndSettle();
    expect(preferences.value.customRules, isEmpty);
    expect(find.textContaining('正则无效'), findsOneWidget);

    var calls = 0;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      _host(
        preferences,
        validator: (next) async {
          calls++;
          expect(next.customRules, ['广告 => 推广']);
          return '自定义规则第 1 条正则无效：模拟错误';
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('正文清理'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-cleanup-rules')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('settings-cleanup-rules')),
      '广告 => 推广',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-save-custom')),
    );
    await tester.tap(find.byKey(const ValueKey('settings-save-custom')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(preferences.value.customRules, isEmpty);
    expect(find.text('自定义规则第 1 条正则无效：模拟错误'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unrelated preference changes keep unsaved cleanup drafts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final preferences = ValueNotifier<DesktopPreferences>(
      const DesktopPreferences(
        protectedWords: ['旧保护词'],
        themeMode: DeskThemeMode.light,
      ),
    );
    addTearDown(preferences.dispose);
    await tester.pumpWidget(_host(preferences));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('正文清理'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('settings-words')));
    await tester.enterText(
      find.byKey(const ValueKey('settings-words')),
      '未保存的新保护词',
    );
    await tester.tap(find.text('常用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('KFX'));
    await tester.pumpAndSettle();
    expect(preferences.value.defaultFormat, 'kfx');
    await tester.tap(find.text('正文清理'));
    await tester.pumpAndSettle();
    final words = tester.widget<TextField>(
      find.byKey(const ValueKey('settings-words')),
    );
    expect(words.controller!.text, '未保存的新保护词');
    await tester.ensureVisible(find.text('保存词表'));
    await tester.tap(find.text('保存词表'));
    await tester.pumpAndSettle();
    expect(preferences.value.protectedWords, ['未保存的新保护词']);
    expect(tester.takeException(), isNull);
  });
}
