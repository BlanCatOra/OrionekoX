import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/agent/agent_activity_status.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('电脑续聊在窄屏个人空间显示同步时间，回到原会话的原消息', (tester) async {
    const title = '北岸潮汐巡检与石阶标记的电脑续聊会话';
    const task = (
      agent: 'north',
      session: 'origin',
      message: 'desktop-reply',
      turn: 'desktop-turn',
    );
    const OxChatTaskRef otherTask = (
      agent: 'south',
      session: 'other',
      message: 'other-reply',
      turn: 'other-turn',
    );
    const OxChatTaskRef oldTask = (
      agent: 'north',
      session: 'older',
      message: 'older-reply',
      turn: 'older-turn',
    );
    const localApproval = (
      agent: 'north',
      session: 'current',
      message: 'local-reply',
      turn: 'local-turn',
    );
    final directory = Directory.systemTemp.createTempSync('ox_remote_today_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final state = File(directory.uri.resolve('state.json').toFilePath());
    state.writeAsStringSync(
      jsonEncode({
        'agentId': task.agent,
        'sessionId': localApproval.session,
        'onboardingCompleted': true,
        'agents': [
          {'id': task.agent, 'name': '北岸记录员'},
          {'id': otherTask.agent, 'name': '南岸记录员'},
        ],
        'chatSessions': [
          {'id': task.session, 'agentId': task.agent, 'title': title},
          {'id': localApproval.session, 'agentId': task.agent, 'title': '当前会话'},
          {
            'id': otherTask.session,
            'agentId': otherTask.agent,
            'title': '南岸会话',
          },
        ],
        'chatMessages': {
          task.session: [
            OxChatMessage(
              id: task.message,
              turnId: task.turn,
              isUser: false,
              text: '电脑端原消息的正文。',
            ).toJson(),
          ],
        },
      }),
    );
    final persistence = OxPersistenceService(filePath: state.path);
    final providers = OxAppProviders(persistence: persistence);
    final router = OxRouter();
    addTearDown(providers.dispose);
    addTearDown(router.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 840);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      OxApp(persistence: persistence, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    expect(chat.activeSessionId, localApproval.session);
    expect(chat.notificationMessage(task)?.id, task.message);

    final sync = DateTime(2001, 3, 4, 9, 17);
    final source = Object();
    final statusSweep = find.descendant(
      of: find.byType(AgentActivityStatus),
      matching: find.byType(ShaderMask),
    );
    for (final (backend, stage, label) in [
      (OxAgentConversationSource.api, null, '等待回复'),
      (OxAgentConversationSource.api, OxAgentTaskStage.thinking, '正在思考'),
      (OxAgentConversationSource.ubuntu, null, '本机正在执行'),
      (OxAgentConversationSource.ubuntu, OxAgentTaskStage.tool, '正在执行工具'),
    ]) {
      providers.agentPresence.updateConversationTasks(source, [
        (
          task: localApproval,
          sessionTitle: '当前会话',
          source: backend,
          stage: stage,
          updatedAtMs: sync.millisecondsSinceEpoch,
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('当前会话 · $label'), findsOneWidget);
      expect(statusSweep, label == '等待回复' ? findsNothing : findsOneWidget);
    }
    providers.agentPresence.updateRequests(source, const [
      (
        kind: OxAgentRequestKind.selection,
        task: localApproval,
        sessionTitle: '当前会话',
        subject: '可用日期',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('等你选择 · 可用日期'), findsOneWidget);
    expect(find.bySemanticsLabel('当前会话 · 正在执行工具'), findsNothing);
    expect(statusSweep, findsNothing);
    providers.agentPresence.updateRequests(source, const []);
    providers.agentPresence.updateConversationTasks(source, const []);

    void publishRemote(OxAgentRemotePhase phase, {OxAgentTaskStage? stage}) {
      providers.agentPresence.updateRemoteTasks(source, [
        (
          task: task,
          sessionTitle: title,
          phase: phase,
          stage: stage,
          lastSyncedAtMs: sync.millisecondsSinceEpoch,
        ),
        (
          task: oldTask,
          sessionTitle: '旧续聊回执',
          phase: OxAgentRemotePhase.waitingToResume,
          stage: null,
          lastSyncedAtMs: null,
        ),
        (
          task: otherTask,
          sessionTitle: '南岸电脑会话',
          phase: OxAgentRemotePhase.running,
          stage: null,
          lastSyncedAtMs: sync.millisecondsSinceEpoch,
        ),
      ]);
    }

    publishRemote(
      OxAgentRemotePhase.running,
      stage: OxAgentTaskStage.responding,
    );
    await tester.pumpAndSettle();
    const running = '$title · 电脑正在生成回复';
    expect(find.bySemanticsLabel(running), findsOneWidget);
    final runningText = find.descendant(
      of: find.byType(AgentActivityStatus),
      matching: find.text(title),
    );
    expect(
      tester.renderObject<RenderParagraph>(runningText).didExceedMaxLines,
      isTrue,
    );
    expect(
      find.bySemanticsLabel('打开 OrionekoX 导航面板').hitTestable(),
      findsOneWidget,
    );
    final transition = find.ancestor(
      of: find.byType(AgentActivityStatus),
      matching: find.byType(OxFadeSlideIn),
    );
    final animation = tester.state(transition);
    publishRemote(
      OxAgentRemotePhase.running,
      stage: OxAgentTaskStage.responding,
    );
    await tester.pump();
    expect(tester.state(transition), same(animation));
    chat.switchSession(task.session);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(running), findsOneWidget);
    expect(tester.state(transition), same(animation));
    tester.view.physicalSize = const Size(320, 840);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(running).hitTestable(), findsOneWidget);
    expect(tester.widget<AgentActivityStatus>(find.byType(AgentActivityStatus)).compact, isTrue);
    chat.switchSession(otherTask.session);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(running), findsNothing);
    expect(find.bySemanticsLabel('南岸电脑会话 · 电脑正在执行'), findsOneWidget);
    chat.switchSession(localApproval.session);
    await tester.pumpAndSettle();

    publishRemote(
      OxAgentRemotePhase.reconnecting,
      stage: OxAgentTaskStage.responding,
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('正在重连电脑'), findsOneWidget);
    expect(find.bySemanticsLabel(running), findsNothing);
    expect(statusSweep, findsNothing);
    final memory = Object();
    providers.agentPresence.beginActivity(
      memory,
      OxAgentActivityKind.memory,
      agentId: task.agent,
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('正在整理记忆'), findsOneWidget);
    expect(statusSweep, findsOneWidget);
    expect(find.bySemanticsLabel('正在重连电脑'), findsNothing);

    publishRemote(
      OxAgentRemotePhase.awaitingApproval,
      stage: OxAgentTaskStage.tool,
    );
    const remoteApproval = (
      kind: OxAgentRequestKind.approval,
      task: task,
      sessionTitle: title,
      subject: null,
    );
    providers.agentPresence.updateRequests(source, const [remoteApproval]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final badge = find.bySemanticsLabel('电脑端待确认');
    expect(badge.hitTestable(), findsOneWidget);
    expect(statusSweep, findsNothing);
    await tester.tap(badge.hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.agentToday);
    final page = find.byType(AgentTodayPage);
    expect(tester.widget<AgentTodayPage>(page).agentId, task.agent);
    providers.agentPresence.updateRequests(source, const [
      remoteApproval,
      (
        kind: OxAgentRequestKind.connection,
        task: localApproval,
        sessionTitle: '连接外部服务',
        subject: 'Gmail',
      ),
    ]);
    await tester.pump();

    Finder row(String title) => find.descendant(
      of: page,
      matching: find.byWidgetPredicate(
        (widget) => widget is OxListTile && widget.title == title,
      ),
    );
    final remote = row(title);
    final rowContext = tester.element(remote);
    expect(MediaQuery.sizeOf(rowContext).width, 320);
    expect(MediaQuery.textScalerOf(rowContext).scale(10), 20);
    final time = MaterialLocalizations.of(rowContext).formatTimeOfDay(
      const TimeOfDay(hour: 9, minute: 17),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(rowContext),
    );
    final subtitle = '电脑续聊 · 电脑端待确认\n最近同步 2001年3月4日 $time';
    expect(tester.widget<OxListTile>(remote).subtitle, subtitle);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: remote, matching: find.text(subtitle)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    final boxes = RegExp(r'\S+')
        .allMatches(subtitle)
        .expand(
          (word) => paragraph.getBoxesForSelection(
            TextSelection(baseOffset: word.start, extentOffset: word.end),
          ),
        );
    expect(boxes, isNotEmpty);
    expect(
      boxes.every((box) => box.right <= paragraph.size.width + 1),
      isTrue,
      reason: '${paragraph.size} $boxes',
    );
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: remote, matching: find.text(title)),
          )
          .didExceedMaxLines,
      isFalse,
    );
    expect(tester.widget<OxListTile>(row('等你连接 Gmail')).subtitle, '连接外部服务');
    expect(row('等你确认'), findsNothing);
    expect(find.text('等你处理'), findsOneWidget);
    final scrollable = find.descendant(
      of: page,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(row('正在整理记忆'), 120, scrollable: scrollable);
    expect(find.text('个人活动'), findsOneWidget);
    final replay = row('旧续聊回执');
    await tester.scrollUntilVisible(replay, 120, scrollable: scrollable);
    expect(find.text('任务进度'), findsOneWidget);
    expect(
      tester.widget<OxListTile>(replay).subtitle,
      '电脑续聊 · 电脑回复待续收\n同步时间未知',
    );
    expect(row('南岸电脑会话'), findsNothing);

    final revealEpoch = chat.messageRevealEpoch;
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(remote.hitTestable());
    await tester.pumpAndSettle();

    expect(router.activeSubEntry, isNull);
    expect(chat.activeSessionId, task.session);
    expect(chat.highlightedMessageId, task.message);
    expect(chat.messageRevealEpoch, greaterThan(revealEpoch));
    expect(find.text('电脑端原消息的正文。', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(persistence.flush);
  });
}
