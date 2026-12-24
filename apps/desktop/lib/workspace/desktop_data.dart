import 'dart:convert';
import 'dart:io';

import 'package:jingshuge_reader_profile/reader_profile.dart';

import 'cover_styles.dart';
import 'desk_theme.dart';

export 'cover_styles.dart';

export 'package:jingshuge_reader_profile/reader_profile.dart';

part 'desktop_preferences.dart';
part 'desktop_store.dart';
part 'session_codec.dart';

const kAppVersion = '2.5.0';

/// Export formats shared by settings, saved review plans and the export step.
/// AZW3 and KFX are generated from the formatted EPUB through the bundled boko.
const deskExportFormats = <String>['epub', 'azw3', 'kfx', 'txt'];

String normalizeDeskFormat(Object? value) =>
    value is String && deskExportFormats.contains(value) ? value : 'epub';

/// Theme preference. "system" follows Windows' app theme.
enum DeskThemeMode { system, light, dark }

/// Font choices shared by the settings drawer, the layout step and EPUB export.
/// The key is persisted; the label and asset belong to the Flutter front end.
const deskFontPresets =
    <
      String,
      ({String label, String? family, String? asset, String? extension})
    >{
      'none': (label: '系统宋体（不嵌入）', family: null, asset: null, extension: null),
      'song': (
        label: '宋体',
        family: '净书阁宋体',
        asset: 'assets/fonts/songti.otf',
        extension: 'otf',
      ),
      'hei': (
        label: '黑体',
        family: '净书阁黑体',
        asset: 'assets/fonts/heiti.otf',
        extension: 'otf',
      ),
      'kai': (
        label: '楷体',
        family: '净书阁楷体',
        asset: 'assets/fonts/kaiti.ttf',
        extension: 'ttf',
      ),
      'fang': (
        label: '仿宋',
        family: '净书阁仿宋',
        asset: 'assets/fonts/fangsong.ttf',
        extension: 'ttf',
      ),
      'yuan': (
        label: '圆体',
        family: '净书阁圆体',
        asset: 'assets/fonts/yuanti.ttf',
        extension: 'ttf',
      ),
    };

const _fontFamilies = <String>{
  '净书阁黑体',
  '净书阁宋体',
  '净书阁楷体',
  '净书阁仿宋',
  '净书阁圆体',
  'Microsoft YaHei UI',
  'SimSun',
  'KaiTi',
};

const _defaultInterfaceFont = DeskType.round;

/// Earlier 2.0.2 previews stored upstream font names; keep those preferences valid.
const _legacyFontFamilies = <String, String>{
  'Source Han Sans SC': '净书阁黑体',
  'Source Han Serif SC': '净书阁宋体',
  'LXGW WenKai': '净书阁楷体',
  'Zhuque Fangsong': '净书阁仿宋',
  '975Maru SC': '净书阁圆体',
};

String normalizeDeskFontFamily(Object? value) {
  if (value is! String) return _defaultInterfaceFont;
  final migrated = _legacyFontFamilies[value] ?? value;
  return _fontFamilies.contains(migrated) ? migrated : _defaultInterfaceFont;
}

String defaultOutputDirectory() {
  final profile = Platform.environment['USERPROFILE'];
  if (profile != null && profile.trim().isNotEmpty) {
    return '$profile${Platform.pathSeparator}Documents${Platform.pathSeparator}净书阁';
  }
  return '${Directory.current.path}${Platform.pathSeparator}净书阁导出';
}

/// Sanitize a book title into a Windows-safe file base name. Reserved device
/// names are detected on the stem before the first dot (`CON.txt` included).
String safeExportFileBase(String input) {
  var value = input
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  value = value.replaceFirst(RegExp(r'[. ]+$'), '');
  if (value.isEmpty) return '未命名';
  if (RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\..*)?$',
    caseSensitive: false,
  ).hasMatch(value)) {
    return '净书阁-$value';
  }
  return value;
}

/// Old 1.1.9 data directory (`JINGSHUGE_HOME` or `~/.jingshuge`).
Directory? legacyDesktopDirectory({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final override = env['JINGSHUGE_HOME']?.trim();
  if (override != null && override.isNotEmpty) return Directory(override);
  final home = env['USERPROFILE']?.trim() ?? env['HOME']?.trim() ?? '';
  if (home.isEmpty) return null;
  return Directory('$home${Platform.pathSeparator}.jingshuge');
}

/// Copy missing settings/history/plans from the 1.1.9 directory once.
/// Existing new files are never overwritten and the legacy directory is read-only.
Future<bool> migrateLegacyDesktopData(
  DesktopStore store, {
  Directory? legacyDirectory,
  Map<String, String>? environment,
}) async {
  try {
    final legacy =
        legacyDirectory ?? legacyDesktopDirectory(environment: environment);
    if (legacy == null) return false;
    if (legacy.path == store.directory.path) return false;
    if (!await legacy.exists()) return false;
    await store.directory.create(recursive: true);
    return await store._withWriteLock(() async {
      final marker = File(
        '${store.directory.path}${Platform.pathSeparator}.legacy-migrated',
      );
      if (await marker.exists()) return false;
      var copied = false;
      for (final name in const [
        'preferences.json',
        'history.json',
        'plans.json',
      ]) {
        final source = File('${legacy.path}${Platform.pathSeparator}$name');
        final target = File(
          '${store.directory.path}${Platform.pathSeparator}$name',
        );
        if (!await source.exists() || await target.exists()) continue;
        final temporary = File('${target.path}.$pid.tmp');
        await temporary.writeAsString(await source.readAsString(), flush: true);
        await temporary.rename(target.path);
        copied = true;
      }
      final reportsSource = Directory(
        '${legacy.path}${Platform.pathSeparator}reports',
      );
      final reportsTarget = Directory(
        '${store.directory.path}${Platform.pathSeparator}reports',
      );
      if (await reportsSource.exists() && !await reportsTarget.exists()) {
        await _copyDirectory(reportsSource, reportsTarget);
        copied = true;
      }
      await marker.writeAsString(
        DateTime.now().toUtc().toIso8601String(),
        flush: true,
      );
      return copied;
    });
  } on Object {
    return false;
  }
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  await for (final entity in source.list(followLinks: false)) {
    final name = entity.path.split(Platform.pathSeparator).last;
    if (entity is Directory) {
      await _copyDirectory(
        entity,
        Directory('${target.path}${Platform.pathSeparator}$name'),
      );
    } else if (entity is File) {
      final destination = File('${target.path}${Platform.pathSeparator}$name');
      if (!await destination.exists()) {
        await entity.copy(destination.path);
      }
    }
  }
}
