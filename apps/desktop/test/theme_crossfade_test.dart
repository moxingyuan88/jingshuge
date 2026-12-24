import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/theme_crossfade.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'theme crossfade overlays old pixels and keeps new theme coherent',
    (tester) async {
      final mode = ValueNotifier<ThemeMode>(ThemeMode.light);
      addTearDown(mode.dispose);
      final bodyKey = GlobalKey();
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (context, currentMode, _) => ThemeCrossfade(
            themeMode: currentMode,
            builder: (context, brightness) => MaterialApp(
              theme: ThemeData(
                brightness: Brightness.light,
                scaffoldBackgroundColor: const Color(0xFFFFFFFF),
                inputDecorationTheme: const InputDecorationTheme(
                  fillColor: Color(0xFFEEEEEE),
                ),
              ),
              darkTheme: ThemeData(
                brightness: Brightness.dark,
                scaffoldBackgroundColor: const Color(0xFF101010),
                inputDecorationTheme: const InputDecorationTheme(
                  fillColor: Color(0xFF222222),
                ),
              ),
              themeMode: brightness == Brightness.dark
                  ? ThemeMode.dark
                  : ThemeMode.light,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: Center(
                  child: TextField(
                    key: bodyKey,
                    decoration: const InputDecoration(labelText: '书稿标题'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Color inputFill() =>
          Theme.of(tester.element(find.byKey(bodyKey)))
              .inputDecorationTheme
              .fillColor!;
      expect(inputFill(), const Color(0xFFEEEEEE));

      // Switch light -> dark.
      mode.value = ThemeMode.dark;

      // Give the post-frame snapshot callback and toImage future time to land.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      // Underneath is already the coherent dark theme (input fill is exact dark,
      // not lerped against a bright text color).
      expect(inputFill(), const Color(0xFF222222));
      expect(
        Theme.of(tester.element(find.byKey(bodyKey))).brightness,
        Brightness.dark,
      );

      // Old light screenshot is fading out on top with partial opacity.
      final overlayOpacities = tester
          .widgetList<Opacity>(
            find.ancestor(
              of: find.byType(RawImage),
              matching: find.byType(Opacity),
            ),
          )
          .map((w) => w.opacity)
          .where((v) => v > 0 && v < 1);
      expect(overlayOpacities, isNotEmpty);
      // Overlay ignores pointers so clicks pass through to live fields.
      expect(
        find.ancestor(
          of: find.byType(RawImage),
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );

      // Reversing mid-fade back to light must settle cleanly without stuck bitmap.
      mode.value = ThemeMode.light;
      await tester.pumpAndSettle();
      expect(inputFill(), const Color(0xFFEEEEEE));
      expect(find.byType(RawImage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
