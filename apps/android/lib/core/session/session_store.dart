import 'dart:convert';
import 'dart:io';

import '../engine/cover_image.dart';
import 'session_snapshot.dart';

/// Persists the editing session under `<app files>/session/`.
///
/// Writes go through a temp file plus a rename so a crash mid-write keeps the
/// previous session intact. Unreadable data is moved aside instead of trusted.
class SessionStore {
  SessionStore(Directory dataDirectory)
    : _root = Directory(
        '${dataDirectory.path}${Platform.pathSeparator}session',
      );

  final Directory _root;
  Future<void> _tail = Future.value();

  /// True after [read] moved an unreadable snapshot to a `.bad-*` backup.
  bool recoveredCorruptData = false;

  File get _snapshotFile =>
      File('${_root.path}${Platform.pathSeparator}session.json');
  File get _coverFile =>
      File('${_root.path}${Platform.pathSeparator}cover.png');

  Future<SessionSnapshot?> read() async {
    try {
      if (!await _snapshotFile.exists()) return null;
      final decoded = jsonDecode(await _snapshotFile.readAsString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('会话文件结构不合法。');
      }
      return SessionSnapshot.decode(
        decoded,
        cover: await _readCover(decoded['cover']),
      );
    } on FormatException {
      await _quarantine();
      return null;
    } on FileSystemException {
      await _quarantine();
      return null;
    }
  }

  Future<CoverImage?> _readCover(Object? meta) async {
    if (meta == null) return null;
    if (meta is! Map) throw const FormatException('会话封面信息不合法。');
    final width = meta['width'];
    final height = meta['height'];
    if (width is! num || height is! num || width <= 0 || height <= 0) {
      throw const FormatException('会话封面尺寸不合法。');
    }
    final bytes = await _coverFile.readAsBytes();
    if (bytes.isEmpty || bytes.length > coverMaxBytes) {
      throw const FormatException('会话封面过大或为空。');
    }
    final name = meta['name'];
    return CoverImage(
      name: name is String && name.isNotEmpty ? name : '会话封面.png',
      bytes: bytes,
      width: width.toInt(),
      height: height.toInt(),
    );
  }

  Future<void> write(SessionSnapshot snapshot) => _enqueue(() async {
    await _root.create(recursive: true);
    final cover = snapshot.cover;
    if (cover != null) {
      await _atomicWrite(_coverFile, cover.bytes);
    } else if (await _coverFile.exists()) {
      await _coverFile.delete();
    }
    await _atomicWrite(
      _snapshotFile,
      utf8.encode(jsonEncode(snapshot.encode())),
    );
  });

  Future<void> clear() => _enqueue(() async {
    await _delete(_snapshotFile);
    await _delete(_coverFile);
  });

  Future<void> _atomicWrite(File target, List<int> bytes) async {
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    // rename 直接替换已有目标（Windows 与 POSIX 均由运行时保证），不再先删后改名，
    // 避免两者之间出现目标文件缺失的窗口。
    await temporary.rename(target.path);
  }

  Future<void> _delete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Older backups may be read-only; dropping the record still degrades safely.
    }
  }

  Future<void> _quarantine() async {
    try {
      if (await _snapshotFile.exists()) {
        final stamp = DateTime.now().millisecondsSinceEpoch;
        await _snapshotFile.rename('${_snapshotFile.path}.bad-$stamp');
      }
      await _delete(_coverFile);
      recoveredCorruptData = true;
    } on FileSystemException {
      // A failed backup must never block startup.
    }
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    final pending = _tail.catchError((Object _) {}).then((_) => operation());
    _tail = pending.catchError((Object _) {});
    return pending;
  }
}
