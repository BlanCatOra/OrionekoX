import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';

void main() {
  testWidgets('等待中切换动效偏好，保留操作状态并停止持续绘制', (tester) async {
    var taps = 0;
    Future<void> show(OxMotionConfig motion, {bool systemReduced = false}) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: systemReduced),
          child: OxMotionScope(
            config: motion,
            child: Column(children: [
              const OxBlueFlutedGlassBanner(label: '正在建立连接…'),
              OxButton(label: '保存', busy: true, onPressed: () => taps++),
            ]),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    const normal = OxMotionConfig();
    await show(normal);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    for (final (config, systemReduced) in [
      (const OxMotionConfig(reduceMotion: true), false),
      (const OxMotionConfig(enabled: false), false),
      (normal, true),
    ]) {
      await show(config, systemReduced: systemReduced);
      expect(find.text('正在建立连接…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.tap(find.text('保存'));
      expect(taps, 0);
    }
    await show(normal);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
  });
}
