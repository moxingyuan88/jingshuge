// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:jingshuge_cover_art/theme_crossfade.dart';

import 'src/rust/api.dart' as rust_api;
import 'src/rust/frb_generated.dart';
import 'workspace/book_inspection.dart';
import 'workspace/desk_home.dart';
import 'workspace/desktop_data.dart';
import 'workspace/desk_theme.dart';
import 'workspace/rust_book_inspection.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final resumeSession = args.contains('--resume-session');
  await _loadAppearance();

  Map<String, dynamic>? session;
  if (resumeSession) {
    try {
      session = await _desktopStore?.readSession();
    } on FileSystemException {
      debugPrint('暂时无法读取上次工作流程。');
    }
  }

  var engineConnected = false;
  try {
    final executableFolder = File(Platform.resolvedExecutable).parent;
    final library = File(
      '${executableFolder.path}${Platform.pathSeparator}jingshuge_engine.dll',
    );
    await RustLib.init(externalLibrary: ExternalLibrary.open(library.path));
    engineConnected =
        await rust_api.greeting(name: '书房') == '净书阁 Rust 引擎已就绪，书房';
  } on Object catch (error, stackTrace) {
    debugPrint('Rust engine connection failed: $error\n$stackTrace');
  }

  final homeKey = GlobalKey<DeskHomeState>();
  runApp(
    JingShuGeApp(
      homeKey: homeKey,
      engineConnected: engineConnected,
      inspectionService: engineConnected ? inspectBookWithRust : null,
      initialSession: session,
      customCleanupValidator: engineConnected ? _validateCustomCleanup : null,
    ),
  );
  _watchUpdateStop(homeKey);
}

Future<String?> _validateCustomCleanup(DesktopPreferences preferences) async {
  try {
    await rust_api.validateCustomCleanup(
      entries: preferences.customCleanupEntries,
    );
    return null;
  } on Object catch (error) {
    return engineFailure(error).message;
  }
}

bool _updateStopping = false;

void _watchUpdateStop(GlobalKey<DeskHomeState> homeKey) {
  final store = _desktopStore;
  if (store == null || !Platform.isWindows) return;
  Timer.periodic(const Duration(milliseconds: 250), (timer) async {
    if (_updateStopping || !store.updateStopRequestFile.existsSync()) return;
    _updateStopping = true;

    try {
      final stopped = await handleUpdateStopRequest(store, () async {
        final state = homeKey.currentState;
        if (state == null) throw StateError('工作流程尚未就绪');
        await state.flushSession();
      });
      if (stopped) {
        timer.cancel();
        exit(0);
      }
    } on Object catch (error) {
      debugPrint('Update stop request failed: $error');
    } finally {
      _updateStopping = false;
    }
  });
}

class JingShuGeApp extends StatelessWidget {
  const JingShuGeApp({
    super.key,
    this.homeKey,
    this.engineConnected = false,
    this.bookPicker,
    this.inspectionService,
    this.initialSession,
    this.customCleanupValidator,
  });

  final GlobalKey<DeskHomeState>? homeKey;
  final bool engineConnected;
  final BookPicker? bookPicker;
  final BookInspectionService? inspectionService;
  final Map<String, dynamic>? initialSession;
  final Future<String?> Function(DesktopPreferences preferences)?
  customCleanupValidator;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DesktopPreferences>(
      valueListenable: _appearance,
      builder: (context, preferences, _) {
        final themeMode = switch (preferences.themeMode) {
          DeskThemeMode.light => ThemeMode.light,
          DeskThemeMode.dark => ThemeMode.dark,
          DeskThemeMode.system => ThemeMode.system,
        };
        return ThemeCrossfade(
          themeMode: themeMode,
          transitionKey: preferences.themeStyle,
          builder: (context, brightness) => MaterialApp(
            title: '净书阁',
            debugShowCheckedModeBanner: false,
            theme: DeskTheme.lightFor(
              fontFamily: preferences.fontFamily,
              style: preferences.themeStyle,
            ),
            darkTheme: DeskTheme.darkFor(
              fontFamily: preferences.fontFamily,
              style: preferences.themeStyle,
            ),
            // ThemeCrossfade already switches from old pixels to new pixels
            // smoothly; underneath it the app uses one coherent target theme
            // so inputDecorationTheme and brightness painters never mismatch.
            themeMode: brightness == Brightness.dark
                ? ThemeMode.dark
                : ThemeMode.light,
            themeAnimationDuration: Duration.zero,
            builder: (context, child) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(
                  textScaler: _DesktopTextScaler(
                    media.textScaler,
                    preferences.fontScale,
                  ),
                ),
                child: child!,
              );
            },
            home: DeskHome(
              key: homeKey,
              engineConnected: engineConnected,
              bookPicker: bookPicker,
              inspectionService: inspectionService,
              preferences: preferences,
              onPreferencesChanged: _setPreferences,
              store: _desktopStore,
              initialSession: initialSession,
              customCleanupValidator: customCleanupValidator,
            ),
          ),
        );
      },
    );
  }
}

class _DesktopTextScaler extends TextScaler {
  const _DesktopTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;

  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;

  @override
  double get textScaleFactor => scale(14) / 14;
}

final _appearance = ValueNotifier<DesktopPreferences>(
  const DesktopPreferences(),
);
DesktopStore? _desktopStore;

Future<void> _loadAppearance() async {
  final appData = Platform.environment['APPDATA'];
  if (appData == null || appData.isEmpty) return;
  _desktopStore = DesktopStore(
    Directory('$appData${Platform.pathSeparator}JingShuGe'),
  );
  try {
    await migrateLegacyDesktopData(_desktopStore!);
  } on Object catch (error) {
    debugPrint('旧版数据迁移失败：$error');
  }
  try {
    _appearance.value = await _desktopStore!.readPreferences();
  } on FileSystemException {
    debugPrint('暂时无法读取本机设置。');
  }
}

Future<void> _setPreferences(DesktopPreferences next) async {
  await _applyPreferences(next);
}

Future<void> _applyPreferences(DesktopPreferences next) async {
  _appearance.value = next;
  try {
    await _desktopStore?.writePreferences(next);
  } on FileSystemException {
    debugPrint('无法保存外观设置，仅在本次使用期间生效。');
  }
}
