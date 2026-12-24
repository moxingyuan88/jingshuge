import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' as gestures;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/mode_switch_slider.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'slider has no grey ink overlay, no tooltip, and crossfades label colors spatially',
    (tester) async {
      await tester.runAsync(() async {
        var simple = true;
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: Brightness.light),
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: StatefulBuilder(
                    builder: (context, setState) => ModeSwitchSlider(
                      simple: simple,
                      onChanged: (value) => setState(() => simple = value),
                      onPositionChanged: (_) {},
                      simpleLabel: '甲甲',
                      detailedLabel: '乙乙',
                      fontSize: 22,
                      width: 200,
                      height: 56,
                      trackColor: const Color(0xFF0000FF),
                      thumbColor: const Color(0xFFFF0000),
                      selectedTextColor: const Color(0xFFFFFFFF),
                      unselectedTextColor: const Color(0xFF00FF00),
                      borderColor: Colors.transparent,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Tooltip), findsNothing);
        expect(find.byType(InkWell), findsNothing);

        Future<ByteData?> sampleStrip() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(boundaryKey),
          );
          final image = await boundary.toImage(pixelRatio: 1);
          try {
            final data = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            return data;
          } finally {
            image.dispose();
          }
        }

        const int width = 800;
        // Hover and press on the slider before sampling so any InkWell
        // highlight/splash overlay would have painted by now.
        final gesture = await tester.createGesture(
          kind: gestures.PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: const Offset(100, 100));
        await tester.pumpAndSettle();
        final sliderCenter = tester.getCenter(find.byType(ModeSwitchSlider));
        await gesture.moveTo(sliderCenter - const Offset(25, 0));
        await tester.pumpAndSettle();
        final down = await tester.startGesture(
          sliderCenter - const Offset(45, 0),
        );
        // Move halfway toward the right option and keep the pointer down.
        await down.moveBy(const Offset(40, 0));
        await tester.pump(const Duration(milliseconds: 30));

        final bytes = await sampleStrip();
        expect(bytes, isNotNull);
        final pixels = bytes!.buffer.asUint8List();

        int redThumb = 0;
        int whiteTextLeft = 0;
        int greenTextLeft = 0;
        int greenTextRight = 0;

        // Sample inside the slider's vertical label band (logical rect).
        final rect = tester.getRect(find.byType(ModeSwitchSlider));
        final top = (rect.top + 12).round();
        final bottom = (rect.bottom - 12).round();
        final left = rect.left.round();
        final mid = rect.center.dx.round();
        final right = rect.right.round();

        for (var y = top; y < bottom; y++) {
          for (var x = left; x < right; x++) {
            final i = (y * width + x) * 4;
            final r = pixels[i];
            final g = pixels[i + 1];
            final b = pixels[i + 2];
            if (r > 235 && g < 35 && b < 35) redThumb++;
            final isLeft = x < mid;
            if (r > 240 && g > 240 && b > 240) {
              if (isLeft) whiteTextLeft++;
            } else if (g > 220 && r < 40 && b < 40) {
              if (isLeft) {
                greenTextLeft++;
              } else {
                greenTextRight++;
              }
            }
          }
        }

        expect(
          redThumb,
          greaterThan(500),
          reason: 'thumb stays pure red with no grey film',
        );
        expect(
          whiteTextLeft,
          greaterThan(20),
          reason: 'part of left label under thumb is white',
        );
        expect(
          greenTextLeft,
          greaterThan(20),
          reason: 'part of left label off thumb stays green',
        );
        expect(
          greenTextRight,
          greaterThan(20),
          reason: 'uncovered right label is green',
        );
        await down.cancel();
        await gesture.removePointer();
      });
    },
  );
}
