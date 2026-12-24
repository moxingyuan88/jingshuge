import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/features/home/home_page.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  final simple = find.byKey(const ValueKey('android-mode-simple'));
  final detailed = find.byKey(const ValueKey('android-mode-detailed'));
  final thumb = find.byKey(const ValueKey('android-mode-thumb'));

  Future<List<bool>> mount(WidgetTester tester, {bool reduced = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(reduced ? 320 : 390, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final changes = <bool>[];
    final engine = FakeEngine();
    final platform = FakePlatform();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduced,
              textScaler: TextScaler.linear(reduced ? 2 : 1),
            ),
            child: StatefulBuilder(
              builder: (context, update) => HomePage(
                engine: engine,
                platform: platform,
                simpleMode: changes.lastOrNull ?? true,
                onSimpleModeChanged: (value) =>
                    update(() => changes.add(value)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return changes;
  }

  testWidgets(
    'tap slides, slightly overshoots and returns to the selected option',
    (tester) async {
      final changes = await mount(tester);
      final start = tester.getCenter(simple).dx;
      final end = tester.getCenter(detailed).dx;
      expect(tester.getCenter(thumb).dx, start);
      await tester.tap(detailed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getCenter(thumb).dx, inExclusiveRange(start, end));
      await tester.pump(const Duration(milliseconds: 140));
      expect(tester.getCenter(thumb).dx, inExclusiveRange(end, end + 3));
      await tester.pumpAndSettle();
      expect(tester.getCenter(thumb).dx, end);
      expect(changes, [false]);
    },
  );

  testWidgets(
    'drag follows pointer; cancel before threshold restores and cross switches live',
    (tester) async {
      final changes = await mount(tester);
      final origin = tester.getCenter(simple);
      final drag = await tester.startGesture(origin);
      await drag.moveBy(const Offset(22, 0));
      await drag.moveBy(const Offset(13, 0));
      await tester.pump();
      expect(
        tester.getCenter(thumb).dx,
        inExclusiveRange(origin.dx, tester.getCenter(detailed).dx),
      );
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(changes, isEmpty);
      expect(tester.getCenter(thumb), origin);
      final swipe = await tester.startGesture(origin);
      await swipe.moveBy(const Offset(51, 0));
      await tester.pump();
      expect(changes, [false]);
      expect(tester.getCenter(thumb).dx, closeTo(origin.dx + 51, .1));
      await swipe.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(thumb), tester.getCenter(detailed));
      await tester.drag(detailed, const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(changes, [false, true]);
    },
  );

  testWidgets('drag switches before release and long press switches at once', (
    tester,
  ) async {
    final changes = await mount(tester);
    final origin = tester.getCenter(simple);
    final drag = await tester.startGesture(origin);
    await drag.moveBy(const Offset(52, 0));
    await tester.pump();
    // Mode already switched while the finger is still down.
    expect(changes, [false]);
    await drag.moveBy(const Offset(4, 0));
    await drag.up();
    await tester.pumpAndSettle();
    // Releasing after a live switch never emits a duplicate callback.
    expect(changes, [false]);

    final hold = await tester.startGesture(tester.getCenter(simple));
    await tester.pump(const Duration(milliseconds: 700));
    expect(changes, [false, true]);
    await hold.up();
    await tester.pumpAndSettle();
    expect(changes, [false, true]);
    expect(tester.getCenter(thumb), tester.getCenter(simple));
  });

  testWidgets('narrow toolbar aligns at large type and reduced motion snaps', (
    tester,
  ) async {
    await mount(tester, reduced: true);
    final settings = find.byKey(const ValueKey('settings-page'));
    expect(tester.getCenter(settings).dy, tester.getCenter(simple).dy);
    expect(
      (tester.getCenter(simple).dx + tester.getCenter(detailed).dx) / 2,
      160,
    );
    expect(tester.getSize(simple).height, greaterThanOrEqualTo(48));
    await tester.tap(detailed);
    await tester.pump();
    expect(tester.getCenter(thumb), tester.getCenter(detailed));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
