import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'cover_styles.dart';

export 'cover_styles.dart';

part 'cover_art_palette.dart';
part 'cover_art_typography.dart';
part 'cover_art_drawing.dart';
part 'cover_art_inscription.dart';
part 'cover_art/illustration.dart';
part 'cover_art/qinglv.dart';
part 'cover_art/bamboo.dart';

const double _coverWidth = 900;
const double _coverHeight = 1200;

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

  String get _style => normalizeDeskCoverStyle(styleKey);
  _Illustration? get _illustration => _illustrations[_style];
  _CoverPalette get _palette =>
      _coverPalettes[normalizeDeskCoverPalette(paletteKey)]!;

  @override
  void paint(Canvas canvas, Size size) {
    final style = _style;
    final palette = _palette;
    final cleaned = _cleanText(title);
    final cleanTitle = cleaned.isEmpty ? '未命名' : cleaned;
    final cleanAuthor = _cleanText(author);
    final random = _Rng(
      _hashStr('$style|${palette.id}|$cleanTitle|$cleanAuthor'),
    );
    final info = _CoverInfo();
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / _coverWidth, size.height / _coverHeight);
    final art = _illustration;
    if (art != null) {
      art.paintLettering(canvas, palette, cleanTitle, cleanAuthor);
    } else if (style == 'qinglv') {
      _drawQinglv(canvas, palette, random, cleanTitle, cleanAuthor, info);
    } else {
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
    final painter = CoverArt(
      title: title,
      author: author,
      styleKey: styleKey,
      paletteKey: paletteKey,
    );
    final art = painter._illustration;
    Widget? background;
    if (art != null) {
      background = Image.asset(
        art.asset,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      );
      final grade = painter._palette.grade;
      if (grade != null)
        background = ColorFiltered(colorFilter: grade, child: background);
    }
    final preview = AspectRatio(
      aspectRatio: 3 / 4,
      child: CustomPaint(foregroundPainter: painter, child: background),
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
  const size = Size(_coverWidth, _coverHeight);
  final painter = CoverArt(
    title: title,
    author: author,
    styleKey: styleKey,
    paletteKey: paletteKey,
  );
  final background = await painter._illustration?.load();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  try {
    if (background != null) {
      canvas.drawImage(
        background,
        Offset.zero,
        Paint()..colorFilter = painter._palette.grade,
      );
    }
    painter.paint(canvas, size);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        size.width.toInt(),
        size.height.toInt(),
      );
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  } finally {
    background?.dispose();
  }
}
