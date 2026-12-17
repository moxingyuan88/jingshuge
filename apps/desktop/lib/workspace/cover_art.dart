import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'desk_theme.dart';

const double _coverWidth = 900;
const double _coverHeight = 1200;

/// Cover templates and palettes ported from 净书阁 1.1.9 (`cover-art.js`).
///
/// The canvas is always laid out at 900×1200 and then scaled to the paint
/// bounds, so previews and exported PNGs are identical. All random marks come
/// from a deterministic seed derived from style, palette, title and author.
class _CoverPalette {
  const _CoverPalette({
    required this.id,
    required this.base,
    required this.base2,
    required this.ink,
    required this.sub,
    required this.accent,
    required this.gold,
    required this.mount,
    required this.cloth,
    required this.wall,
    required this.label,
    required this.labelInk,
  });

  final String id;
  final String base;
  final String base2;
  final String ink;
  final String sub;
  final String accent;
  final String gold;
  final String mount;
  final String cloth;
  final String wall;
  final String label;
  final String labelInk;
}

const Map<String, _CoverPalette> _coverPalettes = <String, _CoverPalette>{
  'xuan': _CoverPalette(
    id: 'xuan',
    base: '#EFE6D3',
    base2: '#DFD3BA',
    ink: '#2A2420',
    sub: '#5F5448',
    accent: '#A8322A',
    gold: '#B08A45',
    mount: '#4B4038',
    cloth: '#2E4A5A',
    wall: '#96322A',
    label: '#F6F0E0',
    labelInk: '#2A2420',
  ),
  'silk': _CoverPalette(
    id: 'silk',
    base: '#E7D4A8',
    base2: '#D6BE8A',
    ink: '#2B2118',
    sub: '#6A553B',
    accent: '#9C2B22',
    gold: '#A9792B',
    mount: '#5A4526',
    cloth: '#7A2E26',
    wall: '#8E2B22',
    label: '#F3E7C8',
    labelInk: '#2B2118',
  ),
  'dai': _CoverPalette(
    id: 'dai',
    base: '#2B4453',
    base2: '#1B2F3B',
    ink: '#EFE6D0',
    sub: '#C7BDA6',
    accent: '#C4473A',
    gold: '#DCBA72',
    mount: '#16252E',
    cloth: '#1B2E3A',
    wall: '#A63A2E',
    label: '#E9E1CC',
    labelInk: '#1E2A31',
  ),
  'zhu': _CoverPalette(
    id: 'zhu',
    base: '#8B2A21',
    base2: '#6B1C16',
    ink: '#F7E9CC',
    sub: '#EBCFA6',
    accent: '#E7C067',
    gold: '#E7C067',
    mount: '#4E1510',
    cloth: '#5C1B16',
    wall: '#8B2A21',
    label: '#F1E0BE',
    labelInk: '#6B1C16',
  ),
  'mo': _CoverPalette(
    id: 'mo',
    base: '#1E1B19',
    base2: '#121110',
    ink: '#EDE4CF',
    sub: '#B9AE9B',
    accent: '#B7402F',
    gold: '#C9A65C',
    mount: '#0F0E0D',
    cloth: '#191817',
    wall: '#7E261E',
    label: '#E8DFC8',
    labelInk: '#1E1B19',
  ),
};

String _canonicalStyleKey(String key) => switch (key) {
  'horizon' ||
  'scroll' ||
  'bind' ||
  'jian' ||
  'qinglv' ||
  'gong' ||
  'shuimo' ||
  'bamboo' => key,
  'label' => 'bind',
  'ruled' => 'jian',
  'mountain' => 'qinglv',
  'gold' => 'gong',
  'ink' => 'shuimo',
  _ => 'horizon',
};

String _canonicalPaletteKey(String key) => switch (key) {
  'xuan' || 'silk' || 'dai' || 'zhu' || 'mo' => key,
  'jin' => 'silk',
  _ => 'xuan',
};

final Map<String, int> _rgbCache = <String, int>{};

int _rgbValue(String hex) {
  final cached = _rgbCache[hex];
  if (cached != null) return cached;
  var value = hex.replaceAll('#', '');
  if (value.length == 3) {
    value = value.split('').map((char) => '$char$char').join();
  }
  final result = int.parse(value, radix: 16) & 0xFFFFFF;
  _rgbCache[hex] = result;
  return result;
}

Color _hex(String hex) => Color(0xFF000000 | _rgbValue(hex));

Color _rgba(String hex, double alpha) =>
    _hex(hex).withValues(alpha: alpha.clamp(0.0, 1.0).toDouble());

double _lum(String hex) {
  final value = _rgbValue(hex);
  final r = (value >> 16) & 0xFF;
  final g = (value >> 8) & 0xFF;
  final b = value & 0xFF;
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
}

int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;

class _Rng {
  _Rng(int seed) : _a = seed & 0xFFFFFFFF;

  int _a;

  double next() {
    _a = (_a + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _a;
    t = _imul(t ^ (t >>> 15), (1 | t) & 0xFFFFFFFF);
    t = ((t + _imul(t ^ (t >>> 7), (61 | t) & 0xFFFFFFFF)) & 0xFFFFFFFF) ^ t;
    return ((t ^ (t >>> 14)) & 0xFFFFFFFF) / 4294967296.0;
  }
}

int _hashStr(String value) {
  var hash = 2166136261;
  for (final code in value.codeUnits) {
    hash ^= code;
    hash = _imul(hash, 16777619);
  }
  return hash & 0xFFFFFFFF;
}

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
  'song': 'Source Han Serif SC',
  'kai': 'LXGW WenKai',
  'fang': 'Zhuque Fangsong',
};

const Map<String, List<String>> _fontFallbacks = <String, List<String>>{
  'song': <String>['Source Han Serif SC', 'SimSun'],
  'kai': <String>['LXGW WenKai', 'KaiTi'],
  'fang': <String>['Zhuque Fangsong', 'FangSong'],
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

Path _rrPath(double x, double y, double w, double h, double r) {
  return Path()..addRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
  );
}

void _paper(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  double x,
  double y,
  double w,
  double h, {
  double? shade,
  bool vignette = true,
  Color? vig,
}) {
  cx.save();
  cx.clipRect(Rect.fromLTWH(x, y, w, h));
  cx.drawRect(Rect.fromLTWH(x, y, w, h), Paint()..color = _hex(palette.base));
  final vertical = ui.Gradient.linear(
    Offset(0, y),
    Offset(0, y + h),
    <Color>[_rgba(palette.base2, 0), _rgba(palette.base2, shade ?? 0.85)],
    const <double>[0, 1],
  );
  cx.drawRect(Rect.fromLTWH(x, y, w, h), Paint()..shader = vertical);
  final spots = (w * h / 1500).round();
  for (var i = 0; i < spots; i++) {
    final px = x + random.next() * w;
    final py = y + random.next() * h;
    final radius = 0.4 + random.next() * 1.3;
    final useInk = random.next() < 0.5;
    final alpha = useInk
        ? 0.03 + random.next() * 0.05
        : 0.05 + random.next() * 0.07;
    cx.drawCircle(
      Offset(px, py),
      radius,
      Paint()
        ..color = useInk ? _rgba(palette.ink, alpha) : _rgba('#ffffff', alpha),
    );
  }
  final fibres = (w * h / 8500).round();
  for (var i = 0; i < fibres; i++) {
    final px = x + random.next() * w;
    final py = y + random.next() * h;
    final angle = random.next() * 6.2832;
    final length = 8 + random.next() * 28;
    final alpha = 0.03 + random.next() * 0.05;
    final path = Path()
      ..moveTo(px, py)
      ..quadraticBezierTo(
        px + math.cos(angle) * length * 0.5 + (random.next() - 0.5) * 9,
        py + math.sin(angle) * length * 0.5 + (random.next() - 0.5) * 9,
        px + math.cos(angle) * length,
        py + math.sin(angle) * length,
      );
    cx.drawPath(
      path,
      Paint()
        ..color = _rgba(palette.ink, alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }
  if (vignette) {
    final innerCenter = Offset(x + w / 2, y + h * 0.45);
    final innerRadius = math.min(w, h) * 0.32;
    final outerRadius = math.max(w, h) * 0.78;
    final endColor =
        vig ??
        (_lum(palette.base) > 0.5
            ? _rgba('#3c2814', 0.16)
            : _rgba('#000000', 0.34));
    final start = (innerRadius / outerRadius).clamp(0.0, 0.99).toDouble();
    cx.drawRect(
      Rect.fromLTWH(x, y, w, h),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(innerCenter.dx, y + h / 2),
          outerRadius,
          <Color>[const Color(0x00000000), endColor],
          <double>[start, 1],
        ),
    );
  }
  cx.restore();
}

void _cloth(
  Canvas cx,
  _Rng random,
  double x,
  double y,
  double w,
  double h,
  double alpha,
) {
  cx.save();
  cx.clipRect(Rect.fromLTWH(x, y, w, h));
  for (var i = 0.0; i < w; i += 4) {
    final lineAlpha = alpha * (0.4 + random.next() * 0.9);
    cx.drawLine(
      Offset(x + i, y),
      Offset(x + i, y + h),
      Paint()
        ..color = _rgba('#ffffff', lineAlpha)
        ..strokeWidth = 1,
    );
  }
  for (var j = 0.0; j < h; j += 4) {
    final lineAlpha = alpha * (0.5 + random.next() * 0.9);
    cx.drawLine(
      Offset(x, y + j),
      Offset(x + w, y + j),
      Paint()
        ..color = _rgba('#000000', lineAlpha)
        ..strokeWidth = 1,
    );
  }
  cx.restore();
}

void _lattice(
  Canvas cx,
  double x,
  double y,
  double w,
  double h,
  String color,
  double alpha,
  double step,
) {
  cx.save();
  cx.clipRect(Rect.fromLTWH(x, y, w, h));
  final paint = Paint()
    ..color = _rgba(color, alpha)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1;
  for (var i = -h; i < w + h; i += step) {
    cx.drawLine(Offset(x + i, y), Offset(x + i + h, y + h), paint);
    cx.drawLine(Offset(x + i + h, y), Offset(x + i, y + h), paint);
  }
  cx.restore();
}

void _blob(
  Canvas cx,
  double cx0,
  double cy0,
  double rx,
  double ry,
  String color,
  double alpha,
) {
  cx.save();
  cx.translate(cx0, cy0);
  cx.scale(1, ry / rx);
  cx.drawCircle(
    Offset.zero,
    rx,
    Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        rx,
        <Color>[
          _rgba(color, alpha),
          _rgba(color, alpha * 0.5),
          _rgba(color, 0),
        ],
        const <double>[0, 0.55, 1],
      ),
  );
  cx.restore();
}

