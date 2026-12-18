part of '../cover_art.dart';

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
