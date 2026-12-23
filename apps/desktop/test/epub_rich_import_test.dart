import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/src/rust/frb_generated.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:jingshuge_desktop/workspace/rust_book_inspection.dart';
import 'package:material_ui/material_ui.dart';

final Uint8List _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEUlEQVR4nGNwaDjwH4QZYAwAVPQJ/Q4itk8AAAAASUVORK5CYII=',
);

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

void _u16(ByteData view, int offset, int value) =>
    view.setUint16(offset, value, Endian.little);
void _u32(ByteData view, int offset, int value) =>
    view.setUint32(offset, value, Endian.little);

/// Builds an uncompressed (STORE) zip archive with correct CRC32 and central directory.
Uint8List _buildStoreZip(List<(String, List<int>)> entries) {
  final local = BytesBuilder();
  final central = BytesBuilder();
  var offset = 0;
  for (final (name, bytes) in entries) {
    final nameBytes = utf8.encode(name);
    final crc = _crc32(bytes);
    final lh = ByteData(30);
    _u32(lh, 0, 0x04034b50);
    _u16(lh, 4, 20);
    _u16(lh, 6, 0x0800);
    _u16(lh, 8, 0);
    _u32(lh, 14, crc);
    _u32(lh, 18, bytes.length);
    _u32(lh, 22, bytes.length);
    _u16(lh, 26, nameBytes.length);
    local.add(lh.buffer.asUint8List());
    local.add(nameBytes);
    local.add(bytes);

    final ch = ByteData(46);
    _u32(ch, 0, 0x02014b50);
    _u16(ch, 4, 20);
    _u16(ch, 6, 20);
    _u16(ch, 8, 0x0800);
    _u16(ch, 10, 0);
    _u32(ch, 16, crc);
    _u32(ch, 20, bytes.length);
    _u32(ch, 24, bytes.length);
    _u16(ch, 28, nameBytes.length);
    _u32(ch, 42, offset);
    central.add(ch.buffer.asUint8List());
    central.add(nameBytes);
    offset += 30 + nameBytes.length + bytes.length;
  }
  final centralBytes = central.toBytes();
  final end = ByteData(22);
  _u32(end, 0, 0x06054b50);
  _u16(end, 8, entries.length);
  _u16(end, 10, entries.length);
  _u32(end, 12, centralBytes.length);
  _u32(end, 16, offset);
  return Uint8List.fromList(<int>[
    ...local.toBytes(),
    ...centralBytes,
    ...end.buffer.asUint8List(),
  ]);
}

Uint8List _syntheticEpub() {
  final container =
      '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">'
      '<rootfiles><rootfile full-path="OEBPS/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>';
  final opf =
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
      '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:title>合成桌面样书</dc:title><dc:creator>桌面作者</dc:creator>'
      '<dc:contributor>桌面译者</dc:contributor><dc:publisher>桌面出版社</dc:publisher>'
      '<dc:identifier>978-7-115-42802-8</dc:identifier><dc:language>zh-CN</dc:language>'
      '<dc:subject>桌面主题</dc:subject><dc:description>桌面简介内容。</dc:description>'
      '</metadata><manifest>'
      '<item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>'
      '<item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/>'
      '<item id="p1" href="text/p1.xhtml" media-type="application/xhtml+xml"/>'
      '<item id="p2" href="text/p2.xhtml" media-type="application/xhtml+xml"/>'
      '<item id="im" href="images/a.png" media-type="image/png"/>'
      '</manifest><spine><itemref idref="p1"/><itemref idref="p2"/></spine></package>';
  final nav =
      '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>'
      '<nav epub:type="toc"><ol><li><a href="text/p1.xhtml">第一辑 山河</a><ol>'
      '<li><a href="text/p1.xhtml#c1">第1章 春山</a></li>'
      '<li><a href="text/p2.xhtml#c2">第2章 秋水</a></li>'
      '</ol></li></ol></nav></body></html>';
  final p1 =
      '<html xmlns="http://www.w3.org/1999/xhtml"><body><h1 id="c1">第1章 春山</h1>'
      '<p>春山如笑，第一行<br/>第二行紧接。</p><p><img src="../images/a.png" alt="春山插图"/></p><p>图注说明。</p></body></html>';
  final p2 =
      '<html xmlns="http://www.w3.org/1999/xhtml"><body><h1 id="c2">第2章 秋水</h1><p>秋水共长天一色。</p></body></html>';
  List<int> u(String s) => utf8.encode(s);
  return _buildStoreZip(<(String, List<int>)>[
    ('mimetype', u('application/epub+zip')),
    ('META-INF/container.xml', u(container)),
    ('OEBPS/package.opf', u(opf)),
    ('OEBPS/nav.xhtml', u(nav)),
    ('OEBPS/text/p1.xhtml', u(p1)),
    ('OEBPS/text/p2.xhtml', u(p2)),
    ('OEBPS/images/cover.png', _pngBytes),
    ('OEBPS/images/a.png', _pngBytes),
  ]);
}

