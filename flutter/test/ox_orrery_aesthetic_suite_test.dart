import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/widgets/ox_lunar_horizon_watermark.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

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

  group('记忆工作台结构与三栏切换', () {
    testWidgets('MemoryWorkbenchPage 使用清晰三栏结构（记忆库/召回测试/向量模型）', (tester) async {
      await tester.pumpWidget(_wrapOrrery(const MemoryWorkbenchPage()));
      await tester.pump(const Duration(milliseconds: 180));

      expect(find.text('记忆库'), findsOneWidget);
      await tester.tap(find.text('召回测试'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('检索'), findsOneWidget);

      await tester.tap(find.text('向量模型'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('重建索引'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('月面水印渲染', () {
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
