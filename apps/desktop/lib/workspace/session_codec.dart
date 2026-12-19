part of 'desktop_data.dart';

abstract final class _SessionCodec {
  static const limit = 16 * 1024 * 1024;
  static bool isCover(String name) =>
      RegExp(r'^session-cover(?:-[0-9]+-[0-9]+)?\.bin$').hasMatch(name);

  static List<int> coverBytes(String encoded) {
    if (encoded.length > (limit + 2) ~/ 3 * 4) {
      throw const FormatException('封面过大。');
    }
    final bytes = base64Decode(encoded);
    if (bytes.length > limit) throw const FormatException('封面过大。');
    return bytes;
  }

  static Map<String, dynamic> decode(String raw) {
    final value = jsonDecode(raw);
    if (value is! Map<String, dynamic> ||
        !const [1, 2].contains(value['schemaVersion'] ?? value['version']) ||
        value['path'] is! String ||
        (value['review'] != null && value['review'] is! Map)) {
      throw const FormatException();
    }
    value['schemaVersion'] = 2;
    return value;
  }

  static Map<String, Object?> encode(Map<String, Object?> value) {
    final review = value['review'];
    return {
      ...value,
      'schemaVersion': 2,
      if (review is Map)
        'review': (Map<String, Object?>.from(review)..remove('coverFile')),
    };
  }
}
