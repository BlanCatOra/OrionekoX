import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';

Widget _wrap(OxAppProviders providers, Widget child) => OxThemeHost(
  controller: providers.themeController,
  child: MaterialApp(home: child),
);

void main() {
  testWidgets('最近任务在同一 Agent 的多条完成记录中展示来源会话与无障碍标签', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);

    providers.notificationSync.buildAndDispatch(
      taskId: 't_alpha',
      chatTask: (agent: 'ox', session: 's_alpha', message: 'm_alpha', turn: 'u1'),
      sessionId: 's_alpha',
      sessionTitle: '研发周报',
      messageId: 'm_alpha',
      deviceId: 'local',
      fullText: '回复已完成',
      connectionState: OxTaskConnectionState.connected,
      lastKnownStatus: '回复已完成',
      permissionGranted: true,
    );
    providers.notificationSync.buildAndDispatch(
      taskId: 't_beta',
      chatTask: (agent: 'ox', session: 's_beta', message: 'm_beta', turn: 'u2'),
      sessionId: 's_beta',
      sessionTitle: '旅行清单',
      messageId: 'm_beta',
      deviceId: 'local',
      fullText: '回复已完成',
      connectionState: OxTaskConnectionState.connected,
      lastKnownStatus: '回复已完成',
      permissionGranted: true,
    );

    final opened = <OxChatTaskRef>[];
    await tester.pumpWidget(
      _wrap(
        providers,
        NotificationsPage(
          providers: providers,
          onOpenTask: opened.add,
          canOpenTask: (_) => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ox 助手的回复 · 研发周报'), findsOneWidget);
    expect(find.text('Ox 助手的回复 · 旅行清单'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Ox 助手的回复 · 研发周报.*回复已完成')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Ox 助手的回复 · 旅行清单.*回复已完成')),
      findsOneWidget,
    );

    await tester.tap(find.text('Ox 助手的回复 · 旅行清单'));
    await tester.pumpAndSettle();
    expect(opened.single.session, 's_beta');
    expect(opened.single.message, 'm_beta');
  });

  testWidgets('最近任务在重建应用状态后保留，并提示无法定位的旧消息', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-recent-tasks-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final storage = OxPersistenceService(filePath: '${dir.path}/state.json');

    final first = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(first.dispose);
    first.notificationSync.buildAndDispatch(
      taskId: 't_keep',
      chatTask: (agent: 'ox', session: 's_keep', message: 'm_keep', turn: 'u1'),
      sessionId: 's_keep',
      sessionTitle: '持久化对话',
      messageId: 'm_keep',
      deviceId: 'local',
      fullText: '回复已完成',
      connectionState: OxTaskConnectionState.connected,
      lastKnownStatus: '回复已完成',
      permissionGranted: true,
    );
    first.notificationSync.buildAndDispatch(
      taskId: 't_gone',
      chatTask: (agent: 'ox', session: 's_gone', message: 'm_gone', turn: 'u2'),
      sessionId: 's_gone',
      sessionTitle: '已删除对话',
      messageId: 'm_gone',
      deviceId: 'local',
      fullText: '回复已完成',
      connectionState: OxTaskConnectionState.connected,
      lastKnownStatus: '回复已完成',
      permissionGranted: true,
    );

    final reopened = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(reopened.dispose);
    final opened = <OxChatTaskRef>[];

    await tester.pumpWidget(
      _wrap(
        reopened,
        NotificationsPage(
          providers: reopened,
          onOpenTask: opened.add,
          canOpenTask: (task) => task.session == 's_keep',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ox 助手的回复 · 持久化对话'), findsOneWidget);
    expect(find.text('Ox 助手的回复 · 已删除对话'), findsOneWidget);
    expect(find.text('原回复已不存在或已清理'), findsOneWidget);

    await tester.tap(find.text('Ox 助手的回复 · 已删除对话'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('无法定位原回复，原消息可能已被删除或清理。'), findsOneWidget);

    await tester.tap(find.text('Ox 助手的回复 · 持久化对话'));
    await tester.pumpAndSettle();
    expect(opened.single.session, 's_keep');
  });

  testWidgets('归档 Agent 的历史保留可读名称、按原名搜索、浏览及直接恢复入口', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-archived-agent-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final storage = OxPersistenceService(filePath: '${dir.path}/state.json');
    final providers = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(providers.dispose);

    providers.upsertAgent(
      const OxAgentSummary(id: 'agent_zeta', name: '策展顾问'),
    );
    expect(await providers.setAgentArchived('agent_zeta', true), isTrue);

    final runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: storage,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    runtime.createSession('展陈梳理', agentId: 'agent_zeta');
    runtime.messages.add(
      OxChatMessage(id: 'm1', isUser: false, text: '第一版展陈大纲'),
    );

    String? openedSession;
    await tester.pumpWidget(
      _wrap(
        providers,
        SessionListPage(
          providers: providers,
          runtime: runtime,
          onOpenSession: (id) => openedSession = id,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('策展顾问（已归档，恢复后可继续对话）'), findsOneWidget);
    expect(find.text('agent_zeta'), findsNothing);

    await tester.enterText(find.byType(OxTextField), '策展顾问');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.text('展陈梳理'), findsOneWidget);
    await tester.tap(find.text('展陈梳理'));
    await tester.pumpAndSettle();
    expect(openedSession, runtime.activeSessionId);

    await tester.tap(find.text('恢复助手'));
    await tester.pumpAndSettle();
    expect(providers.activeAgentById('agent_zeta')?.archived, isFalse);
    expect(find.textContaining('策展顾问（已归档'), findsNothing);
  });
}
