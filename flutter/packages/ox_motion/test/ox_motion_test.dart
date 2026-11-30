import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

void main() {
  group('ox_motion 八大物理动效原语与微交互组件', () {
    testWidgets('输入校验轻晃保留焦点、选区和输入法组合文本', (tester) async {
      final epoch = ValueNotifier(0);
      addTearDown(epoch.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: epoch,
              builder: (_, value, child) =>
                  OxErrorShake(shakeEpoch: value, child: child!),
              child: const TextField(),
            ),
          ),
        ),
      );
      final field = find.byType(EditableText);
      await tester.showKeyboard(field);
      const draft = TextEditingValue(
        text: '当前草稿',
        selection: TextSelection(baseOffset: 2, extentOffset: 3),
        composing: TextRange(start: 1, end: 3),
      );
      tester.testTextInput.updateEditingValue(draft);
      await tester.pump();
      final editor = tester.state<EditableTextState>(field);
      epoch.value++;
      await tester.pump();
      for (final wait in [80, 110, 210]) {
        await tester.pump(Duration(milliseconds: wait));
        expect(tester.state<EditableTextState>(field), same(editor));
        expect(tester.widget<EditableText>(field).controller.value, draft);
        expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      }
    });

    testWidgets('磁吸、速度形变与分层视差零异常渲染与交互', (tester) async {
      int? snappedIndex;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Column(
                children: <Widget>[
                  SizedBox(
                    height: 120,
                    child: Center(
                      child: OxMagneticSnap(
                        anchors: const <Offset>[
                          Offset(-100, 0),
                          Offset.zero,
                          Offset(100, 0),
                        ],
                        onSnapped: (i) => snappedIndex = i,
                        child: const SizedBox(
                          width: 36,
                          height: 36,
                          child: Text('M'),
                        ),
                      ),
                    ),
                  ),
                  const OxVelocityDeform(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('deform'),
                    ),
                  ),
                  const SizedBox(
                    height: 100,
                    child: OxLayeredParallax(
                      backLayer: ColoredBox(color: Color(0xFFEEE8DB)),
                      midLayer: Center(child: Text('mid')),
                      frontLayer: Center(child: Text('front')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('M'), findsOneWidget);
      expect(find.text('deform'), findsOneWidget);
      expect(find.text('front'), findsOneWidget);

      await tester.drag(find.text('M'), const Offset(95, 0));
      await tester.pumpAndSettle();
      expect(snappedIndex, equals(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('液态指示器、滚动聚焦、弹性碰撞画布与手势转场零异常渲染', (tester) async {
      final swipeController = AnimationController(
        vsync: const TestVSync(),
        value: 1.0,
      );
      addTearDown(swipeController.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: SingleChildScrollView(
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      height: 44,
                      width: 240,
                      child: Stack(
                        children: <Widget>[
                          OxLiquidIndicator(
                            targetStart: 0,
                            baseExtent: 80,
                            minBound: 0,
                            maxBound: 240,
                            builder: (context, span) => Positioned(
                              left: span.start,
                              top: 0,
                              bottom: 0,
                              width: span.extent,
                              child: const ColoredBox(color: Color(0xFF9E3B24)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    OxScrollFocusStrip(
                      itemCount: 3,
                      height: 100,
                      itemBuilder: (context, i, focus) => Center(
                        child: Text('card-$i'),
                      ),
                    ),
                    OxCollisionCanvas(
                      height: 120,
                      initialNodes: <OxCollisionNode>[
                        OxCollisionNode(
                          id: 'a',
                          label: '大球',
                          radius: 26,
                          position: const Offset(80, 60),
                        ),
                        OxCollisionNode(
                          id: 'b',
                          label: '小球',
                          radius: 18,
                          position: const Offset(160, 60),
                        ),
                      ],
                      nodeBuilder: (context, node, dragging) => SizedBox(
                        width: node.radius * 2,
                        height: node.radius * 2,
                        child: Center(child: Text(node.label)),
                      ),
                    ),
                    OxSwipeBackGestureDetector(
                      controller: swipeController,
                      onCommitPop: () {},
                      child: const SizedBox(
                        height: 48,
                        child: Center(child: Text('swipe-content')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('card-0'), findsOneWidget);
      expect(find.text('大球'), findsOneWidget);
      expect(find.text('小球'), findsOneWidget);
      expect(find.text('swipe-content'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxSpringCounter、OxFillProgressCard、OxExpandableTrayCard 与 OxCopyFeedbackButton 交互正常', (
      tester,
    ) async {
      var copied = false;
      var expanded = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return Column(
                    children: <Widget>[
                      OxSpringCounter(
                        value: 128,
                        formatter: (v) => '${v.round()} tok',
                      ),
                      const OxFillProgressCard(
                        progress: 0.5,
                        backgroundColor: Color(0xFF1E1914),
                        fillColor: Color(0xFF9E3B24),
                        borderColor: Color(0xFF3F372F),
                        child: Text('todo-progress'),
                      ),
                      OxExpandableTrayCard(
                        unifiedShell: true,
                        trayLabelAlignment: MainAxisAlignment.start,
                        headerCard: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('header'),
                        ),
                        trayLabel: expanded ? '收起明细' : '展开明细',
                        trayBody: const Text('tray-body'),
                        expanded: expanded,
                        onToggle: () => setState(() => expanded = !expanded),
                        trayColor: const Color(0xFFFFFDF9),
                        borderColor: const Color(0xFFD7CDBA),
                      ),
                      OxCopyFeedbackButton(
                        idleIcon: const Text('复制'),
                        copiedIcon: const Text('已复制'),
                        onCopy: () => copied = true,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('128 tok'), findsOneWidget);
      expect(find.text('todo-progress'), findsOneWidget);
      expect(find.text('tray-body'), findsNothing);

      await tester.tap(find.text('展开明细'));
      await tester.pumpAndSettle();
      expect(find.text('tray-body'), findsOneWidget);

      await tester.tap(find.text('复制'));
      await tester.pump();
      expect(copied, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxSpringProgressBar 分段刻度与 OxWaveformScrubBar 分簇波纹零异常渲染', (
      tester,
    ) async {
      double scrubValue = 0.25;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: <Widget>[
                    const OxSpringProgressBar(
                      value: 0.42,
                      trackColor: Color(0xFFE8E0D1),
                      fillColor: Color(0xFF9E3B24),
                      segments: 6,
                      minVisibleFraction: 0.06,
                    ),
                    const SizedBox(height: 16),
                    OxWaveformScrubBar(
                      amplitudes: const <double>[
                        0.4, 0.8, 0.5, 0.7, 0.6, 0.9, 0.3, 0.7, 0.5,
                      ],
                      progress: scrubValue,
                      activeColor: const Color(0xFF181816),
                      inactiveColor: const Color(0x5542413D),
                      groupCount: 3,
                      onChanged: (v) => scrubValue = v,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(OxSpringProgressBar), findsOneWidget);
      expect(find.byType(OxWaveformScrubBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxAnimatedSize 在减弱动效与正常动效下切换高度均零异常', (tester) async {
      for (final reduce in const <bool>[true, false]) {
        var tall = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OxMotionScope(
                config: OxMotionConfig(reduceMotion: reduce),
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return Column(
                      children: <Widget>[
                        GestureDetector(
                          onTap: () => setState(() => tall = !tall),
                          child: const Text('toggle-size'),
                        ),
                        OxAnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          child: SizedBox(
                            height: tall ? 96 : 24,
                            child: Text(tall ? 'tall-box' : 'short-box'),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );

        expect(find.text('short-box'), findsOneWidget);
        await tester.tap(find.text('toggle-size'));
        await tester.pumpAndSettle();
        expect(find.text('tall-box'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('OxSkeletonShimmer 与 OxInteractivePhysicsCard 响应减弱动效与点击', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Column(
                children: <Widget>[
                  const OxSkeletonShimmer(
                    baseColor: Color(0xFFE8E0D1),
                    highlightColor: Color(0x80FFFFFF),
                    child: SizedBox(width: 140, height: 18),
                  ),
                  OxInteractivePhysicsCard(
                    onTap: () => tapped = true,
                    child: const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('physics-card'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.byType(OxSkeletonShimmer), findsOneWidget);
      await tester.tap(find.text('physics-card'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('流光两次扫过之间停止绘制，关闭动效时取消下一次扫描', (tester) async {
      Widget surface({bool reduceMotion = false}) => MaterialApp(
        home: OxMotionScope(
          config: OxMotionConfig(reduceMotion: reduceMotion),
          child: const Center(
            child: OxSkeletonShimmer(
              period: Duration(milliseconds: 500),
              pauseBetweenSweeps: Duration(seconds: 1),
              baseColor: Color(0xFFE8E0D1),
              highlightColor: Color(0xFF7C2A17),
              child: SizedBox(width: 140, height: 18),
            ),
          ),
        ),
      );

      await tester.pumpWidget(surface());
      final sweep = find.descendant(
        of: find.byType(OxSkeletonShimmer),
        matching: find.byType(AnimatedBuilder),
      );
      final phase =
          tester.widget<AnimatedBuilder>(sweep).listenable as Animation<double>;
      await tester.pump(const Duration(milliseconds: 250));
      expect(phase.value, greaterThan(0));
      expect(phase.value, lessThan(1));
      await tester.pump(const Duration(milliseconds: 270));
      expect(phase.value, 1);
      expect(phase.status, AnimationStatus.completed);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(phase.value, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 250));
      expect(phase.value, greaterThan(0));
      expect(phase.value, lessThan(1));
      await tester.pump(const Duration(milliseconds: 270));
      expect(phase.value, 1);
      expect(phase.status, AnimationStatus.completed);
      await tester.pumpWidget(surface(reduceMotion: true));
      await tester.pump(const Duration(seconds: 2));
      expect(sweep, findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxDragDismissSheet 达到阈值触发关闭，未达阈值回弹，OxParallaxHeader 零异常', (
      tester,
    ) async {
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Column(
                children: <Widget>[
                  const OxParallaxHeader(
                    height: 84,
                    scrollOffset: 36,
                    background: ColoredBox(color: Color(0xFFEEE8DB)),
                    foreground: Center(child: Text('parallax-title')),
                  ),
                  Expanded(
                    child: OxDragDismissSheet(
                      dismissThreshold: 80,
                      onDismiss: () => dismissed = true,
                      child: const SizedBox(
                        width: double.infinity,
                        height: 220,
                        child: Center(child: Text('drag-sheet')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('parallax-title'), findsOneWidget);
      // 轻拉未达阈值不应触发关闭
      await tester.drag(find.text('drag-sheet'), const Offset(0, 24));
      await tester.pumpAndSettle();
      expect(dismissed, isFalse);

      // 下拉超过阈值应触发关闭
      await tester.drag(find.text('drag-sheet'), const Offset(0, 140));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxSpringSwitch 支持点按与拖拽切换，OxSpringBadge 响应显隐与计数脉冲', (
      tester,
    ) async {
      var switched = false;
      var count = 1;
      var badgeVisible = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: false),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return Column(
                    children: <Widget>[
                      OxSpringSwitch(
                        value: switched,
                        semanticLabel: '物理弹簧开关',
                        activeTrackColor: const Color(0xFF9E3B24),
                        inactiveTrackColor: const Color(0xFFD7CDBA),
                        thumbColor: const Color(0xFFFFFFFF),
                        onChanged: (next) => setState(() => switched = next),
                      ),
                      GestureDetector(
                        onTap: () => setState(() => count += 1),
                        child: OxSpringBadge(
                          label: '$count 次',
                          visible: badgeVisible,
                          dotColor: const Color(0xFF245B32),
                          backgroundColor: const Color(0xFFF3ECE0),
                          foregroundColor: const Color(0xFF221D18),
                          borderColor: const Color(0xFFD7CDBA),
                        ),
                      ),
                      GestureDetector(
                        onTap: () =>
                            setState(() => badgeVisible = !badgeVisible),
                        child: const Text('toggle-badge'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(switched, isFalse);
      expect(find.text('1 次'), findsOneWidget);

      // 点按切换开关
      await tester.tap(find.byType(OxSpringSwitch));
      await tester.pumpAndSettle();
      expect(switched, isTrue);

      // 向左拖拽关闭开关
      await tester.drag(find.byType(OxSpringSwitch), const Offset(-42, 0));
      await tester.pumpAndSettle();
      expect(switched, isFalse);

      // 徽章计数更新与显隐切换
      await tester.tap(find.text('1 次'));
      await tester.pumpAndSettle();
      expect(find.text('2 次'), findsOneWidget);

      await tester.tap(find.text('toggle-badge'));
      await tester.pumpAndSettle();
      expect(find.text('2 次'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxElasticAccordion 安全展开收起，OxTactileDetentBar 支持离散刻度点击吸附', (
      tester,
    ) async {
      var expanded = false;
      var detentIdx = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: <Widget>[
                        OxElasticAccordion(
                          title: '高级物理参数',
                          subtitle: '阻尼与刚度设定',
                          expanded: expanded,
                          onToggle: () => setState(() => expanded = !expanded),
                          body: const Text('accordion-detail'),
                        ),
                        const SizedBox(height: 16),
                        OxTactileDetentBar(
                          steps: const <String>['0.0', '0.3', '0.7', '1.0'],
                          selectedIndex: detentIdx,
                          activeColor: const Color(0xFF9E3B24),
                          trackColor: const Color(0xFFE0D7C8),
                          tickColor: const Color(0xFF7B7266),
                          onChanged: (idx) => setState(() => detentIdx = idx),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('accordion-detail'), findsNothing);
      await tester.tap(find.text('高级物理参数'));
      await tester.pumpAndSettle();
      expect(find.text('accordion-detail'), findsOneWidget);

      await tester.tap(find.text('1.0'));
      await tester.pumpAndSettle();
      expect(detentIdx, equals(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('离散滑块拖动期间预览，松手或使用键盘与读屏时提交', (tester) async {
      var selected = 0;
      final changes = <int>[];
      const label = 'Thinking Effort';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: StatefulBuilder(
                builder: (context, setState) => OxTactileDetentBar(
                  steps: const ['auto', 'medium', 'high'],
                  selectedIndex: selected,
                  activeColor: Colors.brown,
                  trackColor: Colors.black12,
                  tickColor: Colors.black54,
                  semanticLabel: label,
                  commitOnRelease: true,
                  showStepLabels: false,
                  onChanged: (index) {
                    changes.add(index);
                    setState(() => selected = index);
                  },
                ),
              ),
            ),
          ),
        ),
      ));
      final track = tester.getRect(find.byType(OxTactileDetentBar));
      final start = track.centerLeft + const Offset(14, 0);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(44, 0));
      await gesture.moveBy(const Offset(156, 0));
      await tester.pump();
      expect(find.text('high'), findsOneWidget);
      expect(changes, isEmpty);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.text('auto'), findsOneWidget);
      expect(changes, isEmpty);

      await tester.dragFrom(start, const Offset(206, 0));
      await tester.pumpAndSettle();
      expect(changes, [2]);
      final slider = find.bySemanticsLabel(label);
      expect(tester.getSemantics(slider).value, 'high');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(slider).value, 'medium');
      tester.semantics.performAction(
        find.semantics.byLabel(label),
        SemanticsAction.decrease,
      );
      await tester.pumpAndSettle();
      expect(changes, [2, 1, 0]);
      expect(tester.getSemantics(slider).value, 'auto');
    });

    testWidgets('OxSpringStepper 支持步进增减、边界钳制与自定义格式化', (tester) async {
      var val = 5000;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return Center(
                    child: OxSpringStepper(
                      value: val,
                      min: 4000,
                      max: 6000,
                      step: 1000,
                      formatValue: (v) => '$v 行',
                      onChanged: (next) => setState(() => val = next),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('5000 行'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('增加'));
      await tester.pumpAndSettle();
      expect(val, equals(6000));
      expect(find.text('6000 行'), findsOneWidget);

      // 已触达上限后点击增加不越界
      await tester.tap(find.bySemanticsLabel('增加'));
      await tester.pumpAndSettle();
      expect(val, equals(6000));

      await tester.tap(find.bySemanticsLabel('减少'));
      await tester.pumpAndSettle();
      expect(val, equals(5000));
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxSpringReveal 支持物理入场、减弱动效零计时器与提前卸载安全', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: OxMotionConfig(reduceMotion: true),
              child: OxSpringReveal(
                delay: Duration(milliseconds: 120),
                child: Text('instant-reveal'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('instant-reveal'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: OxMotionConfig(reduceMotion: false),
              child: OxSpringReveal(
                delay: Duration(milliseconds: 80),
                child: Text('spring-reveal'),
              ),
            ),
          ),
        ),
      );
      // 提前卸载验证计时器自动取消，无残留异常
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);
    });
  });
}
