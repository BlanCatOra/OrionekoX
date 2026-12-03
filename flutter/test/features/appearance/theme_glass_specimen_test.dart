import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show ContainerLayer, PictureLayer, RenderBox, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:ox_glass/ox_glass.dart';

final _specimen = find.byKey(const ValueKey('glass-preset-specimen'));

Finder _inside(Finder parent, Finder child) =>
    find.descendant(of: parent, matching: child);

Future<void> _open(
  WidgetTester tester,
  OxBrightnessMode brightness,
  OxBackdropMode backdrop,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.reset);
  final controller = OxThemeController(OxThemeVariant.obsidianGlass)
    ..setBrightnessMode(brightness);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: OxGlassScope(
        mode: backdrop,
        child: OxThemeHost(
          controller: controller,
          child: ThemePresetsPage(controller: controller),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

double _distance(Color first, Color second) =>
    255 *
    ((first.r - second.r).abs() +
        (first.g - second.g).abs() +
        (first.b - second.b).abs());

Iterable<ui.Picture> _recordedPictures(ContainerLayer layer) sync* {
  for (var child = layer.firstChild; child != null; child = child.nextSibling) {
    if (child is PictureLayer && child.picture != null) yield child.picture!;
    if (child is ContainerLayer) yield* _recordedPictures(child);
  }
}

void main() {
  for (final brightness in [OxBrightnessMode.light, OxBrightnessMode.dark]) {
    for (final backdrop in [OxBackdropMode.blur, OxBackdropMode.opaque]) {
      testWidgets('玻璃标本层次与文字对比 · ${brightness.name}/${backdrop.name}', (
        tester,
      ) async {
        await _open(tester, brightness, backdrop);
        final face = _inside(_specimen, find.byType(OxGlassSurface));
        final opaque = backdrop == OxBackdropMode.opaque;
        final filters = _inside(_specimen, find.byType(BackdropFilter));
        expect(filters, opaque ? findsNothing : findsOneWidget);
        if (!opaque) {
          expect(tester.widget<BackdropFilter>(filters).enabled, isTrue);
          final bounds = tester.getRect(_specimen);
          final filtered = tester.getRect(filters);
          expect(filtered.top, greaterThan(bounds.top));
          expect(filtered.right, lessThan(bounds.right));
          expect(filtered.bottom, lessThanOrEqualTo(bounds.bottom));
        }
        final body = _inside(face, find.text('周五，下午 3:30 见。'));
        final fontSample = _inside(face, find.text('Aa · 0123'));
        final boundary = tester.renderObject<RenderRepaintBoundary>(_specimen);
        final rear = tester.renderObject<RenderBox>(
          _inside(_specimen, find.byType(FractionallySizedBox)),
        );
        final edgeX = rear
            .localToGlobal(Offset.zero, ancestor: boundary)
            .dx
            .round();
        final bodyBox = tester.renderObject<RenderBox>(body);
        final fontBox = tester.renderObject<RenderBox>(fontSample);
        final bodyBottom = bodyBox
            .localToGlobal(Offset(0, bodyBox.size.height), ancestor: boundary)
            .dy;
        final fontTop = fontBox
            .localToGlobal(Offset.zero, ancestor: boundary)
            .dy;
        expect(fontTop, greaterThan(bodyBottom));
        final sampleY = ((bodyBottom + fontTop) / 2).round();

        final pixels = (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            Color sample(int x, int y) {
              final i = (y * image.width + x) * 4;
              return Color.fromARGB(
                data.getUint8(i + 3),
                data.getUint8(i),
                data.getUint8(i + 1),
                data.getUint8(i + 2),
              );
            }

            return (
              clean: sample((image.width * .15).round(), sampleY),
              overlap: sample((image.width * .70).round(), sampleY),
              exposed: sample(image.width - 9, sampleY),
              corner: sample(0, 0),
              edge: [
                for (var x = edgeX - 10; x <= edgeX + 10; x++)
                  sample(x, sampleY),
              ],
            );
          } finally {
            image.dispose();
          }
        }))!;
        expect(pixels.corner.a, 0);
        expect(pixels.exposed.a, 1);
        expect(_distance(pixels.exposed, pixels.overlap), greaterThan(24));
        expect(
          _distance(pixels.clean, pixels.overlap),
          opaque ? lessThanOrEqualTo(2) : greaterThan(16),
        );
        final edgeSpan = _distance(pixels.edge.first, pixels.edge.last);
        var largestStep = 0.0;
        for (var i = 1; i < pixels.edge.length; i++) {
          largestStep = math.max(
            largestStep,
            _distance(pixels.edge[i - 1], pixels.edge[i]),
          );
        }
        debugPrint(
          '${brightness.name}/${backdrop.name} 交界色差 ${edgeSpan.round()}，'
          '最大相邻像素色差 ${largestStep.round()}',
        );
        if (opaque) {
          expect(edgeSpan, lessThanOrEqualTo(2));
          expect(largestStep, lessThanOrEqualTo(2));
        } else {
          expect(edgeSpan, greaterThan(16));
          // 边界仍可见，但不会在相邻像素之间完成大部分颜色过渡。
          expect(largestStep, lessThan(edgeSpan * .45));
        }
        for (final sample in [body, fontSample]) {
          final ink = tester.widget<Text>(sample).style!.color!;
          for (final color in [pixels.clean, pixels.overlap]) {
            expect(
              OxContrastAudit.contrastRatio(ink, color),
              greaterThanOrEqualTo(4.5),
            );
          }
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('图库拖动玻璃标本时复用内部绘制层', (tester) async {
    await _open(tester, OxBrightnessMode.light, OxBackdropMode.refractive);
    final strip = find.byType(PageView);
    final pages = tester.widget<PageView>(strip).controller!;
    final pageWidth = pages.position.viewportDimension * pages.viewportFraction;
    final drag = await tester.startGesture(
      tester.getCenter(strip) + const Offset(60, 0),
    );
    await drag.moveBy(const Offset(-36, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await drag.moveBy(Offset(-pageWidth * .12, 0));
    await tester.pump(const Duration(milliseconds: 16));
    final boundary = tester.renderObject<RenderRepaintBoundary>(_specimen);
    final recorded = _recordedPictures(boundary.debugLayer!).toList();
    expect(recorded, hasLength(greaterThanOrEqualTo(2)));
    final firstOffset = pages.page!;
    for (var i = 0; i < 4; i++) {
      await drag.moveBy(Offset(-pageWidth * .08, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.renderObject<RenderRepaintBoundary>(_specimen),
        same(boundary),
      );
      expect(_recordedPictures(boundary.debugLayer!), orderedEquals(recorded));
    }
    expect(pages.page!, greaterThan(firstOffset + .25));
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
