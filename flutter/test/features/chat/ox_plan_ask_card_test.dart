import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_ask_card.dart';
import 'package:ox_chat/ox_chat.dart' show OxPlanQuestionnaire;

void main() {
  for (final reduced in [false, true]) {
    testWidgets('计划问答换题、选中和发送状态使用系统动效偏好（减弱动效 $reduced）', (tester) async {
      final semantics = tester.ensureSemantics();
      final questions = OxPlanQuestionnaire.parse('''
<planask>
<title>整理目录</title>
<question id="q1"><title>处理顺序</title><option id="a">先核对</option><option id="b">先分类</option></question>
<question id="q2"><title>结果位置</title><option id="a">留在本地</option><option id="b">共享目录</option></question>
</planask>''')!;
      final written = Completer<bool>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: OxMotionConfig(reduceMotion: reduced),
              child: SingleChildScrollView(
                child: OxPlanAskCard(
                  questions: questions,
                  onSubmit: (answers, confirm) {
                    expect(answers, {'q1': '先核对', 'q2': '共享目录'});
                    confirm();
                    return written.future;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('先核对'));
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel('先核对')),
        isSemantics(
          label: '先核对',
          hasCheckedState: true,
          isChecked: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.text('下一题'));
      await tester.pump();
      expect(find.text('处理顺序'), findsNothing);
      expect(find.text('结果位置'), findsOneWidget);
      final fade = find.descendant(
        of: find.byType(OxFadeSlideIn),
        matching: find.byType(Opacity),
      );
      if (reduced) {
        expect(fade, findsNothing);
      } else {
        expect(tester.widget<Opacity>(fade).opacity, lessThan(1));
        await tester.pumpAndSettle();
        expect(tester.widget<Opacity>(fade).opacity, 1);
      }
      await tester.tap(find.text('共享目录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('提交答复'));
      await tester.pump();
      final feedback = find.byType(OxStatusMorph);
      expect(
        tester.widget<OxStatusMorph>(feedback).phase,
        OxStatusPhase.running,
      );
      expect(find.text('发送答复中'), findsOneWidget);
      written.complete(true);
      await tester.pumpAndSettle();
      expect(
        tester.widget<OxStatusMorph>(feedback).phase,
        OxStatusPhase.success,
      );
      expect(find.text('答复已发送'), findsOneWidget);
      expect(find.text('提交答复'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }
}
