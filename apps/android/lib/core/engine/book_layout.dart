import 'package:jingshuge_reader_profile/reader_profile.dart';

/// Presentation settings forwarded to the shared engine's `LayoutPlan`.
///
/// Zero metric values keep the engine defaults, matching the pre-settings
/// behaviour of the Android export.
class BookLayoutInput {
  const BookLayoutInput({
    this.fontSizePercent = 0,
    this.lineHeightPercent = 0,
    this.pageMarginTenths = 0,
    this.firstLineIndentTenths = 0,
    this.readerLayout = standard,
    this.readerProfile = ReaderProfile.generic,
    this.tocPage = false,
    this.mergeLines = false,
    this.refreshIdentifier = true,
    this.preserveSourceCss = false,
  });

  static const String standard = 'standard';
  static const String preserve = 'preserve';
  static const String noIndent = 'no-indent';
  static const String indentCss = 'indent-css';

  static const Map<String, String> readerLayoutLabels = {
    standard: '标准段落',
    indentCss: '书内缩进',
    noIndent: '不缩进',
    preserve: '保留原样',
  };

  static const int minFontSizePercent = 50;
  static const int maxFontSizePercent = 300;
  static const int defaultFontSizePercent = 100;

  static const int minLineHeightPercent = 100;
  static const int maxLineHeightPercent = 300;
  static const int defaultLineHeightPercent = 160;

  static const int minPageMarginTenths = 0;
  static const int maxPageMarginTenths = 200;
  static const int defaultPageMarginTenths = 40;

  static const int minIndentTenths = 0;
  static const int maxIndentTenths = 100;
  static const int defaultIndentTenths = 20;

  /// Body font size in percent; 0 keeps the engine default.
  final int fontSizePercent;

  /// Line height in percent; 0 keeps the engine default.
  final int lineHeightPercent;

  /// Page margin in tenths of an em; 0 keeps the engine default.
  final int pageMarginTenths;

  /// First-line indent in tenths of an em; 0 keeps the engine default.
  final int firstLineIndentTenths;

  /// One of [standard], [preserve] or [noIndent].
  final String readerLayout;

  /// Target reader whose recommended CSS is appended to the stylesheet.
  final ReaderProfile readerProfile;

  /// Insert a readable table of contents page before the body.
  final bool tocPage;

  /// Merge consecutive source lines into paragraphs.
  final bool mergeLines;

  /// 是否把清洗后的原书本地 CSS 与 class 带入导出 EPUB（默认关闭，排版仍以净书阁为主）。
  final bool preserveSourceCss;

  /// Mix the export time into the EPUB identifier.
  final bool refreshIdentifier;

  /// True when every metric falls back to the engine default.
  bool get usesDefaultMetrics =>
      fontSizePercent == 0 &&
      lineHeightPercent == 0 &&
      pageMarginTenths == 0 &&
      firstLineIndentTenths == 0;

  BookLayoutInput copyWith({
    int? fontSizePercent,
    int? lineHeightPercent,
    int? pageMarginTenths,
    int? firstLineIndentTenths,
    String? readerLayout,
    ReaderProfile? readerProfile,
    bool? tocPage,
    bool? mergeLines,
    bool? refreshIdentifier,
    bool? preserveSourceCss,
  }) {
    return BookLayoutInput(
      fontSizePercent: fontSizePercent ?? this.fontSizePercent,
      lineHeightPercent: lineHeightPercent ?? this.lineHeightPercent,
      pageMarginTenths: pageMarginTenths ?? this.pageMarginTenths,
      firstLineIndentTenths:
          firstLineIndentTenths ?? this.firstLineIndentTenths,
      readerLayout: readerLayout ?? this.readerLayout,
      readerProfile: readerProfile ?? this.readerProfile,
      tocPage: tocPage ?? this.tocPage,
      mergeLines: mergeLines ?? this.mergeLines,
      refreshIdentifier: refreshIdentifier ?? this.refreshIdentifier,
      preserveSourceCss: preserveSourceCss ?? this.preserveSourceCss,
    );
  }

  /// Applies a full reader preset snapshot while keeping non-snapshot switches
  /// (`refreshIdentifier`, `preserveSourceCss`) and Android default metrics.
  BookLayoutInput withReaderProfile(ReaderProfile profile) {
    return BookLayoutInput(
      fontSizePercent: 0,
      lineHeightPercent: 0,
      pageMarginTenths: 0,
      firstLineIndentTenths: 0,
      readerLayout: profile.readerLayout,
      readerProfile: profile,
      tocPage: profile.tocPage,
      mergeLines: profile.mergeLines,
      refreshIdentifier: refreshIdentifier,
      preserveSourceCss: preserveSourceCss,
    );
  }
}
