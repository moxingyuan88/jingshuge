import 'dart:convert';
import 'dart:io';

import '../../app/app_theme.dart';

/// 应用级设置：界面主题与更新检查记录，保存在应用私有目录的 `settings.json`。
class AppSettings {
  const AppSettings({
    this.themeStyle = AppThemeStyle.ochre,
    this.autoCheckUpdates = true,
    this.lastUpdateCheckAt = '',
  });

  final AppThemeStyle themeStyle;

  /// 启动时是否最多每七天自动查询一次版本信息。
  final bool autoCheckUpdates;

  /// 最近一次检查更新的 UTC 时间（ISO-8601），空串表示尚未检查。
  final String lastUpdateCheckAt;

  AppSettings copyWith({
    AppThemeStyle? themeStyle,
    bool? autoCheckUpdates,
    String? lastUpdateCheckAt,
  }) => AppSettings(
    themeStyle: themeStyle ?? this.themeStyle,
    autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
    lastUpdateCheckAt: lastUpdateCheckAt ?? this.lastUpdateCheckAt,
  );

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version is num && version > 1) return const AppSettings();
    final autoCheck = json['autoCheckUpdates'];
    final lastCheck = json['lastUpdateCheckAt'];
    return AppSettings(
      themeStyle: AppThemeStyle.fromKey(json['themeStyle']),
      autoCheckUpdates: autoCheck is bool ? autoCheck : true,
      lastUpdateCheckAt: lastCheck is String && lastCheck.length <= 40
          ? lastCheck
          : '',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'themeStyle': themeStyle.name,
    'autoCheckUpdates': autoCheckUpdates,
    'lastUpdateCheckAt': lastUpdateCheckAt,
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
