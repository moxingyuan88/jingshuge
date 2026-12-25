import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../../app/app_theme.dart';

/// 应用级设置：界面主题与更新检查记录，保存在应用私有目录的 `settings.json`。
class AppSettings {
  const AppSettings({
    this.themeStyle = AppThemeStyle.ochre,
    this.themeMode = ThemeMode.system,
    this.autoCheckUpdates = true,
    this.lastUpdateCheckAt = '',
    this.simpleMode = true,
    this.fontKey = 'round',
  });

  final AppThemeStyle themeStyle;
  final ThemeMode themeMode;

  /// 启动时是否最多每七天自动查询一次版本信息。
  final bool autoCheckUpdates;

  /// 最近一次检查更新的 UTC 时间（ISO-8601），空串表示尚未检查。
  final String lastUpdateCheckAt;

  /// 常驻快速模式：放入书稿，自动清理后直接导出。
  final bool simpleMode;

  /// 软件界面字体键：round / kai / sans / serif。
  final String fontKey;

  AppSettings copyWith({
    AppThemeStyle? themeStyle,
    ThemeMode? themeMode,
    bool? autoCheckUpdates,
    String? lastUpdateCheckAt,
    bool? simpleMode,
    String? fontKey,
  }) => AppSettings(
    themeStyle: themeStyle ?? this.themeStyle,
    themeMode: themeMode ?? this.themeMode,
    autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
    lastUpdateCheckAt: lastUpdateCheckAt ?? this.lastUpdateCheckAt,
    simpleMode: simpleMode ?? this.simpleMode,
    fontKey: normalizeAppFontKey(fontKey ?? this.fontKey),
  );

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version is num && version > 2) return const AppSettings();
    final autoCheck = json['autoCheckUpdates'];
    final lastCheck = json['lastUpdateCheckAt'];
    final simple = json['simpleMode'];
    return AppSettings(
      themeStyle: AppThemeStyle.fromKey(json['themeStyle']),
      themeMode: switch (json['themeMode']) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      autoCheckUpdates: autoCheck is bool ? autoCheck : true,
      lastUpdateCheckAt: lastCheck is String && lastCheck.length <= 40
          ? lastCheck
          : '',
      simpleMode: simple is bool ? simple : true,
      fontKey: normalizeAppFontKey(json['fontKey']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 2,
    'themeStyle': themeStyle.name,
    // 缺省即跟随系统，兼容已有设置。
    if (themeMode != ThemeMode.system) 'themeMode': themeMode.name,
    'autoCheckUpdates': autoCheckUpdates,
    'lastUpdateCheckAt': lastUpdateCheckAt,
    'simpleMode': simpleMode,
    'fontKey': normalizeAppFontKey(fontKey),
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
    // 直接替换已有设置文件，避免先删后改名之间丢失原设置。
    await temporary.rename(_file.path);
  }
}
