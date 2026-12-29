import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/manual_revision.dart';

void main() {
  test(
    'explicit whole-line cleanup preserves empty replacement and join guards',
    () {
      final store = ManualRevisionStore();
      expect(
        store.add(
          const ManualRevision(line: 5, kind: ManualRevisionKind.deleteLine),
        ),
        isNull,
      );
      expect(store.revisions.single.label, '整行清理');
      expect(store.revisions.single.replacement, '');
      expect(
        store.add(const ManualRevision(line: 4, kind: ManualRevisionKind.join)),
        isNotNull,
      );
      store.remove(5);
      expect(store.revisions, isEmpty);
    },
  );
  test('rejects line numbers below one', () {
    final store = ManualRevisionStore();
    expect(
      store.add(const ManualRevision(line: 0, kind: ManualRevisionKind.join)),
      '行号从 1 开始。',
    );
  });

  test('requires non-empty replacement text for 改行', () {
    final store = ManualRevisionStore();
    expect(
      store.add(
        const ManualRevision(line: 5, kind: ManualRevisionKind.replace),
      ),
      '请填写替换后的整行内容。',
    );
  });

  test('keeps one revision per line and sorts by line', () {
    final store = ManualRevisionStore();
    expect(
      store.add(
        const ManualRevision(
          line: 9,
          kind: ManualRevisionKind.replace,
          replacement: '甲',
        ),
      ),
      isNull,
    );
    expect(
      store.add(const ManualRevision(line: 2, kind: ManualRevisionKind.join)),
      isNull,
    );
    expect(
      store.add(
        const ManualRevision(
          line: 9,
          kind: ManualRevisionKind.replace,
          replacement: '乙',
        ),
      ),
      contains('已有修订'),
    );
    expect([for (final row in store.revisions) row.line], [2, 9]);
  });

  test('blocks edits that overlap a join', () {
    final store = ManualRevisionStore();
    store.add(const ManualRevision(line: 4, kind: ManualRevisionKind.join));

    expect(
      store.add(
        const ManualRevision(
          line: 5,
          kind: ManualRevisionKind.replace,
          replacement: '丙',
        ),
      ),
      contains('无法单独改这一行'),
    );
    expect(
      store.add(const ManualRevision(line: 3, kind: ManualRevisionKind.join)),
      contains('无法在第 3 行接句'),
    );
    // 第 4 行接句后，第 5 行无论改行还是接句都与它重叠，必须在本地拒绝。
    expect(
      store.add(const ManualRevision(line: 5, kind: ManualRevisionKind.join)),
      '第 4 行已与下一行接句，无法再在第 5 行接句。',
    );
    expect(store.length, 1);
  });

  test('removes and clears entries', () {
    final store = ManualRevisionStore();
    store.add(const ManualRevision(line: 1, kind: ManualRevisionKind.join));
    store.add(
      const ManualRevision(
        line: 6,
        kind: ManualRevisionKind.replace,
        replacement: '戊',
      ),
    );
    store.remove(1);
    expect(store.length, 1);
    expect(store[1], isNull);
    store.clear();
    expect(store.isEmpty, isTrue);
  });
}
