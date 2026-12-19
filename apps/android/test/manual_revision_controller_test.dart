import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/features/home/manual_revision_controller.dart';

import 'support/fakes.dart';

const _book = BookProbeResult(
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

void main() {
  test('loads a line and keeps the preview text', () async {
    final controller = ManualRevisionController(
      engine: FakeEngine(),
      currentBook: () => _book,
    );
    addTearDown(controller.dispose);

    await controller.loadLine(3);

    expect(controller.loadedLine, 3);
    expect(controller.original, '第一段原文');
    expect(controller.next, '第二段原文');
    expect(controller.canJoin, isTrue);
    expect(controller.lineError, isNull);
  });

  test('surfaces preview failures without keeping stale text', () async {
    final controller = ManualRevisionController(
      engine: _PreviewFailingEngine(),
      currentBook: () => _book,
    );
    addTearDown(controller.dispose);

    await controller.loadLine(8);

    expect(controller.loadedLine, isNull);
    expect(controller.original, isNull);
    expect(controller.lineError, '无法读取该行内容，请稍后重试。');
  });

  test('adds 改行 and 接句 revisions with overlap guidance', () async {
    final controller = ManualRevisionController(
      engine: FakeEngine(),
      currentBook: () => _book,
    );
    addTearDown(controller.dispose);

    await controller.loadLine(3);
    controller.addReplacement('  修改后的段落  ');
    expect(controller.revisions.single.replacement, '修改后的段落');

    await controller.loadLine(10);
    controller.addJoin();
    expect(controller.count, 2);

    await controller.loadLine(11);
    controller.addReplacement('不应保存');
    expect(controller.actionError, contains('无法单独改这一行'));

    controller.remove(10);
    expect(controller.count, 1);
    controller.clearAll();
    expect(controller.count, 0);
    expect(controller.loadedLine, isNull);
  });

  test('ignores actions before a line is loaded', () {
    final controller = ManualRevisionController(
      engine: FakeEngine(),
      currentBook: () => _book,
    );
    addTearDown(controller.dispose);

    controller.addReplacement('无效');
    controller.addJoin();

    expect(controller.count, 0);
    expect(controller.actionError, isNull);
  });
}

class _PreviewFailingEngine extends FakeEngine {
  @override
  Future<BodyLinePreview> previewLine(BookProbeResult book, int line) async =>
      throw StateError('preview failed');
}
