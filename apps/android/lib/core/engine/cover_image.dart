import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';

/// A decoded cover image already re-encoded as PNG for the engine.
class CoverImage {
  const CoverImage({
    required this.name,
    required this.bytes,
    required this.width,
    required this.height,
  });

  final String name;
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Picks and normalises a cover image; injectable so tests avoid plugins.
typedef CoverPicker = Future<CoverImage?> Function();

/// The engine rejects covers larger than this.
const int coverMaxBytes = 16 * 1024 * 1024;

/// Covers are downscaled to this longest edge to keep EPUB size reasonable.
const int coverMaxEdge = 1600;

const List<String> _coverExtensions = ['png', 'jpg', 'jpeg', 'webp'];

/// Reader-facing failure while preparing a cover.
class CoverPickFailure implements Exception {
  const CoverPickFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Lets the reader choose a cover and returns it as PNG bytes.
Future<CoverImage?> pickCoverImage() async {
  final file = await openFile(
    acceptedTypeGroups: [
      const XTypeGroup(label: '封面图片', extensions: _coverExtensions),
    ],
  );
  if (file == null) return null;
  return encodeCover(name: file.name, raw: await file.readAsBytes());
}

/// Decodes [raw] and re-encodes it as PNG, shrinking oversized images.
///
/// # Errors
/// Throws [CoverPickFailure] when the image cannot be decoded or exceeds
/// [coverMaxBytes] after normalisation.
Future<CoverImage> encodeCover({
  required String name,
  required Uint8List raw,
}) async {
  final first = await _decode(raw);
  final longest = first.width > first.height ? first.width : first.height;
  final image = longest > coverMaxEdge
      ? await _decode(raw, targetWidth: _scaledWidth(first))
      : first;
  if (!identical(image, first)) {
    first.dispose();
  }
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final width = image.width;
  final height = image.height;
  image.dispose();
  if (data == null) throw const CoverPickFailure('封面图片无法转换为 PNG。');
  final bytes = data.buffer.asUint8List();
  if (bytes.length > coverMaxBytes) {
    throw const CoverPickFailure('封面图片过大，请换一张更小的图片。');
  }
  return CoverImage(name: name, bytes: bytes, width: width, height: height);
}

int _scaledWidth(ui.Image image) {
  final longest = image.width > image.height ? image.width : image.height;
  return (image.width * coverMaxEdge / longest).round();
}

Future<ui.Image> _decode(Uint8List raw, {int? targetWidth}) async {
  try {
    final codec = await ui.instantiateImageCodec(raw, targetWidth: targetWidth);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } on Object {
    throw const CoverPickFailure('无法读取该图片，请选择 PNG、JPG 或 WEBP 文件。');
  }
}
