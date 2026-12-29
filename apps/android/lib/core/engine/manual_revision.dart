/// One manual revision the reader requested before export.
///
/// Line numbers are 1-based, matching the engine's manual-edit API.
class ManualRevision {
  const ManualRevision({
    required this.line,
    required this.kind,
    this.replacement = '',
  });

  final int line;
  final ManualRevisionKind kind;
  final String replacement;

  String get label => switch (kind) {
    ManualRevisionKind.replace => '改行',
    ManualRevisionKind.join => '接句',
    ManualRevisionKind.deleteLine => '整行清理',
  };
}

enum ManualRevisionKind { replace, join, deleteLine }

/// Keeps at most one revision per line and rejects overlapping joins.
class ManualRevisionStore {
  final Map<int, ManualRevision> _byLine = {};

  List<ManualRevision> get revisions {
    final lines = _byLine.keys.toList()..sort();
    return [for (final line in lines) _byLine[line]!];
  }

  int get length => _byLine.length;

  bool get isEmpty => _byLine.isEmpty;

  ManualRevision? operator [](int line) => _byLine[line];

  /// Returns a reader-facing error message, or null when the revision is stored.
  String? add(ManualRevision revision) {
    if (revision.line < 1) return '行号从 1 开始。';
    if (revision.kind == ManualRevisionKind.replace &&
        revision.replacement.trim().isEmpty) {
      return '请填写替换后的整行内容。';
    }
    if (_byLine.containsKey(revision.line)) {
      return '第 ${revision.line} 行已有修订，请先移除。';
    }
    if (revision.kind == ManualRevisionKind.join &&
        _byLine.containsKey(revision.line + 1)) {
      return '第 ${revision.line + 1} 行已有修订，无法在第 ${revision.line} 行接句。';
    }
    final previous = _byLine[revision.line - 1];
    if (previous != null && previous.kind == ManualRevisionKind.join) {
      return revision.kind == ManualRevisionKind.replace
          ? '第 ${revision.line - 1} 行已与下一行接句，无法单独改这一行。'
          : '第 ${revision.line - 1} 行已与下一行接句，无法再在第 ${revision.line} 行接句。';
    }
    _byLine[revision.line] = revision;
    return null;
  }

  void remove(int line) {
    _byLine.remove(line);
  }

  void clear() {
    _byLine.clear();
  }
}
