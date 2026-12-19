import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'app_platform.dart';

/// Android profile: load the shared Rust library from jniLibs and store app data
/// in the app-private support directory.
class AndroidPlatform implements AppPlatform {
  const AndroidPlatform();

  static const String engineLibraryName = 'libjingshuge_engine.so';

  @override
  String get id => 'android';

  @override
  String engineLibraryLocation() => engineLibraryName;

  @override
  Future<Directory?> dataDirectory() => getApplicationSupportDirectory();
}
