import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/book_arrival.dart';
import 'package:jingshuge_cover_art/import_art.dart';
import 'package:jingshuge_cover_art/interface_art.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final scene = find.byKey(const ValueKey('book-arrival'));
  testWidgets(
    'only accepted files play, wait for a result, stop on failure or reduced motion',
    (tester) async {
      Future<void> show(
        int id, {
        bool loading = false,
        bool done = false,
        bool reduce = false,
      }) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: BookArrival(
              request: id,
              reading: loading,
              ready: done,
              style: AppThemeStyle.jade,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await show(0, done: true);
      await show(0, loading: true);
      expect(scene, findsNothing);
      await show(1, loading: true);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      ImportArt art() =>
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is ImportArt,
                    ),
                  )
                  .painter!
              as ImportArt;
      expect(art().gather, 1);
      expect(art().finish, 0);
      await show(1, done: true);
      await tester.pump(const Duration(milliseconds: 220));
      expect(art().finish, inExclusiveRange(0, 1));
      await tester.tap(scene);
      await tester.pump(const Duration(milliseconds: 120));
      expect(scene, findsOneWidget);
      await tester.pumpAndSettle();
      expect(scene, findsNothing);
      await show(2, loading: true);
      await tester.pump(const Duration(milliseconds: 200));
      await show(2);
      expect(scene, findsNothing);
      await show(3, done: true, reduce: true);
      expect(scene, findsNothing);
      await show(4, done: true);
      await tester.pump(const Duration(milliseconds: 300));
      await show(5, loading: true);
      expect(art().gather, 0);
      await show(5, loading: true, reduce: true);
      expect(scene, findsNothing);
      await tester.pumpAndSettle();
    },
  );

  final out = Platform.environment['JINGSHUGE_ARRIVAL_FRAMES'];
  testWidgets('capture ink spreading from an off-centre point', (tester) async {
    await (FontLoader(
      '净书阁楷体',
    )..addFont(rootBundle.load('assets/fonts/kaiti.ttf'))).load();
    final style = AppThemeStyle.fromKey(
      Platform.environment['JINGSHUGE_ART_STYLE'],
      fallback: AppThemeStyle.jade,
    );
    final key = GlobalKey();
    tester.view.physicalSize = const Size(720, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> render(int request) => tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(scaffoldBackgroundColor: style.paperLight),
          home: BookArrival(
            request: request,
            reading: false,
            ready: true,
            style: style,
            origin: const Offset(155, 385),
            child: ColoredBox(color: style.paperLight),
          ),
        ),
      ),
    );
    await render(0);
    await render(1);
    for (var i = 0; i < 116; i++) {
      await tester.pump(Duration(milliseconds: i == 0 ? 0 : 40));
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$i.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
    await tester.pumpAndSettle();
  }, skip: out == null);
}
