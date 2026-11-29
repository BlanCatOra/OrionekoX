import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _RequestGate extends HttpOverrides {
  _RequestGate(this.pauseAt);

  final int pauseAt;
  final opened = Completer<void>();
  final resume = Completer<void>();
  int openedCount = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _GatedClient(super.createHttpClient(context), this);
}

class _GatedClient implements HttpClient {
  _GatedClient(this.client, this.gate);

  final HttpClient client;
  final _RequestGate gate;

  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;

  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    final request = await client.postUrl(url);
    if (++gate.openedCount == gate.pauseAt) {
      gate.opened.complete();
      await gate.resume.future;
    }
    return request;
  }

  @override
  void close({bool force = false}) => client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final (scenario, description) in [
    ('removed', '删除匹配规则'),
    ('rebound', '将匹配规则改绑为普通配置'),
    ('no-hit', '无相关记忆的请求仍可发送'),
    ('ordinary-edit', '保留有效规则并编辑其他设置'),
    ('inherited', '撤回工具续轮继承的聊天规则'),
    ('explicit', '撤回明确的工具规则'),
    ('explicit-kept', '撤回聊天规则时保留明确的工具规则'),
    ('workflow', '删除工作流首次请求的匹配规则'),
  ]) {
    test('API 写入前复核相关记忆匹配（$description）', () async {
      final followsTool = const {
        'inherited',
        'explicit',
        'explicit-kept',
      }.contains(scenario);
      final hasToolRule = scenario == 'explicit' || scenario == 'explicit-kept';
      final succeeds = const {
        'ordinary-edit',
        'explicit-kept',
        'no-hit',
      }.contains(scenario);
      final source = scenario == 'workflow' ? 'workflow' : 'chat';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Map<String, dynamic>>[];
      server.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        final callTool = followsTool && requests.length == 1;
        final delta = callTool
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'list-desktop',
                    'type': 'function',
                    'function': {'name': 'desk_list', 'arguments': '{}'},
                  },
                ],
              }
            : {'content': '已核对目录。'};
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta, 'finish_reason': callTool ? 'tool_calls' : 'stop'},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });

      const owner = 'cataloguer';
      const note = 'atlas Q67';
      final query = scenario == 'no-hit' ? 'garden' : 'atlas';
      const model = 'o3-mini';
      const recall = OxPromptProfile(
        id: 'recall',
        name: '查阅档案',
        memoryBinding: 'query',
        blocks: [OxProfileBlock(key: 'memory_top', content: '')],
      );
      const ordinary = OxPromptProfile(id: 'ordinary', name: '普通对话');
      final rule = OxProfileRule(
        profileId: recall.id,
        provider: 'library-api',
        model: model,
        reasoning: 'low',
        source: source,
      );
      const toolRule = OxProfileRule(profileId: 'recall', source: 'tool');
      const fallback = OxProfileRule(profileId: 'ordinary');
      final profiles = OxPromptProfiles(
        enabled: true,
        includeRecall: true,
        profiles: const [recall, ordinary],
        rules: [rule, if (hasToolRule) toolRule, fallback],
      );
      final app = OxAppProviders()..ensureBuiltinTools();
      addTearDown(app.dispose);
      final provider = OxProviderConfig(
        id: 'library-api',
        name: '目录模型',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        authType: 'none',
        models: const ['catalogue', model],
        selectedModel: 'catalogue',
        reasoningEffort: 'low',
      );
      app.upsertProvider(provider);
      app.upsertAgent(
        OxAgentSummary(
          id: owner,
          name: '编目员',
          providerId: provider.id,
          promptProfiles: profiles,
        ),
      );
      app.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'directory',
          agentId: owner,
          layer: OxMemoryLayer.l2,
          content: note,
        ),
      );
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      chat.createSession('编目', agentId: owner);
      chat.updateActiveSessionBinding(modelOverride: model);
      final session = chat.activeSessionId;
      final gate = _RequestGate(followsTool ? 2 : 1);
      final send = HttpOverrides.runWithHttpOverrides(
        () => source == 'workflow'
            ? chat.sendWorkflowMessage(query, (
                agent: owner,
                session: session,
                message: 'workflow-reply',
                turn: 'workflow-query',
              ))
            : chat.sendMessageWithActiveConfig(query),
        gate,
      );
      try {
        await gate.opened.future.timeout(const Duration(seconds: 5));
        expect(requests.length, gate.pauseAt - 1);
        if (followsTool) {
          expect(jsonEncode(requests.single), contains(note));
          expect(requests.single['model'], model);
        }
        final changed = switch (scenario) {
          'rebound' => profiles.change(
            rules: [
              OxProfileRule(profileId: ordinary.id, source: source),
              fallback,
            ],
          ),
          'ordinary-edit' => profiles.change(
            profiles: [
              recall.duplicate(id: recall.id, name: '新版档案配置'),
              ordinary,
            ],
            rules: [
              rule,
              const OxProfileRule(profileId: 'ordinary', source: 'voice'),
              fallback,
            ],
          ),
          'explicit' => profiles.change(rules: [rule, fallback]),
          'explicit-kept' => profiles.change(rules: [toolRule, fallback]),
          _ => profiles.change(rules: [fallback]),
        };
        expect(await app.savePromptProfiles(owner, profiles, changed), isTrue);
        if (scenario == 'ordinary-edit') {
          app.upsertProvider(provider.copyWith(reasoningEffort: 'high'));
        }
      } finally {
        gate.resume.complete();
        await send.timeout(const Duration(seconds: 5));
      }

      expect(requests.length, succeeds ? gate.pauseAt : gate.pauseAt - 1);
      final reply = chat.messagesOf(session).last;
      if (succeeds) {
        expect(reply.deliveryState, 'sent');
        expect(jsonEncode(requests.last).contains(note), scenario != 'no-hit');
        expect(requests.last['model'], model);
        expect(requests.last['reasoning_effort'], 'low');
        expect(reply.firstPromptProfile?.profile?.name, recall.name);
      } else {
        expect(reply.deliveryState, 'failed');
        expect(chat.errorForSession(session), '相关记忆授权已更改，请重新发送。');
      }
    });
  }

  for (final (scenario, description) in [
    ('search', '校订检索命中的条目'),
    ('recent', '暂停最近结果的召回'),
    ('page', '编辑分页原文所引用的消息'),
    ('replay', '同轮后续步骤重用已经校订的结果'),
    ('authorization', '将工具改为需审批'),
    ('approved', '审批后发送仍有效的结果'),
    ('recipient', '更换 Agent 的服务商地址'),
    ('binding', '改绑当前会话的 Agent'),
    ('view', '浏览另一位 Agent 的会话'),
  ]) {
    test('API 写入前复核记忆工具结果并保留回执（$description）', () async {
      final root = Directory.systemTemp.createTempSync('memory-tool-request-');
      addTearDown(() => root.deleteSync(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      final arguments = switch (scenario) {
        'recent' => {'limit': 2},
        'page' => {'record_id': 'shelf', 'layer': 'L2'},
        _ => {'query': 'atlas'},
      };
      server.listen((request) async {
        requests.add(await utf8.decoder.bind(request).join());
        final toolArgs = switch (requests.length) {
          1 => arguments,
          2 when scenario == 'replay' => {'query': 'archive'},
          _ => null,
        };
        final delta = toolArgs != null
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'read-${requests.length}',
                    'type': 'function',
                    'function': {
                      'name': 'memory_search',
                      'arguments': jsonEncode(toolArgs),
                    },
                  },
                ],
              }
            : {'content': '目录已核对。'};
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final chunk = {
          'choices': [
            {
              'delta': delta,
              'finish_reason': toolArgs != null ? 'tool_calls' : 'stop',
            },
          ],
        };
        request.response.write(
          'data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });

      final state = '${root.path}/state.json';
      OxAppProviders openProviders() =>
          OxAppProviders(persistence: OxPersistenceService(filePath: state))
            ..restoreFromDisk()
            ..ensureBuiltinTools();
      var app = openProviders();
      var chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(() {
        chat.dispose();
        app.dispose();
      });
      app.toolRegistry.setPolicy(
        'memory_search',
        scenario == 'approved' ? OxToolPolicy.ask : OxToolPolicy.auto,
      );
      final provider = OxProviderConfig(
        id: 'library-api',
        name: '目录模型',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        authType: 'none',
        models: const ['catalogue'],
        selectedModel: 'catalogue',
      );
      app.upsertProvider(provider);
      const owner = 'librarian';
      const other = 'archivist';
      const id = 'shelf';
      const source = '旧版地图目录位置为 A17。';
      const old = 'atlas A17';
      const corrected = 'atlas B28';
      app.upsertAgent(
        const OxAgentSummary(id: owner, name: '目录员', providerId: 'library-api'),
      );
      if (scenario == 'binding' || scenario == 'view') {
        app.upsertAgent(
          const OxAgentSummary(
            id: other,
            name: '档案员',
            providerId: 'library-api',
          ),
        );
        app.memoryStore.upsert(
          const OxMemoryRecord(
            id: id,
            agentId: other,
            layer: OxMemoryLayer.l2,
            content: 'atlas other',
          ),
        );
      }
      chat.createSession('馆藏登记', agentId: owner);
      final sourceSession = chat.activeSessionId;
      chat.messages.add(
        OxChatMessage(id: 'original', isUser: true, text: source),
      );
      chat.createSession('核对目录', agentId: owner);
      final session = chat.activeSessionId;
      final note = OxMemoryRecord(
        id: id,
        agentId: owner,
        layer: OxMemoryLayer.l2,
        content: old,
        sourceSession: sourceSession,
        sourceTurnId: 'original',
        sourceMessageDigest: OxMemoryRecord.digestSourceMessage(source),
      );
      app.memoryStore.upsert(note);
      if (scenario == 'replay') {
        app.memoryStore.upsert(
          const OxMemoryRecord(
            id: 'archive',
            agentId: owner,
            layer: OxMemoryLayer.l2,
            content: 'archive B33',
          ),
        );
      }

      final gate = _RequestGate(scenario == 'replay' ? 3 : 2);
      final send = HttpOverrides.runWithHttpOverrides(() async {
        expect(await chat.sendMessageWithActiveConfig('请核对纸本地图目录。'), isTrue);
        if (scenario != 'approved') return;
        final reply = chat.messages.last;
        expect(reply.approvalStatus, OxApprovalStatus.pending);
        final done = Completer<void>();
        void observe() {
          if (reply.deliveryState != 'streaming' && !done.isCompleted) {
            done.complete();
          }
        }

        chat.addListener(observe);
        try {
          chat.resolveApproval(reply.id, OxApprovalStatus.approved);
          await done.future;
        } finally {
          chat.removeListener(observe);
        }
      }, gate);
      late final String replyId;
      try {
        await gate.opened.future.timeout(const Duration(seconds: 5));
        expect(requests.length, gate.pauseAt - 1);
        expect(requests.first, isNot(contains(old)));
        final reply = chat.messages.last;
        replyId = reply.id;
        if (scenario == 'replay') {
          expect(requests.last, contains('A17'));
          expect(reply.toolChain.last.outputSummary, contains('B33'));
        }
        final trace = reply.toolChain.first;
        expect(trace.success, isTrue);
        expect(trace.outputSummary, contains('A17'));
        expect(trace.memorySources!.agent, owner);
        expect(
          trace.memorySources!.versionOf((id: id, layer: 'L2'))?.version,
          1,
        );
        switch (scenario) {
          case 'search' || 'replay':
            app.memoryStore.saveNote(
              note.copyWith(content: corrected),
              replacing: note,
            );
          case 'recent':
            app.memoryStore.setRecallPaused(note, paused: true);
          case 'page':
            chat.switchSession(sourceSession);
            chat.editMessage('original', '目录位置正在复核。');
            chat.switchSession(session);
          case 'authorization':
            app.toolRegistry.setPolicy('memory_search', OxToolPolicy.ask);
          case 'recipient':
            app.upsertProvider(
              provider.copyWith(endpoint: '${provider.endpoint}/new'),
            );
          case 'binding':
            chat.updateActiveSessionBinding(agentId: other);
          case 'view':
            chat.createSession('另一份目录', agentId: other);
            expect(app.currentAgentId, other);
        }
      } finally {
        gate.resume.complete();
        await send.timeout(const Duration(seconds: 5));
      }

      final continued = scenario == 'view' || scenario == 'approved';
      expect(
        requests.length,
        continued ? 2 : gate.pauseAt - 1,
        reason: description,
      );
      final reply = chat.messagesOf(session).last;
      expect(reply.deliveryState, switch (scenario) {
        'binding' => 'interrupted',
        'view' || 'approved' => 'sent',
        _ => 'failed',
      });
      expect(chat.errorForSession(session), switch (scenario) {
        'authorization' => '记忆工具授权已更改，请重新发送。',
        'recipient' => '记忆工具接收的服务商已更改，请重新发送。',
        'binding' || 'view' || 'approved' => null,
        _ => '记忆工具来源已更改，请重新发送。',
      });
      if (continued) {
        expect(requests.last, contains('A17'));
        expect(requests.last, isNot(contains('atlas other')));
        expect(requests.last, isNot(contains('localMemorySources')));
      }
      await app.flushPersistence(throwOnError: true);
      chat.dispose();
      app.dispose();
      app = openProviders();
      chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
      final trace = chat
          .messagesOf(session)
          .singleWhere((row) => row.id == replyId)
          .toolChain
          .first;
      final record = app.memoryStore
          .readCurrentRecords(owner)
          .singleWhere((row) => row.id == id);
      expect(trace.success, isTrue);
      expect(trace.outputSummary, contains('A17'));
      expect(
        trace.memorySources!.versionIn((id: id, layer: 'L2'), record)?.content,
        old,
      );
      expect(
        record.content,
        scenario == 'search' || scenario == 'replay' ? corrected : old,
      );
      expect(record.recallPaused, scenario == 'recent');
    });
  }
}