class _Peak {
  const _Peak(this.t, this.h, this.w, this.s);

  final double t;
  final double h;
  final double w;
  final double s;
}

List<Offset> _ridgePts(
  _Rng random,
  double x0,
  double x1,
  double topY,
  double amp,
  int n, {
  List<_Peak>? custom,
}) {
  final peaks = <_Peak>[];
  if (custom != null && custom.isNotEmpty) {
    peaks.addAll(custom);
  } else {
    for (var i = 0; i < n; i++) {
      peaks.add(
        _Peak(
          (i + 0.12 + random.next() * 0.76) / n,
          0.4 + random.next() * 0.5,
          0.042 + random.next() * 0.04,
          random.next() < 0.5 ? -1 : 1,
        ),
      );
    }
  }
  final p1 = random.next() * 6.28;
  final p2 = random.next() * 6.28;
  final p3 = random.next() * 6.28;
  final pts = <Offset>[];
  const steps = 180;
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    var v = 0.0;
    for (final peak in peaks) {
      final d = t - peak.t;
      final w = d * peak.s > 0 ? peak.w : peak.w * 0.68;
      v = math.max(v, peak.h * math.exp(-(d * d) / (2 * w * w)));
    }
    final valley =
        0.2 + 0.1 * math.sin(t * 4.3 + p3) + 0.05 * math.sin(t * 9.1 + p1);
    v =
        math.max(v, valley) * 0.84 +
        0.018 * math.sin(t * 41 + p1) +
        0.01 * math.sin(t * 83 + p2);
    pts.add(
      Offset(
        x0 + (x1 - x0) * t,
        topY + amp * (1 - v.clamp(0.0, 1.15).toDouble()),
      ),
    );
  }
  return pts;
}

List<Offset> _mountain(
  Canvas cx,
  _Rng random, {
  required double x0,
  required double x1,
  required double topY,
  required double amp,
  required double bottomY,
  required String color,
  required double alpha,
  String? color2,
  double? alpha2,
  int n = 3,
  double? soft,
  double? fadeR,
  double? fadeL,
  String? paper,
  String? gold,
  double? goldAlpha,
  double? goldW,
}) {
  final pts = _ridgePts(random, x0, x1, topY, amp, n);
  final shape = Path()..moveTo(x0, bottomY);
  for (final point in pts) {
    shape.lineTo(point.dx, point.dy);
  }
  shape
    ..lineTo(x1, bottomY)
    ..close();
  cx.save();
  final fill = Paint()
    ..shader = ui.Gradient.linear(
      Offset(0, topY - amp),
      Offset(0, bottomY),
      <Color>[
        _rgba(color, alpha),
        _rgba(color2 ?? color, alpha2 ?? alpha * 0.2),
      ],
      const <double>[0, 1],
    );
  if (soft != null) {
    fill.maskFilter = MaskFilter.blur(BlurStyle.normal, soft);
  }
  cx.drawPath(shape, fill);
  if (fadeR != null || fadeL != null) {
    final pc = paper ?? '#ffffff';
    final top = topY - amp;
    cx.save();
    cx.clipPath(shape);
    if (fadeR != null) {
      final w = (x1 - x0) * fadeR;
      cx.drawRect(
        Rect.fromLTWH(x1 - w, top, w + 4, bottomY - top),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x1 - w, 0),
            Offset(x1, 0),
            <Color>[_rgba(pc, 0), _rgba(pc, 0.96)],
          ),
      );
    }
    if (fadeL != null) {
      final w = (x1 - x0) * fadeL;
      cx.drawRect(
        Rect.fromLTWH(x0 - 4, top, w + 4, bottomY - top),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x0, 0),
            Offset(x0 + w, 0),
            <Color>[_rgba(pc, 0.96), _rgba(pc, 0)],
          ),
      );
    }
    cx.restore();
  }
  if (gold != null) {
    final crest = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      crest.lineTo(pts[i].dx, pts[i].dy);
    }
    cx.drawPath(
      crest,
      Paint()
        ..color = _rgba(gold, goldAlpha ?? 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = goldW ?? 1.2
        ..strokeJoin = StrokeJoin.round,
    );
  }
  cx.restore();
  return pts;
}

void _sun(Canvas cx, double x, double y, double r, String color) {
  _blob(cx, x, y, r * 3, r * 3, color, 0.2);
  cx.drawCircle(Offset(x, y), r, Paint()..color = _rgba(color, 0.9));
}

