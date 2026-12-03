import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_agent_diary_tool.dart';
import 'package:orionekox/core/services/tools/ox_chat_effect_tool.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

void main() {
  Future<
    ({
      Directory dir,
      OxAppProviders providers,
      OxChatRuntimeController runtime,
      HttpServer server,
    })
  >
  createHarness(
    Future<void> Function(
      HttpRequest request,
      int requestIndex,
      Map<String, dynamic> body,
    )
    onRequest, {
    String? tempPrefix,
  }) async {
    final dir = await Directory.systemTemp.createTemp(
      tempPrefix ?? 'tool_reg_',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var count = 0;
    server.listen((request) async {
      count += 1;
      final raw = await utf8.decoder.bind(request).join();
      final body = raw.trim().isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);
      await onRequest(request, count, body);
    });

    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    providers.upsertProvider(
      OxProviderConfig(
        id: 'p_test',
        name: 'LocalMock',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const <String>['model-a'],
        selectedModel: 'model-a',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'agent_a',
        name: 'AgentA',
        providerId: 'p_test',
        model: 'model-a',
      ),
    );
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: 'agent_a');

    addTearDown(() async {
      runtime.dispose();
      providers.dispose();
      await server.close(force: true);
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    return (dir: dir, providers: providers, runtime: runtime, server: server);
  }

  void writeSseDelta(HttpResponse response, Map<String, dynamic> delta) {
    response.write(
      'data: ${jsonEncode(<String, dynamic>{
        'choices': <Map<String, dynamic>>[
          <String, dynamic>{'delta': delta},
        ],
      })}\n\n',
    );
  }

  test('操作说明通过真实工具请求读取，API 固定前缀只有一份导航', () async {
    final overrides = HttpOverrides.current;
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = overrides;
    final requests = <Map<String, dynamic>>[];
    final h = await createHarness((request, index, body) async {
      requests.add(body);
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      if (index < 3) {
        final args = index == 1
            ? {'action': 'list'}
            : {'action': 'read', 'name': 'ox-app.md', 'source': 'module'};
        writeSseDelta(request.response, {
          'tool_calls': [
            {
              'index': 0,
              'id': 'guide-$index',
              'type': 'function',
              'function': {'name': 'skill_read', 'arguments': jsonEncode(args)},
            },
          ],
        });
      } else {
        writeSseDelta(request.response, {'content': '已核对操作说明。'});
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    h.providers.ensureBuiltinTools();
    h.providers.setAgent('agent_a');
    h.runtime.attachChatEffectViewport(() => (_) => OxChatEffectStatus.shown);

    expect(await h.runtime.sendMessageWithActiveConfig('查阅应用操作说明'), isTrue);
    expect(requests, hasLength(3));
    final prefixes = <String>{};
    for (final request in requests) {
      final system = (request['messages'] as List).singleWhere(
        (m) => m['role'] == 'system',
      );
      final content = system['content'] as String;
      prefixes.add(content);
      expect('# OX.md'.allMatches(content), hasLength(1));
      expect(content, contains('ox-app.md'));
      expect(content, isNot(contains('# OrionekoX 应用操作')));
    }
    expect(prefixes, hasLength(1));
    Map<String, dynamic> replyAt(int index) => jsonDecode(
      (requests[index]['messages'] as List).last['content'] as String,
    ) as Map<String, dynamic>;
    expect(
      (replyAt(1)['skills'] as List).map((item) => item['name']),
      containsAll(['ox-app.md', 'ox-container.md', 'ox-devices.md']),
    );
    final content = replyAt(2)['body'] as String;
    expect(content, contains('# OrionekoX 应用操作'));
    expect(content, contains('`chat_effect`'));
    expect(content, contains('600–2200'));
    expect(h.runtime.messages.last.text, '已核对操作说明。');
  });

  test('日记写入经过真实审批并与聊天记录、Operit 钩子隔离', () async {
    final httpOverrides = HttpOverrides.current;
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = httpOverrides;
    const channel = MethodChannel(OxVaultClient.channelName);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final vault = SyntheticKeyedVault();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final entries = Map<String, String>.from((call.arguments as Map)['entries'] as Map);
      if (call.method == 'wrapBatch') {
        return {'ok': true, 'entries': await vault.wrapBatch(entries)};
      }
      if (call.method == 'unwrapBatch') {
        return {
          'ok': true,
          'entries': (await vault.unwrapBatch(entries)).map((key, item) =>
              MapEntry(key, {'status': item.status.name, 'value': item.value})),
        };
      }
      throw MissingPluginException(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    const title = 'Quiet harbor';
    const markdown = '# Evening\n\nThe lighthouse blinked twice.';
    const callId = 'diary-note';
    const wait = Duration(seconds: 5);
    final beforeName = Completer<String>();
    final finished = Completer<void>();
    final bodies = <Map<String, dynamic>>[];
    final h = await createHarness((request, index, body) async {
      bodies.add(body);
      final response = request.response;
      response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
      response.bufferOutput = false;
      if (index == 1) {
        writeSseDelta(response, {
          'tool_calls': [{
            'index': 0,
            'id': callId,
            'type': 'function',
            'function': {'arguments': jsonEncode({'title': title, 'markdown': markdown})},
          }],
        });
        await response.flush();
        await beforeName.future.timeout(wait);
        writeSseDelta(response, {
          'tool_calls': [{
            'index': 0,
            'function': {'name': OxAgentDiaryTool.name},
          }],
        });
      } else {
        writeSseDelta(response, {'content': '已保存。'});
      }
      response.write('data: [DONE]\n\n');
      await response.close();
    });
    h.providers.ensureBuiltinTools();

    void check() {
      final reply = h.runtime.messages.lastOrNull;
      final trace = reply?.toolChain.firstOrNull;
      if (trace == null) return;
      if (trace.toolName == 'tool' && !beforeName.isCompleted) {
        beforeName.complete(jsonEncode(reply!.toJson()));
      }
      if (trace.resolvedOutcome == OxToolCallOutcome.success &&
          reply!.deliveryState == 'sent' && !finished.isCompleted) {
        finished.complete();
      }
    }
    h.runtime.addListener(check);
    addTearDown(() => h.runtime.removeListener(check));
    expect(await h.runtime.sendMessageWithActiveConfig('写一篇今天的日记。').timeout(wait), isTrue);
    expect(await beforeName.future, isNot(contains(title)));
    final reply = h.runtime.messages.last;
    final approval = h.runtime.approvalFor(reply.id)!;
    expect(approval.tool?.toolName, OxAgentDiaryTool.name);
    expect(approval.tool?.argsSummary, isEmpty);
    expect(jsonEncode(reply.toJson()), isNot(contains(title)));

    approval.decide(OxApprovalStatus.approved);
    await finished.future.timeout(wait);
    expect(reply.toolChain.single.outputSummary, '已写入日记本');
    await h.providers.persistence!.flush();
    final diskState = await File('${h.dir.path}/state.json').readAsString();
    expect(diskState, contains(OxAgentDiaryTool.name));
    expect(diskState, isNot(contains(title)));
    expect(diskState, isNot(contains('lighthouse blinked')));

    final diary = h.providers.agentDiaryStore;
    final own = (await diary.open('agent_a'))!;
    final other = (await diary.open('agent_b'))!;
    final entry = (await own.list()).single;
    expect(entry.title, title);
    expect(entry.markdown, markdown);
    expect(await other.list(), isEmpty);
    own.close();
    other.close();

    final sent = (bodies.last['messages'] as List).cast<Map<String, dynamic>>();
    expect(sent.last['tool_call_id'], callId);
    expect(jsonDecode(sent.last['content'] as String), containsPair('id', entry.id));
    final call = (sent[sent.length - 2]['tool_calls'] as List).single as Map;
    expect(jsonDecode((call['function'] as Map)['arguments'] as String),
        {'title': title, 'markdown': markdown});
    final hook = OxOperitPromptHistory(sent).event(
      stage: 'finalize', sessionId: 'test-chat', hookId: 'tool-history',
      packageId: 'test-package', model: 'model-a', tools: const [],
    );
    expect(jsonEncode(hook), contains(callId));
    expect(jsonEncode(hook), isNot(contains(title)));
    expect(jsonEncode(hook), isNot(contains('lighthouse blinked')));
  });

  test('审批后发布真实作品，重复调用沿用回执，修改作品保留身份', () async {
    const name = 'Field notes.md';
    const markdown = '# Field notes\n\nThe observation is complete.';
    final bodies = <Map<String, dynamic>>[];
    final h = await createHarness((request, index, body) async {
      bodies.add(body);
      request.response.headers.contentType = ContentType(
        'text', 'event-stream', charset: 'utf-8',
      );
      if (index < 3) {
        writeSseDelta(request.response, {
          'tool_calls': [
            {
              'index': 0,
              'id': 'publish-edition',
              'type': 'function',
              'function': {
                'name': OxWorkspacePublish.name,
                'arguments': jsonEncode({'name': name, 'content': markdown}),
              },
            },
          ],
        });
      } else {
        writeSseDelta(request.response, {'content': '作品已经存入工作区。'});
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    h.providers.ensureBuiltinTools();
    await h.providers.saveWorkspaceFile(const OxWorkspaceFile(path: name, content: 'Existing'));
    expect(await h.runtime.sendMessageWithActiveConfig('请发布观察笔记'), isTrue);
    final reply = h.runtime.messages.last;
    final first = h.runtime.approvalFor(reply.id)!;
    expect(first.tool?.callId, 'publish-edition');
    expect(h.providers.workspaceStore.files, hasLength(1));

    final second = Completer<OxChatApproval>();
    final finished = Completer<void>();
    void check() {
      final pending = h.runtime.approvalFor(reply.id);
      if (reply.toolChain.length == 2 && pending != null && !second.isCompleted) {
        second.complete(pending);
      }
      if (reply.deliveryState == 'sent' &&
          reply.approvalStatus != OxApprovalStatus.pending &&
          !finished.isCompleted) {
        finished.complete();
      }
    }
    h.runtime.addListener(check);
    try {
      first.decide(OxApprovalStatus.approved);
      final replay = await second.future.timeout(const Duration(seconds: 5));
      final saved = h.providers.workspaceStore.files.singleWhere((file) => file.isArtifact);
      final publication = saved.publication!;
      expect(saved.path, 'Field notes (2).md');
      expect(saved.artifactSource?.agentId, 'agent_a');
      expect(saved.artifactSource?.sessionId, h.runtime.activeSessionId);
      expect(saved.artifactSource?.messageId, reply.id);
      expect(saved.content, markdown);
      expect(publication.publishedAtMs, greaterThan(0));
      replay.decide(OxApprovalStatus.approved);
      await finished.future.timeout(const Duration(seconds: 5));
      expect(bodies, hasLength(3));
      expect(h.providers.workspaceStore.files, hasLength(2));
      expect(reply.toolChain.map((trace) => trace.workspaceArtifact?.id), [
        publication.id, publication.id,
      ]);
      for (final trace in reply.toolChain) {
        expect(jsonDecode(trace.argsSummary), {'name': saved.path});
      }
      for (final request in bodies.skip(1)) {
        final outcome = (request['messages'] as List).last as Map;
        expect(outcome['tool_call_id'], 'publish-edition');
        expect(jsonDecode(outcome['content'] as String), {'id': publication.id, 'path': saved.path});
      }
      final copy = OxChatMessage.fromJson(reply.toJson());
      expect(copy.toolChain.first.workspaceArtifact?.id, publication.id);
      expect(OxToolCallTrace.fromJson(
        reply.toolChain.first.toJson(), allowLocalSources: false,
      ).workspaceArtifact, isNull);

      final edited = await h.providers.toolExecutor.execute(
        callId: 'save-edition',
        toolName: 'workspace_write',
        confirmed: true,
        context: (agentId: 'agent_a', sessionId: h.runtime.activeSessionId),
        arguments: {'path': saved.path, 'content': '$markdown\nSecond reading.'},
      );
      expect(edited.ok, isTrue);
      final state = h.providers.persistence!.loadSync()['workspaceStore'] as Map<String, dynamic>;
      final reopened = OxWorkspaceStore()..restore(state);
      addTearDown(reopened.dispose);
      final revised = reopened.byPath(saved.path)!;
      expect(revised.publication?.id, publication.id);
      expect(revised.publication?.publishedAtMs, publication.publishedAtMs);
      expect(revised.previousVersion, markdown);
      expect(revised.content, endsWith('Second reading.'));
      final fork = await h.providers.saveWorkspaceFile(revised, expected: revised, newCopy: true);
      expect(fork.isArtifact, isTrue);
      expect(fork.publication, isNull);
      expect(reopened.byPath(name)?.content, 'Existing');
    } finally {
      h.runtime.removeListener(check);
    }
  });

  group('Agent 工具归属', () {
    const toolName = 'catalog_lookup';
    const second = OxAgentSummary(
      id: 'agent_b',
      name: '目录助手',
      providerId: 'p_test',
      model: 'model-a',
    );

    OxAgentSummary remoteAgent(int port) => OxAgentSummary(
      id: 'remote',
      name: '远端助手',
      harness: 'claude',
      harnessEndpoint: 'http://127.0.0.1:$port',
      harnessAuthType: 'none',
    );

    void writeLookup(HttpResponse response, int index, {int count = 1}) {
      writeSseDelta(response, {
        'tool_calls': [
          for (var slot = 0; slot < count; slot++)
            {
              'index': slot,
              'id': 'lookup-${index + slot}',
              'type': 'function',
              'function': {'name': toolName, 'arguments': '{}'},
            },
        ],
      });
    }

    Future<void> replyToTurn(
      HttpRequest request,
      int index,
      Map<String, dynamic> body,
    ) async {
      final last = (body['messages'] as List).last as Map;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      if (last['role'] == 'tool') {
        writeSseDelta(request.response, {'content': '已处理'});
      } else {
        writeLookup(request.response, index);
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    }

    void register(
      OxAppProviders app,
      OxToolPolicy policy,
      List<String> owners, {
      Future<void> Function()? duringCall,
    }) {
      app.toolRegistry.upsert(
        OxToolSpec(
          name: toolName,
          description: '查询目录',
          source: OxToolSource.builtin,
          policy: policy,
        ),
      );
      app.toolExecutor.registerContextHandler(toolName, (_, context) async {
        owners.add(context!.agentId);
        if (duringCall != null) await duringCall();
        return '找到目录记录';
      });
    }

    test('请求发出后才启用的工具从下一轮声明开始可用', () async {
      final received = Completer<void>();
      final release = Completer<void>();
      final bodies = <Map<String, dynamic>>[];
      final executed = <String>[];
      final h = await createHarness((request, index, body) async {
        bodies.add(body);
        if (index == 1) {
          received.complete();
          await release.future;
        }
        await replyToTurn(request, index, body);
      });
      final firstTurn = h.runtime.sendMessageWithActiveConfig('查看目录');
      await received.future.timeout(const Duration(seconds: 3));
      register(h.providers, OxToolPolicy.auto, executed);
      release.complete();
      expect(await firstTurn, isTrue);
      expect(executed, isEmpty);
      expect(h.runtime.messages.last.toolChain.single.resolvedOutcome, OxToolCallOutcome.denied);
      expect((bodies.first['tools'] as List? ?? []).any((t) => t['function']['name'] == toolName), isFalse);
      expect(await h.runtime.sendMessageWithActiveConfig('现在查看目录'), isTrue);
      expect(executed, ['agent_a']);
      expect((bodies[2]['tools'] as List).any((t) => t['function']['name'] == toolName), isTrue);
    });

    test('同一条回复内前项的旧决定无法批准或拒绝后一项', () async {
      final owners = <String>[];
      final finished = Completer<void>();
      final h = await createHarness((req, index, body) async {
        if (index != 1) {
          await replyToTurn(req, index, body);
          finished.complete();
          return;
        }
        req.response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        writeSseDelta(req.response, {
          'tool_calls': [
            for (var i = 0; i < 2; i++)
              {'index': i, 'id': 'lookup-$i', 'type': 'function',
                'function': {'name': toolName, 'arguments': '{}'}},
          ],
        });
        req.response.write('data: [DONE]\n\n');
        await req.response.close();
      });
      register(h.providers, OxToolPolicy.ask, owners,
          duringCall: () => Future<void>.delayed(const Duration(milliseconds: 65)));
      await h.runtime.sendMessageWithActiveConfig('检查两个目录');
      final reply = h.runtime.messages.last;
      final first = h.runtime.approvalFor(reply.id)!;
      expect(first.tool!.callId, 'lookup-0');
      expect(reply.toolChain.first.durationMs, 0);
      expect(reply.toolChain.first.outputSummary, isEmpty);
      final next = Completer<OxChatApproval>();
      void checkNext() {
        final active = h.runtime.approvalFor(reply.id);
        if (!next.isCompleted && active?.tool?.callId == 'lookup-1') next.complete(active!);
      }
      h.runtime.addListener(checkNext);
      first.decide(OxApprovalStatus.approved);
      final second = await next.future.timeout(const Duration(seconds: 5));
      h.runtime.removeListener(checkNext);
      first.decide(OxApprovalStatus.rejected);
      first.decide(OxApprovalStatus.approved);
      expect(h.runtime.approvalFor(reply.id)?.tool?.callId, 'lookup-1');
      expect(owners, ['agent_a']);
      second.decide(OxApprovalStatus.approved);
      await finished.future.timeout(const Duration(seconds: 5));
      expect(owners, ['agent_a', 'agent_a']);
      expect(reply.toolChain.every((t) => t.durationMs >= 50), isTrue);
      expect(OxChatMessage.fromJson(reply.toJson()).toolChain.last.durationMs, reply.toolChain.last.durationMs);
    });

    test('切换会话后仅取消原语音回复的审批和排队工具', () async {
      final otherReceived = Completer<void>();
      final releaseOther = Completer<void>();
      final owners = <String>[];
      final h = await createHarness((request, index, _) async {
        final response = request.response;
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        if (index == 1) {
          writeSseDelta(response, {'content': '需要确认。'});
          writeLookup(response, 1, count: 2);
        } else {
          if (index == 2) otherReceived.complete();
          await releaseOther.future;
          writeSseDelta(response, {'content': '另一会话回复'});
        }
        response.write('data: [DONE]\n\n');
        await response.close();
      });
      register(h.providers, OxToolPolicy.ask, owners);
      final runtime = h.runtime;
      final session = runtime.activeSessionId;
      late OxChatMessage reply;
      expect(
        await runtime.sendVoiceMessage(
          '检查目录',
          sessionId: session,
          agentId: 'agent_a',
          onBound: (row, _) {
            reply = row;
          },
        ),
        isTrue,
      );
      final stale = runtime.approvalFor(reply.id)!;
      expect(stale.tool!.callId, 'lookup-1');

      runtime.createSession('另一个会话', agentId: 'agent_a');
      final otherSession = runtime.activeSessionId;
      final other = runtime.sendMessageWithActiveConfig('另一轮对话');
      try {
        await otherReceived.future.timeout(const Duration(seconds: 5));
        final otherReply = runtime.messages.last;
        final otherOperation = runtime.activeOperationToken;
        expect(otherOperation, isNotNull);
        expect(runtime.cancelVoiceReply(otherSession, otherReply), isFalse);
        expect(runtime.cancelVoiceReply(otherSession, reply), isFalse);
        expect(runtime.cancelVoiceReply(session, reply), isTrue);
        expect(runtime.cancelVoiceReply(session, reply), isFalse);
        expect(runtime.activeOperationToken, same(otherOperation));
        expect(otherReply.deliveryState, 'streaming');
        expect(reply.approvalStatus, isNull);
        expect(reply.deliveryState, 'interrupted');
        expect(reply.text, '需要确认。');
        expect(
          reply.toolChain.map((trace) => trace.resolvedOutcome),
          [OxToolCallOutcome.cancelled, OxToolCallOutcome.cancelled],
        );
        final saved = h.providers.persistence!.loadSync()['chatMessages'] as Map;
        final savedReply = (saved[session] as List).last as Map<String, dynamic>;
        expect(savedReply['deliveryState'], 'interrupted');
        expect(savedReply['approvalStatus'], isNull);
      } finally {
        releaseOther.complete();
      }
      expect(await other, isTrue);
      expect(runtime.messages.last.text, '另一会话回复');
      runtime.switchSession(session);
      stale.decide(OxApprovalStatus.approved);
      expect(owners, isEmpty);
      expect(runtime.approvalFor(reply.id), isNull);
      expect(runtime.hasPendingApproval(session), isFalse);
    });

    test('停止审批后续跑会取消等待中的调用并忽略迟到的执行结果', () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      final returned = Completer<void>();
      final owners = <String>[];
      var requests = 0;
      final h = await createHarness((request, index, body) async {
        requests++;
        if (index == 1) {
          request.response.headers.contentType = ContentType('text', 'event-stream');
          writeLookup(request.response, 1, count: 2);
          request.response.write('data: [DONE]\n\n');
          await request.response.close();
        } else {
          await replyToTurn(request, index, body);
        }
      });
      register(h.providers, OxToolPolicy.ask, owners, duringCall: () async {
        if (entered.isCompleted) return;
        entered.complete();
        await release.future;
        returned.complete();
      });
      final runtime = h.runtime;
      final session = runtime.activeSessionId;
      late OxChatMessage reply;
      late Object initialOperation;
      expect(
        await runtime.sendVoiceMessage(
          '检查目录',
          sessionId: session,
          agentId: 'agent_a',
          onBound: (row, operation) {
            reply = row;
            initialOperation = operation;
          },
        ),
        isTrue,
      );
      final decision = runtime.approvalFor(reply.id)!;
      decision.decide(OxApprovalStatus.approved);
      try {
        await entered.future.timeout(const Duration(seconds: 5));
        expect(runtime.activeOperationToken, isNotNull);
        expect(runtime.activeOperationToken, isNot(same(initialOperation)));
        expect(runtime.cancelVoiceReply(session, reply), isTrue);
      } finally {
        release.complete();
      }
      await returned.future.timeout(const Duration(seconds: 5));
      decision.decide(OxApprovalStatus.approved);
      await Future<void>.delayed(Duration.zero);
      expect(owners, ['agent_a']);
      expect(requests, 1);
      expect(reply.deliveryState, 'interrupted');
      expect(
        reply.toolChain.map((trace) => trace.resolvedOutcome),
        [OxToolCallOutcome.cancelled, OxToolCallOutcome.cancelled],
      );
      expect(runtime.approvalFor(reply.id), isNull);
      expect(runtime.activeOperationToken, isNull);
    });

    test('准备历史附件时停止语音不会绑定回复或发出请求', () async {
      var requests = 0;
      final h = await createHarness((request, _, _) async {
        requests++;
        final response = request.response;
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        writeSseDelta(response, {'content': '已收到附件'});
        response.write('data: [DONE]\n\n');
        await response.close();
      });
      final file = await File('${h.dir.path}/note.txt').writeAsString('Alpha');
      final runtime = h.runtime;
      runtime.addPendingAttachment(
        OxChatAttachment.local(
          id: 'note',
          name: 'note.txt',
          path: file.path,
          bytes: 5,
        ),
      );
      expect(await runtime.sendMessageWithActiveConfig('保存附件'), isTrue);
      final previous = List<OxChatMessage>.of(runtime.messages);
      expect(
        previous.firstWhere((row) => row.isUser).attachments.single.sha256,
        isNotEmpty,
      );
      runtime.lastErrorMessage = '此前提示';
      runtime.saveDraft('原草稿');

      var current = true;
      var bound = false;
      final turn = runtime.sendVoiceMessage(
        '继续聊天',
        sessionId: runtime.activeSessionId,
        agentId: 'agent_a',
        onBound: (_, _) {
          bound = true;
        },
        isCurrent: () => current,
      );
      expect(runtime.activeOperationToken, isNotNull);
      current = false;
      expect(await turn, isFalse);
      expect(bound, isFalse);
      expect(requests, 1);
      expect(runtime.messages, previous);
      expect(runtime.activeOperationToken, isNull);
      expect(runtime.lastErrorMessage, '此前提示');
      expect(runtime.currentDraft, '原草稿');
    });

    test('切句保持工具调用参数与回执，下一轮普通回复只记录一份', () async {
      final captured = <Map<String, dynamic>>[];
      const text = '前言。\n```json\n{"文":"甲。乙！"}\n```\n结尾。';
      final h = await createHarness((req, index, body) async {
        captured.add(body);
        req.response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        if ((body['messages'] as List).last['role'] == 'tool') {
          writeSseDelta(req.response, {'content': text});
        } else {
          writeLookup(req.response, index);
        }
        req.response.write('data: [DONE]\n\n');
        await req.response.close();
      });
      register(h.providers, OxToolPolicy.auto, []);
      h.providers.waifuStore.save(
        'agent_a',
        '```ox-waifu\n{"version":1,"mode":"longform"}\n```',
        previous: null,
      );
      expect(await h.runtime.sendMessageWithActiveConfig('读目录'), isTrue);
      expect(captured, hasLength(2));
      final history = captured.last['messages'] as List;
      final request = history.singleWhere((row) => row['tool_calls'] != null);
      expect(request['tool_calls'][0]['function']['arguments'], '{}');
      final result = history.singleWhere((row) => row['role'] == 'tool');
      expect(result['content'], '找到目录记录');
      final reply = h.runtime.messages.last;
      expect(reply.text, text);
      expect(reply.replySegments.map((s) => s.text), [
        '前言。\n',
        '```json\n{"文":"甲。乙！"}\n```\n',
        '结尾。',
      ]);
      expect(reply.toolChain.single.outputSummary, '找到目录记录');
      expect(h.runtime.messages, hasLength(2));
    });

    test('两个 Agent 正式发送的工具声明、OX.md 与实际执行各自生效', () async {
      final bodies = <Map<String, dynamic>>[];
      final owners = <String>[];
      final h = await createHarness((request, index, body) async {
        bodies.add(body);
        await replyToTurn(request, index, body);
      });
      h.providers.ensureBuiltinTools();
      register(h.providers, OxToolPolicy.auto, owners);
      final first = h.providers.activeAgentById('agent_a')!;
      expect(
        await h.providers.saveAgentProfile(
          first,
          first.copyWith(disabledTools: {toolName}),
        ),
        isTrue,
      );
      h.providers.upsertAgent(second);
      expect(await h.runtime.sendMessageWithActiveConfig('查目录'), isTrue);
      expect(
        h.runtime.messages.last.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.denied,
      );
      h.runtime.createSession('索引查询', agentId: second.id);
      expect(await h.runtime.sendMessageWithActiveConfig('查目录'), isTrue);
      expect(owners, [second.id]);
      expect(bodies, hasLength(4));
      List<String> declarations(Map body) => [
        for (final tool in body['tools'] as List)
          tool['function']['name'] as String,
      ];
      for (final index in [0, 1, 2, 3]) {
        final allowed = index >= 2;
        final body = bodies[index];
        final system = (body['messages'] as List).firstWhere(
          (message) => message['role'] == 'system',
        );
        expect(declarations(body).contains(toolName), allowed);
        expect(system['content'], contains('ox-tools.md'));
        expect(system['content'], isNot(contains('`$toolName`')));
      }
      expect(
        (bodies[1]['messages'] as List).last['content'],
        contains('此 Agent 已停用'),
      );
      expect((bodies[3]['messages'] as List).last['content'], '找到目录记录');
    });

    test('从不调用的 Agent 可以聊天，Provider 要求调用时仍按 Agent 设置执行', () async {
      final bodies = <Map<String, dynamic>>[];
      final owners = <String>[];
      final h = await createHarness((request, index, body) async {
        bodies.add(body);
        await replyToTurn(request, index, body);
      });
      final p = h.providers.providers.singleWhere((p) => p.id == 'p_test');
      h.providers.upsertProvider(p.copyWith(toolChoice: 'required'));
      final first = h.providers.activeAgentById('agent_a')!;
      h.providers.upsertAgent(first.copyWith(toolPolicy: 'never'));
      h.providers.ensureBuiltinTools();
      register(h.providers, OxToolPolicy.auto, owners);

      expect(await h.runtime.sendMessageWithActiveConfig('查目录'), isTrue);
      expect(owners, isEmpty);
      expect(h.runtime.messages.last.text, '已处理');
      expect(h.runtime.messages.last.toolChain.single.resolvedOutcome,
          OxToolCallOutcome.denied);
      for (final body in bodies) {
        expect(body, isNot(contains('tools')));
        expect(body['tool_choice'], isNot('required'));
        final messages = body['messages'] as List;
        expect(messages.where((m) => m['role'] == 'system').map((m) => m['content']).join(),
            isNot(contains('`$toolName`')));
      }

      h.providers.upsertAgent(second);
      h.runtime.createSession('有工具的对话', agentId: second.id);
      expect(await h.runtime.sendMessageWithActiveConfig('查目录'), isTrue);
      expect(owners, [second.id]);
      expect(bodies.last['tool_choice'], 'required');
    });

    test('审批期间停用后再次检查发起 Agent，本轮回传拒绝结果', () async {
      final owners = <String>[];
      final continuation = Completer<Map<String, dynamic>>();
      final h = await createHarness((request, index, body) async {
        if (index == 2) continuation.complete(body);
        await replyToTurn(request, index, body);
      });
      register(h.providers, OxToolPolicy.ask, owners);
      final first = h.providers.activeAgentById('agent_a')!;
      await h.runtime.sendMessageWithActiveConfig('查目录');
      final reply = h.runtime.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(
        await h.providers.saveAgentProfile(
          first,
          first.copyWith(disabledTools: {toolName}),
        ),
        isTrue,
      );
      h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      final body = await continuation.future.timeout(
        const Duration(seconds: 5),
      );
      expect(owners, isEmpty);
      expect(
        reply.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.denied,
      );
      expect(
        (body['messages'] as List).last['content'],
        contains('此 Agent 已停用'),
      );
      expect(body.containsKey('tools'), isFalse);
    });

    test('审批续轮沿用发起时的人设，OX.md 反映当前授权', () async {
      final bodies = <Map<String, dynamic>>[];
      final continued = Completer<void>();
      final h = await createHarness((request, index, body) async {
        bodies.add(body);
        await replyToTurn(request, index, body);
        if (index == 2) continued.complete();
      });
      h.providers.ensureBuiltinTools();
      register(h.providers, OxToolPolicy.ask, []);
      final first = h.providers.activeAgentById('agent_a')!.copyWith(systemPrompt: '首轮资料');
      h.providers.upsertAgent(first);
      await h.runtime.sendMessageWithActiveConfig('查目录');
      final reply = h.runtime.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      h.providers.upsertAgent(first.copyWith(
        systemPrompt: '下一轮才生效的资料',
        disabledTools: {toolName},
      ));
      h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      await continued.future.timeout(const Duration(seconds: 5));
      String systemOf(Map body) => (body['messages'] as List)
          .singleWhere((m) => m['role'] == 'system')['content'] as String;
      expect(systemOf(bodies.first), contains('ox-tools.md'));
      expect(jsonEncode(bodies.first['tools']), contains(toolName));
      final system = systemOf(bodies.last);
      expect(system, contains('首轮资料'));
      expect(system, isNot(contains('下一轮才生效的资料')));
      expect(system, isNot(contains('`$toolName`')));
    });

    for (final policy in [OxToolPolicy.auto, OxToolPolicy.ask]) {
      test('收到 SSE 工具调用前同一会话改绑，旧轮释放且不交付 ${policy.key}', () async {
        final firstDelta = Completer<void>();
        final release = Completer<void>();
        final owners = <String>[];
        var requests = 0;
        final h = await createHarness((request, index, body) async {
          requests++;
          if (index > 1) {
            await replyToTurn(request, index, body);
            return;
          }
          final response = request.response;
          response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          response.bufferOutput = false;
          writeSseDelta(response, {'content': 'A 已开始'});
          await response.flush();
          await release.future;
          try {
            writeLookup(response, index);
            response.write('data: [DONE]\n\n');
            await response.close();
          } on IOException {
            // 客户端已断开旧请求。
          }
        });
        register(h.providers, policy, owners);
        h.providers.upsertAgent(second.copyWith(disabledTools: {toolName}));
        h.runtime.addListener(() {
          if (!firstDelta.isCompleted &&
              h.runtime.messages.lastOrNull?.text == 'A 已开始') {
            firstDelta.complete();
          }
        });
        final old = h.runtime.sendMessageWithActiveConfig('A 查目录');
        await firstDelta.future.timeout(const Duration(seconds: 3));
        final reply = h.runtime.messages.last;
        h.runtime.updateActiveSessionBinding(agentId: second.id);
        release.complete();
        await old;
        expect(requests, 1);
        expect(owners, isEmpty);
        expect(reply.approvalStatus, isNull);
        expect(reply.deliveryState, 'interrupted');
        expect(reply.text, 'A 已开始');
        expect(reply.toolChain, isEmpty);
        expect(h.runtime.activeOperationToken, isNull);
      });
    }

    test('切换并改绑另一聊天时，原会话继续原 Agent 的工具轮次', () async {
      final received = Completer<void>();
      final release = Completer<void>();
      final owners = <String>[];
      var requests = 0;
      final h = await createHarness((request, index, body) async {
        requests++;
        if (index == 1) {
          received.complete();
          await release.future;
        }
        await replyToTurn(request, index, body);
      });
      register(h.providers, OxToolPolicy.auto, owners);
      h.providers.upsertAgent(second.copyWith(disabledTools: {toolName}));
      final first = h.runtime.activeSessionId;
      final sending = h.runtime.sendMessageWithActiveConfig('继续 A');
      await received.future;
      final originalToken = h.runtime.activeOperationToken;
      h.runtime.updateActiveSessionBinding(
        agentId: ' agent_a ',
        modelOverride: 'model-a',
      );
      expect(h.runtime.activeOperationToken, same(originalToken));
      h.runtime.createSession('另一个聊天', agentId: 'agent_a');
      h.runtime.updateActiveSessionBinding(agentId: second.id);
      release.complete();
      await sending;
      expect(owners, ['agent_a']);
      expect(requests, 2);
      expect(h.runtime.messagesOf(first).last.text, '已处理');
      expect(h.runtime.messages, isEmpty);
    });

    test('远端 Harness 轮次回执前改绑，不再展示或提交旧审批', () async {
      final received = Completer<void>();
      final release = Completer<void>();
      final flushed = Completer<void>();
      final permission = Completer<void>();
      final apiReceived = Completer<void>();
      final releaseApi = Completer<void>();
      final counts = <String, int>{};
      const sessionId = 'oxs_0123456789abcdef';
      const approvalId = '01010101010101010101010101010101';
      final h = await createHarness((request, _, body) async {
        final path = request.uri.path;
        counts[path] = (counts[path] ?? 0) + 1;
        if (path == '/v1/chat/completions') {
          apiReceived.complete();
          await releaseApi.future;
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          writeSseDelta(request.response, {'content': 'B 的回复'});
          request.response.write('data: [DONE]\n\n');
        } else if (path == '/v1/sessions') {
          request.response.statusCode = 201;
          request.response.write(
            jsonEncode({
              'ok': true,
              'session': {'session_id': sessionId},
            }),
          );
        } else if (path.endsWith('/permissions/$approvalId')) {
          request.response.write(jsonEncode({'ok': true}));
          if (!permission.isCompleted) permission.complete();
        } else if (path == '/v1/sessions/$sessionId/turns') {
          received.complete();
          await release.future;
          try {
            request.response.bufferOutput = false;
            for (final record in [
              {
                'type': 'permission_request',
                'approval_id': approvalId,
                'title': '读取',
                'detail': 'fixture.txt',
              },
              {'type': 'tool_call', 'id': 'remote-call', 'name': 'remote_read'},
              {'type': 'done', 'text': 'A 的旧回复'},
            ]) {
              request.response.writeln(
                jsonEncode({'session_id': sessionId, ...record}),
              );
            }
            await request.response.close();
          } on IOException {
            // 已断开的首轮仍会尝试发出迟到的回执。
          } finally {
            flushed.complete();
          }
          return;
        } else {
          fail('意外的桥接请求 ${request.method} $path');
        }
        await request.response.close();
      });
      h.providers.upsertAgent(remoteAgent(h.server.port));
      h.providers.upsertAgent(second);
      h.runtime.updateActiveSessionBinding(agentId: 'remote');
      await h.runtime.sendMessageWithActiveConfig('远端工具');
      await received.future.timeout(const Duration(seconds: 3));
      final old = h.runtime.messages.last;
      var offered = false;
      final settled = Completer<void>();
      void observe() {
        if (h.runtime.activeSession.agentId == second.id &&
            !offered &&
            h.runtime.harnessApprovalFor(old.id) != null) {
          offered = true;
          h.runtime.resolveApproval(old.id, OxApprovalStatus.approved);
        }
        if (old.deliveryState != 'streaming' && !settled.isCompleted) {
          settled.complete();
        }
      }

      h.runtime.addListener(observe);
      h.runtime.updateActiveSessionBinding(agentId: second.id);
      final newTurn = h.runtime.sendMessageWithActiveConfig('B 单独回答');
      await Future.any([
        apiReceived.future,
        newTurn,
      ]).timeout(const Duration(seconds: 3));
      final newToken = h.runtime.activeOperationToken;
      release.complete();
      await flushed.future;
      await settled.future.timeout(const Duration(seconds: 3));
      if (offered) await permission.future.timeout(const Duration(seconds: 3));
      h.runtime.resolveApproval(old.id, OxApprovalStatus.approved);
      final retained =
          newToken != null &&
          identical(h.runtime.activeOperationToken, newToken) &&
          h.runtime.messages.last.deliveryState == 'streaming';
      releaseApi.complete();
      final sent = await newTurn;
      h.runtime.removeListener(observe);
      expect(counts, {
        '/v1/sessions': 1,
        '/v1/sessions/$sessionId/turns': 1,
        '/v1/chat/completions': 1,
      });
      expect(sent, isTrue);
      expect(retained, isTrue);
      expect(offered, isFalse);
      expect(old.toolChain, isEmpty);
      expect(old.deliveryState, 'interrupted');
      expect(old.harnessError, contains('结果未确认'));
      expect(old.text, isEmpty);
      expect(h.runtime.messages.last.text, 'B 的回复');
    });

    for (final action in ['改绑', '先停止再改绑', '删除原会话']) {
      test('「$action」后立即发往 Harness，已开始的 API 工具晚回仍归原轮', () async {
        final toolStarted = Completer<void>();
        final finishTool = Completer<void>();
        final remoteStarted = Completer<void>();
        final finishRemote = Completer<void>();
        final counts = <String, int>{};
        final owners = <String>[];
        const bridge = 'oxs_0123456789abcdef';
        final h = await createHarness((request, index, body) async {
          final path = request.uri.path;
          counts[path] = (counts[path] ?? 0) + 1;
          if (path == '/v1/chat/completions') {
            await replyToTurn(request, index, body);
            return;
          }
          if (path == '/v1/sessions') {
            request.response.statusCode = 201;
            request.response.write(
              jsonEncode({
                'ok': true,
                'session': {'session_id': bridge},
              }),
            );
          } else if (path == '/v1/sessions/$bridge/turns') {
            remoteStarted.complete();
            await finishRemote.future;
            request.response.writeln(
              jsonEncode({
                'type': 'done',
                'session_id': bridge,
                'text': '远端 B 已完成',
              }),
            );
          } else {
            fail('意外的桥接请求 ${request.method} $path');
          }
          await request.response.close();
        });
        register(
          h.providers,
          OxToolPolicy.auto,
          owners,
          duringCall: () {
            toolStarted.complete();
            return finishTool.future;
          },
        );
        h.providers.upsertAgent(remoteAgent(h.server.port));
        final origin = h.runtime.activeSessionId;
        final oldSend = h.runtime.sendMessageWithActiveConfig('A 启动工具');
        await toolStarted.future.timeout(const Duration(seconds: 3));
        final oldReply = h.runtime.messages.last;
        if (action == '删除原会话') {
          h.runtime.createSession('B 的会话', agentId: 'remote');
          h.runtime.deleteSession(origin);
        } else {
          if (action == '先停止再改绑') h.runtime.stopStream();
          h.runtime.updateActiveSessionBinding(agentId: 'remote');
        }

        expect(await h.runtime.sendMessageWithActiveConfig('B 处理'), isTrue);
        await remoteStarted.future.timeout(const Duration(seconds: 3));
        final newReply = h.runtime.messages.last;
        final newToken = h.runtime.activeOperationToken;
        expect(newToken, isNotNull);
        finishTool.complete();
        await oldSend;
        expect(h.runtime.activeOperationToken, same(newToken));
        expect(newReply.deliveryState, 'streaming');
        expect(oldReply.deliveryState, 'interrupted');
        if (action == '改绑') {
          expect(
            oldReply.toolChain.single.resolvedOutcome,
            OxToolCallOutcome.unconfirmed,
          );
        }
        expect(
          oldReply.toolChain.single.outputSummary,
          isNot(contains('找到目录记录')),
        );
        final complete = Completer<void>();
        h.runtime.addListener(() {
          if (!complete.isCompleted && newReply.deliveryState != 'streaming') {
            complete.complete();
          }
        });
        finishRemote.complete();
        await complete.future.timeout(const Duration(seconds: 3));
        expect(counts, {
          '/v1/chat/completions': 1,
          '/v1/sessions': 1,
          '/v1/sessions/$bridge/turns': 1,
        });
        expect(owners, ['agent_a']);
        expect(newReply.deliveryState, 'sent');
        expect(newReply.text, '远端 B 已完成');
        expect(newReply.toolChain, isEmpty);
        expect(h.runtime.activeOperationToken, isNull);
        if (action == '删除原会话') {
          expect(h.runtime.sessions.any((s) => s.id == origin), isFalse);
          expect(h.runtime.messagesOf(origin), isEmpty);
        }
      });
    }

    test('会话改绑使原审批过期，归档或缺失的 Agent 不能借用其他 Agent 发送', () async {
      var requests = 0;
      final owners = <String>[];
      final h = await createHarness((request, index, body) async {
        requests++;
        await replyToTurn(request, index, body);
      });
      register(h.providers, OxToolPolicy.ask, owners);
      h.providers.upsertAgent(second);
      await h.runtime.sendMessageWithActiveConfig('第一次查目录');
      final stale = h.runtime.messages.last;
      expect(stale.approvalStatus, OxApprovalStatus.pending);
      h.runtime.updateActiveSessionBinding(agentId: second.id);
      expect(stale.approvalStatus, OxApprovalStatus.timeout);
      h.runtime.resolveApproval(stale.id, OxApprovalStatus.approved);
      h.runtime.updateActiveSessionBinding(agentId: 'agent_a');
      h.runtime.resolveApproval(stale.id, OxApprovalStatus.approved);
      expect(stale.toolChain.single.resolvedOutcome, OxToolCallOutcome.timeout);
      await h.runtime.sendMessageWithActiveConfig('第二次查目录');
      final pending = h.runtime.messages.last;
      expect(pending.approvalStatus, OxApprovalStatus.pending);
      final first = h.providers.activeAgentById('agent_a')!;
      await h.providers.saveAgent(first.copyWith(archived: true));
      h.runtime.resolveApproval(pending.id, OxApprovalStatus.approved);
      expect(pending.approvalStatus, OxApprovalStatus.timeout);
      expect(await h.runtime.sendMessageWithActiveConfig('重试'), isFalse);
      expect(h.runtime.lastErrorMessage, contains('重新选择 Agent'));
      h.runtime.updateActiveSessionBinding(agentId: 'missing');
      expect(await h.runtime.sendMessageWithActiveConfig('缺失的档案'), isFalse);
      expect(requests, 2);
      expect(owners, isEmpty);
    });

    test('从磁盘重载后已删除的发起 Agent 不能继续完成待审批工具', () async {
      var requests = 0;
      final owners = <String>[];
      final h = await createHarness((request, index, body) async {
        requests++;
        await replyToTurn(request, index, body);
      });
      register(h.providers, OxToolPolicy.ask, owners);
      h.providers.upsertAgent(second);
      await h.runtime.sendMessageWithActiveConfig('查目录');
      final reply = h.runtime.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      final store = h.providers.persistence!;
      final disk = store.loadForBackupExportSync();
      (disk['agents'] as List).removeWhere((agent) => agent['id'] == 'agent_a');
      await store.saveConfirmed(disk);
      await h.providers.restoreFromDiskAsync();
      h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      expect(reply.approvalStatus, OxApprovalStatus.timeout);
      expect(reply.toolChain.single.resolvedOutcome, OxToolCallOutcome.timeout);
      expect(owners, isEmpty);
      expect(requests, 1);
    });
  });

  group('多轮工具循环与预算', () {
    test('支持三轮以上连续工具调用且每轮独立集合不重复执行', () async {
      final recordedBodies = <Map<String, dynamic>>[];
      final executedCalls = <String>[];

      final h = await createHarness((request, index, body) async {
        recordedBodies.add(body);
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (index == 1) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-r1',
                'type': 'function',
                'function': {'name': 'alpha', 'arguments': '{"step":1}'},
              },
            ],
          });
        } else if (index == 2) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-r2',
                'type': 'function',
                'function': {'name': 'alpha', 'arguments': '{"step":2}'},
              },
            ],
          });
        } else if (index == 3) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-r3-a',
                'type': 'function',
                'function': {'name': 'alpha', 'arguments': '{"step":3}'},
              },
              {
                'index': 1,
                'id': 'call-r3-b',
                'type': 'function',
                'function': {'name': 'beta', 'arguments': '{"step":4}'},
              },
            ],
          });
        } else {
          writeSseDelta(request.response, {'content': 'all rounds finished'});
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'alpha',
          description: 'Alpha tool',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'beta',
          description: 'Beta tool',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolExecutor.registerHandler('alpha', (args) async {
        executedCalls.add('alpha:${args['step']}');
        return 'ok-${args['step']}';
      });
      h.providers.toolExecutor.registerHandler('beta', (args) async {
        executedCalls.add('beta:${args['step']}');
        return 'ok-${args['step']}';
      });

      final accepted = await h.runtime.sendMessageWithActiveConfig('run chain');
      expect(accepted, isTrue);
      expect(executedCalls, <String>[
        'alpha:1',
        'alpha:2',
        'alpha:3',
        'beta:4',
      ]);
      expect(recordedBodies, hasLength(4));

      final finalMessages = recordedBodies.last['messages'] as List<dynamic>;
      final toolMessages = finalMessages
          .whereType<Map<String, dynamic>>()
          .where((m) => m['role'] == 'tool')
          .toList();
      expect(toolMessages.map((m) => m['tool_call_id']).toList(), <String>[
        'call-r1',
        'call-r2',
        'call-r3-a',
        'call-r3-b',
      ]);
      expect(toolMessages.map((m) => m['content']).toList(), <String>[
        'ok-1',
        'ok-2',
        'ok-3',
        'ok-4',
      ]);

      final reply = h.runtime.messages.last;
      expect(reply.text, 'all rounds finished');
      expect(reply.deliveryState, 'sent');
      expect(reply.toolChain.map((t) => t.callId).toList(), <String>[
        'call-r1',
        'call-r2',
        'call-r3-a',
        'call-r3-b',
      ]);
      expect(h.runtime.phase, OxStreamPhase.idle);
      expect(h.runtime.streamingSessionId, isNull);
      expect(h.runtime.activeOperationToken, isNull);
    });

    test('用户停止第八轮工具后清理状态', () async {
      var requests = 0;
      var invocations = 0;
      final h = await createHarness((request, index, body) async {
        requests += 1;
        if (requests > 8) {
          request.response.statusCode = 400;
          await request.response.close();
          return;
        }
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        writeSseDelta(request.response, {
          'tool_calls': [
            {
              'index': 0,
              'id': 'loop-$index',
              'type': 'function',
              'function': {'name': 'alpha', 'arguments': '{"n":$index}'},
            },
          ],
        });
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'alpha',
          description: 'Alpha tool',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolExecutor.registerHandler('alpha', (args) async {
        invocations += 1;
        if (invocations == 8) h.runtime.stopStream();
        return 'looped';
      });

      await h.runtime.sendMessageWithActiveConfig('loop forever');
      expect(requests, 8);
      expect(invocations, 8);
      expect(h.runtime.messages.last.deliveryState, 'interrupted');
      expect(h.runtime.phase, OxStreamPhase.idle);
      expect(h.runtime.streamingSessionId, isNull);
      expect(h.runtime.activeOperationToken, isNull);
    });
  });

  group('取消、立即重发与切换会话所有权', () {
    test('工具执行中停止后立即重发，迟到结果不修改新请求', () async {
      var requests = 0;
      final firstStarted = Completer<void>();
      final firstRelease = Completer<void>();

      final h = await createHarness((request, index, body) async {
        requests += 1;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (index == 1) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-old',
                'type': 'function',
                'function': {'name': 'slow_tool', 'arguments': '{"tag":"old"}'},
              },
            ],
          });
        } else {
          writeSseDelta(request.response, {'content': 'fresh-reply'});
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'slow_tool',
          description: 'Slow tool',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolExecutor.registerHandler('slow_tool', (args) async {
        if (args['tag'] == 'old') {
          if (!firstStarted.isCompleted) firstStarted.complete();
          await firstRelease.future;
          return 'late-old-output';
        }
        return 'fresh-output';
      });

      final firstFuture = h.runtime.sendMessageWithActiveConfig('first turn');
      await firstStarted.future.timeout(const Duration(seconds: 5));

      h.runtime.stopStream();
      expect(h.runtime.phase, OxStreamPhase.idle);
      expect(h.runtime.activeOperationToken, isNull);
      final oldReply = h.runtime.messages.last;
      expect(oldReply.deliveryState, 'interrupted');

      // 停止后在迟到工具完成前立即重发新请求。
      final secondFuture = h.runtime.sendMessageWithActiveConfig('second turn');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      firstRelease.complete();

      await Future.wait(<Future<void>>[firstFuture, secondFuture]);

      expect(requests, 2, reason: '被取消的旧轮次不得发出续轮请求');
      expect(oldReply.deliveryState, 'interrupted');
      expect(oldReply.toolChain.single.outputSummary, isNot('late-old-output'));
      expect(h.runtime.messages.last.text, 'fresh-reply');
      expect(h.runtime.messages.last.deliveryState, 'sent');
      expect(h.runtime.phase, OxStreamPhase.idle);
      expect(h.runtime.streamingSessionId, isNull);
      expect(h.runtime.activeOperationToken, isNull);
    });

    test('工具执行期间切换会话，结果仅归档原会话且停止后切走不污染新会话', () async {
      final toolStarted = Completer<void>();
      final toolRelease = Completer<void>();

      final h = await createHarness((request, index, body) async {
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (index == 1) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-s1',
                'type': 'function',
                'function': {'name': 'hold_tool', 'arguments': '{"slot":"a"}'},
              },
            ],
          });
        } else if (index == 2) {
          writeSseDelta(request.response, {'content': 'session-a-done'});
        } else if (index == 3) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-s2',
                'type': 'function',
                'function': {'name': 'hold_tool', 'arguments': '{"slot":"b"}'},
              },
            ],
          });
        } else {
          writeSseDelta(request.response, {'content': 'session-a-second-done'});
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      final secondStarted = Completer<void>();
      final secondRelease = Completer<void>();

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'hold_tool',
          description: 'Hold tool',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolExecutor.registerHandler('hold_tool', (args) async {
        if (args['slot'] == 'a') {
          if (!toolStarted.isCompleted) toolStarted.complete();
          await toolRelease.future;
          return 'held-a';
        }
        if (!secondStarted.isCompleted) secondStarted.complete();
        await secondRelease.future;
        return 'held-b-late';
      });

      final sessionA = h.runtime.activeSessionId;
      final turnA = h.runtime.sendMessageWithActiveConfig('ask in A');
      await toolStarted.future.timeout(const Duration(seconds: 5));

      // 切换到新建的会话 B。
      h.runtime.createSession('Session B', agentId: 'agent_a');
      final sessionB = h.runtime.activeSessionId;
      expect(sessionB, isNot(sessionA));

      toolRelease.complete();
      await turnA;

      expect(h.runtime.messagesOf(sessionB), isEmpty);
      expect(h.runtime.messagesOf(sessionA).last.text, 'session-a-done');
      expect(h.runtime.messagesOf(sessionA).last.deliveryState, 'sent');

      // 会话 B 发起工具轮次后停止并切回会话 A 立即重发，B 的迟到结果不串扰 A。
      final turnB = h.runtime.sendMessageWithActiveConfig('ask in B');
      await secondStarted.future.timeout(const Duration(seconds: 5));
      h.runtime.stopStream();
      h.runtime.switchSession(sessionA);
      final turnA2 = h.runtime.sendMessageWithActiveConfig('ask again in A');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      secondRelease.complete();
      await Future.wait(<Future<void>>[turnB, turnA2]);

      expect(h.runtime.messagesOf(sessionB).last.deliveryState, 'interrupted');
      expect(h.runtime.messagesOf(sessionA).last.text, 'session-a-second-done');
      expect(h.runtime.messagesOf(sessionA).last.deliveryState, 'sent');
      expect(h.runtime.phase, OxStreamPhase.idle);
      expect(h.runtime.streamingSessionId, isNull);
      expect(h.runtime.activeOperationToken, isNull);
    });
  });

  group('审批接线与边界条件', () {
    test('reject 按实际拒绝结果回传模型且不执行工具', () async {
      final recordedBodies = <Map<String, dynamic>>[];
      var invocations = 0;

      final h = await createHarness((request, index, body) async {
        recordedBodies.add(body);
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (index == 1) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-ask-1',
                'type': 'function',
                'function': {
                  'name': 'danger_op',
                  'arguments': '{"target":"a"}',
                },
              },
            ],
          });
        } else {
          writeSseDelta(request.response, {
            'content': 'acknowledged rejection',
          });
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'danger_op',
          description: 'Danger op',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.ask,
        ),
      );
      h.providers.toolExecutor.registerHandler('danger_op', (args) async {
        invocations += 1;
        return 'executed';
      });

      await h.runtime.sendMessageWithActiveConfig('run danger');
      final reply = h.runtime.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(invocations, 0);

      h.runtime.resolveApproval(reply.id, OxApprovalStatus.rejected);
      // 重复调用应被忽略。
      h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(invocations, 0);
      expect(reply.approvalStatus, OxApprovalStatus.rejected);
      expect(
        reply.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.rejected,
      );
      expect(recordedBodies, hasLength(2));
      final toolMsg = (recordedBodies[1]['messages'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .lastWhere((m) => m['role'] == 'tool');
      expect(toolMsg['tool_call_id'], 'call-ask-1');
      expect(toolMsg['content'].toString(), contains('拒绝'));
      expect(reply.text, 'acknowledged rejection');
      expect(h.runtime.phase, OxStreamPhase.idle);
    });

    test('混合 auto 与 ask 工具时仅执行前置 auto，批准后执行待确认与后续工具且不重复执行', () async {
      final order = <String>[];
      final h = await createHarness((request, index, body) async {
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (index == 1) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'c-auto-1',
                'type': 'function',
                'function': {'name': 'auto_one', 'arguments': '{}'},
              },
              {
                'index': 1,
                'id': 'c-ask-2',
                'type': 'function',
                'function': {'name': 'ask_two', 'arguments': '{"x":2}'},
              },
              {
                'index': 2,
                'id': 'c-auto-3',
                'type': 'function',
                'function': {'name': 'auto_three', 'arguments': '{}'},
              },
            ],
          });
        } else {
          writeSseDelta(request.response, {'content': 'mixed complete'});
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'auto_one',
          description: 'auto 1',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'ask_two',
          description: 'ask 2',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.ask,
        ),
      );
      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'auto_three',
          description: 'auto 3',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );

      h.providers.toolExecutor.registerHandler('auto_one', (_) async {
        order.add('auto_one');
        return 'r1';
      });
      h.providers.toolExecutor.registerHandler('ask_two', (_) async {
        order.add('ask_two');
        return 'r2';
      });
      h.providers.toolExecutor.registerHandler('auto_three', (_) async {
        order.add('auto_three');
        return 'r3';
      });

      await h.runtime.sendMessageWithActiveConfig('mixed');
      final reply = h.runtime.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(order, <String>['auto_one']);

      h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      // 重复点击批准不会再次执行。
      h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(order, <String>['auto_one', 'ask_two', 'auto_three']);
      expect(reply.text, 'mixed complete');
      expect(reply.approvalStatus, OxApprovalStatus.approved);
    });

    test('发送新轮次后旧审批过期，无法再触发执行', () async {
      var invocations = 0;
      final h = await createHarness((request, index, body) async {
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (index == 1) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'c-stale',
                'type': 'function',
                'function': {'name': 'ask_op', 'arguments': '{}'},
              },
            ],
          });
        } else {
          writeSseDelta(request.response, {'content': 'new turn reply'});
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'ask_op',
          description: 'ask op',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.ask,
        ),
      );
      h.providers.toolExecutor.registerHandler('ask_op', (_) async {
        invocations += 1;
        return 'done';
      });

      await h.runtime.sendMessageWithActiveConfig('first');
      final staleReply = h.runtime.messages.last;
      expect(staleReply.approvalStatus, OxApprovalStatus.pending);

      await h.runtime.sendMessageWithActiveConfig('move on');
      expect(staleReply.approvalStatus, OxApprovalStatus.timeout);

      h.runtime.resolveApproval(staleReply.id, OxApprovalStatus.approved);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(invocations, 0);
    });
  });

  group('参数校验、Schema 与续轮失败清理', () {
    test('非对象与损坏 JSON 均报错且回传模型修正，合法空对象可执行', () async {
      final recordedBodies = <Map<String, dynamic>>[];
      var invocations = 0;
      final h = await createHarness((request, index, body) async {
        recordedBodies.add(body);
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (index == 1) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-non-obj',
                'type': 'function',
                'function': {'name': 'echo', 'arguments': '[1, 2]'},
              },
            ],
          });
        } else if (index == 2) {
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-empty-obj',
                'type': 'function',
                'function': {'name': 'echo', 'arguments': '{}'},
              },
            ],
          });
        } else {
          writeSseDelta(request.response, {'content': 'corrected'});
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'echo',
          description: 'Echo',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolExecutor.registerHandler('echo', (args) async {
        invocations += 1;
        return 'ok:${args.length}';
      });

      await h.runtime.sendMessageWithActiveConfig('test args');
      expect(invocations, 1, reason: '非对象参数不得执行，仅合法空对象执行一次');
      expect(recordedBodies, hasLength(3));
      final round2ToolMsg = (recordedBodies[1]['messages'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .lastWhere((m) => m['role'] == 'tool');
      expect(round2ToolMsg['tool_call_id'], 'call-non-obj');
      expect(round2ToolMsg['content'].toString(), contains('JSON 对象'));
      expect(h.runtime.messages.last.text, 'corrected');
    });

    test('工具 inputSchema 与 required 注册、持久化并写入真实请求体', () async {
      final capturedBodies = <Map<String, dynamic>>[];
      final h = await createHarness((request, index, body) async {
        capturedBodies.add(body);
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        writeSseDelta(request.response, {'content': 'ok'});
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'search_docs',
          description: 'Search documents',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
          inputSchema: <String, dynamic>{
            'type': 'object',
            'properties': <String, dynamic>{
              'query': <String, dynamic>{'type': 'string'},
              'limit': <String, dynamic>{'type': 'integer'},
            },
            'required': <String>['query'],
          },
        ),
      );
      h.providers.persistNow();

      // 模拟重启恢复。
      final restoredProviders = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${h.dir.path}/state.json'),
      );
      addTearDown(restoredProviders.dispose);
      restoredProviders.restoreFromDisk();

      final restoredSpec = restoredProviders.toolRegistry.byName('search_docs');
      expect(restoredSpec, isNotNull);
      expect(restoredSpec!.requiredParameters, <String>['query']);
      expect(
        (restoredSpec.inputSchema['properties'] as Map)['query'],
        <String, dynamic>{'type': 'string'},
      );

      final restoredRuntime = OxChatRuntimeController(
        appProviders: restoredProviders,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: 'agent_a');
      addTearDown(restoredRuntime.dispose);

      await restoredRuntime.sendMessageWithActiveConfig('search something');
      expect(capturedBodies, hasLength(1));
      final tools = capturedBodies.single['tools'] as List<dynamic>;
      final fn =
          (tools.single as Map<String, dynamic>)['function']
              as Map<String, dynamic>;
      final params = fn['parameters'] as Map<String, dynamic>;
      expect(params['type'], 'object');
      expect(
        (params['properties'] as Map<String, dynamic>).keys.toSet(),
        <String>{'query', 'limit'},
      );
      expect(params['required'], <String>['query']);
    });

    test('续轮请求失败时 phase、streamingSessionId 与操作令牌清理一致且可继续发送', () async {
      final h = await createHarness((request, index, body) async {
        if (index == 1) {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          writeSseDelta(request.response, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-fail-next',
                'type': 'function',
                'function': {'name': 'echo', 'arguments': '{}'},
              },
            ],
          });
          request.response.write('data: [DONE]\n\n');
          await request.response.close();
        } else if (index == 2) {
          request.response.statusCode = 500;
          await request.response.close();
        } else {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          writeSseDelta(request.response, {'content': 'recovered'});
          request.response.write('data: [DONE]\n\n');
          await request.response.close();
        }
      });

      h.providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'echo',
          description: 'Echo',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      h.providers.toolExecutor.registerHandler('echo', (_) async => 'ok');

      await h.runtime.sendMessageWithActiveConfig('trigger failure');
      expect(h.runtime.messages.last.deliveryState, 'failed');
      expect(h.runtime.phase, OxStreamPhase.error);
      expect(h.runtime.streamingSessionId, isNull);
      expect(h.runtime.activeOperationToken, isNull);
      expect(h.runtime.lastErrorMessage, isNotNull);

      // 令牌已清理，后续可正常再次发送。
      final resent = await h.runtime.sendMessageWithActiveConfig('retry');
      expect(resent, isTrue);
      expect(h.runtime.messages.last.text, 'recovered');
      expect(h.runtime.phase, OxStreamPhase.idle);
      expect(h.runtime.streamingSessionId, isNull);
      expect(h.runtime.activeOperationToken, isNull);
    });
  });
}
