part of 'cover_art.dart';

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
