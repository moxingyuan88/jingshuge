import 'dart:typed_data';

import 'package:jingshuge_cover_art/cover_art.dart' as art;

/// Template cover choice shared with the desktop app.
class CoverTemplate {
  const CoverTemplate({
    this.styleKey = art.defaultCoverStyle,
    this.paletteKey = 'xuan',
  });

  final String styleKey;
  final String paletteKey;

  CoverTemplate copyWith({String? styleKey, String? paletteKey}) =>
      CoverTemplate(
        styleKey: styleKey ?? this.styleKey,
        paletteKey: paletteKey ?? this.paletteKey,
      );
}

/// Style and palette keys rendered by the shared cover package.
const Map<String, String> coverTemplateStyles = art.deskCoverStyles;
const Map<String, String> coverTemplatePalettes = art.deskCoverPalettes;

/// Draws a 900×1200 template cover and returns PNG bytes.
typedef CoverTemplateRenderer =
    Future<Uint8List> Function({
      required String title,
      required String author,
      required String styleKey,
      required String paletteKey,
    });

/// Default renderer backed by the shared `packages/cover_art` package.
///
/// The template references the desktop font families; on Android they are not
/// bundled, so text falls back to the system default font.
Future<Uint8List> renderTemplateCover({
  required String title,
  required String author,
  required String styleKey,
  required String paletteKey,
}) => art.renderCoverPng(
  title: title,
  author: author,
  styleKey: styleKey,
  paletteKey: paletteKey,
);
