import 'package:jingshuge_cleanup_review/cleanup_review.dart';
import 'package:test/test.dart';

void main() {
  test('structured codes override translated reasons and unknown codes stay pending', () {
    expect(
      CleanupReviewCategory.forReason('推广语与网址', categoryCode: 'advertising'),
      CleanupReviewCategory.advertising,
    );
    expect(
      CleanupReviewCategory.defaultDecisionForReason(
        '广告',
        categoryCode: 'anomaly',
      ),
      CleanupReviewDecision.acceptCleanup,
    );
    expect(
      CleanupReviewCategory.defaultDecisionForReason(
        '广告',
        categoryCode: 'future_rule',
      ),
      isNull,
    );
    expect(
      CleanupReviewCategory.defaultDecisionForReason('推广语与网址'),
      CleanupReviewDecision.acceptCleanup,
    );
    expect(
      CleanupReviewCategory.forReason('任意文案', categoryCode: 'website'),
      CleanupReviewCategory.website,
    );
    expect(
      CleanupReviewCategory.description(CleanupReviewCategory.other),
      contains('原因'),
    );
  });
  test(
    'batch candidates preserve keeps and manual edits across category scopes',
    () {
      final state = CleanupReviewState<int>(
        items: [
          for (var line = 1; line <= 4; line++)
            CleanupReviewItem(
              line: line,
              reason: line == 4 ? '章节尾标记' : '广告',
              value: line,
            ),
        ],
        decisions: {
          1: CleanupReviewDecision.keepOriginal,
          2: CleanupReviewDecision.edited,
        },
        defaultDecisionFor: (item) =>
            CleanupReviewCategory.defaultDecisionForReason(item.reason),
      );
      expect(state.cleanupCandidates('全部').map((item) => item.line), [3, 4]);
      expect(state.cleanupCandidates('广告类').map((item) => item.line), [3]);
    },
  );
  test('issue navigation respects categories, original lines and boundaries without deciding', () {
    final state = CleanupReviewState<int>(
      items: [
        const CleanupReviewItem(line: 3, reason: '广告', value: 3),
        const CleanupReviewItem(line: 128, reason: '分隔线', value: 128),
        const CleanupReviewItem(line: 287, reason: '广告', value: 287),
      ],
      defaultDecisionFor: (_) => null,
    );
    final first = state.positionIn('广告类', line: 3);
    expect(first.total, 2);
    expect(first.previous, isNull);
    expect(first.next!.line, 287);
    final last = state.positionIn('广告类', line: 287);
    expect(last.next, isNull);
    expect(last.previous!.line, 3);
    expect(state.progress.pending, 3);
    expect(state.positionIn('其他').current, isNull);
    expect(state.positionIn('广告类', line: 999).index, 0);
  });
  test(
    'category labels distinguish cleanup, keep, mixed, pending and incomplete',
    () {
      final rows = [
        for (var line = 1; line <= 2; line++)
          CleanupReviewItem(line: line, reason: '广告类', value: line),
      ];
      final state = CleanupReviewState(
        items: rows,
        defaultDecisionFor: (item) =>
            CleanupReviewCategory.defaultDecisionForReason(item.reason),
      );
      expect(state.categorySummary('广告类', complete: true).label, '已清理');
      expect(state.categorySummary('广告类', complete: false).label, '核对中');
      expect(state.categorySummary('广告类', complete: false).resolved, false);
      expect(
        state
            .decide(1, CleanupReviewDecision.keepOriginal)
            .categorySummary('广告类', complete: true)
            .label,
        '已处理',
      );
      expect(
        state
            .decideVisible('广告类', CleanupReviewDecision.keepOriginal)
            .categorySummary('广告类', complete: true)
            .label,
        '已确认',
      );
      final pending = CleanupReviewState(
        items: [const CleanupReviewItem(line: 4, reason: '章节尾标记', value: 4)],
        defaultDecisionFor: (_) => null,
      );
      expect(pending.categorySummary('其他', complete: true).label, '待确认 1');
      expect(pending.firstPendingCategory, '其他');
    },
  );

  test('advertising, websites and anomalies opt into default cleanup', () {
    for (final item in [
      ('广告标题', 'advertising'),
      ('独立分隔线', 'separator'),
      ('段尾站点网址', 'website'),
      ('网址水印', 'website'),
      ('乱码与异常字符', 'anomaly'),
    ]) {
      expect(
        CleanupReviewCategory.defaultDecisionForReason(
          item.$1,
          categoryCode: item.$2,
        ),
        CleanupReviewDecision.acceptCleanup,
      );
    }
    expect(CleanupReviewCategory.defaultDecisionForReason('章节尾标记'), isNull);
  });
  test(
    'context skips blank lines across batches without renumbering source',
    () async {
      final lines = List.filled(52, '');
      lines[0] = '首行';
      lines[2] = '前文';
      lines[4] = '命中';
      lines[25] = '下一段';
      lines[45] = '再下一段';
      final context = await ReviewContext.read(
        line: 5,
        total: lines.length,
        read: (start, count) async =>
            lines.sublist(start - 1, start - 1 + count),
      );
      expect(context.before.map((row) => row.line), [1, 3]);
      expect(context.after.map((row) => row.line), [26, 46]);
      expect(context.after.map((row) => row.text), ['下一段', '再下一段']);
    },
  );

  test('diff reconstructs long Unicode text and both versions', () {
    for (final pair in [
      ('甲😀乙', '甲🌿乙'),
      ('全部删除', ''),
      ('', '新增'),
      ('相同', '相同'),
      ('长文' * 300 + '广告', '长文' * 300),
    ]) {
      final change = CleanupTextChange.between(pair.$1, pair.$2);
      expect(change.prefix + change.removed + change.suffix, pair.$1);
      expect(change.prefix + change.inserted + change.suffix, pair.$2);
    }
  });

  group('CleanupReviewCategory', () {
    test('groups reason variants consistently across clients', () {
      expect(
        CleanupReviewCategory.forReason('重复分隔线'),
        CleanupReviewCategory.separators,
      );
      expect(
        CleanupReviewCategory.forReason('段尾站点网址'),
        CleanupReviewCategory.chapterEndAndUrl,
      );
      expect(
        CleanupReviewCategory.forReason('重复水印'),
        CleanupReviewCategory.advertising,
      );
      expect(
        CleanupReviewCategory.forReason('其他规则'),
        CleanupReviewCategory.other,
      );
      expect(
        CleanupReviewCategory.defaultDecisionForReason('独立分隔线'),
        CleanupReviewDecision.acceptCleanup,
      );
      expect(
        CleanupReviewCategory.defaultDecisionForReason('广告标题'),
        CleanupReviewDecision.acceptCleanup,
      );
    });
  });

  group('CleanupReviewState', () {
    final items = [
      const CleanupReviewItem(line: 8, reason: '重复水印', value: 'a'),
      const CleanupReviewItem(line: 12, reason: '分隔线', value: 'b'),
      const CleanupReviewItem(line: 21, reason: '段尾站点网址', value: 'c'),
    ];

    CleanupReviewState<String> create({
      Map<int, CleanupReviewDecision> decisions = const {},
    }) => CleanupReviewState<String>(
      items: items,
      decisions: decisions,
      defaultDecisionFor: (_) => null,
    );

    test('filters by shared category and exposes original line ids', () {
      expect(
        create().visible(CleanupReviewCategory.advertising).single.value,
        'a',
      );
      expect(create().linesFor(CleanupReviewCategory.chapterEndAndUrl), [21]);
    });

    test('supports a batch decision and clearing an override', () {
      final decided = create().decideVisible(
        CleanupReviewCategory.advertising,
        CleanupReviewDecision.acceptCleanup,
      );
      expect(decided.progress.acceptedCleanup, 1);
      expect(decided.decide(8, null).progress.pending, 3);
    });

    test(
      'counts each explicit disposition and supplied default identically',
      () {
        final state = CleanupReviewState<String>(
          items: items,
          decisions: const {
            8: CleanupReviewDecision.acceptCleanup,
            12: CleanupReviewDecision.keepOriginal,
          },
          defaultDecisionFor: (_) => CleanupReviewDecision.edited,
        );
        expect(state.progress.total, 3);
        expect(state.progress.processed, 3);
        expect(state.progress.edited, 1);
      },
    );
  });
}
