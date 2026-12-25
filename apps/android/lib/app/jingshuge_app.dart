import 'dart:async';

import 'package:flutter/services.dart';
import 'package:jingshuge_cover_art/theme_crossfade.dart';
import 'package:material_ui/material_ui.dart';

import '../core/engine/engine_gateway.dart';
import '../core/platform/app_platform.dart';
import '../core/settings/app_settings.dart';
import '../core/update/update_check.dart';
import '../features/home/home_page.dart';
import 'app_theme.dart';
import 'system_bars.dart';

/// Root widget for the Android framework.
class JingShuGeApp extends StatefulWidget {
  const JingShuGeApp({
    super.key,
    required this.platform,
    this.initialSettings,
    this.updateChecker,
    this.engine,
  });

  final AppPlatform platform;

  /// Test hook: skip reading `settings.json` and start from these settings.
  final AppSettings? initialSettings;

  /// Test hook: replaces the HTTP update checker.
  final UpdateChecker? updateChecker;

  /// Test hook: replaces the shared Rust engine gateway.
  final EngineGateway? engine;

  @override
  State<JingShuGeApp> createState() => _JingShuGeAppState();
}

class _JingShuGeAppState extends State<JingShuGeApp> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  AppSettings _settings = const AppSettings();
  AppSettingsStore? _store;
  Future<void> _pendingSave = Future<void>.value();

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
    unawaited(_maybeAutoCheckUpdate());
  }

  Future<void> _persistSettings() {
    final store = _store;
    if (store == null) return Future<void>.value();
    // 连续切换明暗和主题时，避免多次写入争用同一个临时文件。
    final next = _settings;
    return _pendingSave = _pendingSave.then((_) async {
      try {
        await store.write(next);
      } on Object {
        // 写入失败不影响当前界面，也不阻塞后续保存。
      }
    });
  }

  /// 启动时最多每七天查询一次版本信息；只提示新版本，不自动下载或安装。
  ///
  /// 只有拿到确定结果（已是最新、有更新或本地版本更高）才记录检查时间；
  /// 离线、超时或响应异常不计入七天周期，下次启动仍会重试。
  Future<void> _maybeAutoCheckUpdate() async {
    if (!_settings.autoCheckUpdates ||
        !automaticUpdateDue(_settings.lastUpdateCheckAt)) {
      return;
    }
    final result = await (widget.updateChecker ?? const UpdateChecker())
        .check();
    if (result.state != UpdateCheckState.error &&
        result.state != UpdateCheckState.unconfigured) {
      _markUpdateChecked();
    }
    if (!mounted || result.state != UpdateCheckState.newer) return;
    _messengerKey.currentState?.showSnackBar(
      SnackBar(content: Text('发现新版本 ${result.latest}，可在设置中查看。')),
    );
  }

  Future<void> _changeThemeStyle(AppThemeStyle style) async {
    if (style == _settings.themeStyle) return;
    setState(() => _settings = _settings.copyWith(themeStyle: style));
    await _persistSettings();
  }

  Future<void> _changeThemeMode(ThemeMode mode) async {
    if (mode == _settings.themeMode) return;
    setState(() => _settings = _settings.copyWith(themeMode: mode));
    await _persistSettings();
  }

  Future<void> _changeAutoCheckUpdates(bool value) async {
    if (value == _settings.autoCheckUpdates) return;
    setState(() => _settings = _settings.copyWith(autoCheckUpdates: value));
    await _persistSettings();
  }

  Future<void> _changeSimpleMode(bool value) async {
    if (value == _settings.simpleMode) return;
    setState(() => _settings = _settings.copyWith(simpleMode: value));
    await _persistSettings();
  }

  Future<void> _changeFontKey(String fontKey) async {
    final normalized = normalizeAppFontKey(fontKey);
    if (normalized == _settings.fontKey) return;
    setState(() => _settings = _settings.copyWith(fontKey: normalized));
    await _persistSettings();
  }

  void _markUpdateChecked() {
    setState(
      () => _settings = _settings.copyWith(
        lastUpdateCheckAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    unawaited(_persistSettings());
  }

  @override
  Widget build(BuildContext context) {
    return ThemeCrossfade(
      themeMode: _settings.themeMode,
      transitionKey: _settings.themeStyle,
      builder: (context, brightness) => MaterialApp(
        title: '净书阁',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: _messengerKey,
        theme: buildAppTheme(
          Brightness.light,
          style: _settings.themeStyle,
          fontKey: _settings.fontKey,
        ),
        darkTheme: buildAppTheme(
          Brightness.dark,
          style: _settings.themeStyle,
          fontKey: _settings.fontKey,
        ),
        // Live app sits in one coherent target theme while ThemeCrossfade
        // fades the previous theme's full screenshot out over it. This avoids
        // inputDecorationTheme snapping and brightness-painter jumps together.
        themeMode: brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light,
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: appOverlayStyle(brightness),
          child: child ?? const SizedBox.shrink(),
        ),
        home: HomePage(
          platform: widget.platform,
          engine: widget.engine,
          simpleMode: _settings.simpleMode,
          onSimpleModeChanged: _changeSimpleMode,
          themeStyle: _settings.themeStyle,
          onThemeStyleChanged: _changeThemeStyle,
          themeMode: _settings.themeMode,
          onThemeModeChanged: _changeThemeMode,
          autoCheckUpdates: _settings.autoCheckUpdates,
          onAutoCheckUpdatesChanged: _changeAutoCheckUpdates,
          fontKey: _settings.fontKey,
          onFontKeyChanged: _changeFontKey,
          onUpdateChecked: _markUpdateChecked,
          updateChecker: widget.updateChecker,
        ),
      ),
    );
  }
}