void _birds(
  Canvas cx,
  _Rng random,
  double x,
  double y,
  int n,
  String color,
  double alpha,
) {
  cx.save();
  for (var i = 0; i < n; i++) {
    final bx = x + i * 44 + random.next() * 16;
    final by = y + (i % 2 == 1 ? 15 : -9) + random.next() * 10;
    final s = 11 + random.next() * 6;
    final path = Path()
      ..moveTo(bx - s, by)
      ..quadraticBezierTo(bx - s * 0.45, by - s * 0.6, bx, by)
      ..quadraticBezierTo(bx + s * 0.45, by - s * 0.6, bx + s, by);
    cx.drawPath(
      path,
      Paint()
        ..color = _rgba(color, alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }
  cx.restore();
}

void _boat(Canvas cx, double x, double y, double w, String color) {
  cx.save();
  final fill = Paint()..color = _rgba(color, 0.72);
  final body = Path()
    ..moveTo(x - w / 2, y)
    ..quadraticBezierTo(x, y + w * 0.17, x + w / 2, y)
    ..quadraticBezierTo(x, y + w * 0.075, x - w / 2, y)
    ..close();
  cx.drawPath(body, fill);
  final canopy = Path()
    ..moveTo(x - w * 0.1, y + w * 0.025)
    ..quadraticBezierTo(x + w * 0.04, y - w * 0.17, x + w * 0.2, y + w * 0.025)
    ..close();
  cx.drawPath(canopy, fill);
  cx.drawCircle(Offset(x - w * 0.28, y - w * 0.05), w * 0.035, fill);
  final pole = Path()
    ..moveTo(x - w * 0.33, y - w * 0.02)
    ..lineTo(x - w * 0.54, y + w * 0.1);
  cx.drawPath(
    pole,
    Paint()
      ..color = _rgba(color, 0.66)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round,
  );
  cx.restore();
}

List<Offset> _shan(
  Canvas cx,
  _Rng random, {
  required double x0,
  required double x1,
  required double topY,
  required double amp,
  required double baseY,
  required String color,
  required double alpha,
  String? color2,
  double? alpha2,
  int n = 3,
  List<_Peak>? peaks,
  double? soft,
  double? taperR,
  double? taperL,
  bool cun = false,
  double cunGap = 9,
  double cunLen = 60,
  double cunA = 0.16,
  String? cunColor,
  int dots = 0,
  double dotA = 0.6,
  String? dotColor,
  double? bodyFade,
  double? fadeR,
  double? fadeL,
  String? paper,
  String? gold,
  double? goldAlpha,
  double? goldW,
}) {
  final pts = _ridgePts(random, x0, x1, topY, amp, n, custom: peaks);
  void taper(bool fromEnd, double k) {
    final count = math.max(2, (pts.length * k).round());
    for (var i = 0; i < count; i++) {
      final index = fromEnd ? pts.length - 1 - i : i;
      final t = 1 - i / count;
      final y = pts[index].dy;
      pts[index] = Offset(pts[index].dx, y + (baseY - y) * math.pow(t, 1.6));
    }
  }

  if (taperR != null) taper(true, taperR);
  if (taperL != null) taper(false, taperL);
  final shape = Path()..moveTo(x0, baseY);
  for (final point in pts) {
    shape.lineTo(point.dx, point.dy);
  }
  shape
    ..lineTo(x1, baseY)
    ..close();
  cx.save();
  final List<Color> colors;
  final List<double> stops;
  if (bodyFade != null) {
    colors = <Color>[
      _rgba(color, alpha),
      _rgba(color, alpha * 0.62),
      _rgba(color, alpha * 0.26),
      _rgba(color2 ?? color, (alpha2 ?? 0) * 0.3),
      _rgba(color2 ?? color, 0),
    ];
    stops = <double>[
      0,
      bodyFade * 0.5,
      bodyFade,
      math.min(1, bodyFade + 0.22),
      1,
    ];
  } else {
    colors = <Color>[
      _rgba(color, alpha),
      _rgba(color2 ?? color, alpha2 ?? alpha * 0.2),
    ];
    stops = <double>[0, 1];
  }
  final fill = Paint()
    ..shader = ui.Gradient.linear(
      Offset(0, topY - amp),
      Offset(0, baseY),
      colors,
      stops,
    );
  if (soft != null) {
    fill.maskFilter = MaskFilter.blur(BlurStyle.normal, soft);
  }
  cx.drawPath(shape, fill);
  if (cun || dots > 0) {
    cx.save();
    cx.clipPath(shape);
    if (cun) {
      final count = ((x1 - x0) / cunGap).round();
      for (var i = 0; i < count; i++) {
        final index = (random.next() * (pts.length - 2)).floor() + 1;
        final point = pts[index];
        final dxSpan = pts[index + 1].dx - pts[index - 1].dx;
        final slope =
            (pts[index + 1].dy - pts[index - 1].dy) /
            (dxSpan == 0 ? 1 : dxSpan);
        final len = cunLen * (0.4 + random.next() * 0.9);
        final dx = (-slope * len * 0.4 + (random.next() - 0.5) * len * 0.1)
            .clamp(-len * 0.42, len * 0.42)
            .toDouble();
        final strokeAlpha = cunA * (0.5 + random.next() * 0.8);
        final path = Path()
          ..moveTo(point.dx, point.dy + 2 + random.next() * 6)
          ..quadraticBezierTo(
            point.dx + dx * 0.3,
            point.dy + len * 0.5,
            point.dx + dx,
            point.dy + len,
          );
        cx.drawPath(
          path,
          Paint()
            ..color = _rgba(cunColor ?? color, strokeAlpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8 + random.next() * 1.1
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    if (dots > 0) {
      for (var i = 0; i < dots; i++) {
        final point = pts[(random.next() * (pts.length - 1)).floor()];
        final count = 1 + (random.next() * 3).floor();
        for (var j = 0; j < count; j++) {
          final alphaValue = dotA * (0.5 + random.next() * 0.6);
          final dx = (random.next() - 0.5) * 14;
          final dy = 2 + random.next() * 10;
          final radius = 1.2 + random.next() * 1.8;
          cx.drawCircle(
            Offset(point.dx + dx, point.dy + dy),
            radius,
            Paint()..color = _rgba(dotColor ?? color, alphaValue),
          );
        }
      }
    }
    cx.restore();
  }
  if (fadeR != null || fadeL != null) {
    final pc = paper ?? '#ffffff';
    final top = topY - amp;
    cx.save();
    cx.clipPath(shape);
    if (fadeR != null) {
      final w = (x1 - x0) * fadeR;
      cx.drawRect(
        Rect.fromLTWH(x1 - w, top, w + 4, baseY - top),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x1 - w, 0),
            Offset(x1, 0),
            <Color>[_rgba(pc, 0), _rgba(pc, 0.96)],
          ),
      );
    }
    if (fadeL != null) {
      final w = (x1 - x0) * fadeL;
      cx.drawRect(
        Rect.fromLTWH(x0 - 4, top, w + 4, baseY - top),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x0, 0),
            Offset(x0 + w, 0),
            <Color>[_rgba(pc, 0.96), _rgba(pc, 0)],
          ),
      );
    }
    cx.restore();
  }
  if (gold != null) {
    final crest = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      crest.lineTo(pts[i].dx, pts[i].dy);
    }
    cx.drawPath(
      crest,
      Paint()
        ..color = _rgba(gold, goldAlpha ?? 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = goldW ?? 1.2
        ..strokeJoin = StrokeJoin.round,
    );
  }
  cx.restore();
  return pts;
}

void _water(
  Canvas cx,
  _Rng random, {
  required double x0,
  required double x1,
  required double y0,
  required double y1,
  required String color,
  required double a,
  required int n,
}) {
  cx.save();
  for (var i = 0; i < n; i++) {
    final y = y0 + (y1 - y0) * random.next();
    final x = x0 + (x1 - x0) * random.next();
    final len = 40 + random.next() * 120;
    final alpha = a * (0.4 + random.next() * 0.8);
    final bend = y + (random.next() - 0.5) * 3;
    final path = Path()
      ..moveTo(x, y)
      ..quadraticBezierTo(x + len * 0.5, bend, x + len, y);
    cx.drawPath(
      path,
      Paint()
        ..color = _rgba(color, alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );
  }
  cx.restore();
}

void _tree(
  Canvas cx,
  _Rng random, {
  required double x,
  required double yBase,
  required double h,
  required String color,
  required double a,
  required bool bare,
}) {
  final topX = x + (random.next() - 0.5) * h * 0.12;
  final topY = yBase - h;
  cx.save();
  final trunk = Path()
    ..moveTo(x, yBase)
    ..quadraticBezierTo(
      x + (random.next() - 0.5) * h * 0.1,
      yBase - h * 0.5,
      topX,
      topY,
    );
  cx.drawPath(
    trunk,
    Paint()
      ..color = _rgba(color, a)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, h * 0.035)
      ..strokeCap = StrokeCap.round,
  );
  final branches = bare ? 5 : 4;
  for (var i = 0; i < branches; i++) {
    final t = 0.42 + 0.58 * (i / branches);
    final bx = x + (topX - x) * t;
    final by = yBase - h * t;
    final dir = i % 2 == 1 ? 1 : -1;
    final len = h * (0.2 + random.next() * 0.22);
    final angle = -math.pi / 2 + dir * (0.45 + random.next() * 0.55);
    final ex = bx + math.cos(angle) * len;
    final ey = by + math.sin(angle) * len;
    final branch = Path()
      ..moveTo(bx, by)
      ..quadraticBezierTo(
        bx + math.cos(angle) * len * 0.5,
        by + math.sin(angle) * len * 0.5 - len * 0.12,
        ex,
        ey,
      );
    cx.drawPath(
      branch,
      Paint()
        ..color = _rgba(color, a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, h * 0.018)
        ..strokeCap = StrokeCap.round,
    );
    if (!bare) {
      for (var j = 0; j < 5; j++) {
        final leafAlpha = a * (0.4 + random.next() * 0.4);
        final lx = ex + (random.next() - 0.5) * 12;
        final ly = ey + (random.next() - 0.5) * 9;
        final radius = 1.5 + random.next() * 2;
        cx.drawCircle(
          Offset(lx, ly),
          radius,
          Paint()..color = _rgba(color, leafAlpha),
        );
      }
    }
  }
  cx.restore();
}

void _rocks(
  Canvas cx,
  _Rng random, {
  required double x0,
  required double x1,
  required double yBase,
  required double h,
  required String color,
  required double a,
  int n = 4,
}) {
  cx.save();
  for (var i = 0; i < n; i++) {
    final w = (x1 - x0) / n * (0.9 + random.next() * 0.5);
    final x = x0 + ((x1 - x0) / n) * i + (random.next() - 0.5) * 20;
    final rockH = h * (0.45 + random.next() * 0.75);
    final shape = Path()
      ..moveTo(x - w * 0.5, yBase)
      ..quadraticBezierTo(
        x - w * 0.42,
        yBase - rockH * 0.7,
        x - w * 0.1,
        yBase - rockH,
      )
      ..quadraticBezierTo(
        x + w * 0.3,
        yBase - rockH * 0.9,
        x + w * 0.5,
        yBase - rockH * 0.3,
      )
      ..lineTo(x + w * 0.55, yBase)
      ..close();
    cx.drawPath(
      shape,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, yBase - rockH),
          Offset(0, yBase),
          <Color>[_rgba(color, a), _rgba(color, a * 0.25)],
        ),
    );
    final outline = Path()
      ..moveTo(x - w * 0.5, yBase)
      ..quadraticBezierTo(
        x - w * 0.42,
        yBase - rockH * 0.7,
        x - w * 0.1,
        yBase - rockH,
      );
    cx.drawPath(
      outline,
      Paint()
        ..color = _rgba(color, a * 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    for (var k = 0; k < 5; k++) {
      final sx = x - w * 0.3 + random.next() * w * 0.6;
      final sy = yBase - rockH * (0.2 + random.next() * 0.6);
      final strokeAlpha = a * (0.3 + random.next() * 0.4);
      final ex = sx + (random.next() - 0.5) * 8;
      final ey = sy + rockH * 0.25;
      cx.drawLine(
        Offset(sx, sy),
        Offset(ex, ey),
        Paint()
          ..color = _rgba(color, strokeAlpha)
          ..strokeWidth = 1,
      );
    }
  }
  cx.restore();
}

void _fretUnit(Canvas cx, double x, double y, double s, Paint paint) {
  final path = Path()
    ..moveTo(x, y + s)
    ..lineTo(x, y)
    ..lineTo(x + s, y)
    ..lineTo(x + s, y + s)
    ..lineTo(x + s * 0.28, y + s)
    ..lineTo(x + s * 0.28, y + s * 0.28)
    ..lineTo(x + s * 0.72, y + s * 0.28)
    ..lineTo(x + s * 0.72, y + s * 0.72)
    ..lineTo(x + s * 0.5, y + s * 0.72);
  cx.drawPath(path, paint);
}

void _seal(
  Canvas cx,
  _Rng random,
  double x,
  double y,
  double size,
  String ch,
  Color bg,
  Color fg,
  String fontKey,
) {
  final cw = (size * 1.3).ceilToDouble();
  final o = (cw - size) / 2;
  cx.save();
  cx.translate(x - o, y - o);
  cx.saveLayer(Rect.fromLTWH(0, 0, cw, cw), Paint());
  cx.drawPath(_rrPath(o, o, size, size, size * 0.09), Paint()..color = bg);
  cx.drawPath(
    _rrPath(
      o + size * 0.075,
      o + size * 0.075,
      size * 0.85,
      size * 0.85,
      size * 0.05,
    ),
    Paint()
      ..color = fg.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, size * 0.028),
  );
  final glyph = _textPainter(ch, fontKey, size * 0.6, fg);
  glyph.paint(
    cx,
    Offset(cw / 2 - glyph.width / 2, cw / 2 + size * 0.02 - glyph.height / 2),
  );
  glyph.dispose();
  final punch = Paint()
    ..color = const Color(0xFF000000)
    ..blendMode = BlendMode.dstOut;
  final particles = (size * 0.85).round();
  for (var i = 0; i < particles; i++) {
    final px = o + random.next() * size;
    final py = o + random.next() * size;
    final radius = 0.4 + random.next() * size * 0.03;
    cx.drawCircle(Offset(px, py), radius, punch);
  }
  cx.restore();
  cx.restore();
}

class _InscribeConfig {
  const _InscribeConfig({
    required this.title,
    required this.author,
    required this.xRight,
    required this.yTop,
    required this.maxH,
    required this.maxFS,
    required this.minFS,
    required this.color,
    required this.subColor,
    required this.sealBg,
    required this.sealFg,
    this.maxCols = 2,
    this.font = 'song',
    this.authorFont,
    this.shadow,
  });

  final String title;
  final String author;
  final double xRight;
  final double yTop;
  final double maxH;
  final int maxFS;
  final int minFS;
  final int maxCols;
  final String font;
  final String? authorFont;
  final Color color;
  final Color subColor;
  final Color sealBg;
  final Color sealFg;
  final _Shadow? shadow;
}

class _CoverInfo {
  double? blockLeft;
  double? blockBottom;
}

void _inscribe(
  Canvas cx,
  _Rng random,
  _CoverPalette palette,
  _InscribeConfig cfg,
  _CoverInfo info,
) {
  final fit = _fitV(
    cfg.title,
    cfg.font,
    cfg.maxH,
    cfg.maxFS,
    cfg.minFS,
    cfg.maxCols,
    1.16,
  );
  final fs = fit.fs;
  final colGap = fs * 1.28;
  final authorFont = cfg.authorFont ?? cfg.font;
  var x = cfg.xRight - fs / 2;
  var bottom = cfg.yTop;
  for (final column in fit.columns) {
    final height = _drawV(
      cx,
      column,
      x,
      cfg.yTop,
      fs.toDouble(),
      cfg.font,
      cfg.color,
      1.16,
      cfg.shadow,
    );
    bottom = math.max(bottom, cfg.yTop + height);
    x -= colGap;
  }
  final blockLeft = x + colGap - fs / 2;
  final gap = fs * 0.24;
  var sealX = math.min(cfg.xRight - fs * 0.9, blockLeft - gap);
  var sealY = bottom + fs * 0.32;
  var sealSize = math.max(54, math.min(96, (fs * 0.62).round())).toDouble();
  if (cfg.author.isNotEmpty) {
    final afs = math.max(18, math.min(fs * 0.44, 36.0).round()).toDouble();
    final authorLayout = _layoutV(cfg.author, afs, authorFont, cfg.maxH, 1.2);
    final authorHeight = authorLayout.total;
    final ax = blockLeft - afs * 0.95;
    final ay =
        cfg.yTop + math.max(0, (bottom - cfg.yTop - authorHeight) * 0.62);
    var lx = ax;
    for (final column in authorLayout.columns) {
      _drawV(
        cx,
        column,
        lx,
        ay,
        afs,
        authorFont,
        cfg.subColor,
        1.2,
        cfg.shadow,
      );
      lx -= afs * 1.3;
    }
    sealSize = math.max(54, math.min(96, (afs * 2.1).round())).toDouble();
    sealX = math.min(ax - sealSize / 2, blockLeft - sealSize - gap);
    sealY = ay + authorHeight + afs * 0.5;
  }
  sealX = math.max(24, sealX);
  sealY = math.max(24, math.min(sealY, _coverHeight - sealSize - 24));
  _seal(
    cx,
    random,
    sealX,
    sealY,
    sealSize,
    _sealChar(cfg.title),
    cfg.sealBg,
    cfg.sealFg,
    'song',
  );
  info
    ..blockLeft = blockLeft
    ..blockBottom = bottom;
}

void _drawHorizon(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  _paper(cx, palette, random, 0, 0, w, h);
  final dark = _lum(palette.base) < 0.5;
  final pine = dark ? palette.ink : '#204b50';
  final mist = dark ? palette.gold : '#49777a';
  _sun(cx, 652, 770, 93, palette.accent);
  _birds(cx, random, 275, 685, 4, palette.ink, 0.8);
  void ridge(
    double top,
    double height,
    double bottom,
    String color,
    double alpha,
    int peaks,
  ) {
    _mountain(
      cx,
      random,
      x0: -18,
      x1: w + 18,
      topY: top,
      amp: height,
      bottomY: bottom,
      color: color,
      alpha: alpha,
      alpha2: 0,
      n: peaks,
    );
  }

  ridge(668, 210, 995, mist, 0.36, 6);
  ridge(726, 225, 1048, pine, 0.56, 4);
  ridge(802, 218, 1108, pine, 0.76, 3);
  _water(
    cx,
    random,
    x0: 0,
    x1: w,
    y0: 984,
    y1: 1190,
    color: pine,
    a: 0.25,
    n: 95,
  );
  _boat(cx, 528, 1050, 114, pine);
  cx.drawRect(
    const Rect.fromLTWH(31, 31, w - 62, h - 62),
    Paint()
      ..color = _rgba(palette.gold, 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
  final chars = title.runes.map(String.fromCharCode).toList();
  final count = math.min(4, (chars.length / 7).ceil());
  final width = (chars.length / count).ceil();
  final size = math
      .min(184, math.min(740 / width, 380 / (count * 1.18)))
      .floorToDouble();
  final step = math.max(size, 12) * 1.18;
  final start = 306 - (count - 1) * step / 2;
  for (var index = 0; index < count; index++) {
    final from = (index * chars.length / count).round();
    final to = ((index + 1) * chars.length / count).round();
    final row = chars.sublist(from, to).join().trim();
    _drawTextCentered(
      cx,
      row,
      w / 2,
      start + index * step,
      'song',
      math.max(12, size),
      _hex(palette.ink),
      weight: FontWeight.w600,
      maxWidth: 752,
    );
  }
  const center = w / 2;
  final baseline = 330 + count * step / 2;
  const stamp = 48.0;
  final authorText = author.isNotEmpty ? '$author 著' : '';
  final authorWidth = math.min(550.0, _measureWidth(authorText, 'kai', 43));
  final left =
      center - (authorWidth + (authorText.isNotEmpty ? 18 : 0) + stamp) / 2;
  if (authorText.isNotEmpty) {
    _drawTextCentered(
      cx,
      authorText,
      left + authorWidth / 2,
      baseline,
      'kai',
      43,
      _hex(palette.sub),
      maxWidth: 550,
    );
  }
  final xSeal = w - left - stamp;
  _seal(
    cx,
    random,
    xSeal,
    baseline - stamp / 2,
    stamp,
    _sealChar(title),
    _hex(palette.accent),
    _hex(palette.base),
    'kai',
  );
  final lines = Path()
    ..moveTo(left - 106, baseline)
    ..lineTo(left - 26, baseline)
    ..moveTo(w - left + 26, baseline)
    ..lineTo(w - left + 106, baseline);
  cx.drawPath(
    lines,
    Paint()
      ..color = _rgba(palette.gold, 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
  info.blockLeft = left;
}

void _drawScroll(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()..color = _hex(palette.mount),
  );
  _cloth(cx, random, 0, 0, w, h, 0.045);
  const rodH = 52.0;
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, rodH),
    Paint()..color = _rgba('#000000', 0.28),
  );
  cx.drawRect(
    const Rect.fromLTWH(0, rodH - 4, w, 3),
    Paint()..color = _rgba('#ffffff', 0.07),
  );
  cx.drawRect(
    const Rect.fromLTWH(0, h - rodH - 14, w, rodH + 14),
    Paint()..color = _rgba('#000000', 0.34),
  );
  cx.drawRect(
    const Rect.fromLTWH(0, h - rodH - 14, w, 3),
    Paint()..color = _rgba('#ffffff', 0.06),
  );
  final shaft = Paint()..color = _rgba(palette.gold, 0.55);
  cx.drawPath(_rrPath(26, h - rodH - 8, 54, rodH + 2, 8), shaft);
  cx.drawPath(_rrPath(w - 80, h - rodH - 8, 54, rodH + 2, 8), shaft);
  const px = 74.0;
  const py = rodH + 26;
  const pw = w - px * 2;
  const ph = h - py - rodH - 40;
  cx.drawRect(
    const Rect.fromLTWH(px - 14, py - 16, pw + 28, ph + 32),
    Paint()..color = _rgba('#ffffff', 0.06),
  );
  cx.drawRect(
    const Rect.fromLTWH(px - 14.5, py - 16.5, pw + 29, ph + 33),
    Paint()
      ..color = _rgba(palette.gold, 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
  _paper(cx, palette, random, px, py, pw, ph);
  cx.save();
  cx.clipRect(const Rect.fromLTWH(px, py, pw, ph));
  _shan(
    cx,
    random,
    x0: px,
    x1: px + pw * 0.72,
    topY: py + ph * 0.16,
    amp: 70,
    n: 3,
    baseY: py + ph * 0.6,
    color: palette.ink,
    alpha: 0.07,
    alpha2: 0.01,
    soft: 3,
    taperR: 0.3,
  );
  final main = _shan(
    cx,
    random,
    x0: px - 30,
    x1: px + pw * 0.68,
    topY: py + ph * 0.13,
    amp: 262,
    n: 2,
    baseY: py + ph * 0.84,
    color: palette.ink,
    alpha: 0.42,
    alpha2: 0.08,
    soft: 1.4,
    peaks: const <_Peak>[
      _Peak(0.3, 1, 0.092, 1),
      _Peak(0.12, 0.6, 0.06, -1),
      _Peak(0.5, 0.74, 0.064, 1),
      _Peak(0.74, 0.42, 0.05, 1),
    ],
    cun: true,
    cunGap: 5,
    cunLen: 48,
    cunA: 0.22,
    dots: 60,
    dotA: 0.55,
    bodyFade: 0.62,
    taperR: 0.26,
  );
  final peak = main[(main.length * 0.3).floor()];
  final waterfall = Path()
    ..moveTo(peak.dx + 14, peak.dy + 70)
    ..quadraticBezierTo(
      peak.dx + 24,
      peak.dy + 170,
      peak.dx + 12,
      peak.dy + 270,
    )
    ..lineTo(peak.dx + 20, peak.dy + 270)
    ..quadraticBezierTo(peak.dx + 34, peak.dy + 170, peak.dx + 22, peak.dy + 70)
    ..close();
  cx.drawPath(waterfall, Paint()..color = _rgba(palette.base, 0.8));
  _blob(cx, px + pw * 0.34, py + ph * 0.82, pw * 0.7, 70, palette.base, 0.74);
  _blob(cx, px + pw * 0.62, py + ph * 0.74, pw * 0.36, 46, palette.base, 0.5);
  _rocks(
    cx,
    random,
    x0: px,
    x1: px + pw * 0.9,
    yBase: py + ph,
    h: 56,
    color: palette.ink,
    a: 0.34,
    n: 5,
  );
  for (final (tx, th, bare) in <(double, double, bool)>[
    (px + 60, 96, true),
    (px + 112, 78, false),
    (px + 168, 104, true),
    (px + 420, 84, false),
  ]) {
    _tree(
      cx,
      random,
      x: tx,
      yBase: py + ph - 14,
      h: th,
      color: palette.ink,
      a: 0.5,
      bare: bare,
    );
  }
  _blob(cx, px + pw * 0.5, py + ph * 0.97, pw * 0.7, 34, palette.base, 0.5);
  cx.restore();
  final dark = _lum(palette.base) < 0.5;
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: px + pw - 96,
      yTop: py + 76,
      maxH: ph * 0.56,
      maxFS: 118,
      minFS: 34,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: dark ? _hex(palette.gold) : _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
      shadow: dark ? _Shadow(_rgba('#000000', 0.35), 2, 2) : null,
    ),
    info,
  );
}

void _drawBind(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()..color = _hex(palette.cloth),
  );
  _cloth(cx, random, 0, 0, w, h, 0.05);
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.radial(
        Offset(w * 0.55, h * 0.42),
        h * 0.8,
        <Color>[_rgba('#ffffff', 0.07), _rgba('#000000', 0.3)],
        const <double>[0.125, 1],
      ),
  );
  cx.drawRect(
    const Rect.fromLTWH(40, 40, w - 80, h - 80),
    Paint()
      ..color = _rgba(palette.label, 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6,
  );
  cx.drawRect(
    const Rect.fromLTWH(0, 0, 96, h),
    Paint()..color = _rgba('#000000', 0.2),
  );
  cx.drawRect(
    const Rect.fromLTWH(96, 0, 2, h),
    Paint()..color = _rgba('#ffffff', 0.05),
  );
  const hx = 58.0;
  final ys = <double>[h * 0.13, h * 0.38, h * 0.62, h * 0.87];
  final thread = _rgba(palette.label, 0.92);
  final threadPath = Path()
    ..moveTo(hx, ys[0])
    ..lineTo(hx, ys[3]);
  for (final y in ys) {
    threadPath
      ..moveTo(0, y)
      ..lineTo(hx, y);
  }
  threadPath
    ..moveTo(hx, ys[0])
    ..lineTo(hx, 0)
    ..moveTo(hx, ys[3])
    ..lineTo(hx, h);
  cx.drawPath(
    threadPath,
    Paint()
      ..color = thread
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round,
  );
  for (final y in ys) {
    cx.drawCircle(Offset(hx, y), 6.5, Paint()..color = _rgba('#000000', 0.55));
  }
  for (final y in ys) {
    cx.drawCircle(
      Offset(hx, y),
      6.5,
      Paint()
        ..color = thread
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }
  const padX = 26.0;
  const padY = 30.0;
  const maxH = h - 300;
  final fit = _fitV(title, 'song', maxH, 92, 34, 2, 1.16, oneMin: 72);
  final fs = fit.fs;
  final colGap = fs * 1.3;
  final titleH = fit.total / fit.columns.length;
  var authorH = 0.0;
  var afs = 0.0;
  _LayoutV? authorLayout;
  if (author.isNotEmpty) {
    afs = math.max(18, math.min(fs * 0.44, 34).round()).toDouble();
    authorLayout = _layoutV(author, afs, 'kai', maxH * 0.6, 1.2);
    authorH = authorLayout.total + fs * 0.4;
  }
  final cols = fit.columns.length;
  final innerW =
      math.max(fs, cols * fs + (cols - 1) * (colGap - fs)) + padX * 2;
  final sw = math.max(170.0, innerW + 8);
  final sh = math.min(h - 190, padY * 2 + titleH + authorH + 8);
  const sx = 142.0;
  const sy = 112.0;
  cx.drawRect(
    Rect.fromLTWH(sx, sy + 6, sw, sh),
    Paint()
      ..color = _rgba('#000000', 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
  );
  cx.drawRect(
    Rect.fromLTWH(sx, sy, sw, sh),
    Paint()..color = _hex(palette.label),
  );
  final innerStroke = Paint()
    ..color = _rgba(palette.labelInk, 0.85)
    ..style = PaintingStyle.stroke;
  cx.drawRect(
    Rect.fromLTWH(sx + 9, sy + 9, sw - 18, sh - 18),
    innerStroke..strokeWidth = 2.4,
  );
  cx.drawRect(
    Rect.fromLTWH(sx + 14.5, sy + 14.5, sw - 29, sh - 29),
    innerStroke..strokeWidth = 1,
  );
  var x = sx + sw - padX - fs / 2;
  final y = sy + padY;
  for (final column in fit.columns) {
    _drawV(
      cx,
      column,
      x,
      y,
      fs.toDouble(),
      'song',
      _hex(palette.labelInk),
      1.16,
      null,
    );
    x -= colGap;
  }
  if (author.isNotEmpty && authorLayout != null) {
    final ay = y + titleH + fs * 0.4;
    final ax = sx + sw / 2;
    var lx = ax + (authorLayout.columns.length - 1) * afs * 0.65;
    for (final column in authorLayout.columns) {
      _drawV(
        cx,
        column,
        lx,
        ay,
        afs,
        'kai',
        _rgba(palette.labelInk, 0.82),
        1.2,
        null,
      );
      lx -= afs * 1.3;
    }
  }
  info.blockLeft = sx;
  const sealSize = 98.0;
  _seal(
    cx,
    random,
    w - 200,
    h - 236,
    sealSize,
    _sealChar(title),
    _hex(palette.accent),
    _hex(palette.label),
    'song',
  );
}

void _drawJian(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  _paper(cx, palette, random, 0, 0, w, h);
  const m = 86.0;
  final line = _lum(palette.base) > 0.5 ? palette.accent : palette.gold;
  final x0 = m + 11;
  final x1 = w - m - 11;
  final y0 = m + 11;
  final y1 = h - m - 11;
  final cfg = _InscribeConfig(
    title: title,
    author: author,
    xRight: x1 - 70,
    yTop: y0 + 60,
    maxH: (y1 - y0) * 0.62,
    maxFS: 116,
    minFS: 34,
    maxCols: 2,
    font: 'kai',
    authorFont: 'kai',
    color: _hex(palette.ink),
    subColor: _hex(palette.sub),
    sealBg: _hex(palette.accent),
    sealFg: _hex(palette.label),
  );
  final probeInfo = _CoverInfo();
  final recorder = ui.PictureRecorder();
  final probe = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));
  _inscribe(probe, _Rng(7), palette, cfg, probeInfo);
  recorder.endRecording().dispose();
  final bandL = (probeInfo.blockLeft ?? 0).roundToDouble() - 16;
  final bandR = cfg.xRight + 16;

  cx.save();
  cx.drawRect(
    const Rect.fromLTWH(m, m, w - m * 2, h - m * 2),
    Paint()
      ..color = _rgba(line, 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5,
  );
  cx.drawRect(
    const Rect.fromLTWH(m + 11, m + 11, w - m * 2 - 22, h - m * 2 - 22),
    Paint()
      ..color = _rgba(line, 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4,
  );
  const n = 10;
  final gridPaint = Paint()
    ..color = _rgba(line, 0.26)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1;
  for (var i = 1; i < n; i++) {
    final x = x0 + ((x1 - x0) * i) / n;
    if (x > bandL && x < bandR) continue;
    cx.drawLine(Offset(x, y0), Offset(x, y1), gridPaint);
  }
  cx.restore();
  _inscribe(cx, random, palette, cfg, info);
}

void _drawQinglv(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  _paper(cx, palette, random, 0, 0, w, h);
  final dark = _lum(palette.base) < 0.5;
  final gilt = dark ? '#f5d591' : '#ce9b54';
  _sun(cx, 313, 325, 74, dark ? '#e8ac65' : '#c95035');
  _birds(cx, random, 375, 414, 3, palette.ink, .65);
  cx.drawRect(
    const Rect.fromLTWH(0, 680, w, h - 680),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 680),
        const Offset(0, h),
        <Color>[_rgba('#70a595', 0), _rgba('#60a39b', dark ? .48 : .26)],
      ),
  );

  void ridge(
    List<List<double>> points,
    double foot,
    String blue,
    String green,
    double opacity,
  ) {
    final edge = <List<double>>[
      <double>[points[0][0], points[0][1]],
    ];
    void crag(List<double> left, List<double> right, int depth) {
      if (depth == 0) {
        edge.add(<double>[right[0], right[1]]);
        return;
      }
      final mid = <double>[
        (left[0] + right[0]) / 2,
        (left[1] + right[1]) / 2 +
            (random.next() - .5) * (right[0] - left[0]) * .39,
      ];
      crag(left, mid, depth - 1);
      crag(mid, right, depth - 1);
    }

    for (var index = 1; index < points.length; index++) {
      crag(points[index - 1], points[index], 4);
    }
    var top = points[0][1];
    for (final point in points) {
      if (point[1] < top) top = point[1];
    }
    final fill = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, top),
        Offset(0, foot),
        <Color>[
          _hex(blue),
          _hex(green),
          _rgba(palette.base, foot > h ? .12 : .06),
        ],
        const <double>[0, .58, 1],
      );
    final crest = Path()..moveTo(edge[0][0], edge[0][1]);
    for (var i = 1; i < edge.length; i++) {
      crest.lineTo(edge[i][0], edge[i][1]);
    }
    final shape = Path.from(crest)
      ..lineTo(edge.last[0], foot)
      ..lineTo(edge[0][0], foot)
      ..close();
    cx.save();
    cx.drawPath(shape, fill);
    cx.drawPath(
      crest,
      Paint()
        ..color = _rgba(gilt, .84)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    cx.clipPath(shape);
    for (final point in edge) {
      final left = point[0];
      final height = point[1];
      final drift = (left < 435 ? -1 : 1) * (18 + random.next() * 115);
      final length = (foot - height) * (.2 + random.next() * .8);
      final strokePath = Path()
        ..moveTo(left, height)
        ..cubicTo(
          left + drift * .1,
          height + length * .45,
          left + drift * .8,
          height + length * .62,
          left + drift,
          height + length,
        );
      final lightStroke = random.next() < .38;
      final strokeColor = lightStroke
          ? _rgba('#081e34', random.next() * .18)
          : _rgba('#e1d088', random.next() * .19);
      cx.drawPath(
        strokePath,
        Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6 + random.next() * 3,
      );
      for (var dot = 0; dot < 11; dot++) {
        final dotColor = dot % 3 != 0 ? '#062f3c' : '#f2ce86';
        final alpha = .24 + random.next() * .35;
        final dx = left + random.next() * 10;
        final dyBase = random.next();
        final dy = height + dyBase * dyBase * 105;
        final dw = random.next() * 3;
        final dh = random.next() * 2;
        cx.drawRect(
          Rect.fromLTWH(dx, dy, dw, dh),
          Paint()..color = _rgba(dotColor, alpha),
        );
      }
    }
    cx.restore();
  }

  ridge(
    <List<double>>[
      <double>[-15, 416],
      <double>[110, 315],
      <double>[168, 399],
      <double>[211, 380],
      <double>[302, 538],
      <double>[372, 482],
      <double>[486, 608],
      <double>[670, 742],
      <double>[920, 584],
    ],
    849,
    '#356e86',
    '#77a694',
    .43,
  );
  ridge(
    <List<double>>[
      <double>[-10, 522],
      <double>[82, 472],
      <double>[134, 547],
      <double>[197, 456],
      <double>[248, 502],
      <double>[275, 591],
      <double>[317, 551],
      <double>[375, 695],
      <double>[421, 657],
      <double>[478, 738],
      <double>[561, 785],
      <double>[753, 849],
    ],
    893,
    '#155585',
    '#258d80',
    .91,
  );
  ridge(
    <List<double>>[
      <double>[270, 925],
      <double>[546, 828],
      <double>[652, 774],
      <double>[697, 791],
      <double>[807, 700],
      <double>[839, 720],
      <double>[920, 643],
    ],
    948,
    '#204a71',
    '#2b897b',
    .77,
  );
  _water(
    cx,
    random,
    x0: 68,
    x1: 840,
    y0: 868,
    y1: 1194,
    color: dark ? gilt : '#265d6b',
    a: .32,
    n: 62,
  );
  _boat(cx, 493, 986, 113, dark ? palette.ink : '#243b40');
  ridge(
    <List<double>>[
      <double>[-12, 698],
      <double>[61, 770],
      <double>[120, 749],
      <double>[171, 863],
      <double>[246, 913],
      <double>[293, 1020],
      <double>[441, 1081],
    ],
    1110,
    '#123f60',
    '#126558',
    1,
  );
  ridge(
    <List<double>>[
      <double>[315, 1240],
      <double>[519, 1150],
      <double>[620, 1125],
      <double>[712, 1007],
      <double>[770, 1033],
      <double>[854, 898],
      <double>[919, 863],
    ],
    1410,
    '#153d56',
    '#0c5550',
    1,
  );
  ridge(
    <List<double>>[
      <double>[-20, 976],
      <double>[65, 1029],
      <double>[103, 1086],
      <double>[175, 1098],
      <double>[260, 1177],
      <double>[505, 1230],
    ],
    1340,
    '#163945',
    '#0b4543',
    1,
  );
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: 800,
      yTop: 100,
      maxH: 516,
      maxFS: 110,
      minFS: 30,
      maxCols: 2,
      font: 'song',
      authorFont: 'kai',
      color: _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
    ),
    info,
  );
}

