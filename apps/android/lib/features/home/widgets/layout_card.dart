import 'package:jingshuge_reader_profile/paragraph_preview.dart';
import 'package:jingshuge_cover_art/reader_preview_body.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/reader_profile_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_reader_profile/reader_profile.dart';

import '../../../core/engine/book_layout.dart';

/// 用一行文字概括当前排版选择，显示在模块标题和导出摘要里。
String describeLayout(BookLayoutInput layout) {
  final mode =
      BookLayoutInput.readerLayoutLabels[layout.readerLayout] ??
      layout.readerLayout;
  final profile = layout.readerProfile == ReaderProfile.generic
      ? ''
      : '${layout.readerProfile.label} · ';
  if (layout.usesDefaultMetrics) return '$profile$mode · 默认字号';
  return '$profile$mode · ${layout.fontSizePercent}% 字号 · '
      '${layout.lineHeightPercent}% 行高';
}

/// Reader-facing layout controls mapped onto the engine's `LayoutPlan`.
///
/// Rendered directly inside the layout module; every control is visible and
/// tappable without an extra expand step.
class LayoutCard extends StatefulWidget {
  const LayoutCard({
    super.key,
    required this.onChanged,
    this.initial = const BookLayoutInput(),
    this.previewText,
  });

  final ValueChanged<BookLayoutInput> onChanged;

  /// Values applied when the card is created, used when a session is restored.
  final BookLayoutInput initial;
  final String? previewText;

  @override
  State<LayoutCard> createState() => _LayoutCardState();
}

