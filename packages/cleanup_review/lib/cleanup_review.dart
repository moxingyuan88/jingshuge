/// Platform-independent policy and state for cleanup review queues.
library;

/// Engine-aligned threshold for oversized-chapter UI checks.
const oversizedChapterUnits = 20000;

/// Broad review categories shared by desktop and Android.
abstract final class CleanupReviewCategory {
  static const all = '全部';
  static const advertising = '广告类';
  static const separators = '分隔线';
  // Legacy label retained for clients without structured engine categories.
  static const chapterEndAndUrl = '章尾与网址';
  static const website = '网址与站点';
  static const repeated = '重复水印';
  static const chapterEnd = '章尾与网页提示';
  static const anomaly = '乱码与异常字符';
  static const custom = '自定义规则';
  static const other = '其他';
  static const values = <String>[
    all,
    advertising,
    separators,
    website,
    repeated,
    chapterEnd,
    anomaly,
    custom,
    chapterEndAndUrl,
    other,
  ];

  static CleanupReviewDecision? defaultDecisionForReason(
    String reason, {
    String categoryCode = '',
  }) => switch (forReason(reason, categoryCode: categoryCode)) {
    advertising ||
    separators ||
    repeated ||
    website ||
    chapterEndAndUrl ||
    anomaly => CleanupReviewDecision.acceptCleanup,
    _ => null,
  };

  static String forReason(String reason, {String categoryCode = ''}) {
    if (categoryCode.isNotEmpty) {
      return switch (categoryCode) {
        'advertising' => advertising,
        'separator' => separators,
        'website' => website,
        'repeated_watermark' => repeated,
        'chapter_end' => chapterEnd,
        'anomaly' => anomaly,
        'custom' => custom,
        _ => other,
      };
    }
    // Compatibility only. Advertising precedes URL wording for mixed reasons.
    if (reason.contains('分隔线')) return separators;
    if (reason.contains('广告') || reason.contains('推广')) {
      return advertising;
    }
    if (reason.contains('乱码') || reason.contains('异常字符')) return anomaly;
    if (reason.contains('网址') ||
        reason.contains('站点') ||
        reason.contains('阅读站名') ||
        reason == '行首站名') {
      return chapterEndAndUrl;
    }
    if (reason.contains('水印')) return advertising;
    return other;
  }

  static String description(String category) => switch (category) {
    anomaly => '替换符、连续私用字、异常控制字符或疑似符号乱码，默认清理；可逐条保留原文。',
    other => '尚未归类的规则建议；请查看每条原因后决定，默认保留待确认。',
    website => '网址和站点提示默认清理；可逐条保留原文。',
    custom => '你配置的替换规则，需核对替换结果。',
    _ => '',
  };
}

/// A stable projection of an engine suggestion used by either UI.
class CleanupReviewItem<T> {
  const CleanupReviewItem({
    required this.line,
    required this.reason,
    this.categoryCode = '',
    required this.value,
  });

  /// Original source line, 1-based.
  final int line;
  final String reason;
  final String categoryCode;
  final T value;

  String get category =>
      CleanupReviewCategory.forReason(reason, categoryCode: categoryCode);
}

/// A user's explicit decision. `null` means follow the supplied default policy.
enum CleanupReviewDecision { keepOriginal, acceptCleanup, edited }

typedef CleanupDefaultDecision<T> = CleanupReviewDecision? Function(
  CleanupReviewItem<T> item,
);

/// Shared queue filtering, decisions, batch targeting, and progress accounting.
///
/// The UI may render this state differently per platform. Defaults are supplied
/// by the caller so platform wiring can preserve existing behavior until the
/// shared default-cleanup policy is finalized.
class CleanupReviewState<T> {
  CleanupReviewState({
    required Iterable<CleanupReviewItem<T>> items,
    Map<int, CleanupReviewDecision> decisions = const {},
    required this.defaultDecisionFor,
  }) : items = List.unmodifiable(items),
       decisions = Map.unmodifiable(decisions) {
    if (this.items.any((item) => item.line < 1)) {
      throw ArgumentError.value(
        items,
        'items',
        'Source lines must be 1-based.',
      );
    }
  }

