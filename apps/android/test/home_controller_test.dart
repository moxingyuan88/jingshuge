import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_metadata.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_failure.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/core/engine/export_options.dart';
import 'package:jingshuge_android/core/engine/manual_revision.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';

import 'support/fakes.dart';

class _FailingEngine implements EngineGateway {
  @override
  String get libraryName => 'libjingshuge_engine.so';

  @override
  Future<String> connect() async => throw StateError('missing library');

  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) async =>
      throw const EngineFailure(code: 'input.not_found', message: '书稿不存在。');

  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async => const ReviewSuggestionsPage(total: 0, rows: []);

  @override
  Future<BodyLinePreview> previewLine(BookProbeResult book, int line) async =>
      throw const EngineFailure(code: 'input.stale', message: '书稿已变更。');

  @override
  Future<EpubExportReceipt> exportEpub(ExportRequest request) async =>
      const EpubExportReceipt(
        outputPath: '/cache/export.epub',
        outputBytes: 0,
        applied: 0,
      );
}

class _RecordingProbeEngine extends FakeEngine {
  final List<String> probedNames = <String>[];

  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) async {
    probedNames.add(name);
    return probeResult.withPath(path);
  }
}

void main() {
  test('shared sourceName overrides temporary cached XFile name', () async {
    final engine = _RecordingProbeEngine();
    final controller = HomeController(platform: FakePlatform(), engine: engine);
    addTearDown(controller.dispose);

    await controller.pickAndProbe(
      incoming: () async => XFile('/cache/incoming-12345.txt'),
      sourceName: '原始分享合成书.txt',
    );
    expect(engine.probedNames, ['原始分享合成书.txt']);
    expect(controller.probe, isNotNull);

    final fallbackFile = XFile('/cache/local_sample.txt');
    await controller.pickAndProbe(incoming: () async => fallbackFile);
    expect(engine.probedNames.last, fallbackFile.name);
  });

  test('start connects engine and resolves data directory', () async {
    final controller = HomeController(
      platform: FakePlatform(
        directory: Directory('/data/user/0/com.jingshuge.app/files'),
      ),
      engine: FakeEngine(message: '净书阁 Rust 引擎已就绪，安卓'),
    );
    addTearDown(controller.dispose);

    await controller.start();

    expect(controller.engineReady, isTrue);
    expect(controller.engineMessage, '净书阁 Rust 引擎已就绪，安卓');
    expect(controller.storageMessage, '/data/user/0/com.jingshuge.app/files');
    expect(controller.platformId, 'android');
  });

  test('engine and storage failures become reader-facing messages', () async {
    final controller = HomeController(
      platform: FakePlatform(directory: null),
      engine: _FailingEngine(),
    );
    addTearDown(controller.dispose);

    await controller.start();

    expect(controller.engineReady, isFalse);
    expect(controller.engineMessage, contains('尚未连接'));
    expect(controller.storageMessage, '未取得应用私有目录。');
  });

  test('pickAndProbe stores summary and maps failures', () async {
    const sample = BookProbeResult(
      name: '样书.txt',
      path: '/cache/sample.txt',
      fingerprint: 'sample-fingerprint',
      sourceFormat: 'txt',
      encoding: 'UTF-8',
      inputBytes: 2048,
      lineCount: 120,
      volumeCount: 1,
      chapterCount: 2,
      candidateCount: 12,
      volumes: [],
    );
    var file = XFile('cache/sample.txt', name: '样书.txt');
    final controller = HomeController(
      platform: FakePlatform(),
      engine: FakeEngine(probeResult: sample),
      pickBook: () async => file,
    );
    addTearDown(controller.dispose);

    await controller.pickAndProbe();
    expect(controller.probe?.chapterCount, 2);
    expect(controller.probeError, isNull);

    file = XFile('cache/missing.txt', name: '不存在.txt');
    final failing = HomeController(
      platform: FakePlatform(),
      engine: _FailingEngine(),
      pickBook: () async => file,
    );
    addTearDown(failing.dispose);
    await failing.pickAndProbe();
    expect(failing.probe, isNull);
    expect(failing.probeError, '书稿不存在。');
  });

  test('cancelled picker leaves state idle', () async {
    final controller = HomeController(
      platform: FakePlatform(),
      engine: FakeEngine(),
      pickBook: () async => null,
    );
    addTearDown(controller.dispose);
    await controller.pickAndProbe();
    expect(controller.probing, isFalse);
    expect(controller.probe, isNull);
    expect(controller.probeError, isNull);
  });

  test(
    'export forwards metadata, layout and manual edits to the engine',
    () async {
      final engine = FakeEngine();
      final controller = HomeController(
        platform: FakePlatform(),
        engine: engine,
        pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
      );
      addTearDown(controller.dispose);

      await controller.pickAndProbe();
      await controller.loadReview();
      await controller.exportEpub(
        const ExportOptions(
          title: '样书',
          author: '测试作者',
          metadata: BookMetadataInput(
            translator: '测试译者',
            publisher: '合成出版社',
            isbn: '9780000000002',
            subjects: ['测试主题'],
            description: '合成简介',
          ),
          manualRevisions: [
            ManualRevision(
              line: 3,
              kind: ManualRevisionKind.replace,
              replacement: '改后',
            ),
            ManualRevision(line: 7, kind: ManualRevisionKind.join),
          ],
        ),
      );

      final request = engine.lastRequest;
      expect(request?.options.metadata.translator, '测试译者');
      expect(request?.options.metadata.publisher, '合成出版社');
      expect(request?.options.metadata.isbn, '9780000000002');
      expect(request?.options.metadata.subjects, ['测试主题']);
      expect(request?.options.metadata.description, '合成简介');
      expect(request?.options.manualRevisions.length, 2);
    },
  );

  test(
    'simple export skips review and lets the engine apply every rule',
    () async {
      final engine = FakeEngine(
        reviewRows: const [
          CleanupSuggestion(
            line: 3,
            reason: '广告',
            original: '广告原文',
            replacement: '',
            deleteLine: true,
          ),
        ],
      );
      final controller = HomeController(
        platform: FakePlatform(),
        engine: engine,
        pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
      );
      addTearDown(controller.dispose);

      await controller.pickAndProbe();
      await controller.exportEpub(
        const ExportOptions(title: '样书', author: ''),
        autoClean: true,
      );

      expect(engine.lastRequest, isNotNull);
      expect(engine.lastRequest!.accepted, isEmpty);
      expect(controller.exportMessage, contains('已保存'));
    },
  );

  test('subject line splits on Chinese and ASCII separators', () {
    expect(BookMetadataInput.splitSubjects('甲，乙、丙;丁  '), ['甲', '乙', '丙', '丁']);
    expect(BookMetadataInput.splitSubjects('   '), isEmpty);
  });
}
