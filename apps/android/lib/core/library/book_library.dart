import 'dart:io';

/// Persistent app-private copies of imported manuscripts.
///
/// The system picker hands back a cached file that Android may delete at any
/// time. Keeping a copy keyed by the engine fingerprint lets review, export and
/// session restore reopen the very same bytes later.
class BookLibrary {
  BookLibrary(Directory dataDirectory)
    : _root = Directory(
        '${dataDirectory.path}${Platform.pathSeparator}library',
      );

  final Directory _root;

  Directory get root => _root;

  /// Copies [sourcePath] into the library and returns the private path.
  ///
  /// Returns null when the copy cannot be written; callers then keep using the
  /// picked file and skip session persistence.
  Future<String?> store({
    required String sourcePath,
    required String fingerprint,
    required String sourceName,
  }) async {
    final fileName = '${_safeKey(fingerprint)}${_extensionOf(sourceName)}';
    final target = File('${_root.path}${Platform.pathSeparator}$fileName');
    final temporary = File('${target.path}.part');
    try {
      await _root.create(recursive: true);
      await File(sourcePath).copy(temporary.path);
      // 直接替换已有副本，避免先删后改名期间旧副本短暂消失。
      await temporary.rename(target.path);
      return target.path;
    } on FileSystemException {
      await _discard(temporary);
      return null;
    }
  }

  /// Resolves a copy by the file name recorded in a session snapshot.
  Future<File?> find(String fileName) async {
    if (!_isCopyName(fileName)) return null;
    final file = File('${_root.path}${Platform.pathSeparator}$fileName');
    return await file.exists() ? file : null;
  }

  /// Returns the library file name for [path], or null when [path] is not one
  /// of our copies (for example because the copy could not be written).
  String? relativeName(String path) {
    final prefix = '${_root.path}${Platform.pathSeparator}';
    if (!path.startsWith(prefix)) return null;
    final name = path.substring(prefix.length);
    return _isCopyName(name) ? name : null;
  }

  Future<void> _discard(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // A leftover `.part` file never matches [_isCopyName].
    }
  }

  static final RegExp _copyName = RegExp(
    r'^[A-Za-z0-9_-]{1,80}\.[A-Za-z0-9]{1,8}$',
  );

  static bool _isCopyName(String name) =>
      _copyName.hasMatch(name) && !name.contains('..');

  static String _safeKey(String fingerprint) {
    final key = fingerprint.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return key.isEmpty
        ? 'book'
        : key.substring(0, key.length > 80 ? 80 : key.length);
  }

  static String _extensionOf(String sourceName) {
    final dot = sourceName.lastIndexOf('.');
    if (dot <= 0 || dot == sourceName.length - 1) return '.txt';
    final extension = sourceName.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,8}$').hasMatch(extension)
        ? '.$extension'
        : '.txt';
  }
}
