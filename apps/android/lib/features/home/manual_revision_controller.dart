import 'package:flutter/foundation.dart';

import '../../core/engine/book_probe.dart';
import '../../core/engine/engine_failure.dart';
import '../../core/engine/engine_gateway.dart';
import '../../core/engine/manual_revision.dart';

/// Owns the manual "改行 / 接句" workflow: load a line, preview it, keep edits.
class ManualRevisionController extends ChangeNotifier {
  ManualRevisionController({required this.engine, required this.currentBook});

  final EngineGateway engine;
  final BookProbeResult? Function() currentBook;
  final ManualRevisionStore _store = ManualRevisionStore();

  int? loadedLine;
  String? original;
  String? next;
  bool loading = false;
  String? lineError;
  String? actionError;
  int? selectedSourceLine;
  void selectSourceLine(int line) {
    if (selectedSourceLine == line) return;
    selectedSourceLine = line;
    _notify();
  }

  String lineDraft = '';
  String replacementDraft = '';

  List<ManualRevision> get revisions => _store.revisions;
  int get count => _store.length;
  bool get canJoin => next != null && next!.trim().isNotEmpty;
  ManualRevision? revisionFor(int line) => _store[line];

  Future<void> loadLine(int line) async {
    final book = currentBook();
    if (book == null || loading) return;
    loading = true;
    lineError = null;
    actionError = null;
    _notify();
    try {
      final preview = await engine.previewLine(book, line);
      if (!identical(book, currentBook())) return;
      loadedLine = preview.line;
      original = preview.original;
      next = preview.next;
    } on EngineFailure catch (error) {
      loadedLine = null;
      original = null;
      next = null;
      lineError = error.message;
    } on Object catch (error) {
      debugPrint('Android line preview failed: $error');
      loadedLine = null;
      original = null;
      next = null;
      lineError = '无法读取该行内容，请稍后重试。';
    } finally {
      loading = false;
      _notify();
    }
  }

  void addReplacement(String text) {
    final line = loadedLine;
    if (line == null) return;
    actionError = _store.add(
      ManualRevision(
        line: line,
        kind: ManualRevisionKind.replace,
        replacement: text.trim(),
      ),
    );
    _notify();
  }

  bool saveReplacementAt(int line, String text) {
    final previous = _store[line];
    _store.remove(line);
    actionError = _store.add(
      ManualRevision(
        line: line,
        kind: ManualRevisionKind.replace,
        replacement: text.trim(),
      ),
    );
    if (actionError != null && previous != null) _store.add(previous);
    _notify();
    return actionError == null;
  }

  Future<bool> deleteSuggestionLine(int line) async {
    final book = currentBook();
    if (book == null) return false;
    try {
      await engine.previewLine(book, line);
      if (!identical(book, currentBook())) return false;
      final previous = _store[line];
      _store.remove(line);
      actionError = _store.add(
        ManualRevision(line: line, kind: ManualRevisionKind.deleteLine),
      );
      if (actionError != null && previous != null) _store.add(previous);
      _notify();
      return actionError == null;
    } catch (_) {
      actionError = '此行受保护或原稿已变化，未执行整行清理。';
      _notify();
      return false;
    }
  }

  void addJoin() {
    final line = loadedLine;
    if (line == null) return;
    if (!canJoin) {
      actionError = '这一行没有可接的下一行。';
      _notify();
      return;
    }
    actionError = _store.add(
      ManualRevision(line: line, kind: ManualRevisionKind.join),
    );
    _notify();
  }

  void remove(int line) {
    _store.remove(line);
    actionError = null;
    _notify();
  }

  void clearAll() {
    _store.clear();
    selectedSourceLine = null;
    lineDraft = '';
    replacementDraft = '';
    loadedLine = null;
    original = null;
    next = null;
    lineError = null;
    actionError = null;
    _notify();
  }

  /// Replaces the list with revisions restored from a saved session.
  void replaceAll(List<ManualRevision> revisions) {
    _store.clear();
    lineDraft = '';
    replacementDraft = '';
    for (final revision in revisions) {
      _store.add(revision);
    }
    loadedLine = null;
    original = null;
    next = null;
    lineError = null;
    actionError = null;
    _notify();
  }

  void _notify() => notifyListeners();
}
