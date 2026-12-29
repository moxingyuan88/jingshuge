import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

class _Pages extends FakeEngine {
  _Pages()
    : super(
        probeResult: const BookProbeResult(
          name: '合成书稿.txt',
          path: '/cache/sample.txt',
          fingerprint: 'sample',
          sourceFormat: 'txt',
          encoding: 'UTF-8',
          inputBytes: 40000,
          lineCount: 500,
          volumeCount: 1,
          chapterCount: 1,
          candidateCount: 1,
          volumes: [
            BookVolume(
              name: '',
              chapters: [
                BookChapter(
                  title: '晨光',
                  startLine: 1,
                  characterCount: 25000,
                  bodyUnits: 25000,
                ),
              ],
            ),
          ],
        ),
      );
  final offsets = <int>[];
  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async {
    offsets.add(offset);
    return ReviewSuggestionsPage(
      total: 260,
      rows: [
        for (var i = offset; i < offset + 128 && i < 260; i++)
          CleanupSuggestion(
            line: i + 2,
            categoryCode: 'chapter_end',
            categoryLabel: '章尾与网页提示',
            reason: '章节尾标记',
            original: '风�吹过。',
            replacement: '风吹过。',
            deleteLine: false,
          ),
      ],
    );
  }
}

void main() {
  for (final keep in [true, false]) {
    testWidgets(
      'export checks all pages and large chapters in one dialog keep=$keep',
      (tester) async {
        tester.view.physicalSize = const Size(420, 960);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final engine = _Pages();
        await tester.pumpWidget(
          MaterialApp(
            home: HomePage(
              platform: FakePlatform(),
              engine: engine,
              pickBook: () async => XFile('cache/sample.txt', name: '合成书稿.txt'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('选择书稿'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('export-preflight')), findsOneWidget);
        await tester.ensureVisible(find.text('导出 EPUB 并打开应用'));
        await tester.tap(find.text('导出 EPUB 并打开应用'));
        await tester.pumpAndSettle();
        expect(find.text('导出前确认'), findsOneWidget);
        expect(engine.lastRequest, isNull);
        expect(find.text('清理建议未确认 260 条 · 超大章未确认 1 个'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('preflight-confirm')),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.byKey(const ValueKey('preflight-confirm-large')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(ValueKey(keep ? 'preflight-keep' : 'preflight-clean')),
        );
        await tester.pumpAndSettle();
        expect(engine.lastRequest, isNull);
        await tester.tap(find.byKey(const ValueKey('preflight-confirm')));
        await tester.pump();
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pumpAndSettle();
        expect(engine.offsets, containsAll([0, 128, 256]));
        expect(engine.lastRequest!.keptLines.length, keep ? 260 : 0);
        expect(engine.lastRequest!.accepted.length, keep ? 0 : 260);
      },
    );
  }
}
