part of 'desktop_data.dart';

class DesktopStore {
  DesktopStore(this.directory);

  final Directory directory;
  Future<void> _tail = Future.value();

  Future<void> _lastWrite = Future.value();

  Future<void> _enqueue(Future<void> Function() operation) {
    final pending = _tail.then((_) => _withWriteLock(operation));
    _lastWrite = pending;
    _tail = pending.catchError((Object _) {});
    return pending;
  }

  File get _preferences =>
      File('${directory.path}${Platform.pathSeparator}preferences.json');
  File get _history =>
      File('${directory.path}${Platform.pathSeparator}history.json');
  File get _plans =>
      File('${directory.path}${Platform.pathSeparator}plans.json');
  File get _session =>
      File('${directory.path}${Platform.pathSeparator}session.json');

  File get _writeLock =>
      File('${directory.path}${Platform.pathSeparator}.store.lock');
  String? _cachedCover;
  File? _cachedFile;
  bool recoveredCorruptData = false;

  /// Written by the installer right before it stops a running app, so the app
  /// can flush the current workflow and exit cleanly before files are replaced.
  File get updateStopRequestFile =>
      File('${directory.path}${Platform.pathSeparator}update-stop.request');

  Future<DesktopPreferences> readPreferences() =>
      _withWriteLock(_readPreferences);
  Future<DesktopPreferences> _readPreferences() async {
    try {
      if (!await _preferences.exists()) {
        return const DesktopPreferences(simpleMode: true);
      }
      final raw = await _preferences.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map ||
          (decoded['version'] is num && (decoded['version'] as num) > 3)) {
        throw const FormatException();
      }
      return DesktopPreferences.decode(raw);
    } on FormatException {
      await _quarantine(_preferences);
      return const DesktopPreferences(simpleMode: true);
    }
  }

  Future<void> _quarantine(File file) async {
    try {
      if (!await file.exists()) return;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      var target = File('${file.path}.bad-$stamp');
      var suffix = 0;
      while (await target.exists()) {
        suffix++;
        target = File('${file.path}.bad-$stamp-$suffix');
      }
      await file.rename(target.path);
      recoveredCorruptData = true;
    } on Object {
      // A failed backup must never block startup.
    }
  }

  Future<void> writePreferences(DesktopPreferences value) async =>
      _enqueue(() => _atomicWrite(_preferences, value.encode()));

  Future<void> clearHistory() => _enqueue(() => _writeList(_history, []));

  Future<void> addHistory(Map<String, Object?> entry) => _enqueue(() async {
    final entries = await _readList(_history);
    entries.insert(0, {
      for (final key in const [
        'timestamp',
        'source',
        'output',
        'fingerprint',
        'format',
        'volumes',
        'chapters',
        'applied',
        'outputHash',
      ])
        if (entry.containsKey(key)) key: entry[key],
    });
    await _writeList(_history, entries.take(100).toList());
  });

  Future<List<Map<String, dynamic>>> history() async =>
      (await _withWriteLock(() => _readList(_history)))
          .whereType<Map<String, dynamic>>()
          .toList();

  Future<List<Map<String, dynamic>>> plans() async =>
      (await _withWriteLock(() => _readList(_plans)))
          .whereType<Map<String, dynamic>>()
          .toList();

  Future<void> savePlan(Map<String, Object?> plan) => _enqueue(() async {
    final plans = await _readList(_plans);
    plans.removeWhere((entry) => entry is Map && entry['name'] == plan['name']);
    plans.insert(0, plan);
    await _writeList(_plans, plans.take(50).toList());
  });

  Future<void> deletePlan(String name) => _enqueue(() async {
    final plans = await _readList(_plans);
    plans.removeWhere((entry) => entry is Map && entry['name'] == name);
    await _writeList(_plans, plans);
  });

  Future<void> clearPlans() => _enqueue(() => _writeList(_plans, []));

  File _coverFile(String name) =>
      File('${directory.path}${Platform.pathSeparator}$name');

  Future<Map<String, dynamic>?> readSession() => _withWriteLock(() async {
    if (!await _session.exists()) return null;
    try {
      final session = _SessionCodec.decode(await _session.readAsString());
      final review = session['review'];
      if (review is Map && review.containsKey('coverFile')) {
        final name = review.remove('coverFile');
        if (name is! String || !_SessionCodec.isCover(name)) {
          throw const FormatException();
        }
        final file = _coverFile(name);
        if (!await file.exists()) {
          review['coverPng'] = '';
          recoveredCorruptData = true;
        } else {
          if (await file.length() > _SessionCodec.limit) {
            throw const FormatException();
          }
          final bytes = await file.readAsBytes();
          if (bytes.length > _SessionCodec.limit) throw const FormatException();
          review['coverPng'] = _cachedCover = base64Encode(bytes);
          _cachedFile = file;
        }
      }
      return session;
    } on FormatException {
      await _quarantine(_session);
      return null;
    }
  });

  Future<void> writeSession(Map<String, Object?> session) => _enqueue(() async {
    final copy = _SessionCodec.encode(session);
    final review = copy['review'];
    File? current;
    if (review is Map) {
      final encoded = review.remove('coverPng') ?? '';
      if (encoded is! String) throw const FormatException();
      if (encoded.isEmpty) {
        review['coverPng'] = '';
      } else {
        if (_cachedCover == encoded &&
            _cachedFile != null &&
            await _cachedFile!.exists()) {
          current = _cachedFile!;
        } else {
          final bytes = _SessionCodec.coverBytes(encoded);
          current = _coverFile(
            'session-cover-$pid-${DateTime.now().microsecondsSinceEpoch}.bin',
          );
          await current.writeAsBytes(bytes, flush: true);
          _cachedCover = encoded;
          _cachedFile = current;
        }
        review['coverFile'] = current.uri.pathSegments.last;
      }
    }
    // Publish the reference only after its immutable bytes are durable.
    await _atomicWrite(_session, jsonEncode(copy));
    await _pruneCovers(current);
  });

  Future<void> _pruneCovers(File? current) async {
    if (current == null) {
      _cachedFile = null;
      _cachedCover = null;
    }
    await for (final file in directory.list(followLinks: false)) {
      if (file is File &&
          file.path != current?.path &&
          _SessionCodec.isCover(file.uri.pathSegments.last)) {
        try {
          await file.delete();
        } on FileSystemException {
          /* retry on next save */
        }
      }
    }
  }

  Future<void> clearSession() => _enqueue(() async {
    if (await _session.exists()) await _session.delete();
    await _pruneCovers(null);
  });

  /// Waits until every queued write has finished.
  Future<void> flush() => _lastWrite;

  Future<List<dynamic>> _readList(File file) async {
    if (!await file.exists()) return <dynamic>[];
    try {
      final raw = jsonDecode(await file.readAsString());
      final decoded = raw is Map && raw['schemaVersion'] == 2
          ? raw['entries']
          : raw;
      if (decoded is! List || decoded.any((item) => item is! Map)) {
        throw const FormatException();
      }
      return decoded;
    } on FormatException {
      await _quarantine(file);
      return <dynamic>[];
    }
  }

  Future<void> _atomicWrite(File target, String contents) async {
    await directory.create(recursive: true);
    final temporary = File('${target.path}.$pid.tmp');
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(target.path);
  }

  Future<void> _writeList(File file, List<dynamic> entries) =>
      _atomicWrite(file, jsonEncode({'schemaVersion': 2, 'entries': entries}));

  Future<T> _withWriteLock<T>(Future<T> Function() operation) async {
    await directory.create(recursive: true);
    final elapsed = Stopwatch()..start();
    late final RandomAccessFile file;
    while (true) {
      try {
        file = await _writeLock.open(mode: FileMode.append);
        break;
      } on FileSystemException {
        if (elapsed.elapsed >= const Duration(seconds: 3)) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
    try {
      while (true) {
        try {
          await file.lock(FileLock.exclusive);
          break;
        } on FileSystemException {
          if (elapsed.elapsed >= const Duration(seconds: 3)) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
      return await operation();
    } finally {
      // Closing the handle releases the OS lock even after an exception.
      await file.close();
    }
  }
}

/// Saves the workflow and removes the installer's stop request if one exists.
/// Returns true when the caller should exit the app for an update.
Future<bool> handleUpdateStopRequest(
  DesktopStore store,
  Future<void> Function() flushSession,
) async {
  final request = store.updateStopRequestFile;
  if (!request.existsSync()) return false;
  Object? failure;
  for (var attempt = 0; attempt < 2; attempt++) {
    failure = null;
    try {
      await flushSession();
    } on Object catch (error) {
      failure = error;
    }
    try {
      await store.flush();
    } on Object catch (error) {
      failure ??= error;
    }
    if (failure == null) break;
    if (attempt == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }
  final errorFile = File(
    '${store.directory.path}${Platform.pathSeparator}update-stop.error',
  );
  try {
    if (failure == null) {
      if (request.existsSync()) await request.delete();
      if (await errorFile.exists()) await errorFile.delete();
    } else {
      await errorFile.writeAsString('更新前保存工作流程失败，请检查磁盘空间和写入权限。', flush: true);
      if (request.existsSync()) await request.delete();
    }
  } on Object {
    return false;
  }
  return failure == null;
}
