import 'dart:ui' show SemanticsRole;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_states.dart';
import 'package:ox_motion/ox_motion.dart';

Future<void> pumpLoadingState(
  WidgetTester tester, {
  OxMotionConfig motion = const OxMotionConfig(),
  double? progress,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: OxMotionScope(
        config: motion,
        child: ListView(
          children: [
            OxLoadingState(title: '正在同步', stage: '读取文件', progress: progress),
          ],
        ),
      ),
    ),
  );
}

void main() {
  for (final (preference, motion, systemReduced) in const [
    ('应用减弱动效', OxMotionConfig(reduceMotion: true), false),
    ('应用关闭动效', OxMotionConfig(enabled: false), false),
    ('系统减弱动效', OxMotionConfig(), true),
  ]) {
    testWidgets('$preference时不定进度条静止，恢复后继续滚动', (tester) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final track = find.byWidgetPredicate(
        (w) =>
            w is Semantics && w.properties.role == SemanticsRole.loadingSpinner,
      );

      await pumpLoadingState(tester);
      await tester.pump(const Duration(milliseconds: 300));
      final bounds = tester.getRect(track);
      expect(bounds.height, 6);
      expect(tester.binding.hasScheduledFrame, isTrue);

      if (systemReduced) {
        dispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await tester.pump();
      } else {
        await pumpLoadingState(tester, motion: motion);
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.getRect(track), bounds);
      expect(tester.widget<Semantics>(track).properties.value, isNull);
      expect(find.text('正在同步'), findsOneWidget);
      expect(find.text('读取文件'), findsOneWidget);

      if (systemReduced) {
        dispatcher.clearAccessibilityFeaturesTestValue();
        await tester.pump();
      } else {
        await pumpLoadingState(tester);
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.binding.hasScheduledFrame, isTrue);
    });
  }

  testWidgets('减弱动效时已知进度按实际数值更新填充和百分比', (tester) async {
    const motion = OxMotionConfig(reduceMotion: true);
    final bar = find.byType(OxSpringProgressBar);
    final fill = find.descendant(
      of: bar,
      matching: find.byType(FractionallySizedBox),
    );

    for (final progress in [0.24, 0.72, 1.0]) {
      await pumpLoadingState(tester, motion: motion, progress: progress);
      expect(find.text('${(progress * 100).round()}%'), findsOneWidget);
      expect(
        tester.getSize(fill).width,
        closeTo(tester.getSize(bar).width * progress, 0.01),
      );
    }
  });
}
