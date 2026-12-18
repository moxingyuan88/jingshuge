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
