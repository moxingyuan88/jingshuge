import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'interface_art.dart';

const _sheet = Rect.fromLTRB(10, 12, 390, 308);

/// Fixed 400 × 320 design space. Reveal the stationary ink wash from the right;
/// only the narrow, rolled leading edge moves.
void paintXuanPaper(
  Canvas canvas,
  AppThemeStyle style,
  Brightness brightness,
  double open,
) {
  if (!open.isFinite || open <= 0) return;
  final t = open.clamp(0.0, 1.0);
  final night = brightness == Brightness.dark;
  // Start almost flat: a short settling motion instead of a travelling roll.
  final left = _sheet.left + 15 * (1 - t);
  final visible = Rect.fromLTRB(left, 12, 390, 308);
  final (day, dusk, pigment) = switch (style) {
    AppThemeStyle.ochre => (0xfff9ecd1, 0xffc7b191, 0xff81452d),
    AppThemeStyle.jade => (0xffe7efdf, 0xffb6b9a1, 0xff26594a),
    AppThemeStyle.indigo => (0xffe8eef3, 0xffaeb8bf, 0xff26486a),
    AppThemeStyle.plum => (0xfff7e8e4, 0xffc5afa7, 0xff733c50),
  };
  final ink = Color(pigment);
  final paper = Color(night ? dusk : day);
  final rim = Color.lerp(paper, ink, night ? .17 : .095)!;
  final edge = RRect.fromRectAndRadius(visible, const Radius.circular(1.6));
  final paint = Paint();
  for (final spread in [4.0, 2.0, .7]) {
    canvas.drawRRect(
      edge.inflate(spread).shift(const Offset(0, 2)),
      paint
        ..color = Colors.black.withValues(
          alpha: (night ? .12 : .05) * math.min(1.0, t * 18),
        ),
    );
  }
  canvas.save();
  canvas.clipRRect(edge);
  canvas.drawRect(
    _sheet,
    paint
      ..shader = RadialGradient(
        center: const Alignment(-.08, -.14),
        radius: .84,
        colors: [Color.lerp(paper, Colors.white, .09)!, paper, rim],
        stops: const [0, .62, 1],
      ).createShader(_sheet),
  );
  switch (style) {
    case AppThemeStyle.ochre:
      _sunset(canvas, ink, paper);
    case AppThemeStyle.jade:
      _bamboo(canvas, ink, paper);
    case AppThemeStyle.indigo:
      _moon(canvas, ink, paper);
    case AppThemeStyle.plum:
      _blossoms(canvas, ink, paper);
  }
  _grain.paint(canvas, ink);
  canvas.drawRRect(
    edge.deflate(.42),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .84
      ..color = ink.withValues(alpha: .28),
  );
  if (t < 1) {
    final strip = Rect.fromLTWH(left, 12, 12, 296);
    canvas.drawRect(
      strip,
      Paint()
        ..shader = LinearGradient(
          colors: [
            ink.withValues(alpha: .13 * (1 - t)),
            Colors.white.withValues(alpha: .31 * (1 - t)),
            Colors.transparent,
          ],
        ).createShader(strip),
    );
  }
  canvas.restore();
}

Paint _brush(Color pigment, double alpha, [double width = 0]) => Paint()
  ..color = pigment.withValues(alpha: alpha)
  ..style = width == 0 ? PaintingStyle.fill : PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeWidth = width;

void _sunset(Canvas c, Color ink, Color paper) {
  c.drawCircle(const Offset(52, 190), 18, _brush(const Color(0xffce5128), .62));
  _paintWash(c, ink, paper);
  for (final (x, y, k) in [
    (39.0, 118.0, .65),
    (56.0, 128.0, 1.0),
    (75.0, 122.0, .53),
    (85.0, 111.0, .4),
  ]) {
    c.save();
    c.translate(x, y);
    c.scale(k);
    c.rotate(-.18);
    c.drawPath(
      Path()
        ..moveTo(-11, -4)
        ..quadraticBezierTo(-3, -4, 0, 0)
        ..quadraticBezierTo(3, -6, 10, -7)
        ..quadraticBezierTo(4, -4, 0, 2)
        ..quadraticBezierTo(-4, -2, -11, -4),
      _brush(ink, .64),
    );
    c.restore();
  }
  for (var i = 0; i < 3; i++) {
    c.drawLine(
      Offset(12 + i * 6, 184 + i * 5),
      Offset(55 + i * 10, 184 + i * 5),
      _brush(paper, .65, 1),
    );
  }
}