  final List<CleanupReviewItem<T>> items;
  final Map<int, CleanupReviewDecision> decisions;
  final CleanupDefaultDecision<T> defaultDecisionFor;

  List<CleanupReviewItem<T>> visible([
    String category = CleanupReviewCategory.all,
  ]) => category == CleanupReviewCategory.all
      ? items
      : List.unmodifiable(items.where((item) => item.category == category));

  CleanupReviewPosition<T> positionIn(String category, {int? line}) =>
      CleanupReviewPosition(visible(category), line: line);

  /// Batch cleanup preserves explicit keeps and all manual/structural edits.
  List<CleanupReviewItem<T>> cleanupCandidates(String category) => [
    for (final item in visible(category))
      if (decisionFor(item) != CleanupReviewDecision.keepOriginal &&
          decisionFor(item) != CleanupReviewDecision.edited)
        item,
  ];

  CleanupReviewDecision? decisionFor(CleanupReviewItem<T> item) =>
      decisions[item.line] ?? defaultDecisionFor(item);

  List<int> linesFor([String category = CleanupReviewCategory.all]) =>
      List.unmodifiable(visible(category).map((item) => item.line));

  CleanupReviewState<T> decide(int line, CleanupReviewDecision? decision) {
    final next = Map<int, CleanupReviewDecision>.of(decisions);
    if (decision == null) {
      next.remove(line);
    } else {
      next[line] = decision;
    }
    return CleanupReviewState<T>(
      items: items,
      decisions: next,
      defaultDecisionFor: defaultDecisionFor,
    );
  }

  CleanupReviewState<T> decideVisible(
    String category,
    CleanupReviewDecision? decision,
  ) {
    final next = Map<int, CleanupReviewDecision>.of(decisions);
    for (final item in visible(category)) {
      if (decision == null) {
        next.remove(item.line);
      } else {
        next[item.line] = decision;
      }
    }
    return CleanupReviewState<T>(
      items: items,
      decisions: next,
      defaultDecisionFor: defaultDecisionFor,
    );
  }

  CleanupCategorySummary categorySummary(
    String category, {
    required bool complete,
  }) {
    final state = CleanupReviewState<T>(
      items: visible(category),
      decisions: decisions,
      defaultDecisionFor: defaultDecisionFor,
    );
    return CleanupCategorySummary(state.progress, complete: complete);
  }

  String? get firstPendingCategory {
    for (final category in CleanupReviewCategory.values.skip(1)) {
      if (categorySummary(category, complete: true).progress.pending > 0) {
        return category;
      }
    }
    return null;
  }

  CleanupReviewProgress get progress {
    var kept = 0;
    var accepted = 0;
    var edited = 0;
    var pending = 0;
    for (final item in items) {
      switch (decisionFor(item)) {
        case CleanupReviewDecision.keepOriginal:
          kept++;
        case CleanupReviewDecision.acceptCleanup:
          accepted++;
        case CleanupReviewDecision.edited:
          edited++;
        case null:
          pending++;
      }
    }
    return CleanupReviewProgress(
      total: items.length,
      keptOriginal: kept,
      acceptedCleanup: accepted,
      edited: edited,
      pending: pending,
    );
  }
}

class CleanupReviewProgress {
  const CleanupReviewProgress({
    required this.total,
    required this.keptOriginal,
    required this.acceptedCleanup,
    required this.edited,
    required this.pending,
  });

  final int total;
  final int keptOriginal;
  final int acceptedCleanup;
  final int edited;
  final int pending;

  int get processed => keptOriginal + acceptedCleanup + edited;
}

/// Exact Unicode-scalar common prefix/suffix diff. Rendering is platform-owned.
/// It never operates on display-truncated snippets.
class CleanupTextChange {
  const CleanupTextChange(
    this.prefix,
    this.removed,
    this.inserted,
    this.suffix,
  );
  final String prefix;
  final String removed;
  final String inserted;
  final String suffix;
  factory CleanupTextChange.between(String original, String result) {
    final old = original.runes.toList();
    final next = result.runes.toList();
    var p = 0;
    while (p < old.length && p < next.length && old[p] == next[p]) {
      p++;
    }
    var s = 0;
    while (s < old.length - p &&
        s < next.length - p &&
        old[old.length - s - 1] == next[next.length - s - 1]) {
      s++;
    }
    String part(List<int> runes, int from, int to) =>
        String.fromCharCodes(runes.sublist(from, to));
    return CleanupTextChange(
      part(old, 0, p),
      part(old, p, old.length - s),
      part(next, p, next.length - s),
      part(old, old.length - s, old.length),
    );
  }
}

