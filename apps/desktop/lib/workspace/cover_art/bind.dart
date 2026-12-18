part of '../cover_art.dart';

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
