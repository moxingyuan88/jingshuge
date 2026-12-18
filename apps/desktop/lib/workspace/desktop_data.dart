import 'dart:convert';
import 'dart:io';

const kAppVersion = '2.0.3';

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

const deskCoverStyles = <String, String>{
  'horizon': '山河远照',
  'scroll': '立轴画卷',
  'bind': '线装题签',
  'jian': '素笺朱栏',
  'qinglv': '青绿山水',
  'gong': '朱墙鎏金',
  'shuimo': '水墨寒江',
  'bamboo': '月下风竹',
};

const deskCoverPalettes = <String, String>{
  'xuan': '宣纸',
  'silk': '绢金',
  'dai': '黛青',
  'zhu': '朱砂',
  'mo': '墨黑',
};

/// Keys persisted by earlier 2.0 previews map onto the 1.1.9 cover keys.
const _coverStyleAliases = <String, String>{
  'label': 'bind',
  'ruled': 'jian',
  'mountain': 'qinglv',
  'gold': 'gong',
  'ink': 'shuimo',
};

const _coverPaletteAliases = <String, String>{'jin': 'silk'};

String normalizeDeskCoverStyle(Object? value) {
  if (value is! String) return 'scroll';
  if (deskCoverStyles.containsKey(value)) return value;
  return _coverStyleAliases[value] ?? 'scroll';
}

String normalizeDeskCoverPalette(Object? value) {
  if (value is! String) return 'xuan';
  if (deskCoverPalettes.containsKey(value)) return value;
  return _coverPaletteAliases[value] ?? 'xuan';
}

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

const _defaultInterfaceFont = '净书阁黑体';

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
    final legacy = legacyDirectory ?? legacyDesktopDirectory(environment: environment);
    if (legacy == null) return false;
    if (legacy.path == store.directory.path) return false;
    if (!await legacy.exists()) return false;
    await store.directory.create(recursive: true);
    final marker = File(
      '${store.directory.path}${Platform.pathSeparator}.legacy-migrated',
    );
    if (await marker.exists()) return false;
    var copied = false;
    for (final name in const ['preferences.json', 'history.json', 'plans.json']) {
      final source = File('${legacy.path}${Platform.pathSeparator}$name');
      final target = File('${store.directory.path}${Platform.pathSeparator}$name');
      if (!await source.exists() || await target.exists()) continue;
      final temporary = File('${target.path}.$pid.tmp');
      await temporary.writeAsString(await source.readAsString(), flush: true);
      await temporary.rename(target.path);
      copied = true;
    }
    final reportsSource = Directory('${legacy.path}${Platform.pathSeparator}reports');
    final reportsTarget = Directory('${store.directory.path}${Platform.pathSeparator}reports');
    if (await reportsSource.exists() && !await reportsTarget.exists()) {
      await _copyDirectory(reportsSource, reportsTarget);
      copied = true;
    }
    await marker.writeAsString(
      DateTime.now().toUtc().toIso8601String(),
      flush: true,
    );
    return copied;
  } on Object {
    return false;
  }
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  await for (final entity in source.list(followLinks: false)) {
    final name = entity.path.split(Platform.pathSeparator).last;
    if (entity is Directory) {
      await _copyDirectory(entity, Directory('${target.path}${Platform.pathSeparator}$name'));
    } else if (entity is File) {
      final destination = File('${target.path}${Platform.pathSeparator}$name');
      if (!await destination.exists()) {
        await entity.copy(destination.path);
      }
    }
  }
}

class DesktopPreferences {
  const DesktopPreferences({
    this.themeMode = DeskThemeMode.system,
    this.fontFamily = _defaultInterfaceFont,
    this.fontScale = 1,
    this.outputDirectory = '',
    this.defaultFormat = 'epub',
    this.defaultFont = 'none',
    this.layoutFontSize = 100,
    this.layoutLineHeight = 180,
    this.layoutMargin = 11,
    this.layoutIndent = 20,
    this.tocPage = false,
    this.customCss = '',
    this.coverStyle = 'scroll',
    this.coverPalette = 'xuan',
    this.protectedWords = const <String>[],
    this.customAdWords = const <String>[],
    this.customAllowLines = const <String>[],
    this.customRules = const <String>[],
  });

  final DeskThemeMode themeMode;
  final String fontFamily;
  final double fontScale;

