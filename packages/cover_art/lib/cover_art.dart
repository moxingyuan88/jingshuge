import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'cover_styles.dart';

export 'cover_styles.dart';

part 'cover_art_palette.dart';
part 'cover_art_typography.dart';
part 'cover_art_drawing.dart';
part 'cover_art_inscription.dart';
part 'cover_art/horizon.dart';
part 'cover_art/scroll.dart';
part 'cover_art/bind.dart';
part 'cover_art/jian.dart';
part 'cover_art/qinglv.dart';
part 'cover_art/gong.dart';
part 'cover_art/shuimo.dart';
part 'cover_art/bamboo.dart';

const double _coverWidth = 900;
const double _coverHeight = 1200;

/// Cover templates and palettes ported from 净书阁 1.1.9 (`cover-art.js`).
///
/// The canvas is always laid out at 900×1200 and then scaled to the paint
/// bounds, so previews and exported PNGs are identical. All random marks come
/// from a deterministic seed derived from style, palette, title and author.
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
    final style = normalizeDeskCoverStyle(styleKey, fallback: 'horizon');
    final palette = _coverPalettes[normalizeDeskCoverPalette(paletteKey)]!;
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
    final shadowColor = Theme.of(context).colorScheme.shadow;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: shadowColor.withValues(alpha: 0.8),
                  blurRadius: 20,
                  offset: const Offset(4, 9),
                ),
                BoxShadow(
                  color: shadowColor.withValues(alpha: 0.12),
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
