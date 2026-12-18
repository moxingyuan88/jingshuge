part of 'desktop_data.dart';

class DesktopStore {
  DesktopStore(this.directory);

  final Directory directory;
  Future<void> _tail = Future.value();

  Future<void> _enqueue(Future<void> Function() operation) {
    final pending = _tail.then((_) => operation());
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

  /// Written by the installer right before it stops a running app, so the app
  /// can flush the current workflow and exit cleanly before files are replaced.
  File get updateStopRequestFile =>
      File('${directory.path}${Platform.pathSeparator}update-stop.request');

  Future<DesktopPreferences> readPreferences() async {
    try {
      if (!await _preferences.exists()) return const DesktopPreferences();
      final raw = await _preferences.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map ||
          (decoded['version'] is num && (decoded['version'] as num) > 2)) {
        throw const FormatException();
      }
      return DesktopPreferences.decode(raw);
    } on Object {
      await _quarantine(_preferences);
      return const DesktopPreferences();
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
    } on Object {
      // A failed backup must never block startup.
    }
  }

  Future<void> writePreferences(DesktopPreferences value) async =>
      _enqueue(() => _atomicWrite(_preferences, value.encode()));

  Future<void> clearHistory() => _enqueue(() => _atomicWrite(_history, '[]'));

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
    await _atomicWrite(_history, jsonEncode(entries.take(100).toList()));
  });

  Future<List<Map<String, dynamic>>> history() async =>
      (await _readList(_history)).whereType<Map<String, dynamic>>().toList();

  Future<List<Map<String, dynamic>>> plans() async =>
      (await _readList(_plans)).whereType<Map<String, dynamic>>().toList();

  Future<void> savePlan(Map<String, Object?> plan) => _enqueue(() async {
    final plans = await _readList(_plans);
    plans.removeWhere((entry) => entry is Map && entry['name'] == plan['name']);
    plans.insert(0, plan);
    await _atomicWrite(_plans, jsonEncode(plans.take(50).toList()));
  });

  Future<void> deletePlan(String name) => _enqueue(() async {
    final plans = await _readList(_plans);
    plans.removeWhere((entry) => entry is Map && entry['name'] == name);
    await _atomicWrite(_plans, jsonEncode(plans));
  });

  Future<void> clearPlans() => _enqueue(() => _atomicWrite(_plans, '[]'));

  Future<Map<String, dynamic>?> readSession() async {
    try {
      final decoded = jsonDecode(await _session.readAsString());
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return null;
    } on Object {
      return null;
    }
  }

  Future<void> writeSession(Map<String, Object?> session) =>
      _enqueue(() => _atomicWrite(_session, jsonEncode(session)));

  Future<void> clearSession() => _enqueue(() async {
    try {
      if (await _session.exists()) await _session.delete();
    } on Object {
      // A missing or locked session file must not block app start or export.
    }
  });

  /// Waits until every queued write has finished.
  Future<void> flush() => _tail;

  Future<List<dynamic>> _readList(File file) async {
    if (!await file.exists()) return <dynamic>[];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) throw const FormatException();
      return decoded;
    } on Object {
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
      await errorFile.writeAsString('更新前保存工作流程失败，安装器可能强制结束程序。', flush: true);
    }
  } on Object {
    // The installer also removes the request file after stopping the app.
  }
  return true;
}
