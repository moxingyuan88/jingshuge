import 'package:flutter/foundation.dart';

import '../../core/engine/book_probe.dart';
import '../../core/engine/engine_failure.dart';
import '../../core/engine/engine_gateway.dart';
import '../../core/files/book_picker.dart';
import '../../core/platform/app_platform.dart';

/// UI-free state controller for the Android framework home page.
///
/// Host services are injected so tests can run without native libraries or
/// platform plugins.
class HomeController extends ChangeNotifier {
  HomeController({
    required AppPlatform platform,
    EngineGateway? engine,
    BookPicker? pickBook,
  }) : _platform = platform,
       _engine = engine ?? RustEngineGateway(platform),
       _pickBook = pickBook ?? pickBookDraft;

  final AppPlatform _platform;
  final EngineGateway _engine;
  final BookPicker _pickBook;
  bool _disposed = false;

  bool engineReady = false;
  String engineMessage = '正在连接 Rust 引擎…';
  String storageMessage = '正在准备应用数据目录…';
  bool probing = false;
  BookProbeResult? probe;
  String? probeError;

  String get platformId => _platform.id;
  String get engineLibrary => _engine.libraryName;

  Future<void> start() async {
    await Future.wait([_connectEngine(), _prepareStorage()]);
  }

  Future<void> _connectEngine() async {
    try {
      engineMessage = await _engine.connect();
      engineReady = true;
    } on Object catch (error) {
      debugPrint('Android engine connection failed: $error');
      engineReady = false;
      engineMessage = 'Rust 引擎尚未连接，请先同步共享引擎库后重试。';
    }
    _notify();
  }

  Future<void> _prepareStorage() async {
    try {
      final directory = await _platform.dataDirectory();
      storageMessage = directory?.path ?? '未取得应用私有目录。';
    } on Object catch (error) {
      debugPrint('Android storage probe failed: $error');
      storageMessage = '应用私有目录暂不可用。';
    }
    _notify();
  }

  Future<void> pickAndProbe() async {
    if (probing) return;
    probing = true;
    probeError = null;
    _notify();
    try {
      final file = await _pickBook();
      if (file == null) return;
      probe = await _engine.probeBook(name: file.name, path: file.path);
    } on BookProbeFailure catch (error) {
      probe = null;
      probeError = error.message;
    } on EngineFailure catch (error) {
      probe = null;
      probeError = error.message;
    } on Object catch (error) {
      debugPrint('Android book probe failed: $error');
      probe = null;
      probeError = '读取书稿时遇到问题，请稍后重试。';
    } finally {
      probing = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
