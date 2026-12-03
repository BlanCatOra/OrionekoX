import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/main.dart';

const _order = ['a1', 'b1', 'a2', 'b2'];
const _grouped = ['a1', 'a2', 'b1', 'b2'];

void main() {
  final drawer = find.byType(OxV4DrawerPanel);
  final page = find.byType(SessionListPage);
  Finder field(Finder scope) =>
      find.descendant(of: scope, matching: find.byType(TextField));
  Finder row(String id) =>
      find.byWidgetPredicate((w) => w is OxListTile && w.title == id);
  late OxPersistenceService disk;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('session-navigation-');
    addTearDown(() => dir.deleteSync(recursive: true));
    disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync({
      'onboardingCompleted': true,
      'agents': [
        OxAgentSummary(id: 'a', name: 'Alpha').toJson(),
        OxAgentSummary(id: 'b', name: 'Béta').toJson(),
      ],
      'agentId': 'a',
      'activeChatSessionId': 'a1',
      'chatSessions': [
        for (final id in _order)
          OxChatSessionMeta(
            id: id,
            title: id,
            agentId: id[0],
            updatedAt: '',
          ).toJson(),
      ],
      'chatDrafts': {for (final id in _order) id: '草稿 $id'},
      'chatMessages': {
        for (final id in _order)
          id: [
            OxChatMessage(id: 'm$id', isUser: true, text: '正文 $id').toJson(),
          ],
      },
    });
  });

  Future<OxChatRuntimeController> mount(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.reset);
    final router = OxRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(OxApp(persistence: disk, router: router));
    await tester.pumpAndSettle();
    return tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> history(WidgetTester tester) async {
    await tap(tester, find.bySemanticsLabel('更多操作'));
    await tap(tester, find.text('会话历史'));
  }

  List<String> titles(WidgetTester tester) => tester
      .widgetList<OxListTile>(
        find.descendant(of: page, matching: find.byType(OxListTile)),
      )
      .map((w) => w.title)
      .toList();

  testWidgets('侧栏和历史都可按 Agent 名进入同一对话', (tester) async {
    final runtime = await mount(tester);
    await tap(tester, find.text('OrionekoX').first);
    final target = find.descendant(
      of: drawer,
      matching: find.byKey(const ValueKey('b1')),
    );
    expect(target, findsNothing);
    for (final query in ['b1', '正文 b1', 'be\u0301ta']) {
      await tester.enterText(field(drawer), query);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
    }
    await tap(tester, target);
    expect(runtime.activeSessionId, 'b1');
    expect(runtime.currentDraft, '草稿 b1');
    runtime.switchSession('a1');
    await tester.pumpAndSettle();
    await history(tester);
    await tester.enterText(field(page), 'be\u0301ta');
    await tester.pumpAndSettle();
    expect(titles(tester), ['b1', 'b2']);
    await tap(tester, row('b1'));
    expect(runtime.activeSessionId, 'b1');
    expect(runtime.highlightedMessageId, isNull);
    await tap(tester, find.bySemanticsLabel('返回会话历史'));
    expect(runtime.activeSessionId, 'a1');
    expect(runtime.currentDraft, '草稿 a1');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    '重开历史保留分组和当前标记，重新启动回到时间顺序',
    (tester) async {
      final runtime = await mount(tester);
      await history(tester);
      expect(titles(tester), _order);
      await tap(tester, find.text('按 Agent'));
      expect(titles(tester), _grouped);
      await tap(tester, row('b1'));
      expect(runtime.activeSessionId, 'b1');
      expect(page, findsNothing);
      await history(tester);
      expect(titles(tester), _grouped);
      expect(
        find.descendant(of: row('b1'), matching: find.text('当前')),
        findsOneWidget,
      );
      await tester.enterText(field(page), 'a2');
      await tester.pumpAndSettle();
      await tap(tester, row('a2').first);
      await tap(tester, find.bySemanticsLabel('返回会话历史'));
      expect(tester.widget<TextField>(field(page)).controller!.text, 'a2');
      await tester.enterText(field(page), '');
      await tester.pumpAndSettle();
      expect(titles(tester), _grouped);
      await tester.pumpWidget(const SizedBox.shrink());
      await mount(tester);
      await history(tester);
      expect(titles(tester), _order);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  for (final removed in [false, true]) {
    testWidgets(removed ? '侧栏改名时目标消失，提示失败且不改其他对话' : '侧栏改名只更新指定对话，保留当前草稿', (
      tester,
    ) async {
      final runtime = await mount(tester);
      await tap(tester, find.text('OrionekoX').first);
      await tester.longPress(
        find.descendant(of: drawer, matching: find.text('a2')),
      );
      await tester.pumpAndSettle();
      await tap(tester, row('重命名此对话'));
      await tester.enterText(find.byType(TextField).last, '调整后的标题');
      if (removed) runtime.deleteSession('a2');
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(OxButton, '保存'));
      expect(runtime.activeSessionId, 'a1');
      expect(runtime.currentDraft, '草稿 a1');
      final state = disk.loadSync();
      expect(state['sessionId'], 'a1');
      expect((state['chatDrafts'] as Map)['a1'], '草稿 a1');
      final saved = {
        for (final item in state['chatSessions'] as List)
          item['id']: item['title'],
      };
      expect(saved, {
        'a1': 'a1',
        'b1': 'b1',
        'b2': 'b2',
        if (!removed) 'a2': '调整后的标题',
      });
      if (removed) {
        expect(find.text('对话已不存在，未修改标题。'), findsOneWidget);
        expect(find.text('对话标题已更新'), findsNothing);
      } else {
        expect((state['chatDrafts'] as Map)['a2'], '草稿 a2');
        expect(find.text('对话标题已更新'), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
