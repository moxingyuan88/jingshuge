import 'dart:ui' show DisplayFeature, DisplayFeatureType;

import 'package:material_ui/material_ui.dart';

/// 单栏内容的最大宽度，避免平板横屏时卡片被拉得过宽。
const double maxColumnWidth = 760;

/// 达到该宽度且已载入书稿时改用双栏。
const double twoPaneMinWidth = 840;

/// 双栏之间的空隙。
const double paneGap = 32;

/// 一栏内容的最小可用宽度，低于它就退回单栏。
const double paneMinWidth = 280;

/// 一栏内容的水平范围，坐标以窗口左边为 0。
class HomePane {
  const HomePane({required this.left, required this.width});

  final double left;
  final double width;
}

/// 主页的横排布局方案。
class HomeLayoutPlan {
  const HomeLayoutPlan._({
    required this.primary,
    this.secondary,
  });

  /// 单栏时就是主栏；双栏时是左栏。
  final HomePane primary;

  /// 双栏时的右栏，单栏为 null。
  final HomePane? secondary;

  bool get isTwoPane => secondary != null;
}

/// 计算主页可用的内容栏位置。
///
/// 规则：横屏、平板和展开的折叠屏优先双栏；有竖直铰链或折痕时按它分栏，
/// 避免内容压在铰链上；栏太窄或还没载入书稿时退回单栏并限制最大宽度。
HomeLayoutPlan planHomeLayout({
  required Size size,
  required EdgeInsets safeInsets,
  required List<DisplayFeature> features,
  required bool hasBook,
}) {
  final leftEdge = safeInsets.left;
  final rightEdge = size.width - safeInsets.right;
  final available = rightEdge - leftEdge;
  if (available <= 0) {
    return const HomeLayoutPlan._(primary: HomePane(left: 0, width: 0));
  }
  final margin = available >= 720 ? 24.0 : 16.0;
  final separator = _verticalSeparator(features, leftEdge, rightEdge);

  if (separator != null) {
    final leftWidth = separator.left - leftEdge - margin * 2;
    final rightWidth = rightEdge - separator.right - margin * 2;
    if (hasBook &&
        leftWidth >= paneMinWidth &&
        rightWidth >= paneMinWidth) {
      return HomeLayoutPlan._(
        primary: HomePane(left: leftEdge + margin, width: leftWidth),
        secondary: HomePane(
          left: separator.right + margin,
          width: rightWidth,
        ),
      );
    }
    final wideLeft = leftWidth >= rightWidth;
    final paneWidth = wideLeft ? leftWidth : rightWidth;
    final paneLeft = wideLeft ? leftEdge + margin : separator.right + margin;
    return HomeLayoutPlan._(
      primary: HomePane(
        left: paneLeft,
        width: paneWidth.clamp(0.0, maxColumnWidth),
      ),
    );
  }

  if (hasBook && available >= twoPaneMinWidth) {
    final width = (available - margin * 2 - paneGap) / 2;
    return HomeLayoutPlan._(
      primary: HomePane(left: leftEdge + margin, width: width),
      secondary: HomePane(
        left: rightEdge - margin - width,
        width: width,
      ),
    );
  }

  final width = (available - margin * 2).clamp(0.0, maxColumnWidth);
  return HomeLayoutPlan._(
    primary: HomePane(
      left: leftEdge + (available - width) / 2,
      width: width,
    ),
  );
}

Rect? _verticalSeparator(
  List<DisplayFeature> features,
  double leftEdge,
  double rightEdge,
) {
  for (final feature in features) {
    // 相机挖孔也会作为展示特性上报，它不是铰链，不能用来分栏。
    if (feature.type != DisplayFeatureType.hinge &&
        feature.type != DisplayFeatureType.fold) {
      continue;
    }
    final bounds = feature.bounds;
    if (bounds.width >= bounds.height) continue;
    if (bounds.left <= leftEdge || bounds.right >= rightEdge) continue;
    return bounds;
  }
  return null;
}
