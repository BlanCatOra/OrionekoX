import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ox_glass/ox_glass.dart';

const _fill = Color(0xff202020);
const _border = Color(0xff387bbe);
const _light = Color(0xffffffff);
const _clear = Color(0x00ffffff);
const _corners = BorderRadius.only(
  topLeft: Radius.elliptical(28, 18),
  topRight: Radius.elliptical(10, 13),
  bottomLeft: Radius.circular(6),
);

Future<ByteData> _pixels(
  WidgetTester tester, {
  double stroke = 2,
  Color highlight = _light,
  Size size = const Size(160, 64),
  BorderRadius corners = _corners,
}) async {
  final boundary = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: boundary,
          child: SizedBox.fromSize(
            size: size,
            child: OxGlassSurface(
              tier: OxGlassBlurTier.none,
              borderWidth: stroke,
              borderColor: _border,
              fallbackColor: _fill,
              innerHighlightColor: highlight,
              borderRadius: corners,
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    ),
  );
  return (await tester.runAsync(() async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 4);
    try {
      return (await image.toByteData())!;
    } finally {
      image.dispose();
    }
  }))!;
}

int _pixel(ByteData frame, double x, double y) =>
    frame.getUint32(((y * 4).floor() * 640 + (x * 4).floor()) * 4);

void main() {
  testWidgets('玻璃内缘避开顶边和两个不同的椭圆角', (tester) async {
    final frame = await _pixels(tester);
    const border = 0x387bbeff;
    for (int x = 28; x <= 150; x++) {
      expect(_pixel(frame, x.toDouble(), 0.5), border);
      expect(_pixel(frame, x.toDouble(), 1.5), border);
      expect(_pixel(frame, x.toDouble(), 2.5) >> 24, greaterThan(80));
    }
    for (int i = 0; i <= 90; i++) {
      final a = math.pi * i / 180;
      expect(
        _pixel(frame, 28 - 27 * math.cos(a), 18 - 17 * math.sin(a)),
        border,
      );
      expect(
        _pixel(frame, 150 + 9 * math.cos(a), 13 - 12 * math.sin(a)),
        border,
      );
    }
    expect(_pixel(frame, 80, 12), 0x202020ff);
  });

  testWidgets('无边框玻璃无发丝线，透明高光与过小表面不着色', (tester) async {
    final clear = await _pixels(tester, stroke: 0, highlight: _clear);
    expect(_pixel(clear, 80, 0), 0x202020ff);
    expect(_pixel(clear, 0, 30), 0x202020ff);
    final lit = await _pixels(tester, stroke: 0);
    expect(_pixel(lit, 80, 0.5) >> 24, greaterThan(80));
    expect(_pixel(lit, 0, 30), 0x202020ff);
    final tiny = await _pixels(tester, stroke: 1, size: const Size(4, 3));
    final plain = await _pixels(
      tester,
      stroke: 1,
      size: const Size(4, 3),
      highlight: _clear,
    );
    expect(tiny.buffer.asUint8List(), plain.buffer.asUint8List());
  });

  testWidgets('高光切换保留子树、起始侧对齐、宽松尺寸和点击', (tester) async {
    int taps = 0;
    const target = ValueKey('content');
    Widget surface(
      Color highlight,
      TextDirection direction, {
      bool tight = true,
    }) => Directionality(
      textDirection: direction,
      child: Center(
        child: SizedBox(
          width: tight ? 180 : null,
          height: tight ? 80 : null,
          child: OxGlassSurface(
            tier: OxGlassBlurTier.none,
            padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 3, 4),
            innerHighlightColor: highlight,
            child: StatefulBuilder(
              key: target,
              builder: (context, setState) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 40, height: 24),
              ),
            ),
          ),
        ),
      ),
    );
    final content = find.byKey(target);
    final glass = find.byType(OxGlassSurface);
    await tester.pumpWidget(surface(_light, TextDirection.ltr));
    final state = tester.state(content);
    expect(tester.getSize(content), const Size(40, 24));
    expect(
      tester.getTopLeft(content) - tester.getTopLeft(glass),
      const Offset(10, 6),
    );
    await tester.tap(content);
    await tester.pumpWidget(surface(_clear, TextDirection.rtl));
    expect(tester.state(content), same(state));
    expect(
      tester.getTopRight(content) - tester.getTopRight(glass),
      const Offset(-10, 6),
    );
    await tester.tap(content);
    await tester.pumpWidget(surface(_light, TextDirection.rtl, tight: false));
    expect(tester.state(content), same(state));
    expect(tester.getSize(glass), const Size(53, 34));
    expect(taps, 2);
  });
}
