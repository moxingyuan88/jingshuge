import 'dart:io';

import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/core/platform/app_platform.dart';

/// In-memory platform used by unit and widget tests.
class FakePlatform implements AppPlatform {
  FakePlatform({this.directory});

  final Directory? directory;

  @override
  String get id => 'android';

  @override
  String engineLibraryLocation() => 'libjingshuge_engine.so';

  @override
  Future<Directory?> dataDirectory() async => directory;
}

/// In-memory engine gateway with configurable responses.
class FakeEngine implements EngineGateway {
  FakeEngine({
    this.message = '净书阁 Rust 引擎已就绪，安卓',
    this.probeResult = const BookProbeResult(
      name: '样书.txt',
      sourceFormat: 'txt',
      encoding: 'UTF-8',
      inputBytes: 2048,
      lineCount: 120,
      volumeCount: 1,
      chapterCount: 2,
      candidateCount: 12,
    ),
  });

  final String message;
  final BookProbeResult probeResult;

  @override
  String get libraryName => 'libjingshuge_engine.so';

  @override
  Future<String> connect() async => message;

  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) async => probeResult;
}
