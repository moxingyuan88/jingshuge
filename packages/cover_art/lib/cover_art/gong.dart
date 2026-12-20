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
  final red = palette.wall;
  cx.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = _hex(red));
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(w, h),
        <Color>[_rgba('#ffffff', .10), _rgba('#000000', .24)],
      ),
  );
  final gold = palette.gold;
  // Clean palace gate motif with one clear focal circle.
  cx.drawCircle(
    const Offset(450, 770),
    208,
    Paint()..color = _rgba('#f6d99a', .12),
  );
  cx.drawCircle(
    const Offset(450, 770),
    170,
    Paint()
      ..color = _rgba(gold, .58)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
  cx.drawCircle(
    const Offset(450, 770),
    154,
    Paint()
      ..color = _rgba(gold, .16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1,
  );
  final gate = Path()
    ..moveTo(166, 1010)
    ..lineTo(166, 700)
    ..quadraticBezierTo(166, 570, 450, 520)
    ..quadraticBezierTo(734, 570, 734, 700)
    ..lineTo(734, 1010);
  cx.drawPath(
    gate,
    Paint()
      ..color = _rgba(gold, .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );
  for (var i = 0; i < 7; i++) {
    final x = 215 + i * 78.0;
    cx.drawLine(
      Offset(x, 690),
      Offset(x, 1010),
      Paint()
        ..color = _rgba(gold, .22)
        ..strokeWidth = 1,
    );
  }
  cx.drawLine(
    const Offset(100, 1010),
    const Offset(800, 1010),
    Paint()
      ..color = _rgba(gold, .62)
      ..strokeWidth = 2,
  );
  cx.drawRect(
    const Rect.fromLTWH(62, 62, w - 124, h - 124),
    Paint()
      ..color = _rgba(gold, .76)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8,
  );
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: 770,
      yTop: 138,
      maxH: 390,
      maxFS: 108,
      minFS: 30,
      maxCols: 2,
      font: 'song',
      authorFont: 'kai',
      color: _hex(gold),
      subColor: _rgba(gold, .82),
      sealBg: _hex(palette.label),
      sealFg: _hex(red),
      shadow: const _Shadow(Color(0x66000000), 2, 2),
    ),
    info,
  );
}
