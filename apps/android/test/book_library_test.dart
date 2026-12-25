import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/library/book_library.dart';

void main() {
  late Directory data;
  late Directory source;

  setUp(() async {
    data = await Directory.systemTemp.createTemp('jingshuge-library');
    source = await Directory.systemTemp.createTemp('jingshuge-source');
  });

  tearDown(() async {
    for (final directory in [data, source]) {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
  });

  Future<File> writeDraft(String name, String text) async {
    final file = File('${source.path}${Platform.pathSeparator}$name');
    await file.writeAsString(text);
    return file;
  }

  test('keeps a copy under the fingerprint and resolves it back', () async {
    final draft = await writeDraft('样书.txt', '合成样书正文');
    final library = BookLibrary(data);

    final path = await library.store(
      sourcePath: draft.path,
      fingerprint: 'abc123',
      sourceName: '样书.txt',
    );

    expect(path, isNotNull);
    expect(await File(path!).readAsString(), '合成样书正文');
    final name = library.relativeName(path);
    expect(name, 'abc123.txt');
    final found = await library.find(name!);
    expect(found, isNotNull);
    expect(await found!.readAsString(), '合成样书正文');
  });

  test('sanitises fingerprints and falls back to txt', () async {
    final draft = await writeDraft('样书', '合成样书正文');
    final library = BookLibrary(data);

    final path = await library.store(
      sourcePath: draft.path,
      fingerprint: 'a/b c',
      sourceName: '样书',
    );

    expect(library.relativeName(path!), 'abc.txt');
  });

  test('returns null when the source cannot be read', () async {
    final library = BookLibrary(data);
    final path = await library.store(
      sourcePath: '${source.path}${Platform.pathSeparator}missing.txt',
      fingerprint: 'deadbeef',
      sourceName: 'missing.txt',
    );
    expect(path, isNull);
  });

  test(
    'replaces an existing copy for the same fingerprint without leftovers',
    () async {
      final first = await writeDraft('初稿.txt', '第一版正文');
      final second = await writeDraft('修订.txt', '第二版正文');
      final library = BookLibrary(data);

      final firstPath = await library.store(
        sourcePath: first.path,
        fingerprint: 'same-key',
        sourceName: '初稿.txt',
      );
      final secondPath = await library.store(
        sourcePath: second.path,
        fingerprint: 'same-key',
        sourceName: '修订.txt',
      );

      expect(secondPath, firstPath);
      expect(await File(secondPath!).readAsString(), '第二版正文');
      final names = library.root
          .listSync()
          .map((entity) => entity.path)
          .toList();
      expect(names.where((path) => path.endsWith('.part')), isEmpty);
    },
  );

  test('rejects names that escape the library', () async {
    final library = BookLibrary(data);
    expect(
      library.relativeName('${data.path}\\library\\..\\secret.txt'),
      isNull,
    );
    expect(library.relativeName('/cache/sample.txt'), isNull);
    expect(await library.find('../secret.txt'), isNull);
    expect(await library.find('missing.txt'), isNull);
  });
}
