import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';

void main() {
  Widget wrap(Widget child, {bool reduceMotion = false}) {
    return MaterialApp(
      home: OxMotionScope(
        config: OxMotionConfig(reduceMotion: reduceMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    );
  }

  group('物理触感与材质组件契约', () {
    testWidgets('OxCopyFeedbackButton 点击后翻转为对勾并弹出已复制，定时后复位', (tester) async {
      var copiedCount = 0;
      await tester.pumpWidget(
        wrap(
          OxCopyFeedbackButton(
            idleIcon: const Icon(Icons.content_copy_rounded, key: ValueKey('idle')),
            copiedIcon: const Icon(Icons.check_rounded, key: ValueKey('copied')),
            feedbackDuration: const Duration(milliseconds: 500),
            onCopy: () => copiedCount += 1,
          ),
        ),
      );

      expect(find.byKey(const ValueKey('idle')), findsOneWidget);
      await tester.tap(find.byType(OxCopyFeedbackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(copiedCount, 1);
      expect(find.byKey(const ValueKey('copied')), findsOneWidget);
      expect(find.text('已复制'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('idle')), findsOneWidget);
    });

    testWidgets('OxErrorShake 触发微震并平滑展示/隐藏错误提示，减弱动态下不阻塞', (tester) async {
      var epoch = 0;
      String? error;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return wrap(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  OxErrorShake(
                    shakeEpoch: epoch,
                    errorText: error,
                    child: const SizedBox(width: 160, height: 40),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      epoch += 1;
                      error = '请输入合法地址';
                    }),
                    child: const Text('trigger'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => error = null),
                    child: const Text('clear'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      expect(find.text('请输入合法地址'), findsNothing);
      await tester.tap(find.text('trigger'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('请输入合法地址'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('clear'));
      await tester.pumpAndSettle();
      expect(find.text('请输入合法地址'), findsNothing);
    });

    testWidgets('OxRadialThemeReveal 在减弱动态下直接执行状态切换且无异常', (tester) async {
      final ctrl = OxRadialThemeRevealController();
      var dark = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return wrap(
              reduceMotion: true,
              OxRadialThemeReveal(
                controller: ctrl,
                child: GestureDetector(
                  onTap: () => ctrl.revealFrom(
                    const Offset(100, 100),
                    () => setState(() => dark = !dark),
                  ),
                  child: Text(dark ? 'DARK' : 'LIGHT'),
                ),
              ),
            );
          },
        ),
      );

      expect(find.text('LIGHT'), findsOneWidget);
      await tester.tap(find.text('LIGHT'));
      await tester.pumpAndSettle();
      expect(find.text('DARK'), findsOneWidget);
    });

    testWidgets('OxStaggeredTitleReveal 与 OxRollingCounter 渲染全部行与数字', (tester) async {
      await tester.pumpWidget(
        wrap(
          const Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              OxStaggeredTitleReveal(
                lines: <String>['第一行标题', '第二行副题'],
                style: TextStyle(fontSize: 20),
              ),
              OxRollingCounter(
                value: 146,
                suffix: ' 条',
                style: TextStyle(fontSize: 28),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('第一行标题'), findsOneWidget);
      expect(find.text('第二行副题'), findsOneWidget);
      expect(find.text('146 条'), findsOneWidget);
    });

    testWidgets('OxFillProgressCard / OxExpandableTrayCard / OxScrollCollapseFab 交互闭环', (tester) async {
      var progress = 0.4;
      var trayExpanded = false;
      var fabExpanded = true;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return wrap(
              SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    OxFillProgressCard(
                      progress: progress,
                      backgroundColor: const Color(0xFFFFFDF9),
                      fillColor: const Color(0x339E3B24),
                      borderColor: const Color(0xFFD7CDBA),
                      onTap: () => setState(() => progress = 1.0),
                      child: const Text('待办进度卡'),
                    ),
                    const SizedBox(height: 12),
                    OxExpandableTrayCard(
                      headerCard: const SizedBox(
                        height: 44,
                        child: Center(child: Text('主卡片')),
                      ),
                      trayLabel: '展开明细',
                      trayBody: const Text('托盘隐藏内容'),
                      expanded: trayExpanded,
                      onToggle: () =>
                          setState(() => trayExpanded = !trayExpanded),
                      trayColor: const Color(0xFFF5F0E6),
                      borderColor: const Color(0xFFD7CDBA),
                    ),
                    const SizedBox(height: 12),
                    OxScrollCollapseFab(
                      expanded: fabExpanded,
                      icon: const Icon(Icons.add_rounded),
                      label: '新建对话',
                      backgroundColor: const Color(0xFF9E3B24),
                      foregroundColor: const Color(0xFFFFFFFF),
                      onTap: () => setState(() => fabExpanded = !fabExpanded),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );

      await tester.tap(find.text('待办进度卡'));
      await tester.pumpAndSettle();
      expect(progress, 1.0);

      expect(find.text('托盘隐藏内容'), findsNothing);
      await tester.tap(find.text('展开明细'));
      await tester.pumpAndSettle();
      expect(find.text('托盘隐藏内容'), findsOneWidget);

      expect(find.text('新建对话'), findsOneWidget);
      await tester.tap(find.byType(OxScrollCollapseFab));
      await tester.pumpAndSettle();
      expect(find.text('新建对话'), findsNothing);
    });

    testWidgets('OxMagnifyDock 与 OxWaveformScrubBar 连续拖动反馈准确', (tester) async {
      var selected = -1;
      var scrubValue = 0.2;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return wrap(
              SizedBox(
                width: 280,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    OxMagnifyDock(
                      itemCount: 4,
                      onSelect: (i) => setState(() => selected = i),
                      itemBuilder: (_, i, _) => SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(child: Text('I$i')),
                      ),
                    ),
                    const SizedBox(height: 16),
                    OxWaveformScrubBar(
                      amplitudes: const <double>[0.3, 0.7, 0.9, 0.5, 0.8, 0.4],
                      progress: scrubValue,
                      activeColor: const Color(0xFF1E1914),
                      inactiveColor: const Color(0x441E1914),
                      onChanged: (v) => setState(() => scrubValue = v),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );

      await tester.tap(find.text('I2'));
      await tester.pumpAndSettle();
      expect(selected, 2);

      final barBox = tester.getRect(find.byType(OxWaveformScrubBar));
      await tester.tapAt(Offset(barBox.left + barBox.width * 0.75, barBox.center.dy));
      await tester.pump();
      expect(scrubValue, closeTo(0.75, 0.08));
    });

    testWidgets('ox_glass 材质组件与同心圆角数学关系正确', (tester) async {
      expect(OxConcentricRadius.compute(14.0, 6.0), 8.0);
      expect(OxConcentricRadius.compute(10.0, 12.0), 4.0);

      await tester.pumpWidget(
        wrap(
          const SizedBox(
            width: 240,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                OxTiltSpecularCard(
                  child: SizedBox(
                    width: 200,
                    height: 80,
                    child: Stack(
                      children: <Widget>[
                        Center(child: Text('3D 倾斜焦点卡')),
                        Positioned.fill(child: OxPaperNoiseOverlay()),
                      ],
                    ),
                  ),
                ),
                OxLuminousDivider(glowOpacity: 0.25),
                OxDashedBorderBox(
                  borderColor: Color(0xFF7B7060),
                  padding: EdgeInsets.all(12),
                  child: Text('虚线空态框'),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('3D 倾斜焦点卡'), findsOneWidget);
      expect(find.text('虚线空态框'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