/// Bounded nonblank context lookup, shared by clients. Physical source numbers
/// are retained; this does not join or modify source text.
class ReviewSourceLine {
  const ReviewSourceLine(this.line, this.text);
  final int line;
  final String text;
}

class ReviewContext {
  const ReviewContext(this.before, this.after);
  final List<ReviewSourceLine> before;
  final List<ReviewSourceLine> after;
  static Future<ReviewContext> read({
    required int line,
    required int total,
    required Future<List<String>> Function(int start, int count) read,
    int neighbours = 2,
    int scanLimit = 200,
  }) async {
    final before = <ReviewSourceLine>[];
    final after = <ReviewSourceLine>[];
    var low = line;
    var high = line;
    while ((before.length < neighbours && low > 1 && line - low < scanLimit) ||
        (after.length < neighbours &&
            high < total &&
            high - line < scanLimit)) {
      if (before.length < neighbours && low > 1 && line - low < scanLimit) {
        final start = (low - 16).clamp((line - scanLimit).clamp(1, line), low);
        final rows = await read(start, low - start);
        for (
          var i = rows.length - 1;
          i >= 0 && before.length < neighbours;
          i--
        ) {
          if (rows[i].trim().isNotEmpty) {
            before.insert(0, ReviewSourceLine(start + i, rows[i]));
          }
        }
        low = start;
      }
      if (after.length < neighbours &&
          high < total &&
          high - line < scanLimit) {
        final count = (total - high).clamp(
          0,
          (scanLimit - (high - line)).clamp(0, 16),
        );
        final rows = await read(high + 1, count);
        for (var i = 0; i < rows.length && after.length < neighbours; i++) {
          if (rows[i].trim().isNotEmpty) {
            after.add(ReviewSourceLine(high + 1 + i, rows[i]));
          }
        }
        high += count;
        if (rows.isEmpty) break;
      }
    }
    return ReviewContext(before, after);
  }
}

/// Category completion is distinct from cleaning: keeping text is a decision,
/// not a deletion. A partial inventory can never prove a category is complete.
class CleanupCategorySummary {
  const CleanupCategorySummary(this.progress, {required this.complete});
  final CleanupReviewProgress progress;
  final bool complete;
  bool get resolved => complete && progress.total > 0 && progress.pending == 0;
  String get label {
    if (progress.pending > 0) {
      return '待确认 ${progress.pending}${complete ? '' : '+'}';
    }
    if (!complete) return '核对中';
    if (progress.total == 0) return '无此项';
    if (progress.acceptedCleanup == progress.total) return '已清理';
    if (progress.keptOriginal == progress.total) return '已确认';
    return '已处理';
  }

  String get detail => resolved
      ? '采纳 ${progress.acceptedCleanup} · 保留 ${progress.keptOriginal} · 修订 ${progress.edited}。导出时生效，原稿未改。点击可重新查看。'
      : complete
      ? '还有 ${progress.pending} 条需要采纳或保留。'
      : '正在核对全部分页，尚不能确认整类完成。';
}

/// Category-scoped navigation in source order, including already decided items.
/// No wrapping or implicit decision; an empty/unknown cursor is safe.
class CleanupReviewPosition<T> {
  CleanupReviewPosition(List<CleanupReviewItem<T>> items, {int? line})
    : items = List.unmodifiable(items),
      index = items.isEmpty
          ? -1
          : items
                .indexWhere((item) => item.line == line)
                .clamp(0, items.length - 1);
  final List<CleanupReviewItem<T>> items;
  final int index;
  int get total => items.length;
  CleanupReviewItem<T>? get current => index < 0 ? null : items[index];
  CleanupReviewItem<T>? get previous => index > 0 ? items[index - 1] : null;
  CleanupReviewItem<T>? get next =>
      index >= 0 && index + 1 < total ? items[index + 1] : null;
}
