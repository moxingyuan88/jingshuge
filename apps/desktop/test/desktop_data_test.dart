import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';

void main() {
  test('reader presets compose preset CSS before the user CSS', () {
    expect(ReaderProfile.fromId('missing'), ReaderProfile.generic);
    expect(ReaderProfile.fromId('wechat'), ReaderProfile.wechat);
    expect(ReaderProfile.generic.composeCss('p{color:red}'), 'p{color:red}');
    expect(
      ReaderProfile.wechat.composeCss(''),
      contains('body{margin:0;padding:0}'),
    );

    final composed = ReaderProfile.wechat.composeCss('body{margin:2em}');
    expect(
      composed.indexOf('body{margin:0'),
      lessThan(composed.indexOf('body{margin:2em}')),
    );
    expect(ReaderProfile.readest.mergeLines, isTrue);
    expect(ReaderProfile.readest.tocPage, isFalse);
  });

  test('reader presets are complete snapshots and generic never leaks css', () {
    expect(ReaderProfile.generic.readerLayout, 'standard');
    expect(ReaderProfile.generic.mergeLines, isFalse);
    expect(ReaderProfile.generic.tocPage, isFalse);
    expect(ReaderProfile.generic.css, isEmpty);
    expect(ReaderProfile.generic.composeCss(''), isEmpty);
    expect(ReaderProfile.generic.composeCss('p{margin:1em}'), 'p{margin:1em}');

    expect(ReaderProfile.wechat.readerLayout, 'no-indent');
    expect(ReaderProfile.wechat.mergeLines, isTrue);
    expect(ReaderProfile.wechat.tocPage, isFalse);
    expect(ReaderProfile.qqreader.readerLayout, 'standard');
    expect(ReaderProfile.duokan.readerLayout, 'no-indent');
    expect(ReaderProfile.readest.readerLayout, 'no-indent');
    for (final profile in ReaderProfile.values) {
      if (profile != ReaderProfile.generic) {
        expect(profile.mergeLines, isTrue);
        expect(profile.tocPage, isFalse);
        expect(profile.useDefaultMetrics, isTrue);
      }
      expect(profile.pageMarginTenths, inInclusiveRange(0, 40));
    }
    // Switching back to generic must not keep another preset's CSS rules.
    final afterWechat = ReaderProfile.generic.composeCss('');
    expect(afterWechat, isNot(contains('margin:0')));
  });

  test(
    'preferences decode legacy appearance and validate persisted values',
    () {
      final legacy = DesktopPreferences.decode('{"darkMode":true}');
      expect(legacy.themeMode, DeskThemeMode.dark);
      expect(legacy.fontFamily, '净书阁圆体');
      expect(legacy.defaultFormat, 'epub');
      expect(legacy.effectiveOutputDirectory, isNotEmpty);

      const legacyFonts = <String, String>{
        'Source Han Sans SC': '净书阁圆体',
        'Source Han Serif SC': '净书阁宋体',
        'LXGW WenKai': '净书阁楷体',
        'Zhuque Fangsong': '净书阁仿宋',
        '975Maru SC': '净书阁圆体',
      };
      for (final entry in legacyFonts.entries) {
        final prefs = DesktopPreferences.decode(
          jsonEncode(<String, Object?>{'fontFamily': entry.key}),
        );
        expect(prefs.fontFamily, entry.value);
      }

      final kfx = DesktopPreferences.decode(
        jsonEncode(<String, Object?>{'defaultFormat': 'kfx'}),
      );
      expect(kfx.defaultFormat, 'kfx');

      final invalid = DesktopPreferences.decode(
        jsonEncode(<String, Object?>{
          'version': 2,
          'themeMode': 'neon',
          'themeStyle': 'neon',
          'fontFamily': 'missing',
          'fontScale': 4,
          'outputDirectory': 5,
          'defaultFormat': 'pdf',
          'defaultFont': 'missing',
          'layoutFontSize': 999,
          'layoutLineHeight': 0,
          'layoutMargin': 999,
          'layoutIndent': 999,
          'readerProfile': 'unknown',
          'tocPage': 'yes',
          'customCss': 'x' * 70000,
          'coverStyle': 'missing',
          'coverPalette': 'missing',
          'protectedWords': 'x',
          'customAdWords': 'x',
          'customAllowLines': 5,
          'customRules': <String, Object?>{},
        }),
      );
      expect(invalid.themeMode, DeskThemeMode.system);
      expect(invalid.themeStyle, DeskThemeStyle.ochre);
      expect(invalid.fontFamily, '净书阁圆体');
      expect(invalid.fontScale, 1);
      expect(invalid.outputDirectory, '');
      expect(invalid.defaultFormat, 'epub');
      expect(invalid.defaultFont, 'none');
      expect(invalid.layoutFontSize, 100);
      expect(invalid.layoutLineHeight, 180);
      expect(invalid.layoutMargin, 11);
      expect(invalid.layoutIndent, 20);
      expect(invalid.readerProfile, ReaderProfile.generic);
      expect(invalid.tocPage, isFalse);
      expect(invalid.coverStyle, 'bind');
      expect(invalid.coverPalette, 'xuan');
      expect(invalid.protectedWords, isEmpty);
      expect(invalid.customAdWords, isEmpty);
      expect(invalid.customAllowLines, isEmpty);
      expect(invalid.customRules, isEmpty);

      final value = const DesktopPreferences(
        themeMode: DeskThemeMode.dark,
        themeStyle: DeskThemeStyle.plum,
        fontFamily: '净书阁楷体',
        fontScale: 1.2,
        outputDirectory: 'synthetic/out',
        defaultFormat: 'txt',
        defaultFont: 'kai',
        layoutFontSize: 125,
        layoutLineHeight: 200,
        layoutMargin: 16,
        layoutIndent: 15,
        readerProfile: ReaderProfile.wechat,
        tocPage: true,
        coverStyle: 'qinglv',
        coverPalette: 'dai',
        protectedWords: ['整行保留一', '整行保留二'],
        customAdWords: ['广告词一', '广告词二'],
        customAllowLines: ['整行白名单'],
        customRules: ['广告 => 推广', r'/测试\d+/ => 内容$1'],
      ).encode();
      final decoded = DesktopPreferences.decode(value);
      expect(decoded.themeMode, DeskThemeMode.dark);
      expect(decoded.themeStyle, DeskThemeStyle.plum);
      expect(decoded.fontFamily, '净书阁楷体');
      expect(decoded.fontScale, 1.2);
      expect(decoded.outputDirectory, 'synthetic/out');
      expect(decoded.defaultFormat, 'txt');
      expect(decoded.defaultFont, 'kai');
      expect(decoded.layoutFontSize, 125);
      expect(decoded.layoutLineHeight, 200);
      expect(decoded.layoutMargin, 16);
      expect(decoded.layoutIndent, 15);
      expect(decoded.readerProfile, ReaderProfile.wechat);
      expect(decoded.tocPage, isTrue);
      expect(decoded.coverStyle, 'qinglv');
      expect(decoded.coverPalette, 'dai');
      expect(decoded.protectedWords, ['整行保留一', '整行保留二']);
      expect(decoded.customAdWords, ['广告词一', '广告词二']);
      expect(decoded.customAllowLines, ['整行白名单']);
      expect(decoded.customRules, ['广告 => 推广', r'/测试\d+/ => 内容$1']);
      expect(decoded.customCleanupEntries, [
        '\u001fad:广告词一',
        '\u001fad:广告词二',
        '\u001fallow:整行白名单',
        '\u001frule:广告 => 推广',
        '\u001frule:/测试\\d+/ => 内容\$1',
      ]);
      expect(decoded.allowlistWithCustom(['保护']), [
        '保护',
        '\u001fad:广告词一',
        '\u001fad:广告词二',
        '\u001fallow:整行白名单',
        '\u001frule:广告 => 推广',
        '\u001frule:/测试\\d+/ => 内容\$1',
      ]);
    },
  );

  test('cover styles default to the first choice and migrate preview keys', () {
    expect(const DesktopPreferences().coverStyle, deskCoverStyles.keys.first);
    expect(deskCoverStyles.keys, [
      'bind',
      'jian',
      'horizon',
      'scroll',
      'gong',
      'shuimo',
      'qinglv',
      'bamboo',
    ]);
    expect(deskCoverPalettes.keys, ['xuan', 'silk', 'dai', 'zhu', 'mo']);
    const aliases = <String, String>{
      'label': 'bind',
      'ruled': 'jian',
      'mountain': 'qinglv',
      'gold': 'gong',
      'ink': 'shuimo',
      'scroll': 'scroll',
      'bamboo': 'bamboo',
      'missing': 'bind',
    };
    for (final entry in aliases.entries) {
      final prefs = DesktopPreferences.decode(
        jsonEncode(<String, Object?>{
          'coverStyle': entry.key,
          'coverPalette': entry.key == 'label' ? 'jin' : 'xuan',
        }),
      );
      expect(prefs.coverStyle, entry.value);
      expect(prefs.coverPalette, entry.key == 'label' ? 'silk' : 'xuan');
    }
    final encoded = const DesktopPreferences(
      coverStyle: 'horizon',
      coverPalette: 'silk',
    ).encode();
    final decoded = DesktopPreferences.decode(encoded);
    expect(decoded.coverStyle, 'horizon');
    expect(decoded.coverPalette, 'silk');
  });

  test(
    'history and plans are bounded and stored without changing source files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jingshuge-store-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/source.txt')
        ..writeAsStringSync('原文');
      final store = DesktopStore(Directory('${directory.path}/appdata'));
      await store.writePreferences(
        const DesktopPreferences(
          themeMode: DeskThemeMode.dark,
          fontFamily: '净书阁黑体',
          fontScale: 1.2,
        ),
      );
      final prefs = await DesktopStore(store.directory).readPreferences();
      expect(prefs.themeMode, DeskThemeMode.dark);
      expect(prefs.fontFamily, '净书阁黑体');
      expect(prefs.fontScale, 1.2);
      for (var i = 0; i < 105; i++) {
        await store.addHistory({
          'output': 'output-$i',
          'timestamp': '$i',
          'manual': '原文',
        });
      }
      expect((await store.history()).length, 100);
      expect((await store.history()).first['output'], 'output-104');
      expect((await store.history()).first, isNot(contains('manual')));
      await store.savePlan({'name': '方案', 'version': 1});
      await store.savePlan({'name': '方案', 'version': 1, 'changed': true});
      expect((await store.plans()).single['changed'], isTrue);
      await store.deletePlan('方案');
      expect(await store.plans(), isEmpty);
      for (var i = 0; i < 51; i++) {
        await store.savePlan({'name': 'plan-$i', 'version': 1});
      }
      final plans = await DesktopStore(store.directory).plans();
      expect(plans, hasLength(50));
      expect(plans.last['name'], 'plan-1');
      await store.clearPlans();
      expect(await store.plans(), isEmpty);
      await store.clearHistory();
      expect(await store.history(), isEmpty);
      expect(await source.readAsString(), '原文');
    },
  );

  test('safe file base handles reserved device names with extensions', () {
    expect(safeExportFileBase('CON.txt'), '净书阁-CON.txt');
    expect(safeExportFileBase('com1.tar.gz'), '净书阁-com1.tar.gz');
    expect(safeExportFileBase('正常书名.'), '正常书名');
    expect(safeExportFileBase('  '), '未命名');
    expect(safeExportFileBase('a<b>c'), 'a b c');
  });

  test(
    'legacy desktop data migrates once without overwriting new files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jingshuge-migrate-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final legacy = Directory('${directory.path}/.jingshuge');
      await legacy.create(recursive: true);
      await File('${legacy.path}/preferences.json')
          .writeAsString('{"version":2,"themeMode":"dark"}');
      await File('${legacy.path}/history.json')
          .writeAsString('[{"output":"old.txt","timestamp":"1"}]');
      await File('${legacy.path}/plans.json').writeAsString('[{"name":"旧方案"}]');
      final reports = Directory('${legacy.path}/reports');
      await reports.create();
      await File('${reports.path}/one.json').writeAsString('{"ok":true}');

      final storeDirectory = Directory('${directory.path}/appdata/JingShuGe');
      await storeDirectory.create(recursive: true);
      await File('${storeDirectory.path}/preferences.json')
          .writeAsString('{"version":2,"themeMode":"light"}');
      final store = DesktopStore(storeDirectory);

      expect(
        await migrateLegacyDesktopData(store, legacyDirectory: legacy),
        isTrue,
      );
      expect((await store.readPreferences()).themeMode, DeskThemeMode.light);
      expect((await store.history()).single['output'], 'old.txt');
      expect((await store.plans()).single['name'], '旧方案');
      expect(
        await File('${storeDirectory.path}/reports/one.json').readAsString(),
        '{"ok":true}',
      );
      expect(await legacy.exists(), isTrue);
      expect(
        await migrateLegacyDesktopData(store, legacyDirectory: legacy),
        isFalse,
      );
    },
  );

  test(
    'corrupted settings and lists are quarantined before falling back',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jingshuge-corrupt-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = DesktopStore(Directory('${directory.path}/appdata'));
      await store.directory.create(recursive: true);
      final preferences = File('${store.directory.path}/preferences.json')
        ..writeAsStringSync('{bad');
      final history = File('${store.directory.path}/history.json')
        ..writeAsStringSync('{"not":"a list"}');
      final plans = File('${store.directory.path}/plans.json')
        ..writeAsStringSync('[broken');

      expect((await store.readPreferences()).themeMode, DeskThemeMode.system);
      expect(await store.history(), isEmpty);
      expect(await store.plans(), isEmpty);
      expect(preferences.existsSync(), isFalse);
      expect(history.existsSync(), isFalse);
      expect(plans.existsSync(), isFalse);
      final backups = store.directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.contains('.bad-'))
          .toList();
      expect(backups.length, 3);
      expect(backups.any((file) => file.readAsStringSync() == '{bad'), isTrue);
      await store.addHistory({'output': 'fresh.txt', 'timestamp': '2'});
      expect((await store.history()).single['output'], 'fresh.txt');
    },
  );
}
