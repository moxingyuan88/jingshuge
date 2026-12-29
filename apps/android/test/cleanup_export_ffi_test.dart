import 'package:jingshuge_android/core/engine/manual_revision.dart';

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
      final home = HomeController(
        platform: FakePlatform(directory: dir),
        engine: gateway,
      );
      addTearDown(home.dispose);
      home.adoptProbe(book);
      await home.loadReview();
      expect(home.acceptedLines, contains(7));
      expect(
        await home.exportEpub(const ExportOptions(title: '合成测试', author: '')),
        isTrue,
      );
      home.setSuggestionAccepted(7, false);
      expect(
        await home.exportEpub(const ExportOptions(title: '明确保留测试', author: '')),
        isTrue,
      );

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
  test(
    'default anomaly cleanup and explicit keeps survive actual EPUB export',
    () async {
      await RustLib.init(externalLibrary: ExternalLibrary.open(dll!));
      addTearDown(RustLib.dispose);
      final dir = await Directory.systemTemp.createTemp('jsg-anomaly-ffi-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/synthetic.txt');
      await file.writeAsString(
        '第一章 晨光\n风�吹过树梢。\n正文照常保留。\n第二章 晚灯\nThe evening is quiet.\n',
      );
      final gateway = RustEngineGateway(FakePlatform(directory: dir));
      final book = await gateway.probeBook(
        name: 'synthetic.txt',
        path: file.path,
      );
      final home = HomeController(
        platform: FakePlatform(directory: dir),
        engine: gateway,
      );
      addTearDown(home.dispose);
      home.adoptProbe(book);
      expect(await home.loadCompleteReview(), isTrue);
      expect(home.reviewRows.single.categoryCode, 'anomaly');
      expect(home.acceptedLines, contains(2));
      home.setSuggestionAccepted(2, false);
      home.resolvePendingForExport([], keep: true);
      expect(home.keptLines, contains(2));
      for (final mode in ['default', 'keep', 'clean', 'delete']) {
        final result = await gateway.exportEpub(
          ExportRequest(
            book: book,
            options: ExportOptions(
              title: '合成样书',
              author: '',
              manualRevisions: mode == 'delete'
                  ? const [
                      ManualRevision(
                        line: 2,
                        kind: ManualRevisionKind.deleteLine,
                      ),
                    ]
                  : const [],
            ),
            accepted: mode == 'clean' ? home.reviewRows : const [],
            keptLines: mode == 'keep' ? home.keptLines.toList() : const [],
          ),
        );
        final output = await gateway.probeBook(
          name: 'result.epub',
          path: result.outputPath,
        );
        final text = (await gateway.readSourceLines(
          output,
          1,
          output.lineCount,
        )).join('\n');
        expect(output.chapterCount, book.chapterCount);
        expect(text, contains('正文照常保留。'));
        if (mode == 'keep') expect(text, contains('风�吹过树梢。'));
        if (mode == 'clean' || mode == 'default') {
          expect(text, contains('风吹过树梢。'));
          expect(text, isNot(contains('�')));
        }
        if (mode == 'delete') expect(text, isNot(contains('树梢')));
      }
      home.setSuggestionAccepted(2, true);
      expect(home.pendingConfirmations([]), 0);
      expect(home.acceptedLines, contains(2));
    },
    skip: dll == null
        ? 'Set JINGSHUGE_ENGINE_DLL for actual gateway verification.'
        : false,
  );
}