  /// Empty means "use [effectiveOutputDirectory]".
  final String outputDirectory;
  final String defaultFormat;
  final String defaultFont;
  final int layoutFontSize;
  final int layoutLineHeight;
  final int layoutMargin;
  final int layoutIndent;
  final bool tocPage;
  final String customCss;
  final String coverStyle;
  final String coverPalette;

  /// Exact full lines (trimmed) that are protected by default in step 3.
  final List<String> protectedWords;

  /// Extra literal ad phrases, exact trimmed-line whitelist entries, and
  /// per-line find/replace rules. They are global settings and apply to books
  /// opened after saving.
  final List<String> customAdWords;
  final List<String> customAllowLines;
  final List<String> customRules;

  /// Internal transport through the existing allowlist FFI parameter.
  List<String> get customCleanupEntries => [
    for (final word in customAdWords) '\u001fad:$word',
    for (final line in customAllowLines) '\u001fallow:$line',
    for (final rule in customRules) '\u001frule:$rule',
  ];

  List<String> allowlistWithCustom(Iterable<String> words) => [
    ...words,
    ...customCleanupEntries,
  ];

  bool get darkMode => themeMode == DeskThemeMode.dark;

  String get effectiveOutputDirectory {
    final stored = outputDirectory.trim();
    return stored.isEmpty ? defaultOutputDirectory() : stored;
  }

  /// Kept so older callers can inspect a sensible light/dark state.
  bool get isLight => themeMode == DeskThemeMode.light;

  DesktopPreferences copyWith({
    DeskThemeMode? themeMode,
    String? fontFamily,
    double? fontScale,
    String? outputDirectory,
    String? defaultFormat,
    String? defaultFont,
    int? layoutFontSize,
    int? layoutLineHeight,
    int? layoutMargin,
    int? layoutIndent,
    bool? tocPage,
    String? customCss,
    String? coverStyle,
    String? coverPalette,
    List<String>? protectedWords,
    List<String>? customAdWords,
    List<String>? customAllowLines,
    List<String>? customRules,
  }) => DesktopPreferences(
    themeMode: themeMode ?? this.themeMode,
    fontFamily: fontFamily ?? this.fontFamily,
    fontScale: fontScale ?? this.fontScale,
    outputDirectory: outputDirectory ?? this.outputDirectory,
    defaultFormat: defaultFormat ?? this.defaultFormat,
    defaultFont: defaultFont ?? this.defaultFont,
    layoutFontSize: layoutFontSize ?? this.layoutFontSize,
    layoutLineHeight: layoutLineHeight ?? this.layoutLineHeight,
    layoutMargin: layoutMargin ?? this.layoutMargin,
    layoutIndent: layoutIndent ?? this.layoutIndent,
    tocPage: tocPage ?? this.tocPage,
    customCss: customCss ?? this.customCss,
    coverStyle: coverStyle ?? this.coverStyle,
    coverPalette: coverPalette ?? this.coverPalette,
    protectedWords: protectedWords ?? this.protectedWords,
    customAdWords: customAdWords ?? this.customAdWords,
    customAllowLines: customAllowLines ?? this.customAllowLines,
    customRules: customRules ?? this.customRules,
  );