void _drawGong(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()..color = _hex(palette.wall),
  );
  _lattice(cx, 0, 0, w, h, '#000000', 0.022, 84);
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(w * .86, h),
        <Color>[
          _rgba('#ffdcaa', .10),
          _rgba('#ffdcaa', .015),
          _rgba('#000000', .32),
        ],
        const <double>[0, .55, 1],
      ),
  );

  final gold = palette.gold;
  const moonX = 300.0;
  const moonY = 590.0;
  const moonR = 154.0;
  cx.drawRect(
    const Rect.fromLTWH(58, 340, 484, 484),
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(moonX, moonY),
        228,
        <Color>[_rgba(gold, .17), _rgba(gold, .055), _rgba(gold, 0)],
        const <double>[0, .68, 1],
      ),
  );
  cx.save();
  cx.drawCircle(
    const Offset(moonX, moonY),
    moonR,
    Paint()
      ..color = _rgba(gold, .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
  cx.drawCircle(
    const Offset(moonX, moonY),
    moonR - 12,
    Paint()
      ..color = _rgba(gold, .2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1,
  );
  final skyline = Path()
    ..moveTo(moonX - 112, moonY + 72)
    ..lineTo(moonX - 88, moonY + 45)
    ..lineTo(moonX - 44, moonY + 45)
    ..lineTo(moonX - 22, moonY + 14)
    ..lineTo(moonX + 18, moonY + 14)
    ..lineTo(moonX + 42, moonY + 45)
    ..lineTo(moonX + 87, moonY + 45)
    ..lineTo(moonX + 112, moonY + 72)
    ..close();
  cx.drawPath(skyline, Paint()..color = _rgba('#32130f', .3));
  final wave = Path()
    ..moveTo(moonX - 128, moonY + 74)
    ..quadraticBezierTo(moonX, moonY + 28, moonX + 128, moonY + 74);
  cx.drawPath(
    wave,
    Paint()
      ..color = _rgba(gold, .5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
  cx.restore();

  cx.save();
  cx.drawRect(
    const Rect.fromLTWH(52, 52, w - 104, h - 104),
    Paint()
      ..color = _rgba(gold, .78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2,
  );
  cx.drawRect(
    const Rect.fromLTWH(66, 66, w - 132, h - 132),
    Paint()
      ..color = _rgba(gold, .38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1,
  );

  const unit = 38.0;
  final corners = <List<double>>[
    <double>[82, 82, 0],
    <double>[w - 82, 82, 1],
    <double>[w - 82, h - 82, 2],
    <double>[82, h - 82, 3],
  ];
  for (final corner in corners) {
    final cxp = corner[0];
    final cyp = corner[1];
    final rot = corner[2].toInt();
    cx.save();
    cx.translate(cxp, cyp);
    cx.rotate((rot * math.pi) / 2);
    _fretUnit(
      cx,
      0,
      0,
      unit,
      Paint()
        ..color = _rgba(gold, .72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.square
        ..strokeJoin = StrokeJoin.miter,
    );
    cx.restore();
  }
  final bandPaint = Paint()
    ..color = _rgba(gold, .42)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1;
  cx.drawLine(const Offset(158, 122), const Offset(w - 158, 122), bandPaint);
  cx.drawLine(
    const Offset(158, h - 122),
    const Offset(w - 158, h - 122),
    bandPaint,
  );
  cx.restore();

  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: w - 196,
      yTop: 206,
      maxH: h * .46,
      maxFS: 112,
      minFS: 34,
      maxCols: 2,
      font: 'song',
      authorFont: 'kai',
      color: _hex(gold),
      subColor: _rgba(gold, .82),
      sealBg: _hex(palette.label),
      sealFg: _hex(palette.wall),
      shadow: const _Shadow(Color(0x66000000), 2, 2),
    ),
    info,
  );
}

void _drawShuimo(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  _paper(cx, palette, random, 0, 0, w, h);
  const moon = '#e8ddbd';
  _sun(cx, 254, 356, 78, moon);
  _shan(
    cx,
    random,
    x0: -25,
    x1: w * 0.82,
    topY: 210,
    amp: 118,
    n: 4,
    baseY: 490,
    color: palette.ink,
    alpha: 0.12,
    alpha2: 0.025,
    soft: 3.2,
    taperR: 0.3,
  );
  _shan(
    cx,
    random,
    x0: w * 0.12,
    x1: w + 28,
    topY: 315,
    amp: 102,
    n: 3,
    baseY: 610,
    color: palette.ink,
    alpha: 0.2,
    alpha2: 0.035,
    soft: 1.8,
    taperL: 0.32,
  );
  _blob(cx, w * 0.52, 558, w * 0.72, 94, palette.base, 0.58);
  _birds(cx, random, 412, 402, 3, palette.ink, 0.52);
  _water(
    cx,
    random,
    x0: 24,
    x1: w - 24,
    y0: 582,
    y1: 878,
    color: palette.ink,
    a: 0.1,
    n: 13,
  );
  _boat(cx, 338, 766, 86, palette.ink);
  _rocks(
    cx,
    random,
    x0: -18,
    x1: 468,
    yBase: h * 1.02,
    h: 148,
    color: palette.ink,
    a: 0.34,
    n: 6,
  );
  for (final (tx, th, bare) in <(double, double, bool)>[
    (46, 192, true),
    (108, 142, false),
    (166, 174, true),
    (228, 112, false),
  ]) {
    _tree(
      cx,
      random,
      x: tx,
      yBase: h * 0.99,
      h: th,
      color: palette.ink,
      a: 0.5,
      bare: bare,
    );
  }
  _rocks(
    cx,
    random,
    x0: 664,
    x1: w + 18,
    yBase: h * 1.02,
    h: 92,
    color: palette.ink,
    a: 0.25,
    n: 4,
  );
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: w - 138,
      yTop: 126,
      maxH: h * .48,
      maxFS: 116,
      minFS: 34,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
    ),
    info,
  );
}

void _drawBamboo(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  _paper(cx, palette, random, 0, 0, w, h);
  final dark = _lum(palette.base) < .5;
  final ink = dark ? '#e5ecd8' : '#172f2a';
  final moon = dark ? '#f4d69e' : '#fffcf0';
  _blob(cx, 309, 357, 341, 341, moon, .18);
  cx.drawCircle(
    const Offset(309, 357),
    204,
    Paint()..color = _rgba(moon, dark ? .12 : .54),
  );

  void blade(
    double left,
    double top,
    double angle,
    double length,
    double density,
  ) {
    final width = length * (.055 + random.next() * .052);
    final bend = (random.next() - .34) * length * .42;
    cx.save();
    cx.translate(left, top);
    cx.rotate(angle);
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(
        length * .27,
        -width * 1.45,
        length * .51,
        bend - width,
        length,
        bend,
      )
      ..cubicTo(length * .52, bend + width * .36, length * .29, width, 0, 0);
    cx.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(length, bend),
          <Color>[
            _rgba(ink, density * .59),
            _rgba(ink, density),
            _rgba(ink, density * .67),
          ],
          const <double>[0, .36, 1],
        ),
    );
    cx.restore();
  }

  void spray(
    double left,
    double top,
    double reach,
    double rise,
    double size,
    double density,
  ) {
    final direction = reach > 0 ? 1.0 : -1.0;
    double atX(double fraction) => left + reach * fraction;
    double atY(double fraction) =>
        top + rise * fraction - 50 * fraction * (1 - fraction);
    cx.drawPath(
      Path()
        ..moveTo(left, top)
        ..quadraticBezierTo(
          left + reach / 2,
          top + rise / 2 - 25,
          atX(1),
          atY(1),
        ),
      Paint()
        ..color = _rgba(ink, density)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 * size,
    );
    const joints = <List<double>>[
      <double>[.29, -.68],
      <double>[.52, .76],
      <double>[.79, -.38],
      <double>[1, .31],
    ];
    const spreads = <double>[-.56, -.08, .29, .83];
    for (final joint in joints) {
      final fraction = joint[0];
      final slope = joint[1];
      final baseX = atX(fraction);
      final baseY = atY(fraction);
      final twigX = baseX + direction * (24 + random.next() * 32) * size;
      final twigY = baseY + slope * (56 + random.next() * 36) * size;
      cx.drawLine(
        Offset(baseX, baseY),
        Offset(twigX, twigY),
        Paint()
          ..color = _rgba(ink, density)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9 * size,
      );
      for (final spread in spreads) {
        final angle = slope + spread + random.next() * .24;
        final length = (70 + random.next() * 100) * size;
        final leafDensity = density * (.68 + random.next() * .32);
        blade(
          twigX,
          twigY,
          direction > 0 ? angle : math.pi - angle,
          length,
          leafDensity,
        );
      }
    }
  }

  void cane(List<List<double>> nodes, double weight, double density) {
    for (var index = 1; index < nodes.length; index++) {
      final startX = nodes[index - 1][0];
      final startY = nodes[index - 1][1];
      final endX = nodes[index][0];
      final endY = nodes[index][1];
      final width = weight * (1 - index / nodes.length * .57);
      final length = math
          .sqrt(math.pow(endX - startX, 2) + math.pow(endY - startY, 2))
          .toDouble();
      cx.save();
      cx.translate(startX, startY);
      cx.rotate(math.atan2(endY - startY, endX - startX));
      final body = Path()
        ..moveTo(3, -width)
        ..quadraticBezierTo(length / 2, -width * .62, length - 3, -width * .83)
        ..lineTo(length - 3, width * .83)
        ..quadraticBezierTo(length / 2, width * .58, 3, width)
        ..close();
      cx.drawPath(
        body,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, -width),
            Offset(0, width),
            <Color>[
              _rgba(ink, density * .95),
              _rgba(ink, density * .77),
              _rgba(ink, density * .48),
              _rgba(ink, density * .61),
              _rgba(ink, density),
            ],
            const <double>[0, .2, .65, .83, 1],
          ),
      );
      final node = Path()
        ..moveTo(length - 6, -width * 1.29)
        ..quadraticBezierTo(length + 3, 0, length - 5, width * 1.22);
      cx.drawPath(
        node,
        Paint()
          ..color = _rgba(ink, density)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      cx.restore();
    }
  }

  cane(
    <List<double>>[
      <double>[334, 1240],
      <double>[283, 966],
      <double>[213, 686],
      <double>[144, 389],
      <double>[86, 92],
      <double>[70, -30],
    ],
    13,
    .2,
  );
  spray(213, 686, 206, -196, .92, .17);
  spray(144, 389, 155, -107, .77, .21);
  cane(
    <List<double>>[
      <double>[-46, 1250],
      <double>[34, 944],
      <double>[106, 653],
      <double>[164, 377],
      <double>[213, 123],
      <double>[222, -48],
    ],
    23,
    .97,
  );
  cane(
    <List<double>>[
      <double>[90, 1250],
      <double>[162, 1034],
      <double>[223, 815],
      <double>[280, 618],
      <double>[314, 472],
    ],
    12,
    .58,
  );
  spray(213, 123, 163, 10, .82, .75);
  spray(164, 377, -155, -151, .98, .89);
  spray(106, 653, 156, -275, 1.14, .94);
  spray(314, 472, 97, -67, .67, .58);
  spray(280, 618, 136, 40, .85, .64);
  spray(223, 815, -184, -94, 1, .59);
  spray(34, 944, 364, -96, 1.22, .97);
  spray(162, 1034, 136, 45, .96, .52);
  spray(972, 1159, -275, -163, 1.04, .87);
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: 807,
      yTop: 116,
      maxH: 606,
      maxFS: 124,
      minFS: 32,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
    ),
    info,
  );
}

