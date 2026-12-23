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
  });

  final ValueChanged<BookLayoutInput> onChanged;

  /// Values applied when the card is created, used when a session is restored.
  final BookLayoutInput initial;

  @override
  State<LayoutCard> createState() => _LayoutCardState();
}

class _LayoutCardState extends State<LayoutCard> {
  bool _defaultMetrics = true;
  double _fontSize = BookLayoutInput.defaultFontSizePercent.toDouble();
  double _lineHeight = BookLayoutInput.defaultLineHeightPercent.toDouble();
  double _margin = BookLayoutInput.defaultPageMarginTenths.toDouble();
  double _indent = BookLayoutInput.defaultIndentTenths.toDouble();
  String _readerLayout = BookLayoutInput.standard;
  ReaderProfile _readerProfile = ReaderProfile.generic;
  bool _tocPage = true;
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

  @override
  void didUpdateWidget(covariant LayoutCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initial;
    if (next.readerProfile == _readerProfile) return;
    setState(() {
      _readerProfile = next.readerProfile;
      _readerLayout = next.readerLayout;
      _tocPage = next.tocPage;
      _mergeLines = next.mergeLines;
      _preserveSourceCss = next.preserveSourceCss;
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

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<ReaderProfile>(
          initialValue: _readerProfile,
          decoration: const InputDecoration(
            labelText: '目标阅读器',
            helperText: '选中即套用推荐排版，之后仍可手动调整',
            helperMaxLines: 2,
          ),
          items: [
            for (final profile in ReaderProfile.values)
              DropdownMenuItem(value: profile, child: Text(profile.label)),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() {
              _readerProfile = value;
              if (value.mergeLines != null) {
                _mergeLines = value.mergeLines!;
              }
              if (value.readerLayout != null) {
                _readerLayout = value.readerLayout!;
              }
              if (value.tocPage != null) _tocPage = value.tocPage!;
            });
            _emit();
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: Text(
            _readerProfile.hint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('使用默认字号与间距'),
          subtitle: const Text('关闭后可自行调整下列数值'),
          value: _defaultMetrics,
          onChanged: (value) {
            setState(() => _defaultMetrics = value);
            _emit();
          },
        ),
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
          label: '首行缩进',
          value: _indent,
          suffix: '/10 em',
          min: BookLayoutInput.minIndentTenths.toDouble(),
          max: BookLayoutInput.maxIndentTenths.toDouble(),
          divisions: 10,
          enabled: !_defaultMetrics,
          onChanged: (value) {
            setState(() => _indent = value);
            _emit();
          },
        ),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          initialValue: _readerLayout,
          decoration: const InputDecoration(labelText: '段落模式'),
          items: [
            for (final entry in BookLayoutInput.readerLayoutLabels.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() => _readerLayout = value);
            _emit();
          },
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
          subtitle: const Text('按空行分段，关闭时保持逐行段落'),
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
        Text('$label：${value.round()}$suffix'),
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
