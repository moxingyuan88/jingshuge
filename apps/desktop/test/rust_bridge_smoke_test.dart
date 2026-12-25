import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as rust_api;
import 'package:jingshuge_desktop/src/rust/frb_generated.dart';
import 'package:jingshuge_desktop/src/rust/txt_inspection.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/rust_book_inspection.dart';

void main() {
  final engineDllPath = Platform.environment['JINGSHUGE_ENGINE_DLL'];

  test(
    'loads the bundled Rust engine and diagnoses a synthetic TXT through FFI',
    () async {
      await RustLib.init(externalLibrary: ExternalLibrary.open(engineDllPath!));

      addTearDown(RustLib.dispose);
      expect(await rust_api.greeting(name: '验收'), '净书阁 Rust 引擎已就绪，验收');

      final directory = await Directory.systemTemp.createTemp('jingshuge-ffi-');
      addTearDown(() => directory.delete(recursive: true));
      final manuscript = File('${directory.path}/合成 书稿.txt');
      await manuscript.writeAsString('第一章 春山\r\n合成正文。\u0000\n第二章 秋水\n');
      final result = await rust_api.inspectTxtBook(
        path: manuscript.path,
        maxPreview: 1,
      );
      expect(result.stage, InspectionStage.lineCandidatesOnly);
      expect(result.encoding, TxtEncoding.utf8);
      expect(result.totalLines, 3);
      expect(result.nulCharacterCount, 1);
      expect(result.strictCandidateCount, 2);
      expect(result.preview, hasLength(1));
      expect(result.preview.single.lineNumber, 1);
      expect(result.preview.single.number, 1);
      expect(result.preview.single.title, '春山');
      expect(result.previewTruncated, isTrue);

      final presentation = await inspectBookWithRust(manuscript.path);
      expect(presentation.encoding, 'UTF-8');
      expect(presentation.nulCharacterCount, 1);
      expect(presentation.candidates, hasLength(2));
      expect(presentation.candidates.first.kindLabel, '编号标题');
      expect(presentation.candidates.first.isStrict, isTrue);
      // The trailing empty heading stays in its predecessor's source range.
      expect(presentation.outline!.chapterCount, 1);
      expect(
        presentation.outline!.volumes.single.chapters.single.endLineInclusive,
        3,
      );
      const multiVolume =
          '第一卷 山\n第一章 东\n甲。\n第二章 西\n乙。\n第三章 南\n丙。\n'
          '第二卷 海\n第一章 风\n丁。\n第二章 雨\n戊。\n第三章 雷\n己。';
      await manuscript.writeAsString(multiVolume);
      final book = (await inspectBookWithRust(manuscript.path)).outline!;
      expect(book.volumeCount, 2);
      expect(book.chapterCount, 6);
      expect(book.loose, isFalse);
      expect(book.volumes.last.name, '第二卷 海');
      expect(book.volumes.last.startLine, 8);
      expect(book.volumes.last.chapters.first.startLine, 9);
      expect(book.volumes.last.chapters.first.number, 1);
      expect(book.volumes.last.chapters.first.heading, '第一章 风');
      expect(book.volumes.last.chapters.last.title, '雷');
      expect(book.volumes.last.chapters.last.heading, '第三章 雷');
      expect(await manuscript.readAsString(), multiVolume);
      await manuscript.writeAsString('神仙一\n甲。\n神仙二\n乙。');
      final fallback = await inspectBookWithRust(manuscript.path);
      expect(fallback.strictCandidateCount, 0);
      expect(fallback.outline!.loose, isTrue);
      expect(fallback.outline!.chapterCount, 2);
      const source =
          '第一章 夏天\r\n山里有蝉声。\n---\r第二章 秋天\n山里有雨声。\n雨落青石。\nhttps://example.com\n';
      await manuscript.writeAsString(source);
      final snapshot = await inspectBookWithRust(manuscript.path);
      expect(snapshot.fingerprint, hasLength(64));
      final page = await rust_api.reviewBook(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        allowlist: ['example'],
        offset: 0,
      );
      expect(page.total, 1);
      expect(page.rows.single.line, 3);
      expect(page.rows.single.original, '---');
      expect(page.rows.single.deleteLine, isTrue);
      final largeManuscript = File('${directory.path}/synthetic-large.txt');
      await largeManuscript.writeAsString(
        '第一章 Synthetic\n'
        '${List<String>.filled(150000, 'Synthetic manuscript body line.\n').join()}'
        '---\n第二章 Synthetic\n正文结束。\n',
      );
      final inspectWatch = Stopwatch()..start();
      final largeSnapshot = await inspectBookWithRust(largeManuscript.path);
      inspectWatch.stop();
      final reviewWatch = Stopwatch()..start();
      final reviewLargePage = await rust_api.reviewBook(
        path: largeManuscript.path,
        fingerprint: largeSnapshot.fingerprint,
        allowlist: [],
        offset: 0,
      );
      reviewWatch.stop();
      expect(reviewLargePage.total, greaterThan(0));
      expect(reviewLargePage.rows, hasLength(lessThanOrEqualTo(128)));
      // Generous anti-hang bounds: shared CI runners can take >10s on cold AV/disk scans.
      expect(inspectWatch.elapsed, lessThan(const Duration(seconds: 45)));
      expect(reviewWatch.elapsed, lessThan(const Duration(seconds: 45)));
      final bodyLine = await rust_api.previewBodyLine(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        allowlist: ['example'],
        line: 2,
      );
      expect(bodyLine.original, '山里有蝉声。');
      expect(bodyLine.next, isNull);
      final joinLine = await rust_api.previewBodyLine(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        allowlist: ['example'],
        line: 5,
      );
      expect(joinLine.next, '雨落青石。');
      final multilineTxt = File('${directory.path}/多行.txt');
      final combinedTask = rust_api.createExportTask();
      addTearDown(combinedTask.dispose);
      await combinedTask.run(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        output: multilineTxt.path,
        title: '',
        allowlist: ['example'],
        edits: const [],
        manualEdits: const [
          rust_api.ReviewEdit(line: 2, replacement: '山中第一句。\n山中第二句。'),
        ],
        joins: [5],
      );
      final desktopTxt = File('${directory.path}/桌面编辑.txt');
      final desktopTask = rust_api.createExportTask();
      addTearDown(desktopTask.dispose);
      await desktopTask.run(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        output: desktopTxt.path,
        title: '',
        allowlist: ['example'],
        edits: const [],
        manualEdits: const [
          rust_api.ReviewEdit(line: 2, replacement: '山中第一句。\n山中第二句。'),
          rust_api.ReviewEdit(line: 6, replacement: ''),
        ],
        joins: [],
        plan: rust_api.DesktopPlan(
          keepLines: [3],
          author: '',
          coverPng: Uint8List(0),
          volumeStarts: [],
          metadata: const rust_api.BookMetadata(
            translator: '',
            publisher: '',
            isbn: '',
            language: 'zh-CN',
            subjects: [],
            description: '',
          ),
          layout: rust_api.LayoutPlan(
            fontSizePercent: 0,
            lineHeightPercent: 0,
            pageMarginTenths: 0,
            firstLineIndentTenths: 0,
            fontName: '',
            fontBytes: Uint8List(0),
            fontExtension: '',
            tocPage: false,
            customCss: '',
            readerLayout: '',
            mergeLines: false,
            refreshIdentifier: false,
            preserveSourceCss: false,
          ),
        ),
      );
      expect(
        await desktopTxt.readAsString(),
        '第一章 夏天\r\n山中第一句。\n山中第二句。\n---\r第二章 秋天\n山里有雨声。\nhttps://example.com\n',
      );
      expect(
        await multilineTxt.readAsString(),
        '第一章 夏天\r\n山中第一句。\n山中第二句。\n---\r第二章 秋天\n山里有雨声。雨落青石。\nhttps://example.com\n',
      );
      expect(await manuscript.readAsString(), source);
      final protectedNext = await rust_api.previewBodyLine(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        allowlist: ['example'],
        line: 6,
      );
      expect(protectedNext.next, isNull);
      final epub = File('${directory.path}/排版 & 复核.epub');
      final cancelled = rust_api.createExportTask();
      addTearDown(cancelled.dispose);
      cancelled.cancel();
      await expectLater(
        cancelled.run(
          path: manuscript.path,
          fingerprint: snapshot.fingerprint,
          output: epub.path,
          title: '山与海',
          allowlist: [],
          edits: [],
          manualEdits: [],
          joins: [],
        ),
        throwsA(
          isA<rust_api.EngineError>()
              .having((e) => e.code, 'code', 'operation.cancelled')
              .having((e) => e.message, 'message', contains('已取消另存')),
        ),
      );
      expect(epub.existsSync(), isFalse);
      final large = File('${directory.path}/长稿.txt');
      await large.writeAsString('远处传来一阵风声。\n' * 200000);
      final largePage = await rust_api.analyzeTxtBook(path: large.path);
      final active = rust_api.createExportTask();
      addTearDown(active.dispose);
      final pending = active.run(
        path: large.path,
        fingerprint: largePage.fingerprint,
        output: epub.path,
        title: '长稿',
        allowlist: [],
        edits: [],
        manualEdits: [],
        joins: [],
      );
      final clock = Stopwatch()..start();
      while (active.stage().isEmpty &&
          clock.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(active.stage(), isNotEmpty);
      active.cancel();
      await expectLater(
        pending,
        throwsA(
          isA<rust_api.EngineError>()
              .having((e) => e.code, 'code', 'operation.cancelled')
              .having((e) => e.message, 'message', contains('已取消另存')),
        ),
      );
      expect(epub.existsSync(), isFalse);
      final task = rust_api.createExportTask();
      addTearDown(task.dispose);
      final receipt = await task.run(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        output: epub.path,
        title: '山与海',
        allowlist: ['example'],
        edits: const [rust_api.ReviewEdit(line: 3, replacement: '　　一场雨。')],
        manualEdits: const [
          rust_api.ReviewEdit(line: 2, replacement: '山里没蝉声。'),
        ],
        joins: const [5],
      );
      expect(receipt.applied, 4);
      expect(task.stage(), '发布前检查');
      expect(receipt.chapters, 2);
      expect(receipt.sourceHash, snapshot.fingerprint);
      final readBack = await inspectBookWithRust(epub.path);
      expect(readBack.encoding, 'EPUB 文本提取');
      final txt = File('${directory.path}/回读.txt');
      await rust_api.exportBook(
        path: epub.path,
        fingerprint: readBack.fingerprint,
        output: txt.path,
        title: '',
        allowlist: [],
        edits: [],
      );
      expect(
        await txt.readAsString(),
        source
            .replaceFirst('---', '　　一场雨。')
            .replaceFirst('山里有蝉声。', '山里没蝉声。')
            .replaceFirst('山里有雨声。\n雨落青石。', '山里有雨声。雨落青石。'),
      );
      expect(await manuscript.readAsString(), source);
      final azw3 = File('${directory.path}/转换.azw3');
      final azw3Task = rust_api.createExportTask();
      addTearDown(azw3Task.dispose);
      await azw3Task.run(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        output: azw3.path,
        title: '山与海',
        allowlist: [],
        edits: [],
        manualEdits: [],
        joins: [],
      );
      final azw3Bytes = await azw3.readAsBytes();
      expect(azw3Bytes.length, greaterThan(68));
      expect(String.fromCharCodes(azw3Bytes.sublist(60, 68)), 'BOOKMOBI');
      final kfx = File('${directory.path}/转换.kfx');
      final kfxTask = rust_api.createExportTask();
      addTearDown(kfxTask.dispose);
      await kfxTask.run(
        path: manuscript.path,
        fingerprint: snapshot.fingerprint,
        output: kfx.path,
        title: '山与海',
        allowlist: [],
        edits: [],
        manualEdits: [],
        joins: [],
      );
      final kfxBytes = await kfx.readAsBytes();
      expect(kfxBytes.length, greaterThan(4));
      expect(String.fromCharCodes(kfxBytes.sublist(0, 4)), 'CONT');
      await expectLater(
        rust_api.exportBook(
          path: manuscript.path,
          fingerprint: snapshot.fingerprint,
          output: epub.path,
          title: '书名',
          allowlist: [],
          edits: [],
        ),
        throwsA(
          isA<rust_api.EngineError>()
              .having((e) => e.code, 'code', 'output.exists')
              .having((e) => e.message, 'message', contains('已存在')),
        ),
      );
      await manuscript.writeAsString('有改动的书稿。');
      await expectLater(
        rust_api.reviewBook(
          path: manuscript.path,
          fingerprint: snapshot.fingerprint,
          allowlist: [],
          offset: 0,
        ),
        throwsA(
          isA<rust_api.EngineError>()
              .having((e) => e.code, 'code', 'input.changed')
              .having((e) => e.message, 'message', contains('已变化')),
        ),
      );
      await expectLater(
        inspectBookWithRust('${directory.path}/missing.txt'),
        throwsA(
          isA<BookInspectionException>()
              .having((e) => e.code, 'code', 'input.not_found')
              .having((error) => error.message, 'message', '未找到书稿，请重新选择文件。'),
        ),
      );
    },
    skip: engineDllPath == null
        ? 'Set JINGSHUGE_ENGINE_DLL to the packaged engine DLL.'
        : false,
  );
}