class CoverArt extends CustomPainter {
  const CoverArt({
    required this.title,
    required this.author,
    required this.styleKey,
    required this.paletteKey,
  });

  final String title;
  final String author;
  final String styleKey;
  final String paletteKey;

  @override
  void paint(Canvas canvas, Size size) {
    final style = _canonicalStyleKey(styleKey);
    final palette = _coverPalettes[_canonicalPaletteKey(paletteKey)]!;
    final cleanTitle = _cleanText(title).isEmpty ? '未命名' : _cleanText(title);
    final cleanAuthor = _cleanText(author);
    final random = _Rng(
      _hashStr('$style|${palette.id}|$cleanTitle|$cleanAuthor'),
    );
    final info = _CoverInfo();
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / _coverWidth, size.height / _coverHeight);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, _coverWidth, _coverHeight),
      Paint()..color = _hex(palette.base),
    );
    switch (style) {
      case 'horizon':
        _drawHorizon(canvas, palette, random, cleanTitle, cleanAuthor, info);
      case 'scroll':
        _drawScroll(canvas, palette, random, cleanTitle, cleanAuthor, info);
      case 'bind':
        _drawBind(canvas, palette, random, cleanTitle, cleanAuthor, info);
      case 'jian':
        _drawJian(canvas, palette, random, cleanTitle, cleanAuthor, info);
      case 'qinglv':
        _drawQinglv(canvas, palette, random, cleanTitle, cleanAuthor, info);
      case 'gong':
        _drawGong(canvas, palette, random, cleanTitle, cleanAuthor, info);
      case 'shuimo':
        _drawShuimo(canvas, palette, random, cleanTitle, cleanAuthor, info);
      default:
        _drawBamboo(canvas, palette, random, cleanTitle, cleanAuthor, info);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CoverArt oldDelegate) =>
      title != oldDelegate.title ||
      author != oldDelegate.author ||
      styleKey != oldDelegate.styleKey ||
      paletteKey != oldDelegate.paletteKey;
}