void _bamboo(Canvas c, Color ink, Color paper) {
  // Stagger the joints; leaves start at the nodes, not at random positions.
  for (final (x, tilt, alpha) in [
    (17.0, -.17, .13),
    (38.0, .09, .24),
    (354.0, .08, .18),
    (386.0, -.17, .37),
  ]) {
    c.save();
    c.translate(x, 284);
    c.rotate(tilt);
    for (var j = 0; j < 6; j++) {
      final y = -j * 49.0;
      c.drawPath(
        Path()
          ..moveTo(-2.8, y)
          ..quadraticBezierTo(-1.3, y - 23, -2.2, y - 47)
          ..lineTo(2.2, y - 47)
          ..quadraticBezierTo(1.4, y - 20, 2.7, y)
          ..close(),
        _brush(ink, alpha),
      );
      c.drawLine(Offset(-3, y), Offset(3, y - 1), _brush(ink, alpha + .08, 1));
      if (j == 0 || j.isEven) continue;
      c.save();
      c.translate(0, y);
      c.scale(x < 100 ? 1 : -1, 1);
      c.drawPath(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(7, -14, 23, -16),
        _brush(ink, alpha, .9),
      );
      for (final (dx, dy, a) in [
        (7.0, -9.0, -1.16),
        (14.0, -13.0, .95),
        (19.0, -15.0, -.38),
        (21.0, -16.0, .39),
      ]) {
        c.save();
        c.translate(dx, dy);
        c.rotate(a + j * .04);
        c.drawPath(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(10, -5, 24, 3)
            ..quadraticBezierTo(12, 1, 0, 0),
          _brush(ink, alpha + .075),
        );
        c.restore();
      }
      c.restore();
    }
    c.restore();
  }
  c.drawRect(
    const Rect.fromLTRB(10, 200, 390, 308),
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [paper.withValues(alpha: 0), paper],
      ).createShader(const Rect.fromLTRB(10, 200, 390, 288)),
  );
  for (var i = 0; i < 6; i++) {
    final y = 267.0 + 6 * i;
    c.drawPath(
      Path()
        ..moveTo(10, y)
        ..cubicTo(85 + i * 8, y + 12, 122, y - 7, 169 + i * 12, y + 2)
        ..quadraticBezierTo(271, y + 13, 390, y - 11),
      _brush(ink, .15 - i * .012, 1),
    );
  }
  for (final x in [36.0, 52.0, 330.0, 353.0, 369.0]) {
    c.drawOval(
      Rect.fromCenter(
        center: Offset(x, 278 + 8 * math.cos(x)),
        width: 9 + x % 15,
        height: 4 + x % 6,
      ),
      _brush(ink, .22),
    );
  }
}

void _moon(Canvas c, Color ink, Color paper) {
  const moon = Offset(55, 92);
  c.drawCircle(
    moon,
    58,
    Paint()
      ..shader = RadialGradient(
        colors: [const Color(0xfffef6da), paper.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: moon, radius: 58)),
  );
  c.drawCircle(moon, 21, _brush(const Color(0xfffff8dc), .95));
  c.drawCircle(moon, 21, _brush(ink, .16, .65));
  c.drawPath(
    Path()
      ..moveTo(10, 254)
      ..lineTo(38, 245)
      ..lineTo(52, 248)
      ..lineTo(83, 259)
      ..lineTo(10, 259)
      ..close()
      ..moveTo(302, 259)
      ..lineTo(366, 237)
      ..lineTo(390, 242)
      ..lineTo(390, 259)
      ..close(),
    _brush(ink, .17),
  );
  for (var i = 0; i < 12; i++) {
    final y = 257 + i * 4.5;
    c.drawPath(
      Path()
        ..moveTo(10, y)
        ..quadraticBezierTo(75, y - 3, 167, y + 1)
        ..quadraticBezierTo(252, y + 5, 390, y - 2)
        ..lineTo(390, 310)
        ..lineTo(10, 310)
        ..close(),
      _brush(ink, .035),
    );
    final w = 4 + 9 * math.sin(i * 7).abs();
    final x = 55 + 5 * math.cos(i * 4);
    c.drawLine(
      Offset(x - w, y),
      Offset(x + w, y),
      _brush(const Color(0xfffff4d6), .84, 1.3),
    );
  }
  _skiff(c, ink);
}

