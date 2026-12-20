part of '../cover_art.dart';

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
  final wall = palette.wall;
  final gold = palette.gold;
  final dark = palette.mount;
  final warm = palette.label;

  // A quiet vermilion wall with a soft falloff keeps the gold restrained.
  cx.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = _hex(wall));
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(w, h),
        <Color>[_rgba('#ffffff', .10), _rgba(wall, .04), _rgba('#180b09', .38)],
        const <double>[0, .42, 1],
      ),
  );
  _cloth(cx, random, 0, 0, w, h, .018);

  // The outer border is deliberately fine, like a gilded album cover.
  cx.drawRect(
    const Rect.fromLTWH(46, 46, w - 92, h - 92),
    Paint()
      ..color = _rgba(gold, .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
  cx.drawRect(
    const Rect.fromLTWH(62, 62, w - 124, h - 124),
    Paint()
      ..color = _rgba(gold, .20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8,
  );

  // Keep the architectural mass to the left so vertical inscriptions stay clear.
  cx.save();
  cx.translate(-30, 80);
  cx.scale(.84, .84);

  // A roof eave sits in the distance, giving the wall a strong upper rhythm.
  final eave = Path()
    ..moveTo(72, 278)
    ..lineTo(690, 278)
    ..lineTo(646, 321)
    ..lineTo(120, 321)
    ..close();
  cx.drawPath(eave, Paint()..color = _rgba(dark, .72));
  cx.drawPath(
    eave,
    Paint()
      ..color = _rgba(gold, .70)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
  cx.drawLine(
    const Offset(90, 329),
    const Offset(670, 329),
    Paint()
      ..color = _rgba(gold, .30)
      ..strokeWidth = 1,
  );
  for (var i = 0; i < 14; i++) {
    final x = 94 + i * 41.0;
    cx.drawLine(
      Offset(x, 280),
      Offset(x + 25, 318),
      Paint()
        ..color = _rgba(gold, .18)
        ..strokeWidth = 1,
    );
  }

  // A warm halo behind the central gate makes the architecture read at a glance.
  cx.drawCircle(
    const Offset(395, 700),
    248,
    Paint()
      ..shader = ui.Gradient.radial(const Offset(395, 700), 248, <Color>[
        _rgba('#f7d99a', .20),
        _rgba('#f7d99a', 0),
      ]),
  );

  // Deep gate opening. The arch is filled first and outlined afterwards for
  // a clean seal-like edge at small preview sizes.
  final opening = Path()
    ..moveTo(154, 1060)
    ..lineTo(154, 672)
    ..cubicTo(154, 505, 244, 430, 395, 430)
    ..cubicTo(546, 430, 636, 505, 636, 672)
    ..lineTo(636, 1060)
    ..close();
  cx.drawPath(opening, Paint()..color = _rgba('#160d0b', .58));
  cx.drawPath(
    opening,
    Paint()
      ..color = _rgba(gold, .82)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2,
  );

  // Door panels and lattice give the focal opening hand-built detail.
  final inner = Path()
    ..moveTo(189, 1048)
    ..lineTo(189, 688)
    ..cubicTo(189, 561, 262, 486, 395, 486)
    ..cubicTo(528, 486, 601, 561, 601, 688)
    ..lineTo(601, 1048)
    ..close();
  cx.drawPath(inner, Paint()..color = _rgba('#2a1511', .34));
  cx.drawLine(
    const Offset(395, 560),
    const Offset(395, 1048),
    Paint()
      ..color = _rgba(gold, .43)
      ..strokeWidth = 1.4,
  );
  for (final x in <double>[228, 279, 330, 460, 511, 562]) {
    cx.drawLine(
      Offset(x, 650),
      Offset(x, 1048),
      Paint()
        ..color = _rgba(gold, .16)
        ..strokeWidth = 1,
    );
  }
  for (var i = 0; i < 4; i++) {
    final y = 730 + i * 72.0;
    cx.drawLine(
      Offset(198, y),
      Offset(592, y),
      Paint()
        ..color = _rgba(gold, .12)
        ..strokeWidth = 1,
    );
  }
  cx.drawCircle(
    const Offset(395, 756),
    22,
    Paint()
      ..color = _rgba(gold, .34)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );
  cx.drawCircle(const Offset(395, 756), 5, Paint()..color = _rgba(gold, .72));

  // Foreground pillars frame the gate and carry the strongest gold accents.
  for (final x in <double>[114, 676]) {
    cx.drawRect(
      Rect.fromLTWH(x, 450, 46, 638),
      Paint()..color = _rgba(dark, .70),
    );
    cx.drawRect(
      Rect.fromLTWH(x + 8, 450, 30, 638),
      Paint()
        ..color = _rgba(gold, .42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
    cx.drawRect(
      Rect.fromLTWH(x - 12, 425, 70, 28),
      Paint()..color = _rgba(gold, .78),
    );
    cx.drawRect(
      Rect.fromLTWH(x - 23, 1082, 92, 24),
      Paint()..color = _rgba(gold, .48),
    );
  }

  // A low stone threshold settles the composition and catches a last glint.
  cx.drawRect(
    const Rect.fromLTWH(92, 1060, 696, 36),
    Paint()..color = _rgba(dark, .76),
  );
  cx.drawLine(
    const Offset(92, 1060),
    const Offset(788, 1060),
    Paint()
      ..color = _rgba(gold, .72)
      ..strokeWidth = 2,
  );
  cx.drawLine(
    const Offset(132, 1105),
    const Offset(748, 1105),
    Paint()
      ..color = _rgba(gold, .22)
      ..strokeWidth = 1,
  );

  cx.restore();

  // Leave the right side calm for the vertical title and author block.
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: 780,
      yTop: 112,
      maxH: 390,
      maxFS: 108,
      minFS: 30,
      maxCols: 2,
      font: 'song',
      authorFont: 'kai',
      color: _hex(warm),
      subColor: _rgba(warm, .84),
      sealBg: _hex(gold),
      sealFg: _hex(wall),
      shadow: const _Shadow(Color(0x6B000000), 2.4, 2.4),
    ),
    info,
  );
}