class CoverPreview extends StatelessWidget {
  const CoverPreview({
    super.key,
    required this.title,
    required this.author,
    required this.styleKey,
    required this.paletteKey,
    this.width,
    this.height,
    this.shadow = true,
  });

  final String title;
  final String author;
  final String styleKey;
  final String paletteKey;
  final double? width;
  final double? height;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final preview = AspectRatio(
      aspectRatio: 3 / 4,
      child: CustomPaint(
        painter: CoverArt(
          title: title,
          author: author,
          styleKey: styleKey,
          paletteKey: paletteKey,
        ),
      ),
    );
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: palette.shadowStrong.withValues(alpha: .55),
                  blurRadius: 20,
                  offset: const Offset(4, 9),
                ),
                BoxShadow(
                  color: palette.shadowSoft,
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(3), child: preview),
    );
  }
}

Future<Uint8List> renderCoverPng({
  required String title,
  required String author,
  required String styleKey,
  required String paletteKey,
}) async {
  const width = 900.0;
  const height = 1200.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));
  CoverArt(
    title: title,
    author: author,
    styleKey: styleKey,
    paletteKey: paletteKey,
  ).paint(canvas, const Size(width, height));
  final image = await recorder.endRecording().toImage(
    width.toInt(),
    height.toInt(),
  );
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
  }
}
