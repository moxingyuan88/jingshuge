import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:jingshuge_android/src/rust/frb_generated.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/core/engine/export_options.dart';

import 'support/fakes.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';

void main() {
  final dll = Platform.environment['JINGSHUGE_ENGINE_DLL'];
  test(
    'actual gateway preserves keeps and structural separators in EPUB output',
    () async {
      await RustLib.init(externalLibrary: ExternalLibrary.open(dll!));
      addTearDown(RustLib.dispose);
      final dir = await Directory.systemTemp.createTemp('jsg-cleanup-ffi-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/synthetic.txt');
      await file.writeAsString(
        '001 开始\n甲。\n---\n\n018 已跳号\n乙。\nhttps://example.com\n019 归途\n丙。',
      );
      final gateway = RustEngineGateway(FakePlatform(directory: dir));
      final book = await gateway.probeBook(
        name: 'synthetic.txt',
        path: file.path,
      );
      final rows = await gateway.reviewBook(book);
      expect(rows.rows.map((row) => row.line), [7]);
      expect(await gateway.readSourceLines(book, 3, 1), ['---']);
      final home = HomeController(platform: FakePlatform(directory: dir), engine: gateway);
      addTearDown(home.dispose);
      home.adoptProbe(book);
      await home.loadReview();
      expect(home.acceptedLines, isEmpty, reason: 'URL category requires explicit confirmation');
      expect(await home.exportEpub(const ExportOptions(title: '合成测试', author: '')), isFalse);
      expect(home.exportMessage, contains('待确认'));
      home.setSuggestionAccepted(7, false);
      expect(await home.exportEpub(const ExportOptions(title: '明确保留测试', author: '')), isTrue);

      for (final keep in [true, false]) {
        final output = await gateway.exportEpub(
          ExportRequest(
            book: book,
            options: const ExportOptions(title: '合成测试', author: ''),
            accepted: const [],
            keptLines: keep ? [7] : [],
          ),
        );
        final result = await gateway.probeBook(
          name: 'result.epub',
          path: output.outputPath,
        );
        expect(result.chapterCount, book.chapterCount);
        final lines = await gateway.readSourceLines(
          result,
          1,
          result.lineCount,
        );
        expect(lines.join('\n'), contains('---'));
        expect(lines.join('\n').contains('https://example.com'), keep);
      }
    },
    skip: dll == null
        ? 'Set JINGSHUGE_ENGINE_DLL for real gateway verification.'
        : false,
  );
}
