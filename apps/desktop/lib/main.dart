// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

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
    session = await _desktopStore?.readSession();
  } else {
    // Only the installer's restart resumes a workflow; a normal launch starts
    // fresh and drops any leftover session from an earlier run.
    await _desktopStore?.clearSession();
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
      customCleanupValidator: engineConnected
          ? _validateCustomCleanup
          : null,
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
    if (error is String) return error;
    final text = '$error';
    if (text.startsWith('AnyhowException(') && text.endsWith(')')) {
      return text.substring('AnyhowException('.length, text.length - 1);
    }
    if (text.startsWith('Exception: ')) return text.substring(11);
    return text;
  }
}

bool _updateStopping = false;

void _watchUpdateStop(GlobalKey<DeskHomeState> homeKey) {
  final store = _desktopStore;
  if (store == null || !Platform.isWindows) return;
  Timer.periodic(const Duration(milliseconds: 250), (timer) async {
    if (_updateStopping || !store.updateStopRequestFile.existsSync()) return;
    _updateStopping = true;
    timer.cancel();
    try {
      await handleUpdateStopRequest(store, () async {
        await homeKey.currentState?.flushSession();
      });
    } on Object catch (error) {
      debugPrint('Update stop request failed: $error');
    } finally {
      exit(0);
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
        return MaterialApp(
          title: '净书阁',
          debugShowCheckedModeBanner: false,
          theme: DeskTheme.lightFor(fontFamily: preferences.fontFamily),
          darkTheme: DeskTheme.darkFor(fontFamily: preferences.fontFamily),
          themeMode: themeMode,
          themeAnimationDuration: const Duration(milliseconds: 480),
          themeAnimationCurve: Curves.easeInOutCubic,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: _DesktopTextScaler(
                  media.textScaler,
                  preferences.fontScale * 1.08,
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
  double scale(double fontSize) =>
      system.scale(fontSize) * (fontSize >= 18 ? 1 : factor);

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
  _appearance.value = await _desktopStore!.readPreferences();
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
