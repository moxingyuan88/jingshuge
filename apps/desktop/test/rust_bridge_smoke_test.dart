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
      await expectLater(
        inspectBookWithRust('${directory.path}/missing.txt'),
        throwsA(
          isA<BookInspectionException>().having(
            (error) => error.message,
            'message',
            '未找到书稿，请重新选择文件。',
          ),
        ),
      );
    },
    skip: engineDllPath == null
        ? 'Set JINGSHUGE_ENGINE_DLL to the packaged engine DLL.'
        : false,
  );
}
