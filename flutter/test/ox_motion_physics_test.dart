import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

void main() {
  Widget wrap(
    Widget child, {
    OxMotionConfig config = const OxMotionConfig(),
    bool disableAnimations = false,
  }) {
    return MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: disableAnimations,
      ),
      child: MaterialApp(
        home: OxMotionScope(
          config: config,
          child: Scaffold(body: child),
        ),
      ),
    );
  }

  group('OxMotionSpec 与 OxMotionScope 动效节奏契约', () {
    test('节奏常量严格符合统一动效参数', () {
      expect(OxMotionSpec.microDuration, const Duration(milliseconds: 150));
      expect(OxMotionSpec.enterDuration, const Duration(milliseconds: 250));
      expect(OxMotionSpec.exitDuration, const Duration(milliseconds: 200));
      expect(OxMotionSpec.inPageMoveDuration, const Duration(milliseconds: 300));
      expect(
        OxMotionSpec.pageTransitionDuration,
        const Duration(milliseconds: 300),
      );
      expect(
        OxMotionSpec.reducedPageFadeDuration,
        const Duration(milliseconds: 100),
      );
      expect(
        OxMotionSpec.expandCollapseDuration,
        const Duration(milliseconds: 300),
      );
      expect(
        OxMotionSpec.loadingCycleDuration,
        const Duration(milliseconds: 800),
      );
      expect(
        OxMotionSpec.liquidIndicatorDuration,
        const Duration(milliseconds: 320),
      );
      expect(OxMotionSpec.swipeCommitFraction, 0.50);
      expect(OxMotionSpec.swipeCommitVelocity, 500.0);
      expect(OxMotionSpec.defaultDampingRatio, 0.70);
    });

    testWidgets('系统 MediaQuery.disableAnimations 自动降级 physicsEnabled', (
      tester,
    ) async {
      late OxMotionConfig resolved;
      await tester.pumpWidget(
        wrap(
          Builder(
            builder: (context) {
              resolved = OxMotionScope.of(context);
              return const SizedBox.shrink();
            },
          ),
          disableAnimations: true,
        ),
      );
      expect(resolved.reduceMotion, isTrue);
      expect(resolved.physicsEnabled, isFalse);
      expect(
        resolved.pageTransitionDuration,
        OxMotionSpec.reducedPageFadeDuration,
      );
    });

    testWidgets('OxDotMatrixPulse 在减弱动态模式下仍保持加载指示运转', (tester) async {
      await tester.pumpWidget(
        wrap(
          const Center(child: OxDotMatrixPulse(color: Color(0xFF9E3B24))),
          config: const OxMotionConfig(reduceMotion: true),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(OxDotMatrixPulse), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
  });

  group('1. OxMagneticSnap 磁吸吸附', () {
    testWidgets('进入吸附半径触发磁吸并回调锚点索引', (tester) async {
      int? snappedIndex;
      await tester.pumpWidget(
        wrap(
          SizedBox(
            width: 300,
            height: 120,
            child: Stack(
              children: [
                OxMagneticSnap(
                  anchors: const <Offset>[
                    Offset(20, 20),
                    Offset(140, 20),
                  ],
                  initialOffset: const Offset(20, 20),
                  snapRadius: 44,
                  hysteresis: 12,
                  onSnapped: (idx) => snappedIndex = idx,
                  child: const SizedBox(
                    key: ValueKey<String>('mag_box'),
                    width: 40,
                    height: 40,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey<String>('mag_box'))),
      );
      // 缓慢拖动至第二个锚点 (140, 20) 的吸附范围内
      await gesture.moveBy(const Offset(108, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(snappedIndex, 1);
    });

    testWidgets('减弱动态模式下松手直接贴齐锚点且无异常', (tester) async {
      int? snappedIndex;
      await tester.pumpWidget(
        wrap(
          SizedBox(
            width: 300,
            height: 120,
            child: Stack(
              children: [
                OxMagneticSnap(
                  anchors: const <Offset>[
                    Offset(20, 20),
                    Offset(140, 20),
                  ],
                  initialOffset: const Offset(20, 20),
                  snapRadius: 44,
                  onSnapped: (idx) => snappedIndex = idx,
                  child: const SizedBox(
                    key: ValueKey<String>('mag_box_reduced'),
                    width: 40,
                    height: 40,
                  ),
                ),
              ],
            ),
          ),
          config: const OxMotionConfig(reduceMotion: true),
        ),
      );

      // 减速拖动时在节点本身上触发拖动，避免 hitTest 告警
      final center = tester.getCenter(
        find.byKey(const ValueKey<String>('mag_box_reduced')),
      );
      final g = await tester.startGesture(center);
      await g.moveBy(const Offset(110, 0));
      await tester.pump();
      await g.up();
      await tester.pump();
      expect(snappedIndex, 1);
    });
  });

  group('2. OxVelocityDeform 速度形变', () {
    testWidgets('外部高速驱动时形变严格受限于 <= 20% 并在归零后弹簧恢复', (tester) async {
      await tester.pumpWidget(
        wrap(
          const Center(
            child: OxVelocityDeform(
              handlePan: false,
              velocity: Offset(9000, 0),
              maxDeform: 0.20,
              child: SizedBox(width: 100, height: 60),
            ),
          ),
        ),
      );
      // 触发 didUpdateWidget 传入极高速度，验证矩阵缩放不超 1.20
      await tester.pumpWidget(
        wrap(
          const Center(
            child: OxVelocityDeform(
              handlePan: false,
              velocity: Offset(12000, 0),
              maxDeform: 0.20,
              child: SizedBox(width: 100, height: 60),
            ),
          ),
        ),
      );
      await tester.pump();

      final deformFinder = find.descendant(
        of: find.byType(OxVelocityDeform),
        matching: find.byType(Transform),
      );
      expect(deformFinder, findsOneWidget);
      final transform = tester.widget<Transform>(deformFinder);
      final scaleX = transform.transform.storage[0];
      expect(scaleX, greaterThan(1.0));
      expect(scaleX, lessThanOrEqualTo(1.201));

      // 速度归零后应平滑弹簧恢复原形（恢复至恒等矩阵后自动移除 Transform 包装）
      await tester.pumpWidget(
        wrap(
          const Center(
            child: OxVelocityDeform(
              handlePan: false,
              velocity: Offset.zero,
              maxDeform: 0.20,
              child: SizedBox(width: 100, height: 60),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(deformFinder, findsNothing);
    });
  });

  group('3. OxLayeredParallax 分层视差', () {
    testWidgets('三层位移严格遵循 0.3x / 0.6x / 1.0x 系数，减弱动态时归零', (tester) async {
      await tester.pumpWidget(
        wrap(
          const Center(
            child: OxLayeredParallax(
              externalOffset: Offset(1.0, 0.0),
              maxShift: 20.0,
              backLayer: SizedBox(key: ValueKey<String>('p_back'), width: 200, height: 80),
              midLayer: SizedBox(key: ValueKey<String>('p_mid'), width: 200, height: 80),
              frontLayer: SizedBox(key: ValueKey<String>('p_front'), width: 200, height: 80),
            ),
          ),
        ),
      );
      await tester.pump();

      final transforms = tester.widgetList<Transform>(find.byType(Transform)).toList();
      expect(transforms.length, greaterThanOrEqualTo(3));
      final dxValues = transforms
          .take(3)
          .map((tr) => tr.transform.getTranslation().x)
          .toList();
      expect(dxValues[0], closeTo(6.0, 0.01)); // 20 * 0.3
      expect(dxValues[1], closeTo(12.0, 0.01)); // 20 * 0.6
      expect(dxValues[2], closeTo(20.0, 0.01)); // 20 * 1.0

      // 减弱动态模式禁用视差位移
      await tester.pumpWidget(
        wrap(
          const Center(
            child: OxLayeredParallax(
              externalOffset: Offset(1.0, 0.0),
              maxShift: 20.0,
              backLayer: SizedBox(width: 200, height: 80),
              midLayer: SizedBox(width: 200, height: 80),
              frontLayer: SizedBox(width: 200, height: 80),
            ),
          ),
          config: const OxMotionConfig(reduceMotion: true),
        ),
      );
      await tester.pump();
      final reducedTransforms = tester.widgetList<Transform>(find.byType(Transform)).take(3);
      for (final tr in reducedTransforms) {
        expect(tr.transform.getTranslation().x, closeTo(0.0, 0.001));
      }
    });
  });

  group('4. OxScrollFocusStrip 滚动聚焦缩放', () {
    testWidgets('中心卡片为 1.0 缩放，邻近卡片随距离连续缩小并回调索引', (tester) async {
      final focusByIndex = <int, double>{};
      int? selected;
      await tester.pumpWidget(
        wrap(
          Center(
            child: OxScrollFocusStrip(
              itemCount: 3,
              initialIndex: 0,
              height: 100,
              onSelectedChanged: (i) => selected = i,
              itemBuilder: (ctx, index, focus) {
                focusByIndex[index] = focus;
                return SizedBox(
                  key: ValueKey<String>('card_$index'),
                  child: Text('卡片 $index'),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(focusByIndex[0], closeTo(1.0, 0.02));
      expect(focusByIndex[1]!, lessThan(0.5));

      await tester.fling(
        find.byType(PageView),
        const Offset(-280, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(selected, 1);
    });
  });

  group('5. OxLiquidSpan 与 OxLiquidTabBar 液态导航指示器', () {
    test('OxLiquidSpan.compute 中段拉伸不超过 +40%、尾段有约 8% 回弹并收敛到终点', () {
      const base = 100.0;
      final start = OxLiquidSpan.compute(
        fromStart: 0,
        toStart: 200,
        baseExtent: base,
        progress: 0.0,
      );
      expect(start.start, 0.0);
      expect(start.extent, base);

      var maxObservedExtent = base;
      var maxLeadingEdge = 0.0;
      for (var i = 1; i < 100; i++) {
        final span = OxLiquidSpan.compute(
          fromStart: 0,
          toStart: 200,
          baseExtent: base,
          progress: i / 100.0,
        );
        if (span.extent > maxObservedExtent) maxObservedExtent = span.extent;
        final leading = span.start + span.extent;
        if (leading > maxLeadingEdge) maxLeadingEdge = leading;
      }

      // 拉伸超过基础宽度，且不超过 1.40x 上限
      expect(maxObservedExtent, greaterThan(base * 1.15));
      expect(maxObservedExtent, lessThanOrEqualTo(base * 1.401));
      // 存在略微过冲（超过目标前沿 300）但不夸张
      expect(maxLeadingEdge, greaterThan(300.0));
      expect(maxLeadingEdge, lessThan(312.0));

      final end = OxLiquidSpan.compute(
        fromStart: 0,
        toStart: 200,
        baseExtent: base,
        progress: 1.0,
      );
      expect(end.start, 200.0);
      expect(end.extent, base);
    });

    testWidgets('液态指示器变更目标时保留当前几何并收敛到新位置', (tester) async {
      var target = 0.0;
      var span = const OxLiquidSpan(start: 0, extent: 54);
      late StateSetter update;
      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return OxLiquidIndicator(
                targetStart: target,
                baseExtent: 54,
                builder: (context, current) {
                  span = current;
                  return const SizedBox.shrink();
                },
              );
            },
          ),
        ),
      );
      update(() => target = 120);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 105));
      final moving = span;
      expect(moving.extent, greaterThan(54));
      update(() => target = 30);
      await tester.pump();
      expect(span.start, closeTo(moving.start, 0.05));
      expect(span.extent, closeTo(moving.extent, 0.05));
      await tester.pumpAndSettle();
      expect(span.start, 30);
      expect(span.extent, 54);
    });

    testWidgets('OxLiquidTabBar 切换选中项流畅回调', (tester) async {
      var index = 0;
      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (ctx, setLocal) {
              return Align(
                alignment: Alignment.bottomCenter,
                child: OxLiquidTabBar(
                  selectedIndex: index,
                  onSelected: (i) => setLocal(() => index = i),
                  backgroundColor: const Color(0xFFFFFFFF),
                  borderColor: const Color(0xFFE3DBCE),
                  indicatorColor: const Color(0x1F9E3B24),
                  indicatorBorderColor: const Color(0x409E3B24),
                  activeColor: const Color(0xFF9E3B24),
                  inactiveColor: const Color(0xFF6E6459),
                  items: const <OxLiquidTabItem>[
                    OxLiquidTabItem(icon: Icons.chat_bubble_outline, label: '对话'),
                    OxLiquidTabItem(icon: Icons.apps, label: '应用'),
                    OxLiquidTabItem(icon: Icons.settings_outlined, label: '设置'),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(index, 2);
    });
  });

  group('6. OxInPlaceExpandable 原位展开', () {
    testWidgets('点击从原位展开全屏，点击关闭按钮缩回原位', (tester) async {
      await tester.pumpWidget(
        wrap(
          Center(
            child: OxInPlaceExpandable(
              semanticLabel: '预览样图',
              thumbnailBuilder: (_) => Container(
                width: 120,
                height: 80,
                color: const Color(0xFF9E3B24),
                child: const Text('缩略图'),
              ),
              fullscreenBuilder: (_, close) => Center(
                child: GestureDetector(
                  onTap: close,
                  child: const Text('关闭全屏'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('缩略图'));
      await tester.pumpAndSettle();
      expect(find.text('关闭全屏'), findsOneWidget);

      await tester.tap(find.text('关闭全屏'));
      await tester.pumpAndSettle();
      expect(find.text('关闭全屏'), findsNothing);
      expect(find.text('缩略图'), findsOneWidget);
    });

    test('measureVisibleGlobalRect 对未挂载节点返回 null（触发淡出降级）', () {
      final orphanKey = GlobalKey();
      expect(measureVisibleGlobalRect(orphanKey, const Size(390, 844)), isNull);
    });
  });

  group('7. OxSwipeBackGestureDetector 跟手转场', () {
    testWidgets('右滑未过半且慢速时弹簧弹回，超过 50% 提交返回', (tester) async {
      var popped = false;
      late AnimationController ctrl;

      await tester.pumpWidget(
        wrap(
          _SwipeHarness(
            onCreated: (c) => ctrl = c,
            onCommitPop: () => popped = true,
          ),
        ),
      );

      // 慢拖 100dp（< 390 * 0.50 = 195dp）应弹回原位且不提交返回
      final g1 = await tester.startGesture(const Offset(10, 300));
      await g1.moveBy(const Offset(100, 0));
      await tester.pump();
      expect(ctrl.value, closeTo(1.0 - 100 / 390, 0.03));
      await g1.up();
      await tester.pumpAndSettle();
      expect(popped, isFalse);
      expect(ctrl.value, closeTo(1.0, 0.02));

      // 拖动 240dp（> 50%）应提交返回
      final g2 = await tester.startGesture(const Offset(10, 300));
      await g2.moveBy(const Offset(240, 0));
      await tester.pump();
      await g2.up();
      await tester.pumpAndSettle();
      expect(popped, isTrue);
    });

    testWidgets('OxUnifiedPageTransitionsBuilder 在减弱动态模式下切换为 FadeTransition', (
      tester,
    ) async {
      const builder = OxUnifiedPageTransitionsBuilder(reduceMotion: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: <TargetPlatform, PageTransitionsBuilder>{
                TargetPlatform.android: builder,
                TargetPlatform.iOS: builder,
                TargetPlatform.linux: builder,
                TargetPlatform.macOS: builder,
                TargetPlatform.windows: builder,
              },
            ),
          ),
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(body: Text('二级页')),
                  ),
                );
              },
              child: const Text('跳转'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('跳转'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(FadeTransition), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.text('二级页'), findsOneWidget);
    });
  });

  group('8. OxCollisionPhysicsEngine 物理碰撞求解器', () {
    test('碰撞不穿透、大球撞小球推挤距离更远且停稳后保持新位置', () {
      const bounds = Size(320, 200);
      final heavy = OxCollisionNode(
        id: 'heavy',
        label: '大',
        radius: 30,
        position: const Offset(90, 100),
      );
      final light = OxCollisionNode(
        id: 'light',
        label: '小',
        radius: 15,
        position: const Offset(138, 100),
      );
      final initialLightPos = light.position;

      final engine = OxCollisionPhysicsEngine(nodes: <OxCollisionNode>[
        heavy,
        light,
      ]);

      // 将大球向右撞击小球
      engine.dragNode(
        index: 0,
        targetPosition: const Offset(115, 100),
        dragVelocity: const Offset(480, 0),
        bounds: bounds,
        physicsEnabled: true,
      );

      // 立即防穿透：中心距 >= 两球半径之和
      final minDist = heavy.radius + light.radius;
      expect(
        (light.position - heavy.position).distance,
        greaterThanOrEqualTo(minDist - 0.5),
      );
      expect(light.velocity.dx, greaterThan(0));

      // 推进物理仿真直至静止
      for (var i = 0; i < 180; i++) {
        engine.step(dtSeconds: 1 / 60, bounds: bounds);
      }

      // 停稳后保持新位置（不会自动复位回 initialLightPos）
      expect(light.position.dx, greaterThan(initialLightPos.dx + 20));
      expect(light.velocity.distance, lessThan(2.0));
      expect(
        (light.position - heavy.position).distance,
        greaterThanOrEqualTo(minDist - 0.5),
      );
    });

    test('质量比：大球撞小球获得的速度显著大于小球撞大球', () {
      const bounds = Size(400, 200);

      // 场景 A：大球 (r=30) 以 400 dp/s 撞静止小球 (r=15)
      final aHeavy = OxCollisionNode(
        id: 'h',
        label: '大',
        radius: 30,
        position: const Offset(100, 100),
      );
      final aLight = OxCollisionNode(
        id: 'l',
        label: '小',
        radius: 15,
        position: const Offset(146, 100),
      );
      final engA = OxCollisionPhysicsEngine(nodes: [aHeavy, aLight]);
      engA.dragNode(
        index: 0,
        targetPosition: const Offset(112, 100),
        dragVelocity: const Offset(400, 0),
        bounds: bounds,
        physicsEnabled: true,
      );
      final lightSpeedWhenHitByHeavy = aLight.velocity.dx;

      // 场景 B：小球 (r=15) 以同样 400 dp/s 撞静止大球 (r=30)
      final bLight = OxCollisionNode(
        id: 'l',
        label: '小',
        radius: 15,
        position: const Offset(100, 100),
      );
      final bHeavy = OxCollisionNode(
        id: 'h',
        label: '大',
        radius: 30,
        position: const Offset(146, 100),
      );
      final engB = OxCollisionPhysicsEngine(nodes: [bLight, bHeavy]);
      engB.dragNode(
        index: 0,
        targetPosition: const Offset(112, 100),
        dragVelocity: const Offset(400, 0),
        bounds: bounds,
        physicsEnabled: true,
      );
      final heavySpeedWhenHitByLight = bHeavy.velocity.dx;

      expect(lightSpeedWhenHitByHeavy, greaterThan(heavySpeedWhenHitByLight * 1.5));
    });
  });
}

class _SwipeHarness extends StatefulWidget {
  const _SwipeHarness({
    required this.onCreated,
    required this.onCommitPop,
  });

  final ValueChanged<AnimationController> onCreated;
  final VoidCallback onCommitPop;

  @override
  State<_SwipeHarness> createState() => _SwipeHarnessState();
}

class _SwipeHarnessState extends State<_SwipeHarness>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, value: 1.0);
    widget.onCreated(_ctrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OxSwipeBackGestureDetector(
      controller: _ctrl,
      enabled: true,
      edgeWidth: 40,
      onCommitPop: widget.onCommitPop,
      child: const SizedBox.expand(child: Center(child: Text('子页面'))),
    );
  }
}
