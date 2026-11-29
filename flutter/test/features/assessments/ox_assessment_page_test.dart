import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_store.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/assessments/ox_assessment_page.dart';
import 'package:orionekox/features/settings/user_profile_sheet.dart';

const _id = 'ipip-neo-120';

void main() {
  testWidgets('从个人资料开始答题，退出后续答并修改已保存题目', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => OxUserProfileSheet.show(context, providers),
              child: const Text('打开个人资料'),
            ),
          ),
        ),
      ),
    );

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('打开个人资料'));
    await tap(find.text('心理测评'));
    await tap(find.text('大五人格自测'));
    await tap(find.text('开始作答'));
    expect(find.text('为很多事情感到担心'), findsOneWidget);
    await tap(find.byKey(const ValueKey('assessment-option-4')));
    expect((await providers.assessmentStore.load(_id))!.answers, isEmpty);
    await tap(find.text('保存并继续'));
    expect(find.text('很容易交到朋友'), findsOneWidget);
    expect((await providers.assessmentStore.load(_id))!.answers, {1: 4});

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('已作答 1 / 120 题'), findsOneWidget);
    await tap(find.text('修改答案'));
    await tap(find.byKey(const ValueKey('assessment-answer-1')));
    expect(find.text('为很多事情感到担心'), findsOneWidget);
    await tap(find.byKey(const ValueKey('assessment-option-2')));
    await tap(find.text('保存修改'));
    expect(find.text('第 1 题 · 比较不准确'), findsOneWidget);
    expect((await providers.assessmentStore.load(_id))!.answers, {1: 2});
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(find.text('继续作答'));
    expect(find.text('很容易交到朋友'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('完成后只在确认时共享五维摘要', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    final store = OxAssessmentStore(null);
    var run = await store.start(_id);
    for (final item in run.definition.items) {
      run = await store.answer(
        _id,
        runId: run.runId,
        expectedRevision: run.revision,
        itemId: item.id,
        value: 3,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: OxAssessmentPage(store: store, instrumentId: _id),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('查看结果'), findsOneWidget);
    await tester.tap(find.text('查看结果'));
    await tester.pumpAndSettle();
    expect(find.text('72 分（24–120）'), findsWidgets);
    expect(await store.sharedSummary(_id), isNull);
    final toggle = find.byType(OxSwitch);
    await tester.scrollUntilVisible(toggle, 200);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await store.sharedSummary(_id), isNull);
    expect(find.text('允许 Agent 读取结果摘要？'), findsOneWidget);
    await tester.tap(find.text('允许读取'));
    await tester.pumpAndSettle();
    expect((await store.sharedSummary(_id))!.domains, hasLength(5));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await store.sharedSummary(_id), isNull);
    expect(tester.takeException(), isNull);
  });
}
