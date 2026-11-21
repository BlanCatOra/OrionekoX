import 'package:flutter/physics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

Widget _host(Widget child, {bool reduceMotion = false}) {
  final tokens = OxThemes.of(OxThemeVariant.paperInk);
  return MaterialApp(
    theme: OxThemes.toMaterialTheme(tokens),
    home: OxThemeScope(
      tokens: tokens,
      child: OxMotionScope(
        config: OxMotionConfig(
          enabled: true,
          reduceMotion: reduceMotion,
          hapticsEnabled: false,
        ),
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

void main() {
  group('OxMotionSpec 弹簧物理收敛校验', () {
    test('standardSpring / gentleSpring / snappySpring 在合理时间内收敛至目标位', () {
      for (final spring in <SpringDescription>[
        OxMotionSpec.standardSpring,
        OxMotionSpec.gentleSpring,
        OxMotionSpec.snappySpring,
      ]) {
        final sim = SpringSimulation(spring, 0.0, 1.0, 0.0);
        expect(sim.x(0.0), closeTo(0.0, 1e-6));
        expect(sim.x(1.2), closeTo(1.0, 0.02));
        expect(sim.dx(1.2).abs(), lessThan(0.08));
      }
    });

    test('reduceMotion 关闭物理弹簧并将时长压至 100ms 内；disabled 彻底归零', () {
      const reduced = OxMotionConfig(enabled: true, reduceMotion: true);
      expect(reduced.physicsEnabled, isFalse);
      expect(reduced.microDuration.inMilliseconds, lessThanOrEqualTo(100));
      expect(reduced.expandDuration.inMilliseconds, lessThanOrEqualTo(100));

      const disabled = OxMotionConfig(enabled: false);
      expect(disabled.physicsEnabled, isFalse);
      expect(disabled.microDuration, Duration.zero);
      expect(disabled.expandDuration, Duration.zero);
    });
  });

  group('OxCollisionPhysicsEngine 质量加权碰撞与防穿透', () {
    test('大球撞小球时小球被推得更远，且不发生重叠穿透', () {
      final heavy = OxCollisionNode(
        id: 'heavy',
        label: '大',
        radius: 40,
        position: const Offset(60, 100),
      );
      final light = OxCollisionNode(
        id: 'light',
        label: '小',
        radius: 20,
        position: const Offset(115, 100),
      );
      expect(heavy.mass, greaterThan(light.mass * 3.5));

      final engine = OxCollisionPhysicsEngine(nodes: <OxCollisionNode>[
        heavy,
        light,
      ]);
      const bounds = Size(320, 220);

      engine.dragNode(
        index: 0,
        targetPosition: const Offset(102, 100),
        dragVelocity: const Offset(480, 0),
        bounds: bounds,
        physicsEnabled: true,
      );

      // 防穿透校验：分离后两球心距 >= r1 + r2 + padding
      final dist = (light.position - heavy.position).distance;
      expect(dist, greaterThanOrEqualTo(heavy.radius + light.radius));
      // 质量传递校验：轻球获得显著正向速度
      expect(light.velocity.dx, greaterThan(150));

      // 步进多帧后自然阻尼衰减停止，且保持在边界内
      for (var i = 0; i < 90; i++) {
        engine.step(dtSeconds: 1 / 60, bounds: bounds, physicsEnabled: true);
      }
      expect(light.position.dx, greaterThan(140));
      expect(light.position.dx, lessThanOrEqualTo(bounds.width - light.radius));
      expect(light.velocity.distance, lessThan(20));
    });

    test('reduceMotion 关闭物理后仍保持防穿透但不保留残余速度', () {
      final a = OxCollisionNode(
        id: 'a',
        label: 'A',
        radius: 30,
        position: const Offset(80, 100),
      );
      final b = OxCollisionNode(
        id: 'b',
        label: 'B',
        radius: 24,
        position: const Offset(120, 100),
      );
      final engine = OxCollisionPhysicsEngine(nodes: <OxCollisionNode>[a, b]);
      engine.dragNode(
        index: 0,
        targetPosition: const Offset(110, 100),
        dragVelocity: const Offset(500, 0),
        bounds: const Size(300, 200),
        physicsEnabled: false,
      );
      expect((b.position - a.position).distance, greaterThanOrEqualTo(54));
      expect(b.velocity, Offset.zero);
    });
  });

  group('物理触感交互组件回归验收', () {
    testWidgets('OxMagneticSnap 拖动进入吸附半径后触发吸附回调', (tester) async {
      int? snappedIndex;
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 300,
            height: 200,
            child: Stack(
              children: <Widget>[
                OxMagneticSnap(
                  anchors: const <Offset>[Offset(120, 40)],
                  snapRadius: 60,
                  onSnapped: (idx) => snappedIndex = idx,
                  child: Container(
                    key: const ValueKey<String>('mag_chip'),
                    width: 48,
                    height: 48,
                    color: const Color(0xFF9E3B24),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.drag(
        find.byKey(const ValueKey<String>('mag_chip')),
        const Offset(105, 32),
      );
      await tester.pumpAndSettle();
      expect(snappedIndex, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxVelocityDeform 与 OxLayeredParallax 响应输入且 reduceMotion 安全', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              OxVelocityDeform(
                velocity: const Offset(900, 0),
                handlePan: false,
                child: const SizedBox(width: 120, height: 60),
              ),
              const SizedBox(height: 12),
              const SizedBox(
                width: 180,
                height: 90,
                child: OxLayeredParallax(
                  externalOffset: Offset(0.6, -0.4),
                  interactive: false,
                  backLayer: ColoredBox(color: Color(0xFFEEE8DB)),
                  midLayer: SizedBox.expand(),
                  frontLayer: Center(child: Text('视差前景')),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('视差前景'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 180,
            height: 90,
            child: OxLayeredParallax(
              externalOffset: Offset(0.8, 0.8),
              interactive: false,
              backLayer: ColoredBox(color: Color(0xFFEEE8DB)),
              midLayer: SizedBox.expand(),
              frontLayer: Center(child: Text('减弱动态')),
            ),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      expect(find.text('减弱动态'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxExpandableTrayCard unifiedShell 一体卡片展开与收起流畅无报错', (
      tester,
    ) async {
      var open = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _host(
              SizedBox(
                width: 320,
                child: OxExpandableTrayCard(
                  unifiedShell: true,
                  expanded: open,
                  trayLabel: open ? '收起明细' : '展开明细',
                  headerColor: const Color(0xFFFFFDF9),
                  trayColor: const Color(0xFFF5F0E6),
                  borderColor: const Color(0xFFD7CDBA),
                  onToggle: () => setState(() => open = !open),
                  headerCard: const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('主卡片标题'),
                  ),
                  trayBody: const Text('托盘隐藏内容'),
                ),
              ),
            );
          },
        ),
      );

      expect(find.text('展开明细'), findsOneWidget);
      await tester.tap(find.text('展开明细'));
      await tester.pumpAndSettle();
      expect(find.text('收起明细'), findsOneWidget);
      expect(find.text('托盘隐藏内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxScrollCollapseFab 展开/收起状态切换与点击回调正常', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(
          OxScrollCollapseFab(
            expanded: true,
            icon: const Icon(Icons.arrow_downward_rounded),
            label: '回到最新',
            backgroundColor: const Color(0xFFFFFFFF),
            foregroundColor: const Color(0xFF1E1914),
            borderColor: const Color(0xFFD7CDBA),
            onTap: () => taps++,
          ),
        ),
      );
      expect(find.text('回到最新'), findsOneWidget);
      await tester.tap(find.text('回到最新'));
      expect(taps, 1);

      await tester.pumpWidget(
        _host(
          OxScrollCollapseFab(
            expanded: false,
            icon: const Icon(Icons.arrow_downward_rounded),
            label: '回到最新',
            backgroundColor: const Color(0xFFFFFFFF),
            foregroundColor: const Color(0xFF1E1914),
            borderColor: const Color(0xFFD7CDBA),
            onTap: () => taps++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('回到最新'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxRadialThemeReveal 在 reduceMotion 下零延迟立即执行切换回调', (
      tester,
    ) async {
      final ctrl = OxRadialThemeRevealController();
      var switched = false;
      await tester.pumpWidget(
        _host(
          OxRadialThemeReveal(
            controller: ctrl,
            child: const Text('主题主体'),
          ),
          reduceMotion: true,
        ),
      );

      await ctrl.revealFrom(const Offset(100, 100), () {
        switched = true;
      });
      await tester.pump();
      expect(switched, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
