import 'dart:async';

import 'package:jingshuge_cleanup_review/review_page_cache.dart';
import 'package:test/test.dart';

typedef Page = ({int total, List<int> rows});
ReviewPageCache<Page, int> cache(Future<Page> Function(int) read) =>
    ReviewPageCache(
      read: read,
      rowsOf: (p) => p.rows,
      totalOf: (p) => p.total,
      lineOf: (r) => r,
    );
void main() {
  test(
    'preload and foreground reads coalesce and finished pages are reused',
    () async {
      final calls = <int>[];
      final gate = Completer<void>();
      final c = cache((offset) async {
        calls.add(offset);
        if (offset == 0) await gate.future;
        return (total: 3, rows: offset == 0 ? [1, 2] : [3]);
      });
      final preload = c.preload();
      final first = c.load(0);
      gate.complete();
      await Future.wait([preload, first]);
      await c.preload();
      await c.load(2);
      expect(calls, [0, 2]);
      expect(c.loadedCount, 3);
      expect(c.total, 3);
    },
  );
  test('synchronous failures evict the request and can retry', () async {
    var attempts = 0;
    final c = cache((offset) {
      if (++attempts == 1) throw StateError('read failed');
      return Future.value((total: 1, rows: [1]));
    });
    await expectLater(c.load(0), throwsStateError);
    await c.preload();
    expect(attempts, 2);
    expect(c.loadedCount, 1);
  });
  test('duplicate later page fails without poisoning retry', () async {
    var repeated = true;
    final c = cache(
      (offset) async => (total: 2, rows: offset == 0 || repeated ? [1] : [2]),
    );
    await expectLater(c.preload(), throwsStateError);
    repeated = false;
    await c.preload();
    expect(c.loadedCount, 2);
  });
  test('disposed scope stops old background continuation', () async {
    final gate = Completer<void>();
    final calls = <int>[];
    final c = cache((offset) async {
      calls.add(offset);
      await gate.future;
      return (total: 2, rows: [1]);
    });
    final pending = c.preload();
    c.dispose();
    gate.complete();
    await expectLater(pending, throwsStateError);
    expect(calls, [0]);
  });
}
