import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_failure.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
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
}

void main() {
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
      sourceFormat: 'txt',
      encoding: 'UTF-8',
      inputBytes: 2048,
      lineCount: 120,
      volumeCount: 1,
      chapterCount: 2,
      candidateCount: 12,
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
}