void _blossoms(Canvas c, Color ink, Color paper) {
  _paintWash(c, ink, paper);
  const bark = Color(0xff493031);
  c.drawPath(
    Path()
      ..moveTo(7, 178)
      ..lineTo(31, 117)
      ..lineTo(32, 82)
      ..lineTo(79, 45)
      ..lineTo(126, 28)
      ..lineTo(79, 48)
      ..lineTo(37, 84)
      ..lineTo(36, 120)
      ..lineTo(7, 194)
      ..close(),
    _brush(bark, .66),
  );
  c.drawPath(
    Path()
      ..moveTo(32, 86)
      ..lineTo(18, 54)
      ..lineTo(22, 21)
      ..moveTo(35, 108)
      ..lineTo(64, 78)
      ..lineTo(82, 76)
      ..moveTo(63, 59)
      ..lineTo(68, 33)
      ..lineTo(59, 17)
      ..moveTo(90, 41)
      ..lineTo(102, 45)
      ..lineTo(134, 36),
    _brush(bark, .62, 1.35),
  );
  for (final (x, y, r) in [
    (22.0, 37.0, 6.0),
    (26.0, 68.0, 4.0),
    (34.0, 86.0, 8.0),
    (66.0, 33.0, 7.0),
    (58.0, 61.0, 6.5),
    (80.0, 45.0, 5.0),
    (105.0, 44.0, 4.0),
    (66.0, 77.0, 5.0),
    (118.0, 30.0, 3.0),
  ]) {
    c.save();
    c.translate(x, y);
    c.rotate(x);
    for (var j = 0; j < 5; j++) {
      c.rotate(math.pi * .4);
      c.drawOval(
        Rect.fromCenter(
          center: Offset(r * .56, 0),
          width: r * 1.17,
          height: r * .97,
        ),
        _brush(const Color(0xffae324c), .42 + j * .055),
      );
      c.drawLine(Offset.zero, Offset(r * .48, 0), _brush(paper, .84, .55));
      c.drawCircle(Offset(r * .48, 0), .64, _brush(const Color(0xffe5b55b), 1));
    }
    c.restore();
  }
  for (final (x, y) in [
    (70.0, 115.0),
    (49.0, 151.0),
    (59.0, 183.0),
    (103.0, 281.0),
    (138.0, 290.0),
  ]) {
    c.save();
    c.translate(x, y);
    c.rotate(y);
    c.drawOval(const Rect.fromLTWH(-3, -1.6, 6, 3.2), _brush(ink, .42));
    c.restore();
  }
}

void _paintWash(Canvas canvas, Color ink, Color paper) {
  void ridge(Path silhouette, double top, double base, double density) {
    canvas.drawPath(
      silhouette,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ink.withValues(alpha: density),
            ink.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTRB(10, top, 390, base)),
    );
  }

  // A pass on the far shore disappears behind low mist.
  ridge(
    Path()
      ..moveTo(10, 198)
      ..lineTo(22, 208)
      ..lineTo(26, 207)
      ..quadraticBezierTo(34, 211, 43, 232)
      ..lineTo(54, 225)
      ..lineTo(61, 227)
      ..cubicTo(76, 253, 72, 244, 88, 261)
      ..lineTo(124, 282)
      ..lineTo(10, 282)
      ..close(),
    198,
    271,
    .15,
  );
  ridge(
    Path()
      ..moveTo(10, 235)
      ..lineTo(24, 228)
      ..lineTo(28, 234)
      ..quadraticBezierTo(46, 260, 58, 259)
      ..lineTo(93, 287)
      ..lineTo(10, 287)
      ..close(),
    229,
    287,
    .19,
  );
  ridge(
    Path()
      ..moveTo(241, 285)
      ..lineTo(295, 263)
      ..lineTo(307, 265)
      ..lineTo(327, 243)
      ..quadraticBezierTo(337, 238, 349, 213)
      ..lineTo(354, 217)
      ..lineTo(362, 207)
      ..lineTo(370, 187)
      ..lineTo(377, 181)
      ..lineTo(390, 195)
      ..lineTo(390, 287)
      ..close(),
    184,
    283,
    .16,
  );
  ridge(
    Path()
      ..moveTo(261, 292)
      ..lineTo(308, 273)
      ..lineTo(321, 268)
      ..quadraticBezierTo(342, 249, 351, 244)
      ..lineTo(362, 249)
      ..lineTo(390, 216)
      ..lineTo(390, 293)
      ..close(),
    222,
    294,
    .20,
  );
  ridge(
    Path()
      ..moveTo(289, 307)
      ..quadraticBezierTo(310, 296, 333, 293)
      ..lineTo(350, 285)
      ..lineTo(359, 286)
      ..lineTo(390, 268)
      ..lineTo(390, 308)
      ..lineTo(289, 308)
      ..close(),
    271,
    314,
    .29,
  );
  final mist = Paint()..color = paper.withValues(alpha: .48);
  canvas.drawPath(
    Path()
      ..moveTo(308, 250)
      ..quadraticBezierTo(345, 247, 388, 236)
      ..quadraticBezierTo(360, 248, 308, 250)
      ..close()
      ..moveTo(10, 248)
      ..quadraticBezierTo(31, 254, 76, 255)
      ..quadraticBezierTo(28, 258, 10, 248)
      ..close(),
    mist,
  );
}

