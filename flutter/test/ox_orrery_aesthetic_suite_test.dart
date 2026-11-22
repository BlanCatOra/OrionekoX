import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/widgets/ox_acoustic_call_sheet.dart';
import 'package:orionekox/features/chat/widgets/ox_lunar_horizon_watermark.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/memory/widgets/ox_orrery_memory_canvas.dart';

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final hi = math.max(l1, l2);
  final lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

Widget _wrapOrrery(
  Widget child, {
  OxThemeVariant variant = OxThemeVariant.orreryAstral,
  OxMotionConfig motion = const OxMotionConfig(),
  double textScale = 1.0,
}) {
  return MaterialApp(
    home: OxThemeHost(
      controller: OxThemeController(variant),
      child: OxMotionScope(
        config: motion,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('星仪素纸主题与对比度契约', () {
    test('orreryAstral 核心文字与边框对比度达标', () {
      final t = OxThemes.of(OxThemeVariant.orreryAstral);
      final c = t.colors;

      expect(t.id, 'orrery_astral');
      expect(t.brightness, Brightness.light);
      expect(_contrastRatio(c.inkPrimary, c.canvas), greaterThanOrEqualTo(12.0));
      expect(_contrastRatio(c.inkSecondary, c.canvas), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(c.borderStrong, c.canvas), greaterThanOrEqualTo(3.0));
      expect(_contrastRatio(c.accentOn, c.accent), greaterThanOrEqualTo(10.0));
    });
  });

  group('星仪记忆投影与雕版星图组件', () {
    const sampleClusters = <OxOrreryCluster>[
      OxOrreryCluster(
        id: 'c1',
        romanIndex: 'I',
        code: 'PERMANENT ANCHOR',
        label: '常驻核心约束',
        count: 3,
        excerpts: <String>['统一使用 material_ui 包导入', '窄屏顶栏标题字号限制'],
        orbitAngle: -0.6,
        orbitRadiusFraction: 0.45,
      ),
      OxOrreryCluster(
        id: 'c2',
        romanIndex: 'II',
        code: 'RECENT SUMMARY',
        label: '近期活跃记忆',
        count: 5,
        excerpts: <String>['外观参数支持实时预览与回滚'],
        orbitAngle: 0.8,
        orbitRadiusFraction: 0.68,
      ),
    ];

    testWidgets('OxOrreryProjectorCanvas 支持投影与惯性月球检视切换', (tester) async {
      await tester.pumpWidget(
        _wrapOrrery(
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: OxOrreryProjectorCanvas(
                totalCount: 8,
                sinceLabel: 'LOCAL ARCHIVE · 8 SLICES',
                clusters: sampleClusters,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('KEPT IN MIND'), findsOneWidget);
      expect(find.text('常驻核心约束'), findsOneWidget);
      expect(find.text('月球检视'), findsOneWidget);

      // 星仪投影态下水平拨动轨道平面，惯性微调相位无异常
      await tester.drag(
        find.byKey(const ValueKey<String>('orrery_projector')),
        const Offset(75, 0),
      );
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('月球检视'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('返回星仪'), findsOneWidget);

      await tester.drag(
        find.byType(OxOrreryProjectorCanvas),
        const Offset(90, 0),
      );
      await tester.pump(const Duration(milliseconds: 240));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('返回星仪'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('月球检视'), findsOneWidget);
    });

    testWidgets('OxConstellationTimelineView 窄屏 360dp 1.3x 字体无溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const entries = <OxConstellationEntry>[
        OxConstellationEntry(
          romanNumeral: 'I',
          dateTag: '19:18 · 引用',
          title: 'M1 引用节点',
          description: '聊天工作台编译检查召回核心约束。',
          seed: 109,
          metaNote: 'ID m1',
        ),
        OxConstellationEntry(
          romanNumeral: 'II',
          dateTag: '上周 · 过期',
          title: 'M2 降权校准',
          description: '历史草稿已降权并归档。',
          seed: 146,
          metaNote: 'ID m2',
        ),
      ];

      await tester.pumpWidget(
        _wrapOrrery(
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: OxConstellationTimelineView(entries: entries),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.pump(const Duration(milliseconds: 180));

      expect(find.text('M1 引用节点'), findsOneWidget);
      expect(find.text('M2 降权校准'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MemoryWorkbenchPage 使用清晰三栏结构（记忆库/召回测试/向量模型）', (tester) async {
      await tester.pumpWidget(_wrapOrrery(const MemoryWorkbenchPage()));
      await tester.pump(const Duration(milliseconds: 180));

      expect(find.text('记忆库'), findsOneWidget);
      expect(find.byType(OxOrreryProjectorCanvas), findsNothing);
      await tester.tap(find.text('召回测试'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('检索'), findsOneWidget);

      await tester.tap(find.text('向量模型'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('重建索引'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('实时声波语音通话浮层与月面水印', () {
    testWidgets('OxAcousticCallSheet 计时、静音、书签与波形拖拽交互正常', (tester) async {
      var bookmarked = false;
      await tester.pumpWidget(
        _wrapOrrery(
          OxAcousticCallSheet(
            agentName: 'Orioneko',
            callSequence: 22,
            onBookmark: () => bookmarked = true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('Orioneko'), findsOneWidget);
      expect(find.text('ON THE LINE · N° 22'), findsOneWidget);
      expect(find.text('00:49'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('00:50'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('静音麦克风'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('-- dB'), findsOneWidget);
      expect(find.text('MUTED · STANDBY'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('收藏本次通话记录'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(bookmarked, isTrue);

      await tester.drag(find.byType(OxWaveformScrubBar), const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxLunarHorizonWatermark 正常渲染且不拦截手势', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrapOrrery(
          Scaffold(
            body: Stack(
              children: <Widget>[
                GestureDetector(
                  onTap: () => tapped = true,
                  child: const SizedBox.expand(child: Center(child: Text('底层画布'))),
                ),
                const Positioned.fill(
                  child: OxLunarHorizonWatermark(
                    inkColor: Color(0xFF181816),
                    opacity: 0.09,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('底层画布'));
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
