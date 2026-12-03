import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

import 'workflow_runtime_test.dart' show response, waitFor;

void main() {
  late Directory dir;
  late HttpServer server;
  late OxAppProviders app;
  late OxChatRuntimeController chat;
  late OxWorkflowStore store;
  late OxWorkflowRuntime runtime;
  late OxWorkflowRule rule;
  late OxChatSessionMeta inbox;
  late String other;
  final requests = <HttpRequest>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox_contact_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests.clear();
    server.listen((request) async {
      await request.drain<void>();
      requests.add(request);
    });
    final persistence = OxPersistenceService(
      filePath: '${dir.path}/state.json',
    );
    app = OxAppProviders(persistence: persistence)..ensureBuiltinTools();
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本地',
        endpoint: 'http://${server.address.address}:${server.port}/v1',
        models: const ['local'],
        selectedModel: 'local',
      ),
    );
    app.upsertAgent(
      OxAgentSummary(
        id: 'reader',
        name: '读者',
        providerId: 'local',
        model: 'local',
      ),
    );
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false)
      ..createSession('约好读书', agentId: 'reader');
    inbox = chat.activeSession;
    store = OxWorkflowStore.open(persistence.filePath);
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
    store.savePolicy(
      const OxWorkflowPolicy(quietStart: 0, quietEnd: 0, intervalHours: 0),
    );
    rule = runtime.save(
      name: '主动联系',
      agent: 'reader',
      session: inbox.id,
      prompt: '聊书',
      trigger: OxWorkflowTrigger.idle,
      minutes: 1,
      mode: OxContactMode.mood,
      grantContact: true,
    );
    store.changeContact(
      'reader',
      inbox.id,
      store.contactVersion(rule),
      'plan',
      at: DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      feeling: '期待',
      topic: '第二章',
    );
    chat.organizeSessions([inbox], OxSessionAction.archive);
    chat.createSession('旅行计划', agentId: 'reader');
    other = chat.activeSessionId;
  });

  tearDown(() async {
    runtime.dispose();
    chat.dispose();
    app.dispose();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<void> chatNormally() async {
    final n = requests.length;
    final turn = chat.sendMessageWithActiveConfig('聊一会儿');
    await waitFor(() => requests.length == n + 1);
    await response(requests[n], {'content': '好。'});
    expect(await turn, isTrue);
    await waitFor(() => chat.activeOperationToken == null);
  }

  test('同角色的新会话不改归档会话的预约或跳过决定', () async {
    final next = store.nextDue()!;
    final version = store.contactVersion(rule);
    await runtime.automation.attach(foreground: true);
    await chatNormally();
    expect(store.nextDue(), next);
    expect(store.contactVersion(rule), version);
    expect(store.contactPlan(rule.id)['topic'], '第二章');
    expect(inbox.isArchived, isTrue);
    runtime.skipContact(rule, version);
    await chatNormally();
    expect(store.contactPlan(rule.id)['paused_until_chat'], isTrue);
    chat.switchSession(inbox.id);
    await chatNormally();
    expect(store.contactPlan(rule.id), isEmpty);
  });

  test('另一会话仍在回复时，主动联系回到原会话并保持未回复次数', () async {
    store.collectDue(DateTime.fromMillisecondsSinceEpoch(store.nextDue()!));
    await runtime.automation.attach(foreground: true);
    await waitFor(() => requests.length == 1);
    final turn = chat.sendMessageWithActiveConfig('去哪里旅行？');
    await waitFor(() => requests.length == 2);
    expect(chat.streamingSessionId, other);
    await response(requests.first, {
      'content':
          '{"send":true,"feeling":"期待","topic":"第二章","message":"你读完第二章了吗？"}',
    });
    await waitFor(() => !store.history(rule.id).single.status.active);
    expect(store.history(rule.id).single.status, OxWorkflowStatus.succeeded);
    expect(chat.messagesOf(inbox.id).last.text, '你读完第二章了吗？');
    expect(inbox.isArchived, isFalse);
    expect(chat.activeSessionId, other);
    expect(chat.streamingSessionId, other);
    await response(requests[1], {'content': '去海边。'});
    expect(await turn, isTrue);
    await waitFor(() => chat.activeOperationToken == null);
    expect(chat.messagesOf(other).last.text, '去海边。');
    await chatNormally();
    expect(store.contactCount(rule.id), 1);
    chat.switchSession(inbox.id);
    await chatNormally();
    expect(store.contactCount(rule.id), 0);
  });

  test('收件会话自己续聊时仍能撤回正在判断的联系', () async {
    chat.switchSession(inbox.id);
    store.collectDue(DateTime.fromMillisecondsSinceEpoch(store.nextDue()!));
    await runtime.automation.attach(foreground: true);
    await waitFor(() => requests.length == 1);
    final turn = chat.sendMessageWithActiveConfig('我已经读完了');
    await waitFor(() => requests.length == 2);
    expect(store.history(rule.id).single.status, OxWorkflowStatus.cancelled);
    await response(requests.first, {
      'content': '{"send":true,"feeling":"期待","topic":"第二章","message":"读完了吗？"}',
    });
    await response(requests[1], {'content': '最喜欢哪段？'});
    expect(await turn, isTrue);
    await waitFor(() => chat.activeOperationToken == null);
    expect(chat.messagesOf(inbox.id).last.text, '最喜欢哪段？');
    expect(chat.messagesOf(inbox.id).any((m) => m.text == '读完了吗？'), isFalse);
    expect(store.contactCount(rule.id), 0);
  });
}
