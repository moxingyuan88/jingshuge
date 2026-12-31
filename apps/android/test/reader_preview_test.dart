import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_android/features/home/widgets/layout_card.dart';
import 'package:jingshuge_android/core/engine/book_layout.dart';
import 'package:jingshuge_cover_art/reader_preview_body.dart';

void main() {
  testWidgets(
    'reader buttons update preview paragraphs and export options together',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      BookLayoutInput? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LayoutCard(
                previewText: '　　第一段。\n第二段！\n段内断\n行内容。',
                onChanged: (value) => selected = value,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReaderPreviewBody>(find.byType(ReaderPreviewBody))
            .paragraphs,
        hasLength(4),
      );
      for (final reader in ['wechat', 'duokan', 'readest']) {
        await tester.ensureVisible(
          find.byKey(ValueKey('layout-reader-$reader')),
        );
        await tester.tap(find.byKey(ValueKey('layout-reader-$reader')));
        await tester.pumpAndSettle();
        final preview = tester.widget<ReaderPreviewBody>(
          find.byType(ReaderPreviewBody),
        );
        expect(preview.paragraphs, ['第一段。', '第二段！', '段内断行内容。']);
        expect(preview.indentEm, 0);
        expect(selected!.mergeLines, isTrue);
        expect(selected!.readerLayout, 'no-indent');
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey('layout-reader-qqreader')),
      );
      await tester.tap(find.byKey(const ValueKey('layout-reader-qqreader')));
      await tester.pumpAndSettle();
      final qqPreview = tester.widget<ReaderPreviewBody>(
        find.byType(ReaderPreviewBody),
      );
      expect(qqPreview.paragraphs, ['第一段。', '第二段！', '段内断行内容。']);
      expect(qqPreview.indentEm, 2);
      expect(selected!.mergeLines, isTrue);
      expect(selected!.readerLayout, 'standard');
      await tester.ensureVisible(
        find.byKey(const ValueKey('layout-reader-generic')),
      );
      await tester.tap(find.byKey(const ValueKey('layout-reader-generic')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReaderPreviewBody>(find.byType(ReaderPreviewBody))
            .paragraphs,
        hasLength(4),
      );
      expect(selected!.mergeLines, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
