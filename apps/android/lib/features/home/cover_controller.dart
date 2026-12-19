import 'package:flutter/foundation.dart';

import '../../core/engine/cover_image.dart';
import '../../core/engine/cover_template.dart';

/// Owns cover selection: either a picked image or a rendered template.
class CoverController extends ChangeNotifier {
  CoverController({
    CoverPicker? picker,
    CoverTemplateRenderer? templateRenderer,
  }) : _picker = picker ?? pickCoverImage,
       _renderTemplate = templateRenderer ?? renderTemplateCover;

  final CoverPicker _picker;
  final CoverTemplateRenderer _renderTemplate;

  CoverImage? cover;
  CoverTemplate template = const CoverTemplate();
  bool picking = false;
  bool generating = false;
  String? error;

  Future<void> pick() async {
    if (picking) return;
    picking = true;
    error = null;
    notifyListeners();
    try {
      final picked = await _picker();
      if (picked != null) cover = picked;
    } on CoverPickFailure catch (failure) {
      error = failure.message;
    } on Object catch (failure) {
      debugPrint('Android cover pick failed: $failure');
      error = '封面选择失败，请重试。';
    } finally {
      picking = false;
      notifyListeners();
    }
  }

  void selectTemplate(CoverTemplate value) {
    template = value;
    error = null;
    notifyListeners();
  }

  Future<void> generateFromTemplate({
    required String title,
    required String author,
  }) async {
    if (generating) return;
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      error = '请先填写书名，再生成模板封面。';
      notifyListeners();
      return;
    }
    generating = true;
    error = null;
    notifyListeners();
    try {
      final bytes = await _renderTemplate(
        title: cleanTitle,
        author: author.trim(),
        styleKey: template.styleKey,
        paletteKey: template.paletteKey,
      );
      cover = CoverImage(
        name: '$cleanTitle-封面.png',
        bytes: bytes,
        width: 900,
        height: 1200,
      );
    } on CoverPickFailure catch (failure) {
      error = failure.message;
    } on Object catch (failure) {
      debugPrint('Android template cover failed: $failure');
      error = '封面生成失败，请重试。';
    } finally {
      generating = false;
      notifyListeners();
    }
  }

  void clear() {
    cover = null;
    error = null;
    notifyListeners();
  }

  /// Replaces the current cover with one restored from a saved session.
  void adopt(CoverImage? value) {
    cover = value;
    error = null;
    notifyListeners();
  }
}
