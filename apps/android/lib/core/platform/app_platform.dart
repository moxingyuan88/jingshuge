import 'dart:io';

import 'android_platform.dart';

/// Host capabilities required by the shared framework core.
///
/// Feature code depends only on this interface; other platforms can be added by
/// implementing it and extending [currentAppPlatform].
abstract interface class AppPlatform {
  /// Stable identifier such as `android`.
  String get id;

  /// Library path or file name passed to `ExternalLibrary.open`.
  String engineLibraryLocation();

  /// Writable app-private directory for settings, cache and session data.
  Future<Directory?> dataDirectory();

  /// Copies an EPUB to an Android document destination and opens the app chooser.
  Future<bool> saveAndOpenEpub({
    required String sourcePath,
    required String suggestedName,
  });

  /// Opens an http / https link (release page, license, repository) in the browser.
  Future<bool> openUrl(String url);
}

AppPlatform currentAppPlatform() => const AndroidPlatform();
