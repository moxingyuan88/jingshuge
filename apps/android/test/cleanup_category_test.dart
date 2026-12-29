import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cleanup_review/cleanup_review.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/core/engine/export_options.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';

import 'support/fakes.dart';

class ManyPages extends FakeEngine {
  bool fail = false;
  bool empty = false;
  bool repeat = false;
  Completer<void>? delay;
  final offsets = <int>[];
  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async {
    offsets.add(offset);
    if (delay != null) await delay!.future;
    if (offset > 0 && fail) throw StateError('page unavailable');
    return ReviewSuggestionsPage(
      total: 260,
      rows: [
        if (!(empty && offset > 0))
          for (
            var i = repeat ? 0 : offset;
            i < (repeat ? 0 : offset) + 128 && i < 260;
            i++
          )
            CleanupSuggestion(
              line: i + 1,
              reason: i.isEven ? '推广水印' : '独立分隔线',
              original: '合成建议 $i',
              replacement: '',
              deleteLine: true,
            ),
      ],
    );
  }
}

void main() {
  test(
    'import preloads all suggestions and review, batch and export reuse them',
    () async {
      final engine = ManyPages();
      final home = HomeController(platform: FakePlatform(), engine: engine);
      addTearDown(home.dispose);
      home.adoptProbe(engine.probeResult);
      expect(await home.loadCompleteReview(), true);
      expect(engine.offsets, [0, 128, 256]);
      expect(home.reviewPreparedCount, 260);
      await home.loadCompleteReview();
      await home.acceptCategory(
        CleanupReviewCategory.advertising,
        protectedLines: () => {},
      );
      await home.exportEpub(const ExportOptions(title: '合成稿', author: ''));
      expect(engine.offsets, [0, 128, 256]);
      home.adoptProbe(engine.probeResult.withPath('/cache/new.txt'));
      await home.loadCompleteReview();
      expect(engine.offsets, [0, 128, 256, 0, 128, 256]);
    },
  );

  test('whole-book category traverses 128-row pages, keeps manual/kept lines, undo and export agree', () async {
    final engine = ManyPages();
    final home = HomeController(platform: FakePlatform(), engine: engine);
    addTearDown(home.dispose);
    home.adoptProbe(engine.probeResult);
    await home.loadReview();
    home.setSuggestionAccepted(1, false);
    final count = await home.acceptCategory(
      CleanupReviewCategory.advertising,
      protectedLines: () => {3},
    );
    expect(engine.offsets, [0, 128, 256]);
    expect(count, 128);
    expect(home.reviewRows.length, 260);
    expect(home.keptLines, {1});
    expect(home.reviewedLines, contains(259));
    expect(home.reviewedLines, isNot(contains(3)));
    expect(home.reviewedLines, isNot(contains(260)));
    await home.exportEpub(const ExportOptions(title: '合成稿', author: ''));
    expect(engine.lastRequest!.keptLines, [1]);
    home.undoCategory();
    expect(home.reviewedLines, {1});
    expect(home.keptLines, {1});
    expect(home.acceptedLines, isNot(contains(1)));
    expect(home.canUndoBatch, false);
  });

  for (final kind in ['failure', 'empty', 'repeat']) {
    test(
      'incomplete $kind batch does not partially apply or change existing choices',
      () async {
        final engine = ManyPages();
        final home = HomeController(platform: FakePlatform(), engine: engine);
        addTearDown(home.dispose);
        home.adoptProbe(engine.probeResult);
        await home.loadReview();
        home.setSuggestionAccepted(2, false);
        final before = {...home.acceptedLines};
        engine.fail = kind == 'failure';
        engine.empty = kind == 'empty';
        engine.repeat = kind == 'repeat';
        expect(
          await home.acceptCategory(
            CleanupReviewCategory.separators,
            protectedLines: () => {},
          ),
          isNull,
        );
        expect(home.acceptedLines, before);
        expect(home.reviewRows.length, 128);
        expect(home.reviewedLines, {2});
        expect(home.reviewError, contains('尚未应用'));
      },
    );
  }

  test(
    'book replacement while loading invalidates the pending batch',
    () async {
      final engine = ManyPages()..delay = Completer<void>();
      final home = HomeController(platform: FakePlatform(), engine: engine);
      addTearDown(home.dispose);
      home.adoptProbe(engine.probeResult);
      final future = home.acceptCategory(
        CleanupReviewCategory.all,
        protectedLines: () => {},
      );
      home.adoptProbe(engine.probeResult.withPath('/cache/different.txt'));
      engine.delay!.complete();
      expect(await future, isNull);
      expect(home.reviewRows, isEmpty);
      expect(home.acceptedLines, isEmpty);
      expect(home.canUndoBatch, false);
    },
  );

  test(
    'restored explicit keeps remain protected even on unloaded pages',
    () async {
      final engine = ManyPages();
      final home = HomeController(platform: FakePlatform(), engine: engine);
      addTearDown(home.dispose);
      home.adoptProbe(engine.probeResult, accepted: [2, 260]);
      final count = await home.acceptCategory(
        CleanupReviewCategory.separators,
        protectedLines: () => {},
      );
      expect(count, 2);
      expect(home.acceptedLines, {2, 260});
      expect(home.keptLines, containsAll([1, 258, 259]));
    },
  );
}
