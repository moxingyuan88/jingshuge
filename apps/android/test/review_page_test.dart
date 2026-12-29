import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/core/engine/export_options.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';
import 'package:jingshuge_android/features/home/manual_revision_controller.dart';
import 'package:jingshuge_android/features/home/pages/review_page.dart';

import 'support/fakes.dart';

void main() {
  testWidgets(
    'review card explains the proposed change and advances decisions',
    (tester) async {
      const book = BookProbeResult(
        name: '合成样书.txt',
        path: '/cache/synthetic.txt',
        fingerprint: 'synthetic-fingerprint',
        sourceFormat: 'txt',
        encoding: 'UTF-8',
        inputBytes: 128,
        lineCount: 8,
        volumeCount: 1,
        chapterCount: 1,
        candidateCount: 2,
        volumes: [
          BookVolume(
            name: '第一卷',
            chapters: [
              BookChapter(
                title: '第一章',
                heading: '第一章',
                startLine: 1,
                characterCount: 40,
              ),
            ],
          ),
        ],
      );
      final engine = FakeEngine(
        probeResult: book,
        reviewRows: const [
          CleanupSuggestion(
            line: 3,
            reason: '章节尾标记',
            original: '本书来自 example.invalid',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 6,
            reason: '章节尾标记',
            original: '（本章完）',
            replacement: '',
            deleteLine: true,
          ),
        ],
      );
      final platform = FakePlatform();
      final home = HomeController(platform: platform, engine: engine);
      home.adoptProbe(book);
      await home.loadReview();
      final manual = ManualRevisionController(
        engine: engine,
        currentBook: () => home.probe,
      );
      addTearDown(home.dispose);
      addTearDown(manual.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const ValueKey('open-review'),
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ReviewPage(controller: home, manual: manual),
                  ),
                ),
                child: const Text('复核入口页'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-review')));
      await tester.pumpAndSettle();

      expect(find.text('清理正文复核'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cleanup-category-全部')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('review-current-card')),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('本书来自 example.invalid'), findsWidgets);
      expect(find.text('待确认 · 尚未采纳'), findsOneWidget);
      expect(find.text('第一卷 · 第一章'), findsOneWidget);
      expect(find.text('前文'), findsOneWidget);
      expect(find.textContaining('第一段原文'), findsWidgets);
      expect(find.text('后文'), findsOneWidget);
      expect(find.textContaining('第二段原文'), findsWidgets);
      expect(find.textContaining('其他类型请确认'), findsOneWidget);
      expect(find.textContaining('1 / 2'), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('review-current-card')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('2 / 2'), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('review-current-card')),
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('1 / 2'), findsOneWidget);

      expect(home.acceptedLines, isEmpty);
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-keep-original')),
      );
      await tester.tap(find.byKey(const ValueKey('review-keep-original')));
      await tester.pumpAndSettle();
      expect(home.acceptedLines, isNot(contains(3)));
      expect(home.acceptedLines, isNot(contains(6)));
      expect(find.byKey(const ValueKey('review-page')), findsOneWidget);
      expect(find.textContaining('2 / 2'), findsWidgets);
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-accept-cleanup')),
      );
      await tester.tap(find.byKey(const ValueKey('review-accept-cleanup')));
      await tester.pumpAndSettle();
      expect(find.text('复核入口页'), findsOneWidget);
    },
  );

  testWidgets('manual edit opens with the selected suggestion line loaded', (
    tester,
  ) async {
    const book = BookProbeResult(
      name: '合成样书.txt',
      path: '/cache/synthetic.txt',
      fingerprint: 'synthetic-fingerprint',
      sourceFormat: 'txt',
      encoding: 'UTF-8',
      inputBytes: 128,
      lineCount: 8,
      volumeCount: 1,
      chapterCount: 1,
      candidateCount: 1,
      volumes: [],
    );
    final engine = FakeEngine(
      probeResult: book,
      linePreview: const BodyLinePreview(
        line: 3,
        original: '建议命中的合成原文',
        next: '下一句合成上下文',
      ),
      reviewRows: const [
        CleanupSuggestion(
          line: 3,
          reason: '章节尾标记',
          original: '建议命中的合成原文',
          replacement: '',
          deleteLine: true,
        ),
      ],
    );
    final home = HomeController(platform: FakePlatform(), engine: engine);
    home.adoptProbe(book);
    await home.loadReview();
    expect(home.acceptedLines, isEmpty);
    final manual = ManualRevisionController(
      engine: engine,
      currentBook: () => home.probe,
    );
    addTearDown(home.dispose);
    addTearDown(manual.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ReviewPage(controller: home, manual: manual),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('review-edit-line')),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('review-edit-line')));
    await tester.pumpAndSettle();

    expect(find.textContaining('原稿第 3 行'), findsOneWidget);
    expect(find.byKey(const ValueKey('manual-inline-line')), findsNothing);
    expect(home.acceptedLines, isNot(contains(3)));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(home.acceptedLines, isNot(contains(3)));
    expect(manual.revisionFor(3), isNull);
    await tester.ensureVisible(find.byKey(const ValueKey('review-edit-line')));
    await tester.tap(find.byKey(const ValueKey('review-edit-line')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('review-editor-text')),
      '新的合成正文',
    );
    await tester.tap(find.byKey(const ValueKey('review-editor-save')));
    await tester.pumpAndSettle();
    expect(manual.revisionFor(3)?.replacement, '新的合成正文');
    expect(home.acceptedLines, isNot(contains(3)));
    expect(find.byKey(const ValueKey('review-editor-text')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category bulk acts on full category and preserves other choices',
    (tester) async {
      const book = BookProbeResult(
        name: '合成样书.txt',
        path: '/cache/synthetic.txt',
        fingerprint: 'synthetic-fingerprint',
        sourceFormat: 'txt',
        encoding: 'UTF-8',
        inputBytes: 128,
        lineCount: 8,
        volumeCount: 1,
        chapterCount: 1,
        candidateCount: 3,
        volumes: [],
      );
      final engine = FakeEngine(
        probeResult: book,
        reviewRows: const [
          CleanupSuggestion(
            line: 2,
            reason: '网址水印',
            original: '测试网址',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 4,
            reason: '网址水印',
            original: '另一个测试网址',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 7,
            reason: '章节尾标记',
            original: '（本章完）',
            replacement: '',
            deleteLine: true,
          ),
        ],
      );
      final home = HomeController(platform: FakePlatform(), engine: engine);
      home.adoptProbe(book);
      await home.loadReview();
      final manual = ManualRevisionController(
        engine: engine,
        currentBook: () => home.probe,
      );
      addTearDown(home.dispose);
      addTearDown(manual.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewPage(controller: home, manual: manual),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cleanup-category-章尾与网址')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 / 2'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('review-batch-category')),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('review-batch-category')));
      await tester.pumpAndSettle();
      expect(home.acceptedLines, containsAll(<int>[2, 4]));
      expect(home.acceptedLines, isNot(contains(7)));
    },
  );
  test(
    'keeps survive reload and are carried into export without manual conflicts',
    () async {
      final engine = _PagedEngine();
      final home = HomeController(platform: FakePlatform(), engine: engine);
      addTearDown(home.dispose);
      home.adoptProbe(engine.probeResult);
      await home.loadReview();
      expect(home.acceptedLines, {3});
      home.setSuggestionAccepted(3, false);
      await home.loadReview();
      expect(home.keptLines, {3});
      await home.exportEpub(const ExportOptions(title: '合成测试', author: ''));
      expect(engine.lastRequest!.keptLines, [3]);
      expect(engine.lastRequest!.accepted.map((r) => r.line), [6]);
    },
  );

  testWidgets(
    'paging advances and category completion never exits with unloaded rows',
    (tester) async {
      final engine = _PagedEngine();
      final home = HomeController(platform: FakePlatform(), engine: engine);
      home.adoptProbe(engine.probeResult);
      await home.loadReview();
      final manual = ManualRevisionController(
        engine: engine,
        currentBook: () => home.probe,
      );
      addTearDown(home.dispose);
      addTearDown(manual.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ReviewPage(controller: home, manual: manual),
        ),
      );
      await tester.pumpAndSettle();
      expect(home.reviewRows.length, 2);
      expect(
        find.byKey(const ValueKey('cleanup-completed-collapsed')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('cleanup-category-全部')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('review-accept-cleanup')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('review-accept-cleanup')));
      await tester.pumpAndSettle();
      expect(home.reviewRows.length, 2);
      expect(home.reviewedLines, {3});
      expect(home.acceptedLines, {3, 6});
      expect(find.text('本轮复核完成，可继续整理'), findsOneWidget);
    },
  );
}

class _PagedEngine extends FakeEngine {
  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async => ReviewSuggestionsPage(
    total: 2,
    rows: [
      CleanupSuggestion(
        line: offset == 0 ? 3 : 6,
        reason: '独立分隔线',
        original: '---',
        replacement: '',
        deleteLine: true,
      ),
    ],
  );
}