class _LayoutCardState extends State<LayoutCard> {
  bool _defaultMetrics = true;
  bool? _metricsExpandedOverride;
  double _fontSize = BookLayoutInput.defaultFontSizePercent.toDouble();
  double _lineHeight = BookLayoutInput.defaultLineHeightPercent.toDouble();
  double _margin = BookLayoutInput.defaultPageMarginTenths.toDouble();
  double _indent = BookLayoutInput.defaultIndentTenths.toDouble();
  String _readerLayout = BookLayoutInput.standard;
  ReaderProfile _readerProfile = ReaderProfile.generic;
  bool _tocPage = false;
  bool _mergeLines = false;
  bool _refreshIdentifier = true;
  bool _preserveSourceCss = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _defaultMetrics = initial.usesDefaultMetrics;
    _fontSize = _metricOr(
      initial.fontSizePercent,
      BookLayoutInput.defaultFontSizePercent,
    );
    _lineHeight = _metricOr(
      initial.lineHeightPercent,
      BookLayoutInput.defaultLineHeightPercent,
    );
    _margin = _metricOr(
      initial.pageMarginTenths,
      BookLayoutInput.defaultPageMarginTenths,
    );
    _indent = _metricOr(
      initial.firstLineIndentTenths,
      BookLayoutInput.defaultIndentTenths,
    );
    if (BookLayoutInput.readerLayoutLabels.containsKey(initial.readerLayout)) {
      _readerLayout = initial.readerLayout;
    }
    _readerProfile = initial.readerProfile;
    _tocPage = initial.tocPage;
    _mergeLines = initial.mergeLines;
    _refreshIdentifier = initial.refreshIdentifier;
    _preserveSourceCss = initial.preserveSourceCss;
  }

  static double _metricOr(int value, int fallback) =>
      (value == 0 ? fallback : value).toDouble();

  bool _inSyncWith(BookLayoutInput next) {
    if (_readerProfile != next.readerProfile ||
        _readerLayout != next.readerLayout ||
        _tocPage != next.tocPage ||
        _mergeLines != next.mergeLines ||
        _preserveSourceCss != next.preserveSourceCss ||
        _refreshIdentifier != next.refreshIdentifier ||
        _defaultMetrics != next.usesDefaultMetrics) {
      return false;
    }
    if (next.usesDefaultMetrics) return true;
    return _fontSize.round() == next.fontSizePercent &&
        _lineHeight.round() == next.lineHeightPercent &&
        _margin.round() == next.pageMarginTenths &&
        _indent.round() == next.firstLineIndentTenths;
  }

  @override
  void didUpdateWidget(covariant LayoutCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initial;
    if (identical(oldWidget.initial, next) || _inSyncWith(next)) return;
    setState(() {
      _defaultMetrics = next.usesDefaultMetrics;
      _fontSize = _metricOr(
        next.fontSizePercent,
        BookLayoutInput.defaultFontSizePercent,
      );
      _lineHeight = _metricOr(
        next.lineHeightPercent,
        BookLayoutInput.defaultLineHeightPercent,
      );
      _margin = _metricOr(
        next.pageMarginTenths,
        BookLayoutInput.defaultPageMarginTenths,
      );
      _indent = _metricOr(
        next.firstLineIndentTenths,
        BookLayoutInput.defaultIndentTenths,
      );
      _readerProfile = next.readerProfile;
      _readerLayout = next.readerLayout;
      _tocPage = next.tocPage;
      _mergeLines = next.mergeLines;
      _preserveSourceCss = next.preserveSourceCss;
      _refreshIdentifier = next.refreshIdentifier;
    });
  }

  void _emit() {
    widget.onChanged(
      BookLayoutInput(
        fontSizePercent: _defaultMetrics ? 0 : _fontSize.round(),
        lineHeightPercent: _defaultMetrics ? 0 : _lineHeight.round(),
        pageMarginTenths: _defaultMetrics ? 0 : _margin.round(),
        firstLineIndentTenths: _defaultMetrics ? 0 : _indent.round(),
        readerLayout: _readerLayout,
        readerProfile: _readerProfile,
        tocPage: _tocPage,
        mergeLines: _mergeLines,
        refreshIdentifier: _refreshIdentifier,
        preserveSourceCss: _preserveSourceCss,
      ),
    );
  }

  void _selectReaderProfile(ReaderProfile value) {
    final generic = value == ReaderProfile.generic;
    setState(() {
      _readerProfile = value;
      _mergeLines = value.mergeLines;
      _readerLayout = value.readerLayout;
      _tocPage = value.tocPage;
      _defaultMetrics = value.useDefaultMetrics;
      _metricsExpandedOverride = null;
      _fontSize = generic
          ? BookLayoutInput.defaultFontSizePercent.toDouble()
          : value.fontSizePercent.toDouble();
      _lineHeight = generic
          ? BookLayoutInput.defaultLineHeightPercent.toDouble()
          : value.lineHeightPercent.toDouble();
      _margin = generic
          ? BookLayoutInput.defaultPageMarginTenths.toDouble()
          : value.pageMarginTenths.toDouble();
      _indent = value.firstLineIndentTenths.toDouble();
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final metricsExpanded = _metricsExpandedOverride ?? !_defaultMetrics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ReaderProfilePicker(
          value: _readerProfile,
          keyPrefix: 'layout-reader',
          minHeight: 44,
          fontSize: 13,
          horizontalPadding: 4,
          spacing: 6,
          runSpacing: 8,
          customized: !_readerProfile.matchesSnapshot(
            readerLayout: _readerLayout,
            mergeLines: _mergeLines,
            tocPage: _tocPage,
            fontSizePercent: _defaultMetrics ? null : _fontSize.round(),
            lineHeightPercent: _defaultMetrics ? null : _lineHeight.round(),
            pageMarginTenths: _defaultMetrics ? null : _margin.round(),
            firstLineIndentTenths: _defaultMetrics ? null : _indent.round(),
          ),
          readerLayout: _readerLayout,
          mergeLines: _mergeLines,
          tocPage: _tocPage,
          onChanged: _selectReaderProfile,
        ),
        if (widget.previewText != null) ...[
          const SizedBox(height: 8),
          Container(
            key: const ValueKey('layout-text-preview'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '正文预览 · ${_readerProfile.label}',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 180,
                  child: SingleChildScrollView(
                    child: ReaderPreviewBody(
                      paragraphs: readerPreviewParagraphs(
                        widget.previewText!,
                        mergeLines: _mergeLines,
                        readerLayout: _readerLayout,
                      ),
                      indentEm: readerPreviewIndent(
                        _readerLayout,
                        _defaultMetrics ? 0 : _indent.round(),
                      ),
                      preserveWhitespace: _readerLayout == 'preserve',
                      paragraphGapEm: _readerProfile.previewParagraphGapEm,
                      style: (theme.textTheme.bodyMedium ?? const TextStyle())
                          .copyWith(
                            fontSize:
                                14 * (_defaultMetrics ? 1 : _fontSize / 100),
                            height: _defaultMetrics ? 1.75 : _lineHeight / 100,
                          ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '预览分段与缩进；字体与原书样式以成品为准。',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          '段落样式',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        ChoiceButtonGroup<String>(
          value: _readerLayout,
          keyPrefix: 'layout-paragraph',
          options: [
            for (final entry in BookLayoutInput.readerLayoutLabels.entries)
              ChoiceOption<String>(value: entry.key, label: entry.value),
          ],
          onChanged: (value) {
            setState(() => _readerLayout = value);
            _emit();
          },
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('使用默认字号与间距'),
          value: _defaultMetrics,
          onChanged: (value) {
            setState(() {
              _defaultMetrics = value;
              _metricsExpandedOverride = null;
            });
            _emit();
          },
        ),
        InkWell(
          key: const ValueKey('layout-metrics-toggle'),
          borderRadius: BorderRadius.circular(10),
          onTap: () =>
              setState(() => _metricsExpandedOverride = !metricsExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '字号与间距微调',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _defaultMetrics
                          ? '当前使用默认数值'
                          : '${_fontSize.round()}% 字号 · ${_lineHeight.round()}% 行高',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedExpandChevron(expanded: metricsExpanded),
                ],
              ),
            ),
          ),
        ),
        SmoothExpandable(
          expanded: metricsExpanded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MetricSlider(
                label: '正文字号',
                value: _fontSize,
                suffix: '%',
                min: BookLayoutInput.minFontSizePercent.toDouble(),
                max: BookLayoutInput.maxFontSizePercent.toDouble(),
                divisions: 25,
                enabled: !_defaultMetrics,
                onChanged: (value) {
                  setState(() => _fontSize = value);
                  _emit();
                },
              ),
              _MetricSlider(
                label: '行高',
                value: _lineHeight,
                suffix: '%',
                min: BookLayoutInput.minLineHeightPercent.toDouble(),
                max: BookLayoutInput.maxLineHeightPercent.toDouble(),
                divisions: 20,
                enabled: !_defaultMetrics,
                onChanged: (value) {
                  setState(() => _lineHeight = value);
                  _emit();
                },
              ),
              _MetricSlider(
                label: '页边距',
                value: _margin,
                suffix: '/10 em',
                min: BookLayoutInput.minPageMarginTenths.toDouble(),
                max: BookLayoutInput.maxPageMarginTenths.toDouble(),
                divisions: 20,
                enabled: !_defaultMetrics,
                onChanged: (value) {
                  setState(() => _margin = value);
                  _emit();
                },
              ),
              _MetricSlider(
                label: _readerLayout == 'indent-css'
                    ? '首行缩进（书内固定 2em）'
                    : _readerLayout == 'no-indent'
                    ? '首行缩进（由阅读器控制）'
                    : '首行缩进',
                value: readerPreviewIndent(_readerLayout, _indent.round()) * 10,
                suffix: '/10 em',
                min: BookLayoutInput.minIndentTenths.toDouble(),
                max: BookLayoutInput.maxIndentTenths.toDouble(),
                divisions: 10,
                enabled:
                    !_defaultMetrics &&
                    _readerLayout != 'indent-css' &&
                    _readerLayout != 'no-indent',
                onChanged: (value) {
                  setState(() => _indent = value);
                  _emit();
                },
              ),
            ],
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('生成目录页'),
          value: _tocPage,
          onChanged: (value) {
            setState(() => _tocPage = value);
            _emit();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('合并连续行成段'),
          subtitle: const Text('保留句末、缩进和空行形成的段落边界'),
          value: _mergeLines,
          onChanged: (value) {
            setState(() => _mergeLines = value);
            _emit();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('保留原书 CSS 样式'),
          subtitle: const Text('仅对 EPUB 导出生效；字号、行距与缩进仍以净书阁为准'),
          value: _preserveSourceCss,
          onChanged: (value) {
            setState(() => _preserveSourceCss = value);
            _emit();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('导出时刷新图书标识'),
          subtitle: const Text('便于阅读器丢弃旧副本'),
          value: _refreshIdentifier,
          onChanged: (value) {
            setState(() => _refreshIdentifier = value);
            _emit();
          },
        ),
      ],
    );
  }
}

class _MetricSlider extends StatelessWidget {
  const _MetricSlider({
    required this.label,
    required this.value,
    required this.suffix,
    required this.min,
    required this.max,
    required this.divisions,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final double value;
  final String suffix;
  final double min;
  final double max;
  final int divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label：${value.round()}$suffix',
          style: TextStyle(
            color: enabled
                ? null
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }
}
