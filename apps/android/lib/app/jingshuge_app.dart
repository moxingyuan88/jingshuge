import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform/app_platform.dart';
import '../core/settings/app_settings.dart';
import '../features/home/home_page.dart';
import 'app_theme.dart';
import 'system_bars.dart';

/// Root widget for the Android framework.
class JingShuGeApp extends StatefulWidget {
  const JingShuGeApp({super.key, required this.platform, this.initialSettings});

  final AppPlatform platform;

  /// Test hook: skip reading `settings.json` and start from these settings.
  final AppSettings? initialSettings;

  @override
  State<JingShuGeApp> createState() => _JingShuGeAppState();
}

class _JingShuGeAppState extends State<JingShuGeApp> {
  AppSettings _settings = const AppSettings();
  AppSettingsStore? _store;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSettings;
    if (initial != null) {
      _settings = initial;
    } else {
      unawaited(_loadSettings());
    }
  }

  Future<void> _loadSettings() async {
    final directory = await widget.platform.dataDirectory();
    if (directory == null || !mounted) return;
    final store = AppSettingsStore(directory);
    final settings = await store.read();
    if (!mounted) return;
    setState(() {
      _store = store;
      _settings = settings;
    });
  }

  Future<void> _changeThemeStyle(AppThemeStyle style) async {
    if (style == _settings.themeStyle) return;
    setState(() => _settings = _settings.copyWith(themeStyle: style));
    final store = _store;
    if (store == null) return;
    try {
      await store.write(_settings);
    } on Object {
      // 保存失败时主题仍在本次使用期间生效，下次启动回落到上次成功的设置。
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '净书阁',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light, style: _settings.themeStyle),
      darkTheme: buildAppTheme(Brightness.dark, style: _settings.themeStyle),
      themeMode: ThemeMode.system,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: appOverlayStyle(Theme.of(context).brightness),
        child: child ?? const SizedBox.shrink(),
      ),
      home: HomePage(
        platform: widget.platform,
        themeStyle: _settings.themeStyle,
        onThemeStyleChanged: _changeThemeStyle,
      ),
    );
  }
}
