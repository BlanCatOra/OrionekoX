import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/dev_gallery/gallery_header.dart';
import 'package:orionekox/features/dev_gallery/state_gallery_page.dart';

void main() {
  for (final (title, page) in [
    ('状态画廊', const OxStateGalleryPage()),
    ('组件画廊', const OxComponentGalleryPage()),
  ]) {
    testWidgets('$title 大字号标题可读，列表和返回仍可操作', (tester) async {
      tester.view.physicalSize = const Size(320, 660);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('打开'),
                onPressed: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => page)),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final header = find.byType(GalleryHeader);
      final label = find.descendant(of: header, matching: find.text(title));
      final back = find.descendant(
        of: header,
        matching: find.bySemanticsLabel('返回'),
      );
      final headerBounds = tester.getRect(header);
      expect(headerBounds.contains(tester.getCenter(label)), isTrue);
      expect(
        tester.getRect(label).bottom,
        lessThanOrEqualTo(headerBounds.bottom),
      );
      expect(tester.getSize(back).height, greaterThanOrEqualTo(44));
      if (page is OxComponentGalleryPage) {
        final longest = find.text('surface.elevated');
        expect(longest, findsOneWidget);
        final labelBounds = tester.getRect(longest);
        final chip = tester.getRect(find.ancestor(
          of: longest,
          matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null),
        ).first);
        expect(labelBounds.left, greaterThanOrEqualTo(chip.left));
        expect(labelBounds.right, lessThanOrEqualTo(chip.right));
      }
      final list = find.byType(ListView).first;
      await tester.drag(list, const Offset(0, -90));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getRect(header).top, closeTo(headerBounds.top, 0.01));
      expect(tester.getRect(header).size, headerBounds.size);
      expect(tester.takeException(), isNull);
      await tester.tap(back);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('打开').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
