/// Book-and-rule-scoped read cache. Clients own the scope/key and dispose it on
/// replacement. It never stores decisions or suppresses export fingerprint checks.
class ReviewPageCache<P, R> {
  ReviewPageCache({
    required this.read,
    required this.rowsOf,
    required this.totalOf,
    required this.lineOf,
    this.onProgress,
  });
  final Future<P> Function(int offset) read;
  final List<R> Function(P page) rowsOf;
  final int Function(P page) totalOf;
  final int Function(R row) lineOf;
  final void Function()? onProgress;
  final Map<int, Future<P>> _requests = {};
  final Set<int> _loaded = {};
  final Map<int, P> _completed = {};
  Iterable<R> get cachedRows sync* {
    final offsets = _completed.keys.toList()..sort();
    for (final offset in offsets) {
      yield* rowsOf(_completed[offset] as P);
    }
  }

  Future<void>? _preparing;
  bool _disposed = false;
  int? total;
  int get loadedCount => _loaded.length;

  Future<P> load(int offset) {
    if (_disposed) return Future.error(StateError('Review cache closed'));
    return _requests.putIfAbsent(offset, () => _read(offset));
  }

  Future<P> _read(int offset) async {
    try {
      final page = await Future<P>.sync(() => read(offset));
      if (_disposed) throw StateError('Review cache closed');
      final rows = rowsOf(page);
      final count = totalOf(page);
      if (count < 0 ||
          (total != null && total != count) ||
          (rows.isEmpty && offset < count) ||
          offset + rows.length > count ||
          rows.map(lineOf).toSet().length != rows.length ||
          rows.any((row) => lineOf(row) < 1 || _loaded.contains(lineOf(row)))) {
        throw StateError('Incomplete review page');
      }
      total = count;
      _loaded.addAll(rows.map(lineOf));
      _completed[offset] = page;
      onProgress?.call();
      return page;
    } catch (_) {
      _requests.remove(offset);
      rethrow;
    }
  }

  Future<void> preload() => _preparing ??= _readAll();

  Future<void> _readAll() async {
    try {
      var offset = 0;
      final seen = <int>{};
      do {
        final page = await load(offset);
        final rows = rowsOf(page);
        if (rows.any((row) => !seen.add(lineOf(row)))) {
          _requests.remove(offset);
          throw StateError('Repeated review page');
        }
        offset += rows.length;
        if (offset >= totalOf(page)) return;
      } while (!_disposed);
    } finally {
      _preparing = null;
    }
  }

  void dispose() {
    _disposed = true;
    _requests.clear();
    _loaded.clear();
    _completed.clear();
  }
}
