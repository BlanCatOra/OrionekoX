import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';

void main() {
  group('ox_glass 材质组件库', () {
    test('OxConcentricRadius 正确计算嵌套内圆角', () {
      expect(OxConcentricRadius.compute(16, 4), equals(12.0));
      expect(OxConcentricRadius.compute(8, 12, minRadius: 2.0), equals(2.0));
    });

    testWidgets('OxGlassSurface 支持三级模糊与关闭回退渲染', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                OxGlassSurface(
                  tier: OxGlassBlurTier.none,
                  padding: EdgeInsets.all(12),
                  child: Text('none'),
                ),
                OxGlassSurface(
                  tier: OxGlassBlurTier.staticBlur,
                  padding: EdgeInsets.all(12),
                  child: Text('staticBlur'),
                ),
                OxGlassSurface(
                  tier: OxGlassBlurTier.live,
                  padding: EdgeInsets.all(12),
                  child: Text('live'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('none'), findsOneWidget);
      expect(find.text('staticBlur'), findsOneWidget);
      expect(find.text('live'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'OxFloatingDock、OxPaperNoiseOverlay、OxLuminousDivider 与 OxDashedBorderBox 零异常渲染',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: OxPaperNoiseOverlay(opacity: 0.04),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        OxDashedBorderBox(
                          borderColor: Color(0xFF7B7060),
                          padding: EdgeInsets.all(12),
                          child: Text('dashed'),
                        ),
                        OxLuminousDivider(color: Color(0xFFD7CDBA)),
                        OxTiltSpecularCard(
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('specular'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: OxFloatingDock(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: <Widget>[
                          Text('Esc'),
                          Text('Ctrl'),
                          Text('Tab'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('dashed'), findsOneWidget);
        expect(find.text('specular'), findsOneWidget);
        expect(find.text('Esc'), findsOneWidget);
        expect(find.text('Tab'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('OxFrostedSheetSurface 支持拖拽指示条与毛玻璃回退渲染', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: OxFrostedSheetSurface(
                tintColor: Color(0xF2FCF9F2),
                fallbackColor: Color(0xFFFFFDF9),
                borderColor: Color(0xFFD8CEBC),
                highlightColor: Color(0xE6FFFFFF),
                shadowColor: Color(0x18000000),
                showDragHandle: true,
                safeBottom: true,
                padding: EdgeInsets.all(16),
                child: Text('sheet-body'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('sheet-body'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxGlassPill 与 OxAdaptiveCardShell 支持点击回调、状态点与同心圆角推导', (
      tester,
    ) async {
      var pillTapped = false;
      const shell = OxAdaptiveCardShell(
        backgroundColor: Color(0xFFFFFDF9),
        borderColor: Color(0xFFD7CDBA),
        rimHighlightColor: Color(0xD9FFFFFF),
        shadowColor: Color(0x1248321A),
        outerRadius: 18,
        paperNoiseOpacity: 0.04,
        child: Text('shell-content'),
      );
      expect(shell.innerRadiusFor(6), equals(BorderRadius.circular(12)));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                OxGlassPill(
                  label: 'Ox 助手 · gpt-4.1',
                  dotColor: const Color(0xFF245B32),
                  trailingIcon: Icons.keyboard_arrow_down_rounded,
                  onTap: () => pillTapped = true,
                ),
                const SizedBox(height: 12),
                shell,
              ],
            ),
          ),
        ),
      );

      expect(find.text('Ox 助手 · gpt-4.1'), findsOneWidget);
      expect(find.text('shell-content'), findsOneWidget);
      await tester.tap(find.text('Ox 助手 · gpt-4.1'));
      expect(pillTapped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxSpotlightSurface 与 OxGlassHeaderBar 在交互与回退渲染下零异常', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                OxGlassHeaderBar(
                  title: '记忆工作台',
                  subtitle: 'SQLite FTS5 本地索引',
                  tintColor: Color(0xF5F4EFE5),
                  fallbackColor: Color(0xFFFFFDF9),
                  borderColor: Color(0xFFD7CDBA),
                  trailing: Text('操作'),
                ),
                SizedBox(height: 12),
                OxSpotlightSurface(
                  glowColor: Color(0x28FFFFFF),
                  child: SizedBox(
                    width: 240,
                    height: 96,
                    child: Center(child: Text('spotlight-body')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('记忆工作台'), findsOneWidget);
      expect(find.text('SQLite FTS5 本地索引'), findsOneWidget);
      expect(find.text('spotlight-body'), findsOneWidget);
      await tester.drag(find.text('spotlight-body'), const Offset(40, 10));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxGlassSegmentedTrack 支持同心胶囊滑移，OxAdaptiveBackdropScrim 支持遮罩点击关闭', (
      tester,
    ) async {
      var selected = 'paper';
      var scrimTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: <Widget>[
                OxAdaptiveBackdropScrim(
                  baseColor: const Color(0xFF0A0D14),
                  opacity: 0.45,
                  blurSigma: 4.0,
                  onTap: () => scrimTapped = true,
                ),
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        return OxGlassSegmentedTrack<String>(
                          options: const <OxGlassSegmentOption<String>>[
                            OxGlassSegmentOption(
                              value: 'paper',
                              label: '纸墨',
                              icon: Icons.menu_book_outlined,
                            ),
                            OxGlassSegmentOption(
                              value: 'glass',
                              label: '玻璃',
                              icon: Icons.blur_on_rounded,
                            ),
                            OxGlassSegmentOption(
                              value: 'mono',
                              label: '终端',
                              icon: Icons.terminal_rounded,
                            ),
                          ],
                          selectedValue: selected,
                          trackTint: const Color(0xFFF3EFE6),
                          trackBorderColor: const Color(0xFFD7CDBA),
                          activePillColor: const Color(0xFFFFFFFF),
                          activeTextColor: const Color(0xFF1F1A15),
                          inactiveTextColor: const Color(0xFF6B6258),
                          onChanged: (next) => setState(() => selected = next),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('纸墨'), findsOneWidget);
      await tester.tap(find.text('终端'));
      await tester.pumpAndSettle();
      expect(selected, equals('mono'));

      await tester.tapAt(const Offset(10, 400));
      await tester.pump();
      expect(scrimTapped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxAmbientHaloBackdrop 与 OxGlassBottomBar 零异常渲染且不拦截手势', (
      tester,
    ) async {
      var barActionTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: <Widget>[
                const OxAmbientHaloBackdrop(
                  color: Color(0xFF3E68D8),
                  diameter: 280,
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: OxGlassBottomBar(
                    tintColor: const Color(0xCC121722),
                    fallbackColor: const Color(0xFF121722),
                    borderColor: const Color(0x33FFFFFF),
                    child: GestureDetector(
                      onTap: () => barActionTapped = true,
                      child: const Center(child: Text('继续操作')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(OxAmbientHaloBackdrop), findsOneWidget);
      expect(find.text('继续操作'), findsOneWidget);
      await tester.tap(find.text('继续操作'));
      await tester.pump();
      expect(barActionTapped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxMaterialBevelFrame 在深浅主题下正确绘制双色倒角外框', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                OxMaterialBevelFrame(
                  backgroundColor: Color(0xFFF4F1EA),
                  isDark: false,
                  padding: EdgeInsets.all(12),
                  child: Text('light-bevel'),
                ),
                OxMaterialBevelFrame(
                  backgroundColor: Color(0xFF141821),
                  isDark: true,
                  padding: EdgeInsets.all(12),
                  child: Text('dark-bevel'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(OxMaterialBevelFrame), findsNWidgets(2));
      expect(find.text('light-bevel'), findsOneWidget);
      expect(find.text('dark-bevel'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxGlassMetricTile 渲染倒角计量卡并响应点击回调', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: OxGlassMetricTile(
                eyebrow: 'LOCAL MEMORY',
                value: '128 条',
                caption: 'SQLite FTS5 就绪',
                leadingIcon: Icons.auto_stories_outlined,
                backgroundColor: const Color(0xFFFFFDF9),
                foregroundColor: const Color(0xFF1F1A15),
                mutedColor: const Color(0xFF6B6258),
                accentColor: const Color(0xFF9E3B24),
                onTap: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('LOCAL MEMORY'), findsOneWidget);
      expect(find.text('128 条'), findsOneWidget);
      await tester.tap(find.text('128 条'));
      await tester.pump();
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
