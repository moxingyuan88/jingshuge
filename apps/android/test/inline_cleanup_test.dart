import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

class ContextEngine extends FakeEngine {
  ContextEngine()
    : super(
        reviewRows: const [
          CleanupSuggestion(
            line: 4,
            reason: '段尾推广水印',
            original: '风吹过河岸，叶子落在桥头。请记住本站地址：www.example.com',
            replacement: '风吹过河岸，叶子落在桥头。',
            deleteLine: false,
          ),
          CleanupSuggestion(
            line: 8,
            reason: '独立分隔线',
            original: '-----',
            replacement: '',
            deleteLine: true,
          ),
        ],
      );
  bool failContext = true;
  final requests = <int>[];
  @override
  Future<List<String>> readSourceLines(
    BookProbeResult book,
    int start,
    int count,
  ) async {
    requests.add(start);
    if (failContext) throw StateError('temporary context failure');
    return [for (var i = 0; i < count; i++) '第 ${start + i} 行合成上下文：山路通向河边的小桥。'];
  }
}

void main() {
  for (final width in [390.0, 320.0]) {
    testWidgets(
      'inline cleanup has context, no nested route, and fits width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final shots = Platform.environment['JSG_INLINE_SHOTS'];
        if (shots != null && width == 390) {
          await (FontLoader(
            'JingShuGeRound',
          )..addFont(rootBundle.load('assets/fonts/yuanti.ttf'))).load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        }
        final paint = GlobalKey();
        final engine = ContextEngine();
        await tester.pumpWidget(
          RepaintBoundary(
            key: paint,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildAppTheme(Brightness.light, style: AppThemeStyle.jade),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(width == 320 ? 1.25 : 1),
                ),
                child: child!,
              ),
              home: HomePage(
                platform: FakePlatform(),
                engine: engine,
                pickBook: () async =>
                    XFile('cache/synthetic.txt', name: '合成预览.txt'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('选择书稿'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<PageView>(find.byKey(const ValueKey('home-pages')))
              .controller!
              .page,
          0,
        );
        await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('cleanup-inline-review')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('module-structure-check')),
          findsNothing,
        );
        expect(find.text('查看完整复核'), findsNothing);
        expect(find.byKey(const ValueKey('review-page')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('cleanup-category-全部')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('上下文读取失败，点击重试'));
        await tester.pumpAndSettle();
        engine.failContext = false;
        await tester.tap(find.text('上下文读取失败，点击重试'));
        await tester.pumpAndSettle();
        expect(find.text('前文'), findsOneWidget);
        expect(find.text('后文'), findsOneWidget);
        expect(find.textContaining('第 2 行合成上下文'), findsOneWidget);
        expect(find.textContaining('第 6 行合成上下文'), findsOneWidget);
        expect(engine.requests, [1, 1, 5]);
        if (shots != null && width == 390) {
          await tester.ensureVisible(
            find.byKey(const ValueKey('module-cleanup-review')),
          );
          await tester.pumpAndSettle();
          final box =
              paint.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await box.toImage();
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$shots/inline-cleanup-top.png')
                .writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-keep-original')),
        );
        await tester.pumpAndSettle();
        if (shots != null && width == 390) {
          final box =
              paint.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await box.toImage();
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$shots/inline-cleanup-context.png')
                .writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.tap(find.byKey(const ValueKey('review-keep-original')));
        await tester.pumpAndSettle();
        expect(find.text('1 / 2'), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('下一个问题'));
        await tester.tap(find.byTooltip('下一个问题'));
        await tester.pumpAndSettle();
        expect(find.text('2 / 2'), findsOneWidget);
        expect(find.byKey(const ValueKey('review-page')), findsNothing);
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-accept-cleanup')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('review-accept-cleanup')));
        await tester.pumpAndSettle();
        expect(find.text('本轮复核完成，可继续整理'), findsOneWidget);
        expect(
          tester
              .widget<PageView>(find.byKey(const ValueKey('home-pages')))
              .controller!
              .page,
          1,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
