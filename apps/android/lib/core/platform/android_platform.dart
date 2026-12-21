import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_platform.dart';

/// Android profile: load the shared Rust library from jniLibs and store app data
/// in the app-private support directory.
class AndroidPlatform implements AppPlatform {
  const AndroidPlatform();

  static const _epubChannel = MethodChannel('com.jingshuge/epub');

  static const String engineLibraryName = 'libjingshuge_engine.so';

  @override
  String get id => 'android';

  @override
  String engineLibraryLocation() => engineLibraryName;

  @override
  Future<Directory?> dataDirectory() => getApplicationSupportDirectory();

  @override
  Future<bool> saveAndOpenBook({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async =>
      await _epubChannel.invokeMethod<bool>('saveAndOpenBook', {
        'sourcePath': sourcePath,
        'suggestedName': suggestedName,
        'mimeType': mimeType,
      }) ??
      false;

  @override
  Future<bool> openUrl(String url) async {
    try {
      return await _epubChannel.invokeMethod<bool>('openUrl', {
            'url': url,
          }) ??
          false;
    } on Object {
      return false;
    }
  }
}