  factory DesktopPreferences.decode(String source) {
    try {
      final value = jsonDecode(source);
      if (value is! Map<String, dynamic>) {
        return const DesktopPreferences();
      }
      final version = value['version'];
      if (version is num && version > 2) {
        return const DesktopPreferences();
      }
      final themeMode = switch (value['themeMode']) {
        'light' => DeskThemeMode.light,
        'dark' => DeskThemeMode.dark,
        'system' => DeskThemeMode.system,
        _ when value.containsKey('darkMode') =>
          value['darkMode'] == true ? DeskThemeMode.dark : DeskThemeMode.light,
        _ => DeskThemeMode.system,
      };
      final font = value['fontFamily'];
      final scale = value['fontScale'];
      final css = value['customCss'];
      final words = value['protectedWords'];
      final adWords = value['customAdWords'];
      final allowLines = value['customAllowLines'];
      final rules = value['customRules'];

      int boundedInt(String key, int fallback, int min, int max) {
        final raw = value[key];
        return raw is num && raw >= min && raw <= max ? raw.toInt() : fallback;
      }

      return DesktopPreferences(
        themeMode: themeMode,
        fontFamily: normalizeDeskFontFamily(font),
        fontScale: scale is num && scale >= .85 && scale <= 1.3
            ? scale.toDouble()
            : 1,
        outputDirectory: value['outputDirectory'] is String
            ? (value['outputDirectory'] as String).trim()
            : '',
        defaultFormat: normalizeDeskFormat(value['defaultFormat']),
        defaultFont:
            value['defaultFont'] is String &&
                deskFontPresets.containsKey(value['defaultFont'])
            ? value['defaultFont'] as String
            : 'none',
        layoutFontSize: boundedInt('layoutFontSize', 100, 60, 200),
        layoutLineHeight: boundedInt('layoutLineHeight', 180, 100, 300),
        layoutMargin: boundedInt('layoutMargin', 11, 1, 40),
        layoutIndent: boundedInt('layoutIndent', 20, 0, 40),
        tocPage: value['tocPage'] == true,
        customCss: css is String && css.length <= 65536 ? css : '',
        coverStyle: normalizeDeskCoverStyle(value['coverStyle']),
        coverPalette: normalizeDeskCoverPalette(value['coverPalette']),
        protectedWords: words is List
            ? words
                  .whereType<String>()
                  .map((line) => line.trim())
                  .where((line) => line.isNotEmpty)
                  .take(5000)
                  .toList(growable: false)
            : const <String>[],
        customAdWords: adWords is List
            ? adWords
                  .whereType<String>()
                  .map((line) => line.trim())
                  .where((line) => line.length >= 2 && line.length <= 30)
                  .toSet()
                  .take(500)
                  .toList(growable: false)
            : const <String>[],
        customAllowLines: allowLines is List
            ? allowLines
                  .whereType<String>()
                  .map((line) => line.trim())
                  .where((line) => line.isNotEmpty && line.length <= 200)
                  .toSet()
                  .take(2000)
                  .toList(growable: false)
            : const <String>[],
        customRules: rules is List
            ? rules
                  .whereType<String>()
                  .map((line) => line.trim())
                  .where(
                    (line) =>
                        line.isNotEmpty &&
                        line.length <= 4096 &&
                        !line.contains('\n') &&
                        !line.contains('\r'),
                  )
                  .take(200)
                  .toList(growable: false)
            : const <String>[],
      );
    } on Object {
      return const DesktopPreferences();
    }
  }

  String encode() => jsonEncode({
    'version': 2,
    'themeMode': themeMode.name,
    'fontFamily': fontFamily,
    'fontScale': fontScale,
    'outputDirectory': outputDirectory,
    'defaultFormat': defaultFormat,
    'defaultFont': defaultFont,
    'layoutFontSize': layoutFontSize,
    'layoutLineHeight': layoutLineHeight,
    'layoutMargin': layoutMargin,
    'layoutIndent': layoutIndent,
    'tocPage': tocPage,
    'customCss': customCss,
    'coverStyle': coverStyle,
    'coverPalette': coverPalette,
    'protectedWords': protectedWords,
    'customAdWords': customAdWords,
    'customAllowLines': customAllowLines,
    'customRules': customRules,
  });
}

class DesktopStore {
  DesktopStore(this.directory);

  final Directory directory;
  Future<void> _tail = Future.value();

  Future<void> _enqueue(Future<void> Function() operation) {
    final pending = _tail.then((_) => operation());
    _tail = pending.catchError((Object _) {});
    return pending;
  }

  File get _preferences =>
      File('${directory.path}${Platform.pathSeparator}preferences.json');
  File get _history =>
      File('${directory.path}${Platform.pathSeparator}history.json');
  File get _plans =>
      File('${directory.path}${Platform.pathSeparator}plans.json');
  File get _session =>
      File('${directory.path}${Platform.pathSeparator}session.json');

  /// Written by the installer right before it stops a running app, so the app
  /// can flush the current workflow and exit cleanly before files are replaced.
  File get updateStopRequestFile =>
      File('${directory.path}${Platform.pathSeparator}update-stop.request');

