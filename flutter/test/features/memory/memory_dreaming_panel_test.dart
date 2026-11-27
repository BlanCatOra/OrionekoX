import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

void main() {
  testWidgets('从工作台查看三个来源，切换 Agent 后不能提交旧建议，暂停恢复后可确认及撤销', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    providers.upsertAgent(const OxAgentSummary(id: 'other', name: '另一位'));
    final store = providers.memoryStore;
    for (final agent in ['ox', 'other']) {
      for (var i = 0; i < 3; i++) {
        store.appendL0(
          agentId: agent,
          turnId: 'row-$i',
          sourceSession: 'book-$i',
          content: '给 $agent 的整理论据',
        );
      }
    }
    OxMemoryRecord? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(
            providers: providers,
            onOpenSource: (r) => opened = r,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('整理');
    await tap('开始整理');
    expect(find.text('给 ox 的整理论据'), findsOneWidget);
    await tap('查看 3 个来源');
    await tap('来源 2 · L0');
    expect(opened?.sourceTurnId, 'row-1');
    expect(opened?.agentId, 'ox');
    await tap('收起来源');
    final oldConfirm = tester
        .widget<OxButton>(find.widgetWithText(OxButton, '确认存为 L2'))
        .onPressed!;
    providers.setAgent('other');
    await tester.pumpAndSettle();
    oldConfirm();
    await tester.pumpAndSettle();
    expect(store.recordsOf('other').where((r) => r.isLongTerm), isEmpty);
    expect(store.recordsOf('ox').where((r) => r.isLongTerm), isEmpty);
    expect(find.text('给 ox 的整理论据'), findsNothing);
    providers.setAgent('ox');
    await tester.pumpAndSettle();
    await tap('暂停');
    await tap('继续整理');
    await tap('确认存为 L2');
    expect(
      store.recordsOf('ox').singleWhere((r) => r.isLongTerm).layer,
      OxMemoryLayer.l2,
    );
    await tap('撤销此次保存');
    expect(store.recordsOf('ox').where((r) => r.isLongTerm), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('后台草稿保留编辑与来源，关闭、空白及其他窗口修改都可恢复', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final store = providers.memoryStore;
    store.configureBackgroundDreaming(
      'ox',
      store.dreamingReview('ox'),
      enabled: true,
    );
    final epoch = store.dreamingRegistration('ox')!;
    final state = {
      'agents': [
        {'id': 'ox'},
      ],
      'chatSessions': [
        {'id': 's', 'agentId': 'ox'},
      ],
      'chatMessages': {
        's': [
          for (var i = 0; i < 50; i++)
            {
              'id': 'turn-$i',
              'isUser': true,
              'text': i < 3 ? '周末去散步' : '不同的原文 $i',
              'dreamingCompletion': ['ox', epoch],
            },
        ],
      },
    };
    for (var stage = 0; stage < 6; stage++) {
      expect(
        await store.advanceBackgroundDreaming(
          'ox',
          tier: 'standard',
          readChat: () => state,
          allowed: () async => true,
        ),
        isTrue,
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final control = find.text(label).last;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    final field = find.byType(EditableText);
    await tap('整理');
    await tap('编辑草稿');
    expect(find.bySemanticsLabel('关闭面板'), findsOneWidget);
    await tester.enterText(field, '  ');
    await tap('保存草稿');
    expect(find.text('草稿正文不能为空。'), findsOneWidget);
    await tester.enterText(field, '暂不保存');
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    final draft = store.dreamingReview('ox').background.drafts.single;
    expect(draft.editedText, isNull);

    await tap('编辑草稿');
    await tester.enterText(field, '本机手写草稿');
    store.editBackgroundDraft(
      'ox',
      store.dreamingReview('ox'),
      draft.digest,
      '来自另一窗口',
    );
    await tap('保存草稿');
    expect(tester.widget<EditableText>(field).controller.text, '本机手写草稿');
    expect(
      store.dreamingReview('ox').background.drafts.single.editedText,
      '来自另一窗口',
    );
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    await tap('编辑草稿');
    expect(tester.widget<EditableText>(field).controller.text, '来自另一窗口');
    await tester.enterText(field, '每天散步半小时');
    await tap('保存草稿');
    final saved = store.dreamingReview('ox').background.drafts.single;
    expect(saved.editedText, '每天散步半小时');
    expect(saved.sources.map((s) => s.turn), draft.sources.map((s) => s.turn));
    expect(store.recordsOf('ox').where((r) => r.isLongTerm), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