void _skiff(Canvas canvas, Color ink) {
  // A lone covered skiff and three broken reflections below the calligraphy.
  final boat = Path()
    ..moveTo(232, 281)
    ..quadraticBezierTo(246, 285, 261, 280)
    ..lineTo(256, 284)
    ..lineTo(238, 285)
    ..close()
    ..moveTo(240, 283)
    ..quadraticBezierTo(244, 271, 252, 282)
    ..close();
  canvas.drawPath(boat, Paint()..color = ink.withValues(alpha: .56));
  canvas.drawPath(
    Path()
      ..moveTo(250, 276)
      ..lineTo(266, 285)
      ..moveTo(219, 286)
      ..lineTo(254, 286)
      ..moveTo(244, 288)
      ..lineTo(275, 288)
      ..moveTo(233, 291)
      ..lineTo(249, 291),
    Paint()
      ..color = ink.withValues(alpha: .36)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65,
  );
}

// Batch the tiny marks by pigment. Keep their positions fixed across frames
// and across theme changes; no per-frame random sampling or blur filters.
final _grain = _PaperGrain();

class _PaperGrain {
  final straw = Path(), silk = Path(), flecks = Path(), glints = Path();
  _PaperGrain() {
    final rand = math.Random(418);
    final r = rand.nextDouble;
    for (var i = 0; i < 1150; i++) {
      final x = 10 + r() * 380, y = 12 + r() * 296;
      final a = r() * math.pi;
      final length = .6 + math.pow(r(), 3) * 6;
      final dx = math.cos(a) * length, dy = math.sin(a) * length;
      (i.isEven ? straw : silk)
        ..moveTo(x, y)
        ..quadraticBezierTo(
          x + dx * .52 + dy * .14,
          y + dy * .52 - dx * .14,
          x + dx,
          y + dy,
        );
    }
    for (var i = 0; i < 174; i++) {
      final x = 10 + r() * 380, y = 12 + r() * 296;
      if (x > 78 && x < 318 && y > 36 && y < 270) continue;
      final w = .35 + math.pow(r(), 3) * 2.8;
      final h = w * (.36 + r() * .65);
      flecks
        ..moveTo(x, y)
        ..lineTo(x + w * .78, y - h * .5)
        ..lineTo(x + w, y + h * .46)
        ..lineTo(x + w * .35, y + h)
        ..close();
      glints
        ..moveTo(x, y)
        ..lineTo(x + w * .78, y - h * .5)
        ..lineTo(x + w * .34, y + h * .35)
        ..close();
    }
  }

  void paint(Canvas canvas, Color ink) {
    final fiber = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .46;
    canvas.drawPath(straw, fiber..color = ink.withValues(alpha: .088));
    canvas.drawPath(silk, fiber..color = Colors.white.withValues(alpha: .23));
    canvas.drawPath(flecks, Paint()..color = const Color(0x96b18133));
    canvas.drawPath(glints, Paint()..color = const Color(0xcaffdf88));
  }
}
