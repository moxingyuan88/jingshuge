part of 'cover_art.dart';

String _cleanText(String? source) {
  return (source ?? '')
      .replaceAll(RegExp(r'[《》〈〉「」『』【】〔〕()［］\[\]"“”‘’]'), '')
      .replaceAll(RegExp(r'^[\s·、。：；！？—\-]+|[\s·、。：；！？—\-]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _sealChar(String title) {
  final match = RegExp(r'[\u3400-\u9FFF]').firstMatch(title);
  return match?.group(0) ?? '书';
}

const Map<String, String> _fontFamilies = <String, String>{
  'song': '净书阁宋体',
  'kai': '净书阁楷体',
  'fang': '净书阁仿宋',
};

const Map<String, List<String>> _fontFallbacks = <String, List<String>>{
  'song': <String>['净书阁宋体', 'SimSun'],
  'kai': <String>['净书阁楷体', 'KaiTi'],
  'fang': <String>['净书阁仿宋', 'FangSong'],
};

TextStyle _canvasTextStyle(
  String fontKey,
  double px,
  Color color, {
  FontWeight? weight,
}) => TextStyle(
  fontFamily: _fontFamilies[fontKey] ?? _fontFamilies['song'],
  fontFamilyFallback: _fontFallbacks[fontKey] ?? _fontFallbacks['song'],
  fontSize: px.roundToDouble(),
  height: 1,
  fontWeight: weight,
  color: color,
  decoration: TextDecoration.none,
);

TextPainter _textPainter(
  String text,
  String fontKey,
  double px,
  Color color, {
  FontWeight? weight,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: _canvasTextStyle(fontKey, px, color, weight: weight),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return painter;
}

final Map<String, double> _measureCache = <String, double>{};

double _measureWidth(String text, String fontKey, double px) {
  if (text.isEmpty) return 0;
  final rounded = px.round();
  final key = '$fontKey|$rounded|$text';
  final cached = _measureCache[key];
  if (cached != null) return cached;
  if (_measureCache.length > 6000) _measureCache.clear();
  final painter = _textPainter(
    text,
    fontKey,
    rounded.toDouble(),
    const Color(0xFF000000),
  );
  final width = painter.width;
  painter.dispose();
  _measureCache[key] = width;
  return width;
}

void _paintCentered(
  Canvas canvas,
  TextPainter painter,
  double x,
  double yCenter, {
  double? maxWidth,
}) {
  if (painter.width <= 0) return;
  if (maxWidth != null && painter.width > maxWidth) {
    canvas.save();
    canvas.translate(x, yCenter);
    canvas.scale(maxWidth / painter.width, 1);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  } else {
    painter.paint(
      canvas,
      Offset(x - painter.width / 2, yCenter - painter.height / 2),
    );
  }
}

void _drawTextCentered(
  Canvas canvas,
  String text,
  double x,
  double yCenter,
  String fontKey,
  double px,
  Color color, {
  FontWeight? weight,
  double? maxWidth,
}) {
  if (text.isEmpty) return;
  final painter = _textPainter(text, fontKey, px, color, weight: weight);
  _paintCentered(canvas, painter, x, yCenter, maxWidth: maxWidth);
  painter.dispose();
}

class _Run {
  _Run(this.latin, this.text);

  final bool latin;
  String text;
}

List<_Run> _runs(String text) {
  final out = <_Run>[];
  _Run? current;
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (ch == ' ') {
      current = null;
      continue;
    }
    if (rune >= 0x21 && rune <= 0x7E) {
      if (current == null) {
        current = _Run(true, '');
        out.add(current);
      }
      current.text += ch;
    } else {
      out.add(_Run(false, ch));
      current = null;
    }
  }
  return out;
}

double _runHeight(_Run run, double fs, String fontKey, double lineH) {
  if (!run.latin) return fs * lineH;
  return _measureWidth(run.text, fontKey, fs) + fs * 0.22;
}

class _Column {
  _Column(this.items, this.height);

  final List<_Run> items;
  final double height;
}

class _LayoutV {
  _LayoutV(this.columns, this.total);

  final List<_Column> columns;
  final double total;
}

_LayoutV _layoutV(
  String text,
  double fs,
  String fontKey,
  double maxH,
  double lineH,
) {
  final runs = _runs(text);
  if (runs.isEmpty) return _LayoutV(const <_Column>[], 0);
  final heights = <double>[
    for (final run in runs) _runHeight(run, fs, fontKey, lineH),
  ];
  final total = heights.fold<double>(0, (sum, value) => sum + value);
  final count = math.max(1, (total / maxH).ceil());
  final target = total / count;
  final columns = <_Column>[];
  var current = <_Run>[];
  var currentH = 0.0;
  for (var i = 0; i < runs.length; i++) {
    if (columns.length < count - 1 &&
        current.isNotEmpty &&
        currentH + heights[i] > target * 1.12) {
      columns.add(_Column(current, currentH));
      current = <_Run>[];
      currentH = 0;
    }
    current.add(runs[i]);
    currentH += heights[i];
  }
  if (current.isNotEmpty) columns.add(_Column(current, currentH));
  return _LayoutV(columns, total);
}

class _FitResult {
  _FitResult(this.fs, this.columns, this.total);

  final int fs;
  final List<_Column> columns;
  final double total;
}

_FitResult _fitV(
  String text,
  String fontKey,
  double maxH,
  int maxFS,
  int minFS,
  int maxCols,
  double lineH, {
  int? oneMin,
}) {
  final floor1 = math.max(minFS, oneMin ?? 56);
  if (floor1 > 0) {
    for (var fs = maxFS; fs >= floor1; fs -= 3) {
      final layout = _layoutV(text, fs.toDouble(), fontKey, maxH, lineH);
      if (layout.columns.length <= 1) {
        return _FitResult(fs, layout.columns, layout.total);
      }
    }
  }
  var fs = maxFS;
  while (fs >= minFS) {
    final layout = _layoutV(text, fs.toDouble(), fontKey, maxH, lineH);
    if (layout.columns.length <= maxCols) {
      return _FitResult(fs, layout.columns, layout.total);
    }
    fs -= 3;
  }
  final layout = _layoutV(text, minFS.toDouble(), fontKey, maxH, lineH);
  return _FitResult(minFS, layout.columns, layout.total);
}

void _drawRun(
  Canvas canvas,
  _Run run,
  double x,
  double cy,
  double fs,
  String fontKey,
  Color color,
) {
  final painter = _textPainter(run.text, fontKey, fs, color);
  if (run.latin) {
    canvas.save();
    canvas.translate(x, cy);
    canvas.rotate(math.pi / 2);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  } else {
    painter.paint(
      canvas,
      Offset(x - painter.width / 2, cy - painter.height / 2),
    );
  }
  painter.dispose();
}

class _Shadow {
  const _Shadow(this.color, this.dx, this.dy);

  final Color color;
  final double dx;
  final double dy;
}

double _drawV(
  Canvas canvas,
  _Column column,
  double x,
  double yTop,
  double fs,
  String fontKey,
  Color color,
  double lineH,
  _Shadow? shadow,
) {
  var y = yTop;
  for (final run in column.items) {
    final height = _runHeight(run, fs, fontKey, lineH);
    if (shadow != null) {
      _drawRun(
        canvas,
        run,
        x + shadow.dx,
        y + height / 2 + shadow.dy,
        fs,
        fontKey,
        shadow.color,
      );
    }
    _drawRun(canvas, run, x, y + height / 2, fs, fontKey, color);
    y += height;
  }
  return y - yTop;
}
