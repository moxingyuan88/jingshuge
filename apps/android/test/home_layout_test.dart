import 'dart:ui';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/features/home/home_layout.dart';

DisplayFeature hinge(Rect bounds) => DisplayFeature(
  bounds: bounds,
  type: DisplayFeatureType.hinge,
  state: DisplayFeatureState.postureFlat,
);

void main() {
  test('手机竖屏保持单栏并留出左右边距', () {
    final plan = planHomeLayout(
      size: const Size(400, 800),
      safeInsets: EdgeInsets.zero,
      features: const [],
      hasBook: true,
    );
    expect(plan.isTwoPane, isFalse);
    expect(plan.primary.left, 16);
    expect(plan.primary.width, 368);
  });

  test('平板横屏在载入书稿后改为双栏', () {
    final plan = planHomeLayout(
      size: const Size(1280, 800),
      safeInsets: EdgeInsets.zero,
      features: const [],
      hasBook: true,
    );
    expect(plan.isTwoPane, isTrue);
    expect(plan.primary.left, 24);
    expect(plan.primary.width, 600);
    expect(plan.secondary!.left, 656);
    expect(plan.secondary!.width, 600);
  });

  test('平板未载入书稿时仍是限宽单栏', () {
    final plan = planHomeLayout(
      size: const Size(1280, 800),
      safeInsets: EdgeInsets.zero,
      features: const [],
      hasBook: false,
    );
    expect(plan.isTwoPane, isFalse);
    expect(plan.primary.width, maxColumnWidth);
    expect(plan.primary.left, (1280 - maxColumnWidth) / 2);
  });

  test('竖直铰链把折叠屏分成两栏并避开铰链', () {
    final plan = planHomeLayout(
      size: const Size(800, 1000),
      safeInsets: EdgeInsets.zero,
      features: [hinge(const Rect.fromLTWH(392, 0, 16, 1000))],
      hasBook: true,
    );
    expect(plan.isTwoPane, isTrue);
    expect(plan.primary.left, 24);
    expect(plan.primary.width, 344);
    expect(plan.secondary!.left, 432);
    expect(plan.secondary!.width, 344);
  });

  test('铰链两侧太窄时退回较宽一侧的单栏', () {
    final plan = planHomeLayout(
      size: const Size(600, 800),
      safeInsets: EdgeInsets.zero,
      features: [hinge(const Rect.fromLTWH(292, 0, 16, 800))],
      hasBook: true,
    );
    expect(plan.isTwoPane, isFalse);
    expect(plan.primary.left, 16);
    expect(plan.primary.width, 260);
  });

  test('相机挖孔不算铰链，不会把竖屏单栏挤窄', () {
    final plan = planHomeLayout(
      size: const Size(400, 800),
      safeInsets: EdgeInsets.zero,
      features: const [
        DisplayFeature(
          bounds: Rect.fromLTWH(180, 0, 40, 60),
          type: DisplayFeatureType.cutout,
          state: DisplayFeatureState.unknown,
        ),
      ],
      hasBook: true,
    );
    expect(plan.isTwoPane, isFalse);
    expect(plan.primary.left, 16);
    expect(plan.primary.width, 368);
  });

  test('横屏安全区会同时缩小两侧可用宽度', () {
    final plan = planHomeLayout(
      size: const Size(1280, 800),
      safeInsets: const EdgeInsets.only(left: 40, right: 40),
      features: const [],
      hasBook: true,
    );
    expect(plan.isTwoPane, isTrue);
    expect(plan.primary.left, 64);
    expect(plan.secondary!.left + plan.secondary!.width, 1216);
  });
}
