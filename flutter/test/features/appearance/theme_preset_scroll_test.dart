import 'package:flutter/rendering.dart' show RenderBox;
import 'package:flutter/widgets.dart' show debugOnRebuildDirtyWidget;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:ox_glass/ox_glass.dart' show OxPaperNoiseOverlay;

Finder _inside(Finder parent, Finder child) =>
    find.descendant(of: parent, matching: child);

bool _isSpecimenContent(Widget widget) =>
    (widget is OxPaperNoiseOverlay && widget.density == 110) ||
    (widget is Text && widget.data == '周五，下午 3:30 见。');

void main() {
  for (final reduced in [false, true]) {
    final mode = reduced ? '减弱动态' : '完整动效';
    testWidgets('预设图库滑动复用静态标本 · $mode', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final controller = OxThemeController();
      addTearDown(controller.dispose);
      final counts = <Element, int>{};
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        final widget = element.widget;
        if (_isSpecimenContent(widget) ||
            widget is ThemePresetsPage ||
            widget is OxLayeredParallax) {
          counts.update(element, (count) => count + 1, ifAbsent: () => 1);
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);

      await tester.pumpWidget(
        MaterialApp(
          home: OxMotionScope(
            config: OxMotionConfig(reduceMotion: reduced),
            child: OxThemeHost(
              controller: controller,
              child: ThemePresetsPage(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final strip = find.byType(PageView);
      final pages = tester.widget<PageView>(strip).controller!;
      final firstLabel = _inside(
        strip,
        find.text(OxThemeVariant.paperInk.label),
      );
      final firstCard = find.ancestor(
        of: firstLabel,
        matching: find.byType(OxLayeredParallax),
      );
      final firstElement = tester.element(firstCard);
      final pageElement = tester.element(find.byType(ThemePresetsPage));
      final staticContent = _inside(
        firstCard,
        find.byWidgetPredicate(_isSpecimenContent),
      );
      final contentElements = tester.elementList(staticContent).toList();
      expect(contentElements, hasLength(2));
      final staticBefore = [
        for (final element in contentElements) counts[element]!,
      ];
      expect(staticBefore, everyElement(greaterThan(0)));
      final pageBefore = counts[pageElement]!;
      final effectBefore = counts[firstElement]!;
      expect(_inside(firstCard, find.text('当前')), findsOneWidget);
      expect(find.text('1 / 4'), findsOneWidget);

      final pageWidth =
          pages.position.viewportDimension * pages.viewportFraction;
      final drag = await tester.startGesture(
        tester.getCenter(strip) + Offset(pageWidth * .3, 0),
      );
      await drag.moveBy(
        const Offset(-36, 0),
        timeStamp: const Duration(milliseconds: 16),
      );
      await tester.pump(const Duration(milliseconds: 16));
      for (var i = 0; i < 4; i++) {
        await drag.moveBy(
          Offset(-pageWidth * .17, 0),
          timeStamp: Duration(milliseconds: (i + 2) * 16),
        );
        await tester.pump(const Duration(milliseconds: 16));
        final page = pages.page!;
        expect(page, inExclusiveRange(0, 1));
        final painted = tester
            .renderObject<RenderBox>(firstCard)
            .getTransformTo(null);
        expect(
          painted.entry(0, 0),
          closeTo(reduced ? 1 : 1 - .06 * page, .003),
        );
        final transforms = tester
            .widgetList<Transform>(_inside(firstCard, find.byType(Transform)))
            .toList();
        expect(transforms.length, greaterThanOrEqualTo(3));
        final front = transforms[2].transform.getTranslation().x;
        expect(front, closeTo(reduced ? 0 : .55 * 8 * page, .01));
      }

      final progress = tester.widget<Text>(find.text('2 / 4'));
      expect(progress.semanticsLabel, '预览第 2 款，共 4 款');
      expect(controller.value, OxThemeVariant.paperInk);
      final staticAfter = [
        for (final element in contentElements) counts[element]!,
      ];
      debugPrint(
        '$mode 静态标本构建 $staticBefore → $staticAfter，'
        '视差层 $effectBefore → ${counts[firstElement]}',
      );
      expect(tester.elementList(staticContent), orderedEquals(contentElements));
      expect(staticAfter, staticBefore);
      expect(counts[pageElement], pageBefore);
      expect(
        counts[firstElement],
        reduced ? effectBefore : greaterThan(effectBefore),
      );

      await tester.pump(const Duration(milliseconds: 150));
      await drag.up(timeStamp: const Duration(milliseconds: 230));
      await tester.pumpAndSettle();
      final next = OxThemeVariant.obsidianGlass;
      final nextLabel = _inside(strip, find.text(next.label)).hitTestable();
      await tester.tap(nextLabel);
      await tester.pumpAndSettle();
      expect(controller.value, next);
      expect(tester.widget<PageView>(strip).controller, same(pages));
      final nextCard = find.ancestor(
        of: nextLabel,
        matching: find.byType(OxLayeredParallax),
      );
      expect(_inside(nextCard, find.text('当前')), findsOneWidget);

      pages.jumpToPage(OxThemeVariant.terminalMono.index);
      await tester.pumpAndSettle();
      expect(find.text('3 / 4'), findsOneWidget);
      expect(controller.value, next);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('滚动聚焦更换外接控制器后回报一次实际索引', (tester) async {
    final original = PageController(viewportFraction: .72);
    final next = PageController(viewportFraction: .72);
    addTearDown(original.dispose);
    addTearDown(next.dispose);
    final indexes = <int>[];
    Widget gallery(PageController? controller) => MaterialApp(
      home: Scaffold(
        body: OxScrollFocusStrip(
          itemCount: 3,
          controller: controller,
          onSelectedChanged: indexes.add,
          listenableItemBuilder: (context, index, focus) =>
              ValueListenableBuilder<double>(
                valueListenable: focus,
                builder: (_, value, _) =>
                    Text('$index · ${value.toStringAsFixed(2)}'),
              ),
        ),
      ),
    );

    await tester.pumpWidget(gallery(original));
    await tester.pumpAndSettle();
    expect(find.text('0 · 1.00'), findsOneWidget);
    original.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(indexes, [1]);
    expect(find.text('1 · 1.00'), findsOneWidget);

    await tester.pumpWidget(gallery(next));
    await tester.pumpAndSettle();
    expect(original.hasClients, isFalse);
    expect(next.hasClients, isTrue);
    expect(next.page, 1);
    expect(find.text('1 · 1.00'), findsOneWidget);
    expect(indexes, [1]);
    next.jumpToPage(2);
    await tester.pumpAndSettle();
    expect(indexes, [1, 2]);
    expect(find.text('2 · 1.00'), findsOneWidget);

    await tester.pumpWidget(gallery(null));
    await tester.pumpAndSettle();
    expect(next.hasClients, isFalse);
    expect(find.text('2 · 1.00'), findsOneWidget);
    await tester.pumpWidget(gallery(original));
    await tester.pumpAndSettle();
    expect(original.page, 2);
    expect(find.text('2 · 1.00'), findsOneWidget);
    expect(indexes, [1, 2]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(original.hasClients, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('滚动聚焦从末页缩减到单项后立即同步预览', (tester) async {
    final indexes = <int>[];
    Widget gallery(int count) => MaterialApp(
      home: Scaffold(
        body: OxScrollFocusStrip(
          itemCount: count,
          initialIndex: 3,
          onSelectedChanged: indexes.add,
          itemBuilder: (_, index, focus) =>
              Text('$index · ${focus.toStringAsFixed(2)}'),
        ),
      ),
    );

    await tester.pumpWidget(gallery(4));
    await tester.pumpAndSettle();
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    expect(controller.page, 3);
    expect(find.text('3 · 1.00'), findsOneWidget);
    expect(indexes, isEmpty);

    await tester.pumpWidget(gallery(1));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller,
      same(controller),
    );
    expect(controller.page, 0);
    expect(find.text('0 · 1.00'), findsOneWidget);
    expect(indexes, [0]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
