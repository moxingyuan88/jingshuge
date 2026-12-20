import 'dart:convert';
import 'dart:io';

import '../../app/app_theme.dart';

/// 应用级设置。目前只有界面主题，后续可继续追加。
class AppSettings {
  const AppSettings({this.themeStyle = AppThemeStyle.ochre});

  final AppThemeStyle themeStyle;

  AppSettings copyWith({AppThemeStyle? themeStyle}) =>
      AppSettings(themeStyle: themeStyle ?? this.themeStyle);

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version is num && version > 1) return const AppSettings();
    return AppSettings(themeStyle: AppThemeStyle.fromKey(json['themeStyle']));
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'themeStyle': themeStyle.name,
  };
}

/// 把设置保存到应用私有目录的 `settings.json`。
///
/// 写入先落到临时文件再替换，读取失败或结构不合法时回落到默认设置，
/// 不会因为设置文件损坏而阻止应用启动。
class AppSettingsStore {
  AppSettingsStore(Directory directory)
    : _file = File('${directory.path}${Platform.pathSeparator}settings.json');

  final File _file;

  Future<AppSettings> read() async {
    try {
      if (!await _file.exists()) return const AppSettings();
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is! Map<String, dynamic>) return const AppSettings();
      return AppSettings.fromJson(decoded);
    } on Object {
      return const AppSettings();
    }
  }

  Future<void> write(AppSettings settings) async {
    await _file.parent.create(recursive: true);
    final temporary = File('${_file.path}.tmp');
    await temporary.writeAsString(jsonEncode(settings.toJson()), flush: true);
    if (await _file.exists()) await _file.delete();
    await temporary.rename(_file.path);
  }
}
