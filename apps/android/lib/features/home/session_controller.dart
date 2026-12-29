import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/engine/book_layout.dart';
import '../../core/engine/book_metadata.dart';
import '../../core/engine/cover_template.dart';
import '../../core/engine/engine_gateway.dart';
import '../../core/library/book_library.dart';
import '../../core/platform/app_platform.dart';
import '../../core/session/session_snapshot.dart';
import '../../core/session/session_store.dart';
import '../../core/update/update_check.dart';
import 'cover_controller.dart';
import 'home_controller.dart';
import 'manual_revision_controller.dart';

/// Values the page owns that a restored session must write back into widgets.
class RestoredDraft {
  const RestoredDraft({
    required this.title,
    required this.author,
    required this.metadata,
    required this.layout,
  });

  final String title;
  final String author;
  final BookMetadataInput metadata;
  final BookLayoutInput layout;
}

/// Restores the last editing session and keeps saving it while the reader works.
class SessionController extends ChangeNotifier {
  SessionController({
    required this.platform,
    required this.engine,
    required this.home,
    required this.manual,
    required this.cover,
  });

  final AppPlatform platform;
  final EngineGateway engine;
  final HomeController home;
  final ManualRevisionController manual;
  final CoverController cover;

  SessionStore? _store;
  BookLibrary? _library;
  _Draft? _pending;
  Timer? _timer;
  Future<void> _tail = Future.value();
  bool _disposed = false;
  RestoredDraft? _restored;

  bool restoring = false;

  /// Reader-facing hint about the last restore attempt.
  String? notice;

  /// Reader-facing hint when the latest save did not go through.
  String? saveError;

  /// Returns the restored draft once, so the page can fill its own fields.
  RestoredDraft? takeRestored() {
    final value = _restored;
    _restored = null;
    return value;
  }

  /// Reads the saved session, verifies the private copy and applies it.
  Future<void> restore() async {
    if (restoring) return;
    restoring = true;
    _notify();
    try {
      if (home.probe != null) {
        notice = '已在编辑中，本次跳过自动恢复。';
        return;
      }
      if (!await _ensureStorage()) {
        notice = '应用私有目录不可用，本次不会自动恢复会话。';
        return;
      }
      final store = _store!;
      final library = _library!;
      final snapshot = await store.read();
      if (snapshot == null) {
        if (store.recoveredCorruptData) {
          notice = '上次会话的数据无法读取，已移到备份文件。';
        }
        return;
      }
      if (snapshot.appVersion == kAndroidAppVersion) {
        // 正常关闭或进程被结束后再次打开时不再恢复；只有升级安装
        // （版本号变化）才把更新前未完成的工作流程接回来。
        await store.clear();
        notice = '已从头开始，上次未完成的编辑不会恢复。';
        return;
      }
      final file = await library.find(snapshot.fileName);
      if (file == null) {
        await store.clear();
        notice = '上次会话的书稿副本已不存在，记录已清除。';
        return;
      }
      final book = await engine.probeBook(
        name: snapshot.sourceName,
        path: file.path,
      );
      if (book.fingerprint != snapshot.fingerprint) {
        await store.clear();
        notice = '上次会话的书稿已变更，记录已清除。';
        return;
      }
      home.privateCopyMessage = '已从私有副本恢复书稿。';
      home.adoptProbe(book, accepted: snapshot.accepted, kept: snapshot.kept);
      manual.replaceAll(snapshot.revisions);
      cover.adopt(snapshot.cover);
      cover.selectTemplate(snapshot.template);
      _restored = RestoredDraft(
        title: snapshot.title,
        author: snapshot.author,
        metadata: snapshot.metadata,
        layout: snapshot.layout,
      );
      notice = '已恢复上次的编辑会话。';
      await home.loadReview();
    } on Object catch (error) {
      debugPrint('Android session restore failed: $error');
      notice = '上次会话未能恢复，已从头开始。';
    } finally {
      restoring = false;
      _notify();
    }
  }

  /// Queues a save shortly after the latest edit; repeated edits collapse.
  void scheduleSave({
    required String title,
    required String author,
    required BookMetadataInput metadata,
    required BookLayoutInput layout,
    required CoverTemplate template,
  }) {
    if (restoring || _disposed) return;
    _pending = _Draft(
      title: title,
      author: author,
      metadata: metadata,
      layout: layout,
      template: template,
    );
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), flush);
  }

  /// Writes the pending draft now, keeping writes in order.
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final draft = _pending;
    if (draft == null) return;
    _pending = null;
    if (!await _ensureStorage()) {
      saveError = '应用私有目录不可用，编辑进度无法保存。';
      _notify();
      return;
    }
    final snapshot = _buildSnapshot(draft);
    final store = _store;
    if (snapshot == null || store == null) return;
    if (saveError != null) {
      saveError = null;
      _notify();
    }
    final pending = _tail
        .catchError((Object _) {})
        .then((_) => store.write(snapshot));
    _tail = pending.catchError((Object _) {});
    return pending.catchError((Object error) {
      debugPrint('Android session save failed: $error');
      saveError = '编辑进度暂时未能保存。';
      _notify();
    });
  }

  /// Drops any queued save, used when the workbench is cleared.
  void cancelScheduled() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
  }

  /// Removes the stored snapshot after a successful export or a reset.
  Future<void> clearSaved() async {
    cancelScheduled();
    _restored = null;
    if (!await _ensureStorage()) return;
    await _store!.clear();
  }

  /// Creates the store and library on first use, when the app directory exists.
  Future<bool> _ensureStorage() async {
    if (_store != null && _library != null) return true;
    final directory = await platform.dataDirectory();
    if (directory == null) return false;
    _store ??= SessionStore(directory);
    _library ??= BookLibrary(directory);
    return true;
  }

  SessionSnapshot? _buildSnapshot(_Draft draft) {
    final book = home.probe;
    final library = _library;
    if (book == null || library == null) return null;
    final fileName = library.relativeName(book.path);
    if (fileName == null) {
      if (saveError == null) {
        saveError = '本次导入没有私有副本，会话不会自动保存。';
        _notify();
      }
      return null;
    }
    return SessionSnapshot(
      fingerprint: book.fingerprint,
      fileName: fileName,
      sourceName: book.name,
      title: draft.title,
      author: draft.author,
      appVersion: kAndroidAppVersion,
      metadata: draft.metadata,
      layout: draft.layout,
      template: draft.template,
      cover: cover.cover,
      accepted: {...home.acceptedLines},
      kept: {...home.keptLines},
      revisions: manual.revisions,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}

class _Draft {
  const _Draft({
    required this.title,
    required this.author,
    required this.metadata,
    required this.layout,
    required this.template,
  });

  final String title;
  final String author;
  final BookMetadataInput metadata;
  final BookLayoutInput layout;
  final CoverTemplate template;
}
