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
