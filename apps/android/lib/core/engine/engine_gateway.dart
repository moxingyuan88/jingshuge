import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../../src/rust/api.dart' as rust_api;
import '../../src/rust/frb_generated.dart';
import '../platform/app_platform.dart';
import 'book_probe.dart';

/// Contract used by features to talk to the shared Rust engine.
abstract interface class EngineGateway {
  /// Engine library name shown in diagnostics.
  String get libraryName;

  /// Loads the native library and verifies the bridge is responsive.
  Future<String> connect();

  /// Parses one manuscript path through the shared API.
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  });
}

/// Default gateway backed by flutter_rust_bridge and the generated shared API.
class RustEngineGateway implements EngineGateway {
  RustEngineGateway(this._platform);

  final AppPlatform _platform;

  @override
  String get libraryName => _platform.engineLibraryLocation();

  @override
  Future<String> connect() async {
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(_platform.engineLibraryLocation()),
    );
    return rust_api.greeting(name: '安卓');
  }

  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) => probeBookFile(name: name, path: path);
}
