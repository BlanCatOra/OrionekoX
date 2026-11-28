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
    final role = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.role == SemanticsRole.progressBar,
    );
    final fill = find.descendant(
      of: bar,
      matching: find.byType(FractionallySizedBox),
    );

    for (final progress in [0.24, 0.72, 1.0]) {
      await pumpLoadingState(tester, motion: motion, progress: progress);
      expect(find.text('${(progress * 100).round()}%'), findsOneWidget);
      expect(
        tester.widget<Semantics>(role).properties.value,
        '${(progress * 100).round()}',
      );
      expect(
        tester.getSize(fill).width,
        closeTo(tester.getSize(bar).width * progress, 0.01),
      );
    }

    await pumpLoadingState(tester, motion: motion, progress: double.nan);
    expect(role, findsNothing);
    expect(find.text('读取文件'), findsOneWidget);
  });

  testWidgets('状态交接时只朗读当前文案，窄屏大字版面可换行', (tester) async {
    final semantics = tester.ensureSemantics();

    Future<void> show(String label) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 176,
              child: OxInlineTextMorph(text: label, maxLines: null),
            ),
          ),
        ),
      ),
    );
    try {
      await show('正在传输附件');
      expect(find.bySemanticsLabel('正在传输附件'), findsOneWidget);
      await show('等待主机确认附件');
      await tester.pump(const Duration(milliseconds: 75));
      expect(find.bySemanticsLabel('等待主机确认附件'), findsOneWidget);
      expect(find.bySemanticsLabel('正在传输附件'), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('正在传输附件'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });
}