  Future<DesktopPreferences> readPreferences() async {
    try {
      if (!await _preferences.exists()) return const DesktopPreferences();
      final raw = await _preferences.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map ||
          (decoded['version'] is num && (decoded['version'] as num) > 2)) {
        throw const FormatException();
      }
      return DesktopPreferences.decode(raw);
    } on Object {
      await _quarantine(_preferences);
      return const DesktopPreferences();
    }
  }

  Future<void> _quarantine(File file) async {
    try {
      if (!await file.exists()) return;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      var target = File('${file.path}.bad-$stamp');
      var suffix = 0;
      while (await target.exists()) {
        suffix++;
        target = File('${file.path}.bad-$stamp-$suffix');
      }
      await file.rename(target.path);
    } on Object {
      // A failed backup must never block startup.
    }
  }

  Future<void> writePreferences(DesktopPreferences value) async =>
      _enqueue(() => _atomicWrite(_preferences, value.encode()));

  Future<void> clearHistory() => _enqueue(() => _atomicWrite(_history, '[]'));

  Future<void> addHistory(Map<String, Object?> entry) => _enqueue(() async {
    final entries = await _readList(_history);
    entries.insert(0, {
      for (final key in const [
        'timestamp',
        'source',
        'output',
        'fingerprint',
        'format',
        'volumes',
        'chapters',
        'applied',
        'outputHash',
      ])
        if (entry.containsKey(key)) key: entry[key],
    });
    await _atomicWrite(_history, jsonEncode(entries.take(100).toList()));
  });

  Future<List<Map<String, dynamic>>> history() async =>
      (await _readList(_history)).whereType<Map<String, dynamic>>().toList();

  Future<List<Map<String, dynamic>>> plans() async =>
      (await _readList(_plans)).whereType<Map<String, dynamic>>().toList();

  Future<void> savePlan(Map<String, Object?> plan) => _enqueue(() async {
    final plans = await _readList(_plans);
    plans.removeWhere((entry) => entry is Map && entry['name'] == plan['name']);
    plans.insert(0, plan);
    await _atomicWrite(_plans, jsonEncode(plans.take(50).toList()));
  });

  Future<void> deletePlan(String name) => _enqueue(() async {
    final plans = await _readList(_plans);
    plans.removeWhere((entry) => entry is Map && entry['name'] == name);
    await _atomicWrite(_plans, jsonEncode(plans));
  });

  Future<void> clearPlans() => _enqueue(() => _atomicWrite(_plans, '[]'));

  Future<Map<String, dynamic>?> readSession() async {
    try {
      final decoded = jsonDecode(await _session.readAsString());
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return null;
    } on Object {
      return null;
    }
  }

  Future<void> writeSession(Map<String, Object?> session) =>
      _enqueue(() => _atomicWrite(_session, jsonEncode(session)));

  Future<void> clearSession() => _enqueue(() async {
    try {
      if (await _session.exists()) await _session.delete();
    } on Object {
      // A missing or locked session file must not block app start or export.
    }
  });

  /// Waits until every queued write has finished.
  Future<void> flush() => _tail;

  Future<List<dynamic>> _readList(File file) async {
    if (!await file.exists()) return <dynamic>[];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) throw const FormatException();
      return decoded;
    } on Object {
      await _quarantine(file);
      return <dynamic>[];
    }
  }

  Future<void> _atomicWrite(File target, String contents) async {
    await directory.create(recursive: true);
    final temporary = File('${target.path}.$pid.tmp');
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(target.path);
  }
}

/// Saves the workflow and removes the installer's stop request if one exists.
/// Returns true when the caller should exit the app for an update.
Future<bool> handleUpdateStopRequest(
  DesktopStore store,
  Future<void> Function() flushSession,
) async {
  final request = store.updateStopRequestFile;
  if (!request.existsSync()) return false;
  Object? failure;
  for (var attempt = 0; attempt < 2; attempt++) {
    failure = null;
    try {
      await flushSession();
    } on Object catch (error) {
      failure = error;
    }
    try {
      await store.flush();
    } on Object catch (error) {
      failure ??= error;
    }
    if (failure == null) break;
    if (attempt == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }
  final errorFile = File(
    '${store.directory.path}${Platform.pathSeparator}update-stop.error',
  );
  try {
    if (failure == null) {
      if (request.existsSync()) await request.delete();
      if (await errorFile.exists()) await errorFile.delete();
    } else {
      await errorFile.writeAsString(
        '更新前保存工作流程失败，安装器可能强制结束程序。',
        flush: true,
      );
    }
  } on Object {
    // The installer also removes the request file after stopping the app.
  }
  return true;
}
