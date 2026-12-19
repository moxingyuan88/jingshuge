import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('shows engine, storage and parsed draft summary', (tester) async {
    final engine = FakeEngine(
      message: '净书阁 Rust 引擎已就绪，安卓',
      probeResult: const BookProbeResult(
        name: '样书.txt',
        sourceFormat: 'txt',
        encoding: 'UTF-8',
        inputBytes: 2048,
        lineCount: 120,
        volumeCount: 1,
        chapterCount: 2,
        candidateCount: 12,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(
            directory: Directory('/data/user/0/com.jingshuge.app/files'),
          ),
          engine: engine,
          pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('净书阁 · 安卓基础框架'), findsOneWidget);
    expect(find.text('净书阁 Rust 引擎已就绪，安卓'), findsOneWidget);
    expect(find.textContaining('libjingshuge_engine.so'), findsOneWidget);
    expect(find.text('/data/user/0/com.jingshuge.app/files'), findsOneWidget);

    await tester.tap(find.text('选择书稿并解析'));
    await tester.pumpAndSettle();

    expect(find.text('样书.txt'), findsOneWidget);
    expect(find.text('1 卷，2 章'), findsOneWidget);
    expect(find.text('12 条'), findsOneWidget);
  });
}
