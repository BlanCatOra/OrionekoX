import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ox_glass/ox_glass.dart';

Widget _host(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: child),
    );

void main() {
  testWidgets('live 档构建 BackdropFilter', (tester) async {
    await tester.pumpWidget(_host(
      const OxGlassSurface(
        blurSigma: 20,
        tier: OxGlassBlurTier.live,
        child: SizedBox(width: 200, height: 120),
      ),
    ));
    final filter = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
    expect(filter.filter, isA<ui.ImageFilter>());
  });

  testWidgets('none 档回退到不透明填充', (tester) async {
    await tester.pumpWidget(_host(
      const OxGlassSurface(
        tier: OxGlassBlurTier.none,
        fallbackColor: Color(0xFF181A1F),
        child: SizedBox(width: 200, height: 120),
      ),
    ));
    expect(find.byType(BackdropFilter), findsNothing);
    final box = tester.widget<DecoratedBox>(
      find.byType(DecoratedBox).first,
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.color, const Color(0xFF181A1F),
        reason: '无模糊时必须用不透明色保证可读');
  });

  testWidgets('全局开关关闭时同样回退', (tester) async {
    oxGlassEnabled = false;
    addTearDown(() => oxGlassEnabled = true);
    await tester.pumpWidget(_host(
      const OxGlassSurface(child: SizedBox(width: 200, height: 120)),
    ));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('内顶高光由 CustomPaint 绘制且透明时跳过', (tester) async {
    await tester.pumpWidget(_host(
      const OxGlassSurface(
        tier: OxGlassBlurTier.none,
        child: SizedBox(width: 200, height: 120),
      ),
    ));
    final painted = find.descendant(
      of: find.byType(OxGlassSurface),
      matching: find.byWidgetPredicate(
        (Widget w) => w is CustomPaint && w.painter != null,
      ),
    );
    expect(painted, findsOneWidget, reason: '深色抬升靠内缘高光，不是投影');

    await tester.pumpWidget(_host(
      const OxGlassSurface(
        tier: OxGlassBlurTier.none,
        innerHighlightColor: Color(0x00000000),
        child: SizedBox(width: 200, height: 120),
      ),
    ));
    expect(painted, findsNothing);
  });

  testWidgets('三层同时存在不抛异常', (tester) async {
    await tester.pumpWidget(_host(
      Stack(
        children: <Widget>[
          const Positioned.fill(child: ColoredBox(color: Color(0xFF101315))),
          for (var i = 0; i < 3; i++)
            Positioned(
              left: 20.0 + i * 30,
              top: 40.0 + i * 30,
              width: 200,
              height: 120,
              child: const OxGlassSurface(child: SizedBox.expand()),
            ),
        ],
      ),
    ));
    expect(find.byType(OxGlassSurface), findsNWidgets(3));
  });
}
