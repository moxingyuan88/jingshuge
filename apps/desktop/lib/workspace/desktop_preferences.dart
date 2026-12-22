part of 'desktop_data.dart';

class DesktopPreferences {
  const DesktopPreferences({
    this.themeMode = DeskThemeMode.system,
    this.themeStyle = DeskThemeStyle.ochre,
    this.fontFamily = _defaultInterfaceFont,
    this.fontScale = 1,
    this.outputDirectory = '',
    this.defaultFormat = 'epub',
    this.defaultFont = 'none',
    this.layoutFontSize = 100,
    this.layoutLineHeight = 180,
    this.layoutMargin = 11,
    this.layoutIndent = 20,
    this.readerProfile = ReaderProfile.generic,
    this.tocPage = false,
    this.customCss = '',
    this.coverStyle = defaultCoverStyle,
    this.coverPalette = 'xuan',
    this.protectedWords = const <String>[],
    this.customAdWords = const <String>[],
    this.customAllowLines = const <String>[],
    this.customRules = const <String>[],
    this.autoCheckUpdates = true,
    this.lastUpdateCheckAt = '',
    this.simpleMode = false,
  });

  final DeskThemeMode themeMode;
  final DeskThemeStyle themeStyle;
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
  final ReaderProfile readerProfile;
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
  final bool autoCheckUpdates;
  final String lastUpdateCheckAt;

  /// Simple one-click workspace: drop a book, fill in the title and export.
  final bool simpleMode;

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
    DeskThemeStyle? themeStyle,
    String? fontFamily,
    double? fontScale,
    String? outputDirectory,
    String? defaultFormat,
    String? defaultFont,
    int? layoutFontSize,
    int? layoutLineHeight,
    int? layoutMargin,
    int? layoutIndent,
    ReaderProfile? readerProfile,
    bool? tocPage,
    String? customCss,
    String? coverStyle,
    String? coverPalette,
    List<String>? protectedWords,
    List<String>? customAdWords,
    List<String>? customAllowLines,
    List<String>? customRules,
    bool? autoCheckUpdates,
    String? lastUpdateCheckAt,
    bool? simpleMode,
  }) => DesktopPreferences(
    themeMode: themeMode ?? this.themeMode,
    themeStyle: themeStyle ?? this.themeStyle,
    fontFamily: fontFamily ?? this.fontFamily,
    fontScale: fontScale ?? this.fontScale,
    outputDirectory: outputDirectory ?? this.outputDirectory,
    defaultFormat: defaultFormat ?? this.defaultFormat,
    defaultFont: defaultFont ?? this.defaultFont,
    layoutFontSize: layoutFontSize ?? this.layoutFontSize,
    layoutLineHeight: layoutLineHeight ?? this.layoutLineHeight,
    layoutMargin: layoutMargin ?? this.layoutMargin,
    layoutIndent: layoutIndent ?? this.layoutIndent,
    readerProfile: readerProfile ?? this.readerProfile,
    tocPage: tocPage ?? this.tocPage,
    customCss: customCss ?? this.customCss,
    coverStyle: coverStyle ?? this.coverStyle,
    coverPalette: coverPalette ?? this.coverPalette,
    protectedWords: protectedWords ?? this.protectedWords,
    customAdWords: customAdWords ?? this.customAdWords,
    customAllowLines: customAllowLines ?? this.customAllowLines,
    customRules: customRules ?? this.customRules,
    autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
    lastUpdateCheckAt: lastUpdateCheckAt ?? this.lastUpdateCheckAt,
    simpleMode: simpleMode ?? this.simpleMode,
  );

  factory DesktopPreferences.decode(String source) {
    try {
      final value = jsonDecode(source);
      if (value is! Map<String, dynamic>) {
        return const DesktopPreferences();
      }
      final version = value['version'];
      if (version is num && version > 3) {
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
      final autoCheck = value['autoCheckUpdates'];
      final lastCheck = value['lastUpdateCheckAt'];

      int boundedInt(String key, int fallback, int min, int max) {
        final raw = value[key];
        return raw is num && raw >= min && raw <= max ? raw.toInt() : fallback;
      }

      final storedFont = normalizeDeskFontFamily(font);
      final fontFamily =
          (version is! num || version < 3) && storedFont == '净书阁黑体'
          ? DeskType.round
          : storedFont;

      return DesktopPreferences(
        themeMode: themeMode,
        themeStyle: DeskThemeStyle.fromKey(value['themeStyle']),
        fontFamily: fontFamily,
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
        readerProfile: ReaderProfile.fromId(value['readerProfile']),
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
        autoCheckUpdates: autoCheck is bool ? autoCheck : true,
        lastUpdateCheckAt: lastCheck is String && lastCheck.length <= 40
            ? lastCheck
            : '',
        simpleMode: value['simpleMode'] is bool
            ? value['simpleMode'] as bool
            : true,
      );
    } on Object {
      return const DesktopPreferences();
    }
  }

  String encode() => jsonEncode({
    'version': 3,
    'themeMode': themeMode.name,
    'themeStyle': themeStyle.name,
    'fontFamily': fontFamily,
    'fontScale': fontScale,
    'outputDirectory': outputDirectory,
    'defaultFormat': defaultFormat,
    'defaultFont': defaultFont,
    'layoutFontSize': layoutFontSize,
    'layoutLineHeight': layoutLineHeight,
    'layoutMargin': layoutMargin,
    'layoutIndent': layoutIndent,
    'readerProfile': readerProfile.id,
    'tocPage': tocPage,
    'customCss': customCss,
    'coverStyle': coverStyle,
    'coverPalette': coverPalette,
    'protectedWords': protectedWords,
    'customAdWords': customAdWords,
    'customAllowLines': customAllowLines,
    'customRules': customRules,
    'autoCheckUpdates': autoCheckUpdates,
    'lastUpdateCheckAt': lastUpdateCheckAt,
    'simpleMode': simpleMode,
  });
}
