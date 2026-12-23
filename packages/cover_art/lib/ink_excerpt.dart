import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _sampleSize = 16 * 1024;
final _skip = RegExp(
  r'^(?:第[一二三四五六七八九十百千万零〇两\d]+[卷章节回部篇]|作者|书名|译者|出版|版权|简介|目录|内容提要|序言|前言|正文|楔子)|https?://|www\.|公众号|关注微信|电子书下载|版权所有|加入书架|求月票|求推荐|[<>\u0000\uFFFD]',
  caseSensitive: false,
);
final _punctuation = RegExp(r'[，。！？；、…,.!?;]+');
final _phrase = RegExp(r'^[“‘「『]?([\u3400-\u4DBF\u4E00-\u9FFF]{4,10})[”’」』]?$');

/// Pick a single run of adjacent clauses. Never splice distant words or
/// display a partial clause cut off by the sample boundary.
String? inkExcerpt(String source) {
  final text = source.length > _sampleSize
      ? source.substring(0, _sampleSize)
      : source;
  String? best;
  var bestCount = 0;
  for (final row in const LineSplitter().convert(text)) {
    final line = row.trim();
    if (line.isEmpty || _skip.hasMatch(line)) continue;
    final run = <String>[];
    var start = 0;
    for (final mark in _punctuation.allMatches(line)) {
      final phrase = _phrase
          .firstMatch(line.substring(start, mark.start).trim())
          ?.group(1);
      start = mark.end;
      if (phrase == null) {
        run.clear();
        continue;
      }
      run.add(phrase);
      if (run.length == 3) return run.join('\n');
      if (run.length > bestCount) {
        best = run.join('\n');
        bestCount = run.length;
      }
    }
  }
  return best;
}

/// Read only a bounded prefix of a selected local TXT. Other formats use
/// the description already provided by the normal import pipeline.
Future<String?> readInkExcerpt(String path) async {
  if (path.isEmpty ||
      path.startsWith(r'\\') ||
      path.startsWith('//') ||
      path.contains('://'))
    return null;
  try {
    final file = await File(path).open();
    try {
      final bytes = await file.read(_sampleSize);
      if (bytes.length < 2) return null;
      final data = ByteData.sublistView(bytes);
      final bom = data.getUint16(0);
      if (bom == 0xfffe || bom == 0xfeff) {
        final order = bom == 0xfffe ? Endian.little : Endian.big;
        return inkExcerpt(
          String.fromCharCodes([
            for (var i = 2; i + 1 < bytes.length; i += 2)
              data.getUint16(i, order),
          ]),
        );
      }
      // A multibyte character may straddle the limit. Only that last
      // incomplete character may be dropped; never guess legacy encodings.
      var end = bytes.length;
      if (end == _sampleSize) {
        var i = end - 1;
        while (i > 0 && (bytes[i] & 0xc0) == 0x80) {
          i--;
        }
        final width = bytes[i] >= 0xf0
            ? 4
            : bytes[i] >= 0xe0
            ? 3
            : bytes[i] >= 0xc0
            ? 2
            : 1;
        if (i + width > end) end = i;
      }
      return inkExcerpt(utf8.decode(Uint8List.sublistView(bytes, 0, end)));
    } finally {
      await file.close();
    }
  } on Exception {
    return null;
  }
}
