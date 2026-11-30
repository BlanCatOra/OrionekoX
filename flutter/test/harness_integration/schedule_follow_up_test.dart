import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

Future<void> _waitFor(bool Function() condition) async {
  final timer = Stopwatch()..start();
  while (!condition()) {
    if (timer.elapsed > const Duration(seconds: 8)) fail('等待跟进回执超时');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  for (final confirm in [false, true]) {
    test('聊天确认与共享文件变更按发起会话生效（$confirm）', () async {
      final directory = await Directory.systemTemp.createTemp('ox_follow_up_');
      addTearDown(() => directory.delete(recursive: true));
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      final requests = <Map<String, dynamic>>[];
      const path = 'gallery/bulletin.md';
      const keyword = '加场';
      const tool = OxScheduleFollowUpTool.name;
      const agent = 'gallery';
      api.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        final first = requests.length == 1;
        final delta = first
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'gallery-follow-up',
                    'type': 'function',
                    'function': {
                      'name': tool,
                      'arguments': jsonEncode({
                        'title': '展览加场',
                        'workspace_path': path,
                        'contains': keyword,
                        'interval_minutes': 180,
                      }),
                    },
                  },
                ],
              }
            : {'content': '已处理请求。'};
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta, 'finish_reason': first ? 'tool_calls' : 'stop'},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });

      final disk = OxPersistenceService(
        filePath: '${directory.path}/state.json',
      );
      final app = OxAppProviders(persistence: disk)..ensureBuiltinTools();
      addTearDown(app.dispose);
      app.upsertProvider(
        OxProviderConfig(
          id: 'fixture',
          name: 'Gallery',
          models: const ['research'],
          selectedModel: 'research',
          endpoint: 'http://127.0.0.1:${api.port}/v1',
        ),
      );
      app.upsertAgent(
        const OxAgentSummary(
          id: agent,
          name: 'Gallery guide',
          providerId: 'fixture',
          model: 'research',
        ),
      );
      app.workspaceStore.upsert(
        const OxWorkspaceFile(path: path, content: '开放中\n加场：周四\n第 1 版'),
      );
      app.persistNow();
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      )..createSession('展览', agentId: agent);
      addTearDown(chat.dispose);
      final origin = chat.activeSessionId;
      final store = OxWorkflowStore.open(disk.filePath);
      store.savePolicy(
        const OxWorkflowPolicy(
          enabled: true,
          quietStart: 0,
          quietEnd: 0,
          intervalHours: 0,
        ),
      );
      final runtime = OxWorkflowRuntime(store, chat);
      addTearDown(runtime.dispose);
      await runtime.initialize(readLegacy: () async => null);
      await runtime.automation.attach(foreground: true);
      app.toolRegistry.setPolicy(tool, OxToolPolicy.auto);

      expect(await chat.sendMessageWithActiveConfig('跟进展览安排。'), isTrue);
      final reply = chat.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(reply.toolChain.single.followUpApprovalArguments, contains(path));
      expect(reply.toolChain.single.argsSummary, isEmpty);
      expect(store.rules(), isEmpty);
      expect(
        jsonEncode(disk.loadSync()['chatMessages'][origin]),
        isNot(contains(path)),
      );
      chat.resolveApproval(
        reply.id,
        confirm ? OxApprovalStatus.approved : OxApprovalStatus.rejected,
      );
      await _waitFor(
        () => reply.text.contains('已处理请求。') && reply.deliveryState == 'sent',
      );
      expect(reply.toolChain.single.followUpApprovalArguments, isEmpty);
      expect(reply.toolChain.single.argsSummary, isEmpty);
      expect(requests, hasLength(2));
      if (!confirm) {
        expect(store.rules(), isEmpty);
        expect(reply.toolChain.single.followUpRuleId, isNull);
        return;
      }

      expect(store.rules(), hasLength(1), reason: reply.toolChain.single.outputSummary);
      final rule = store.rules().single;
      expect(reply.toolChain.single.followUpRuleId, rule.id);
      expect(rule.session, origin);
      expect(rule.agent, agent);
      expect(rule.followUp?.workspacePath, path);
      chat.createSession('新会话', agentId: agent);
      final other = chat.activeSessionId;
      expect(
        runtime.todayOverview(agent, now: DateTime.now()).next?.id,
        rule.id,
      );
      expect(
        runtime.todayOverview(agent, now: DateTime.now()).next?.isFollowUp,
        isTrue,
      );

      Future<OxWorkflowRun> check() async {
        final started = runtime.start(rule.id);
        await _waitFor(() => store.run(started.id)?.status.active == false);
        final run = store.run(started.id)!;
        expect(run.status, OxWorkflowStatus.succeeded, reason: run.detail);
        return run;
      }

      final baseline = await check();
      expect(baseline.followUpDigest, isNull);
      expect(runtime.chatTarget(baseline), isNull);
      app.workspaceStore.updateContent(path, '开放中\n加场：周四\n第 2 版');
      final unchanged = await check();
      expect(unchanged.followUpDigest, isNull);
      expect(runtime.chatTarget(unchanged), isNull);

      app.workspaceStore.updateContent(path, '开放中\n加场：周日\n第 3 版');
      final changed = await check();
      expect(changed.followUpDigest, isNotNull);
      expect(runtime.chatTarget(changed)?.session, origin);
      expect(chat.activeSessionId, other);
      final update = chat
          .messagesOf(origin)
          .singleWhere((m) => m.id == changed.replyId);
      expect(update.text, contains('加场：周日'));
      expect(update.text, contains(path));
      expect(update.isModelHistory, isFalse);
      expect(
        chat
            .messagesOf(other)
            .where((m) => m.inputSource == OxChatInputSource.followUp),
        isEmpty,
      );
      final persisted = (disk.loadSync()['chatMessages'][origin] as List)
          .where((row) => row['id'] == changed.replyId)
          .single as Map<String, dynamic>;
      final restored = OxChatMessage.fromJson(persisted);
      expect(restored.inputSource, OxChatInputSource.followUp);
      expect(restored.rawMarkdown, update.rawMarkdown);
      expect(restored.isModelHistory, isFalse);

      expect((await check()).followUpDigest, isNull);
      expect(
        chat
            .messagesOf(origin)
            .where((m) => m.inputSource == OxChatInputSource.followUp),
        hasLength(1),
      );
      expect(requests, hasLength(2));
    });
  }
}