/// 按中央目录读取 zip 内条目（支持 STORE 与 DEFLATE），用于核验真实引擎导出包内部结构。
Map<String, String> _readZipTextEntries(List<int> bytes) {
  final data = Uint8List.fromList(bytes);
  final view = ByteData.sublistView(data);
  var eocd = -1;
  for (var i = data.length - 22; i >= 0; i--) {
    if (view.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw StateError('未找到 zip 中央目录');
  final count = view.getUint16(eocd + 10, Endian.little);
  var pos = view.getUint32(eocd + 16, Endian.little);
  final result = <String, String>{};
  for (var n = 0; n < count; n++) {
    final method = view.getUint16(pos + 10, Endian.little);
    final compressedSize = view.getUint32(pos + 20, Endian.little);
    final nameLen = view.getUint16(pos + 28, Endian.little);
    final extraLen = view.getUint16(pos + 30, Endian.little);
    final commentLen = view.getUint16(pos + 32, Endian.little);
    final localOffset = view.getUint32(pos + 42, Endian.little);
    final name = utf8.decode(data.sublist(pos + 46, pos + 46 + nameLen));
    final lNameLen = view.getUint16(localOffset + 26, Endian.little);
    final lExtraLen = view.getUint16(localOffset + 28, Endian.little);
    final dataStart = localOffset + 30 + lNameLen + lExtraLen;
    final raw = data.sublist(dataStart, dataStart + compressedSize);
    if (method == 0 || method == 8) {
      final plain = method == 0 ? raw : ZLibCodec(raw: true).decode(raw);
      result[name] = utf8.decode(plain, allowMalformed: true);
    }
    pos += 46 + nameLen + extraLen + commentLen;
  }
  return result;
}

Uint8List _batch2Epub() {
  final container =
      '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">'
      '<rootfiles><rootfile full-path="OEBPS/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>';
  final opf =
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
      '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>桥接富样式样书</dc:title><dc:language>zh-CN</dc:language></metadata>'
      '<manifest>'
      '<item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>'
      '<item id="css" href="styles/a.css" media-type="text/css"/>'
      '<item id="p1" href="text/a.xhtml" media-type="application/xhtml+xml"/>'
      '<item id="p2" href="text/b.xhtml" media-type="application/xhtml+xml"/>'
      '</manifest><spine><itemref idref="p1"/><itemref idref="p2"/></spine></package>';
  final nav =
      '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>'
      '<nav epub:type="toc"><ol><li><a href="text/a.xhtml#h1">第一章 山</a></li><li><a href="text/b.xhtml#h2">第二章 水</a></li></ol></nav>'
      '</body></html>';
  final css =
      '@import "https://css.invalid/x.css"; .lead { color: #234; } .bg { background: url(https://css.invalid/b.png); }';
  final p1 =
      '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>'
      '<h1 id="h1">第一章 山</h1>'
      '<p class="lead">前言<strong>粗体内容</strong>与<em>斜体内容</em>。</p>'
      '<p style="text-align:center">居中句子</p>'
      '<blockquote><p>引用甲</p><p>引用乙</p></blockquote>'
      '<ul><li>列表甲</li><li>列表乙</li></ul>'
      '<table><tr><td>甲列</td><td>乙列</td></tr></table>'
      '<p>查看<a href="b.xhtml#target">第二章目标</a>及脚注<a href="#fn-a" epub:type="noteref">注</a>。</p>'
      '<aside epub:type="footnote" id="fn-a"><p>脚注正文内容</p></aside>'
      '</body></html>';
  final p2 =
      '<html xmlns="http://www.w3.org/1999/xhtml"><body>'
      '<h2 id="h2">第二章 水</h2><p id="target">第二章目标段落正文。</p>'
      '</body></html>';
  List<int> u(String s) => utf8.encode(s);
  return _buildStoreZip(<(String, List<int>)>[
    ('mimetype', u('application/epub+zip')),
    ('META-INF/container.xml', u(container)),
    ('OEBPS/package.opf', u(opf)),
    ('OEBPS/styles/a.css', u(css)),
    ('OEBPS/nav.xhtml', u(nav)),
    ('OEBPS/text/a.xhtml', u(p1)),
    ('OEBPS/text/b.xhtml', u(p2)),
  ]);
}

api.LayoutPlan _layout({
  bool mergeLines = false,
  bool preserveSourceCss = false,
}) => api.LayoutPlan(
  fontSizePercent: 0,
  lineHeightPercent: 0,
  pageMarginTenths: 0,
  firstLineIndentTenths: 0,
  fontName: '',
  fontBytes: Uint8List(0),
  fontExtension: '',
  tocPage: false,
  customCss: '',
  readerLayout: 'no-indent',
  mergeLines: mergeLines,
  refreshIdentifier: false,
  preserveSourceCss: preserveSourceCss,
);

Future<void> _tapText(WidgetTester tester, String text) async {
  await _tapFinder(tester, find.text(text));
}

Future<void> _tapFinder(WidgetTester tester, Finder finder) async {
  await tester.pump();
  expect(finder.evaluate(), isNotEmpty, reason: '未找到待点击控件: $finder');
  final target = finder.last;
  if (find
      .ancestor(of: target, matching: find.byType(Scrollable))
      .evaluate()
      .isNotEmpty) {
    await tester.ensureVisible(target);
  }
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tap(target);
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  final engineDllPath = Platform.environment['JINGSHUGE_ENGINE_DLL'];

  test(
    'desktop FFI imports rich EPUB, inherits cover/metadata and round-trips images',
    () async {
      await RustLib.init(externalLibrary: ExternalLibrary.open(engineDllPath!));
      addTearDown(RustLib.dispose);
      final dir = await Directory.systemTemp.createTemp('jingshuge-epub-ffi-');
      addTearDown(() => dir.delete(recursive: true));
      final source = File('${dir.path}/合成桌面样书.epub');
      await source.writeAsBytes(_syntheticEpub());

      final workspace = await api.analyzeTxtBook(path: source.path);
      expect(workspace.sourceFormat, 'epub');
      expect(workspace.suggestedTitle, '合成桌面样书');
      expect(workspace.suggestedAuthor, '桌面作者');
      expect(workspace.metadata.translator, '桌面译者');
      expect(workspace.metadata.publisher, '桌面出版社');
      expect(workspace.metadata.isbn, '9787115428028');
      expect(workspace.metadata.subjects, <String>['桌面主题']);
      expect(workspace.coverBytes, _pngBytes);

      final inspection = await inspectBookWithRust(source.path);
      expect(inspection.isEpubSource, isTrue);
      expect(inspection.suggestedPublisher, '桌面出版社');
      expect(inspection.sourceCoverBytes, _pngBytes);
      expect(inspection.outline!.chapterCount, 2);

      final outEpub = '${dir.path}/导出桌面.epub';
      await api.createExportTask().run(
        path: source.path,
        fingerprint: workspace.fingerprint,
        output: outEpub,
        title: '导出桌面',
        allowlist: const <String>[],
        edits: const <api.ReviewEdit>[],
        manualEdits: const <api.ReviewEdit>[],
        joins: const <int>[],
        plan: api.DesktopPlan(
          keepLines: const <int>[],
          author: '',
          coverPng: Uint8List(0),
          volumeStarts: const <api.VolumeStart>[],
          metadata: const api.BookMetadata(
            translator: '',
            publisher: '',
            isbn: '',
            language: '',
            subjects: <String>[],
            description: '',
          ),
          layout: _layout(),
        ),
      );

      final exported = await api.analyzeTxtBook(path: outEpub);
      expect(exported.coverBytes, _pngBytes, reason: '未自选封面时导出应完整继承源封面字节');
      expect(exported.metadata.publisher, '桌面出版社');
      expect(exported.metadata.translator, '桌面译者');
      final range = await api.previewLargeLines(
        path: outEpub,
        fingerprint: exported.fingerprint,
        startLine: 1,
        count: 50,
      );
      final joined = range.lines.join('\n');
      expect(joined.contains('春山如笑，第一行\u{2028}第二行紧接。'), isTrue);
      expect(joined.contains('[插图]\n图注说明。'), isTrue);

      final outTxt = '${dir.path}/导出桌面.txt';
      await api.createExportTask().run(
        path: source.path,
        fingerprint: workspace.fingerprint,
        output: outTxt,
        title: '导出桌面TXT',
        allowlist: const <String>[],
        edits: const <api.ReviewEdit>[],
        manualEdits: const <api.ReviewEdit>[],
        joins: const <int>[],
      );
      final txt = await File(outTxt).readAsString();
      expect(txt.contains('\u0000'), isFalse);
      expect(txt.contains('[插图]'), isTrue);
    },
    skip: engineDllPath == null
        ? 'Set JINGSHUGE_ENGINE_DLL to the built engine DLL.'
        : false,
  );

  test(
    'desktop FFI round-trips rich structure, links, footnotes and CSS switch',
    () async {
      await RustLib.init(externalLibrary: ExternalLibrary.open(engineDllPath!));
      addTearDown(RustLib.dispose);
      final dir = await Directory.systemTemp.createTemp('jingshuge-epub-b2-');
      addTearDown(() => dir.delete(recursive: true));
      final source = File('${dir.path}/rich2.epub');
      await source.writeAsBytes(_batch2Epub());
      final ws = await api.analyzeTxtBook(path: source.path);
      final srcLines = await api.previewLargeLines(
        path: source.path,
        fingerprint: ws.fingerprint,
        startLine: 1,
        count: 100,
      );

      Future<Map<String, String>> exportAndRead(
        String name,
        bool preserveCss,
      ) async {
        final out = '${dir.path}/$name';
        await api.createExportTask().run(
          path: source.path,
          fingerprint: ws.fingerprint,
          output: out,
          title: name,
          allowlist: const <String>[],
          edits: const <api.ReviewEdit>[],
          manualEdits: const <api.ReviewEdit>[],
          joins: const <int>[],
          plan: api.DesktopPlan(
            keepLines: const <int>[],
            author: '',
            coverPng: Uint8List(0),
            volumeStarts: const <api.VolumeStart>[],
            metadata: const api.BookMetadata(
              translator: '',
              publisher: '',
              isbn: '',
              language: '',
              subjects: <String>[],
              description: '',
            ),
            layout: _layout(preserveSourceCss: preserveCss),
          ),
        );
        return _readZipTextEntries(await File(out).readAsBytes());
      }

      final offEntries = await exportAndRead('off.epub', false);
      final onEntries = await exportAndRead('on.epub', true);
      expect(offEntries['EPUB/style.css']!.contains('.lead'), isFalse);
      expect(onEntries['EPUB/style.css']!.contains('.lead'), isTrue);
      expect(onEntries['EPUB/style.css']!.contains('css.invalid'), isFalse);
      expect(onEntries['EPUB/style.css']!.contains('@import'), isFalse);

      for (final entries in <Map<String, String>>[offEntries, onEntries]) {
        final bodyFiles = entries.keys
            .where((k) => k.startsWith('EPUB/p') && k.endsWith('.xhtml'))
            .toList();
        final allBody = bodyFiles.map((k) => entries[k]).join('\n');
        for (final token in <String>[
          '<strong>',
          '<em>',
          '<table',
          '<blockquote',
          '<ul>',
          'epub:type="footnote"',
          'epub:type="noteref"',
          'text-align:center',
          'href="',
        ]) {
          expect(allBody.contains(token), isTrue, reason: '导出正文缺少 $token');
        }
        // 所有内部链接目标页和锚点存在
        final hrefRe = RegExp(r'<a\b[^>]*href="([^"]+)"');
        for (final k in bodyFiles) {
          final xml = entries[k]!;
          for (final m in hrefRe.allMatches(xml)) {
            final href = m.group(1)!;
            if (href.startsWith('http')) continue;
            final parts = href.split('#');
            final targetFile = parts.first.isEmpty ? k : 'EPUB/${parts.first}';
            expect(
              entries.containsKey(targetFile),
              isTrue,
              reason: '死链文件 $href',
            );
            if (parts.length > 1 && parts[1].isNotEmpty) {
              expect(
                entries[targetFile]!.contains('id="${parts[1]}"'),
                isTrue,
                reason: '死链锚点 $href',
              );
            }
          }
        }
      }
      expect(
        offEntries.entries.any(
          (e) => e.key.startsWith('EPUB/p') && e.value.contains('class="lead"'),
        ),
        isFalse,
      );
      expect(
        onEntries.entries.any(
          (e) => e.key.startsWith('EPUB/p') && e.value.contains('class="lead"'),
        ),
        isTrue,
      );

      final reimport = await api.analyzeTxtBook(path: '${dir.path}/on.epub');
      final backLines = await api.previewLargeLines(
        path: '${dir.path}/on.epub',
        fingerprint: reimport.fingerprint,
        startLine: 1,
        count: 100,
      );
      expect(backLines.lines.join('\n'), srcLines.lines.join('\n'));
    },
    skip: engineDllPath == null
        ? 'Set JINGSHUGE_ENGINE_DLL to the built engine DLL.'
        : false,
  );

  final epubInspection = BookInspection(
    encoding: 'EPUB 文本提取',
    sourceFormat: 'epub',
    inputBytes: 2048,
    characterCount: 120,
    lineCount: 10,
    strictCandidateCount: 2,
    looseOnlyCandidateCount: 0,
    previewTruncated: false,
    candidates: const <HeadingCandidatePreview>[],
    fingerprint: 'epub-fp',
    suggestedTitle: '合成桌面样书',
    suggestedAuthor: '桌面作者',
    suggestedTranslator: '桌面译者',
    suggestedPublisher: '桌面出版社',
    suggestedIsbn: '9787115428028',
    suggestedLanguage: 'zh-CN',
    suggestedSubjects: const <String>['桌面主题'],
    suggestedDescription: '桌面简介内容。',
    sourceCoverBytes: _pngBytes,
  );

  testWidgets(
    'simple mode keeps source EPUB cover by default and mergeLines=false for EPUB only',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final plans = <DesktopExportPlan?>[];
      Future<api.ExportReceipt> write({
        required String path,
        required String fingerprint,
        required String output,
        required String title,
        required List<String> allowlist,
        required List<api.ReviewEdit> edits,
        required List<api.ReviewEdit> manualEdits,
        required List<int> joins,
        DesktopExportPlan? plan,
      }) async {
        plans.add(plan);
        return api.ExportReceipt(
          outputBytes: 100,
          applied: 0,
          volumes: 1,
          chapters: 2,
          sourceHash: fingerprint,
          outputHash: 'hash',
        );
      }

      var currentInspection = epubInspection;
      var currentBook = XFile(r'C:\合成\桌面样书.epub');
      var generation = 0;

      Widget host() => StatefulBuilder(
        builder: (context, setState) => SimpleModeWorkspace(
          key: ValueKey('simple-epoch-$generation'),
          book: currentBook,
          state: BookInspectionState.ready(currentInspection),
          dragging: false,
          choosing: false,
          preferences: const DesktopPreferences(
            outputDirectory: r'C:\合成输出',
            defaultFormat: 'epub',
            readerProfile: ReaderProfile.duokan,
          ),
          store: null,
          write: write,
          onChoose: () {},
          onSwitchToDetailed: () {},
          onHome: () {},
          onDraftChanged: (title, author, format) {},
          onPreferencesChanged: (_) {},
          onExported: (_, _) {},
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: Scaffold(body: host()),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('沿用原书封面'), findsOneWidget);
      await _tapText(tester, '导出 EPUB');
      expect(plans, hasLength(1));
      expect(plans.single!.coverPng, isEmpty, reason: '未自选封面时不应用模板封面顶掉原书封面');
      expect(
        plans.single!.layout!.mergeLines,
        isFalse,
        reason: 'EPUB 在简单模式默认不跨段合并',
      );
      expect(plans.single!.metadata!.language, 'zh-CN');
      expect(plans.single!.author, '桌面作者');

      // 导出成功页切回编辑后，显式点选模板样式才改用生成封面。
      generation++;
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: Scaffold(body: host()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));
      await _tapText(tester, '青绿山水');
      await _tapText(tester, '导出 EPUB');
      expect(plans, hasLength(2));
      expect(plans.last!.coverPng, isNotEmpty, reason: '显式选择模板后仍生成模板封面');
    },
  );

  testWidgets('simple mode keeps TXT mergeLines profile behavior untouched', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DesktopExportPlan? captured;
    Future<api.ExportReceipt> write({
      required String path,
      required String fingerprint,
      required String output,
      required String title,
      required List<String> allowlist,
      required List<api.ReviewEdit> edits,
      required List<api.ReviewEdit> manualEdits,
      required List<int> joins,
      DesktopExportPlan? plan,
    }) async {
      captured = plan;
      return api.ExportReceipt(
        outputBytes: 10,
        applied: 0,
        volumes: 1,
        chapters: 1,
        sourceHash: fingerprint,
        outputHash: 'hash',
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: SimpleModeWorkspace(
            book: XFile(r'C:\合成\纯文本.txt'),
            state: const BookInspectionState.ready(
              BookInspection(
                encoding: 'UTF-8',
                sourceFormat: 'txt',
                inputBytes: 100,
                characterCount: 50,
                lineCount: 5,
                strictCandidateCount: 1,
                looseOnlyCandidateCount: 0,
                previewTruncated: false,
                candidates: <HeadingCandidatePreview>[],
                fingerprint: 'txt-fp',
              ),
            ),
            dragging: false,
            choosing: false,
            preferences: const DesktopPreferences(
              outputDirectory: r'C:\合成输出',
              defaultFormat: 'epub',
              readerProfile: ReaderProfile.duokan,
            ),
            store: null,
            write: write,
            onChoose: () {},
            onSwitchToDetailed: () {},
            onHome: () {},
            onDraftChanged: (title, author, format) {},
            onPreferencesChanged: (_) {},
            onExported: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tapText(tester, '导出 EPUB');
    expect(captured, isNotNull);
    expect(captured!.layout!.mergeLines, isTrue, reason: 'TXT 仍尊重用户目标阅读器配置');
  });

  testWidgets(
    'detailed flow prefills EPUB bibliographic fields and shows source cover preview',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      DesktopExportPlan? lastPlan;
      Future<api.ReviewPage> load({
        required String path,
        required String fingerprint,
        required List<String> allowlist,
        required int offset,
      }) async => api.ReviewPage(
        total: 0,
        offset: offset,
        rows: const <api.ReviewRow>[],
      );
      Future<api.ExportReceipt> write({
        required String path,
        required String fingerprint,
        required String output,
        required String title,
        required List<String> allowlist,
        required List<api.ReviewEdit> edits,
        required List<api.ReviewEdit> manualEdits,
        required List<int> joins,
        DesktopExportPlan? plan,
      }) async {
        lastPlan = plan;
        return api.ExportReceipt(
          outputBytes: 10,
          applied: 0,
          volumes: 1,
          chapters: 2,
          sourceHash: fingerprint,
          outputHash: 'hash',
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: Scaffold(
            body: ReviewFlow(
              path: r'C:\合成\桌面样书.epub',
              fingerprint: 'epub-fp',
              inspection: epubInspection,
              initialTitle: epubInspection.suggestedTitle,
              initialAuthor: epubInspection.suggestedAuthor,
              initialTabIndex: 1,
              preferences: const DesktopPreferences(
                outputDirectory: r'C:\合成输出',
              ),
              load: load,
              write: write,
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      final texts = <String>{
        for (final e in find.byType(TextField).evaluate())
          (e.widget as TextField).controller?.text ?? '',
        for (final e in find.byType(TextFormField).evaluate())
          (e.widget as TextFormField).controller?.text ??
              (e.widget as TextFormField).initialValue ??
              '',
      };
      expect(
        texts,
        containsAll(<String>[
          '桌面译者',
          '桌面出版社',
          '9787115428028',
          'zh-CN',
          '桌面主题',
          '桌面简介内容。',
        ]),
      );
      expect(
        find.byKey(const ValueKey('source-cover-preview')),
        findsOneWidget,
      );

      await _tapText(tester, '导出');
      await _tapText(tester, '开始导出');
      expect(lastPlan, isNotNull);
      expect(
        lastPlan!.coverPng,
        isEmpty,
        reason: '用户未自选封面时 plan 不带封面，由引擎继承原书封面',
      );
      expect(lastPlan!.metadata!.publisher, '桌面出版社');
      expect(lastPlan!.metadata!.translator, '桌面译者');
      expect(lastPlan!.metadata!.subjects, <String>['桌面主题']);
      expect(lastPlan!.layout!.mergeLines, isFalse);
    },
  );
}
