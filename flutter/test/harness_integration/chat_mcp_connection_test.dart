import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/ox_mcp_elicitation.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connect_tool.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _agent = 'reader';
const _other = 'editor';
const _model = 'test-model';
const _secret = 'credential-fixture';
const _lookupState = ' eyJwYWdlIjozfQ==\n';
const _deadline = Duration(seconds: 5);

Map<String, dynamic> _call(
  String id,
  String tool,
  Map<String, dynamic> args, {
  int index = 0,
}) => {
  'index': index,
  'id': id,
  'type': 'function',
  'function': {'name': tool, 'arguments': jsonEncode(args)},
};

Iterable<Map> _toolResponses(Map body) => (body['messages'] as List)
    .whereType<Map>()
    .where((row) => row['role'] == 'tool');

Iterable<String> _toolNames(Map body) => (body['tools'] as List? ?? const [])
    .whereType<Map>()
    .map((row) => (row['function'] as Map)['name'] as String);

Future<T> _chatEvent<T>(
  OxChatRuntimeController runtime,
  T? Function() read,
) async {
  final found = Completer<T>();
  void check() {
    final value = read();
    if (value != null && !found.isCompleted) found.complete(value);
  }

  runtime.addListener(check);
  try {
    check();
    return await found.future.timeout(_deadline);
  } finally {
    runtime.removeListener(check);
  }
}

class _LocalHttp extends HttpOverrides {}

class _Fixture {
  _Fixture(this.host, this.app, this.chat, this.disk, this.respondToTool);

  final HttpServer host;
  final OxAppProviders app;
  final OxChatRuntimeController chat;
  final OxPersistenceService disk;
  final Map<String, Object?> Function(Map<String, dynamic> request)?
  respondToTool;
  final providerBodies = <Map<String, dynamic>>[];
  final toolRequests = <Map<String, dynamic>>[];
  final rpcCalls = <String>[];
  final listReceived = Completer<void>();
  Completer<void>? releaseList;

  static Future<_Fixture> start(
    Map<String, dynamic> Function(Map<String, dynamic>, int) respond, {
    Map<String, Object?> Function(Map<String, dynamic>)? respondToTool,
  }) async {
    final directory = await Directory.systemTemp.createTemp('ox-chat-mcp-');
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final disk = OxPersistenceService(filePath: '${directory.path}/state.json');
    final app = OxAppProviders()..ensureBuiltinTools();
    app.upsertProvider(
      OxProviderConfig(
        id: 'test',
        name: 'Fixture',
        endpoint: 'http://127.0.0.1:${host.port}/v1',
        models: const [_model],
        selectedModel: _model,
        protocol: 'openai',
      ),
    );
    for (final id in [_agent, _other]) {
      app.upsertAgent(
        OxAgentSummary(id: id, name: id, providerId: 'test', model: _model),
      );
    }
    final chat = OxChatRuntimeController(
      appProviders: app,
      persistence: disk,
      seedInitialDemo: false,
      seedCardGreeting: false,
    )..updateActiveSessionBinding(agentId: _agent);
    final fixture = _Fixture(host, app, chat, disk, respondToTool);
    host.listen((req) async {
      final body = jsonDecode(
        await utf8.decoder.bind(req).join(),
      ) as Map<String, dynamic>;
      if (req.uri.path == '/mcp') {
        await fixture._mcp(req, body);
      } else {
        fixture.providerBodies.add(body);
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final delta = respond(body, fixture.providerBodies.length);
        req.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'index': 0, 'delta': delta},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
      }
      await req.response.close();
    });
    addTearDown(() async {
      chat.dispose();
      app.dispose();
      if (fixture.releaseList case final release? when !release.isCompleted) {
        release.complete();
      }
      await host.close(force: true);
      await directory.delete(recursive: true);
    });
    return fixture;
  }

  OxMcpServerConfig config(String id, String name, String owner) =>
      OxMcpServerConfig(
        id: id,
        name: name,
        command: '',
        transport: OxMcpTransport.streamableHttp,
        endpoint: 'http://127.0.0.1:${host.port}/mcp',
        headers: const {'Authorization': 'Bearer $_secret'},
        agentIds: {owner},
      );

  Future<void> _mcp(HttpRequest req, Map<String, dynamic> body) async {
    expect(req.headers.value('authorization'), 'Bearer $_secret');
    final method = body['method'] as String;
    rpcCalls.add(method);
    if (method == 'tools/call') toolRequests.add(body);
    if (method == 'tools/list') {
      if (!listReceived.isCompleted) listReceived.complete();
      await releaseList?.future;
    }
    final response = switch (method) {
      'server/discover' => {
        'resultType': 'complete',
        'supportedVersions': [OxMcpProcessService.modernVersion],
        'capabilities': {'tools': <String, dynamic>{}},
      },
      'tools/list' => {
        'resultType': 'complete',
        'tools': [
          {
            'name': 'lookup',
            'inputSchema': {'type': 'object'},
          },
        ],
      },
      'tools/call' =>
        respondToTool?.call(body) ??
            {
              'resultType': 'complete',
              'content': [
                {'type': 'text', 'text': '已核对目录'},
              ],
            },
      _ => throw StateError('意外的 MCP 夹具方法 $method'),
    };
    req.response.headers.contentType = ContentType.json;
    req.response.write(
      jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': response}),
    );
  }

  Future<OxPendingMcpConnection> pending() =>
      _chatEvent(chat, () => chat.pendingMcpConnection);

  OxChatMcpConnectionView? view(OxChatMessage reply) =>
      chat.mcpConnectionViewFor(
        reply,
        reply.toolChain.firstWhere(
          (step) => step.toolName == OxMcpConnectTool.name,
        ),
      );
}

Map<String, Object?> _lookupWithQuestion(Map<String, dynamic> request) {
  final params = request['params'] as Map;
  if (!params.containsKey('inputResponses')) {
    return {
      'resultType': 'input_required',
      'requestState': _lookupState,
      'inputRequests': {
        'selection': {
          'method': 'elicitation/create',
          'params': {
            'message': '请选择要核对的分类。',
            'requestedSchema': {
              'type': 'object',
              'properties': {
                'category': {
                  'type': 'string',
                  'enum': ['observatory', 'library'],
                },
                'limit': {'type': 'integer', 'minimum': 1},
              },
              'required': ['category'],
            },
          },
        },
        'authorization': {
          'method': 'elicitation/create',
          'params': {
            'mode': 'url',
            'message': '请在浏览器中确认目录服务。',
            'url': 'https://example.invalid/authorize?state=fixture',
          },
        },
      },
    };
  }
  return {
    'resultType': 'complete',
    'content': [
      {'type': 'text', 'text': '目录已核对。'},
    ],
  };
}

Future<_Fixture> _startWithToolQuestion() async {
  final fixture = await _Fixture.start(
    (body, round) => round == 1
        ? {
            'tool_calls': [
              _call(
                'lookup',
                _toolNames(body)
                    .singleWhere((name) => name.startsWith('mcp_lookup_')),
                {'section': 'evening'},
              ),
            ],
          }
        : {'content': '核对结束。'},
    respondToTool: _lookupWithQuestion,
  );
  final config = fixture.config('directory', '目录服务', _agent);
  expect(await fixture.app.saveMcpServer(config, approveLaunch: true), isTrue);
  expect(await fixture.app.mcpChatTools.connect(config.id), isTrue);
  return fixture;
}

void main() {
  test(
    '已批准的 MCP 工具等候答复，Agent 状态可回原轮，答复只发给该服务',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final fixture = await _startWithToolQuestion();
      final chat = fixture.chat;
      final origin = chat.activeSessionId;
      final sent = chat.sendMessageWithActiveConfig('核对晚间目录。');
      await sent.timeout(_deadline);
      final reply = chat.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(fixture.app.agentPresence.conversationTasksFor(_agent), isEmpty);
      expect(fixture.toolRequests, isEmpty);
      chat.resolveApproval(reply.id, OxApprovalStatus.approved);
      final question = await _chatEvent(chat, () => chat.pendingMcpElicitation);
      final request = fixture.app.agentPresence.requestsFor(_agent).single;
      expect(request.kind, OxAgentRequestKind.answer);
      expect(request.subject, '目录服务');
      expect(request.task.session, origin);
      expect(request.task.message, reply.id);
      final performing = fixture.app.agentPresence
          .conversationTasksFor(_agent)
          .single;
      expect(performing.task, request.task);
      expect(performing.stage, OxAgentTaskStage.tool);
      expect(fixture.app.agentPresence.requestsFor(_other), isEmpty);
      expect(question.request.fields.map((field) => field.id), [
        'category',
        'limit',
      ]);
      expect(fixture.providerBodies, hasLength(1));
      expect(fixture.toolRequests, hasLength(1));
      final revision = chat.sessionSelectionRevision;
      chat.createSession('旁侧笔记', agentId: _agent);
      expect(chat.pendingMcpElicitation, isNull);
      expect(fixture.app.agentPresence.requestsFor(_agent).single, request);
      chat.switchSession(origin);
      expect(chat.pendingMcpElicitation, same(question));
      expect(
        await chat.presentMcpElicitationFromChat(
          question,
          selectionRevision: revision,
          present: (_) async => throw StateError('stale selection'),
        ),
        isFalse,
      );
      expect(
        await chat.presentMcpElicitationFromChat(
          question,
          selectionRevision: chat.sessionSelectionRevision,
          present: (_) async =>
              const OxMcpElicitationResponse.accept({'category': 'unknown'}),
        ),
        isFalse,
      );
      expect(fixture.toolRequests, hasLength(1));
      expect(fixture.app.agentPresence.requestsFor(_agent), [request]);
      expect(
        await chat.presentMcpElicitationFromChat(
          question,
          selectionRevision: chat.sessionSelectionRevision,
          present: (current) async {
            expect(current(), isTrue);
            return const OxMcpElicitationResponse.accept({
              'category': 'observatory',
              'limit': 17,
            });
          },
        ),
        isTrue,
      );
      final authorization = await _chatEvent(chat, () {
        final pending = chat.pendingMcpElicitation;
        return pending?.request.mode == OxMcpElicitationMode.url
            ? pending
            : null;
      });
      final authorizationRequest = fixture.app.agentPresence
          .requestsFor(_agent)
          .single;
      expect(authorizationRequest.kind, OxAgentRequestKind.credential);
      expect(authorizationRequest.subject, '目录服务');
      expect(authorizationRequest.task, request.task);
      expect(
        await chat.presentMcpElicitationFromChat(
          authorization,
          selectionRevision: chat.sessionSelectionRevision,
          present: (_) async => const OxMcpElicitationResponse.accept(),
        ),
        isTrue,
      );
      await _chatEvent(
        chat,
        () => reply.deliveryState == 'sent' && reply.text == '核对结束。'
            ? reply
            : null,
      );
      expect(fixture.toolRequests, hasLength(2));
      final original = fixture.toolRequests.first;
      final resumed = fixture.toolRequests.last;
      expect(original['id'], isNot(resumed['id']));
      expect(resumed['params'], {
        ...(original['params'] as Map),
        'requestState': _lookupState,
        'inputResponses': {
          'selection': {
            'action': 'accept',
            'content': {'category': 'observatory', 'limit': 17},
          },
          'authorization': {'action': 'accept'},
        },
      });
      expect(
        _toolResponses(fixture.providerBodies.last).single,
        containsPair('content', '目录已核对。'),
      );
      expect(
        jsonEncode(fixture.providerBodies),
        isNot(contains('observatory')),
      );
      expect(fixture.app.agentPresence.requestsFor(_agent), isEmpty);
      expect(fixture.app.agentPresence.conversationTasksFor(_agent), isEmpty);
      final trace = reply.toolChain.single;
      final stored = trace.toJson();
      expect(jsonEncode(stored), isNot(contains('observatory')));
      expect(jsonEncode(stored), isNot(contains('请选择要核对的分类')));
      expect(
        OxToolCallTrace.fromJson(stored).mcpElicitation?.status,
        OxChatMcpElicitationStatus.answered,
      );
      expect(
        OxToolCallTrace.fromJson(
          stored,
          allowLocalSources: false,
        ).mcpElicitation,
        isNull,
      );
    }, _LocalHttp()),
  );

  test(
    '关闭 MCP 连接会撤回进行中的补问，迟到答复不会提交',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final fixture = await _startWithToolQuestion();
      final chat = fixture.chat;
      await chat.sendMessageWithActiveConfig('核对晚间目录。').timeout(_deadline);
      final reply = chat.messages.last;
      chat.resolveApproval(reply.id, OxApprovalStatus.approved);
      final question = await _chatEvent(chat, () => chat.pendingMcpElicitation);
      final answer = Completer<OxMcpElicitationResponse>();
      final presentation = chat.presentMcpElicitationFromChat(
        question,
        selectionRevision: chat.sessionSelectionRevision,
        present: (_) => answer.future,
      );
      expect(fixture.app.agentPresence.requestsFor(_agent), isEmpty);
      fixture.app.setMcpServerEnabled('directory', false);
      answer.complete(
        const OxMcpElicitationResponse.accept({'category': 'observatory'}),
      );
      expect(await presentation.timeout(_deadline), isFalse);
      await _chatEvent(
        chat,
        () => chat.activeStreamingReply == null ? reply : null,
      );
      expect(fixture.toolRequests, hasLength(1));
      expect(fixture.providerBodies, hasLength(1));
      expect(chat.pendingMcpElicitation, isNull);
      expect(fixture.app.agentPresence.requestsFor(_agent), isEmpty);
      expect(
        reply.toolChain.single.mcpElicitation?.status,
        OxChatMcpElicitationStatus.expired,
      );
    }, _LocalHttp()),
  );

  test('MCP 工具只接受通用模式与已知标识', () {
    expect(OxMcpConnectTool.parse({'action': 'connect'}).connectionId, isNull);
    for (final preset in OxMcpConnectorPreset.values) {
      expect(
        OxMcpConnectTool.parse({'action': 'connect', 'preset_id': preset.name})
            .preset,
        preset,
      );
    }
    for (final args in [
      {'action': 'connect', 'endpoint': 'https://example.invalid/mcp'},
      {'action': 'connect', 'token': _secret},
      {'action': 'connect', 'connection_id': 'https://example.invalid/mcp'},
      {'action': 'connect', 'preset_id': 'unknown'},
      {'action': 'connect', 'preset_id': 'github', 'connection_id': 'saved'},
      {'action': 'list', 'connection_id': 'saved'},
    ]) {
      expect(() => OxMcpConnectTool.parse(args), throwsFormatException);
    }
  });

  test(
    '通用提议等到真实目录完成，原轮继续并按既有审批调用新工具',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final fixture = await _Fixture.start(
        (body, round) => switch (round) {
          1 => {
            'tool_calls': [
              _call('propose', OxMcpConnectTool.name, {'action': 'connect'}),
            ],
          },
          2 => {
            'tool_calls': [
              _call(
                'lookup',
                _toolNames(body)
                    .singleWhere((name) => name.startsWith('mcp_lookup_')),
                {},
              ),
            ],
          },
          _ => {'content': '处理完成。'},
        },
      );
      fixture.releaseList = Completer<void>();
      final chat = fixture.chat;
      final original = chat.activeSessionId;
      final sent = chat.sendMessageWithActiveConfig('请连接目录服务。');
      final proposal = await fixture.pending();
      final reply = chat.activeStreamingReply!;
      expect(proposal.agentId, _agent);
      expect(proposal.sessionId, original);
      expect(proposal.replyId, reply.id);
      expect(proposal.callId, 'propose');
      expect(proposal.connection, isNull);
      expect(fixture.view(reply)?.status, OxChatMcpConnectionStatus.waiting);
      final request = fixture.app.agentPresence.requestsFor(_agent).single;
      expect(request.kind, OxAgentRequestKind.connection);
      expect(request.subject, isNull);
      expect(fixture.rpcCalls, isEmpty);
      expect(fixture.providerBodies, hasLength(1));
      expect(
        _toolNames(fixture.providerBodies.single),
        contains(OxMcpConnectTool.name),
      );
      expect(
        _toolNames(fixture.providerBodies.single)
            .where((name) => name.startsWith('mcp_')),
        isEmpty,
      );

      expect(fixture.app.mcpServers, isEmpty);
      late OxMcpServerConfig config;
      final authorized = chat.connectMcpFromChat(
        proposal,
        selectionRevision: chat.sessionSelectionRevision,
        authorize: (current) async {
          expect(current(), isTrue);
          expect(
            await fixture.app.saveMcpServer(
              fixture.config('fixture-mcp', '目录', _agent),
              approveLaunch: true,
              stillCurrent: current,
            ),
            isTrue,
          );
          config = fixture.app.mcpServers.single;
          expect(await fixture.app.mcpChatTools.connect(config.id), isTrue);
          return config;
        },
      );
      await fixture.listReceived.future.timeout(_deadline);
      expect(fixture.view(reply)?.status, OxChatMcpConnectionStatus.connecting);
      expect(fixture.app.agentPresence.requestsFor(_agent), isEmpty);
      expect(fixture.providerBodies, hasLength(1));
      fixture.releaseList!.complete();
      expect(await authorized.timeout(_deadline), isTrue);
      await sent.timeout(_deadline);

      expect(fixture.rpcCalls, ['server/discover', 'tools/list']);
      expect(fixture.providerBodies, hasLength(2));
      final follow = fixture.providerBodies.last;
      final result = _toolResponses(follow).single;
      final wireName = _toolNames(follow)
          .singleWhere((name) => name.startsWith('mcp_lookup_'));
      expect(result['tool_call_id'], 'propose');
      expect(jsonDecode(result['content'] as String), {
        'status': 'connected',
        'connection_id': config.id,
        'tool_count': 1,
        'tools_available': [wireName],
      });
      expect(chat.pendingMcpConnection, isNull);
      expect(fixture.view(reply)?.status, OxChatMcpConnectionStatus.connected);
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(
        fixture.app.agentPresence.requestsFor(_agent).single.kind,
        OxAgentRequestKind.approval,
      );

      chat.resolveApproval(reply.id, OxApprovalStatus.approved);
      await _chatEvent(
        chat,
        () => reply.deliveryState == 'sent' && reply.text == '处理完成。'
            ? reply
            : null,
      );
      expect(fixture.rpcCalls, ['server/discover', 'tools/list', 'tools/call']);
      expect(
        _toolResponses(fixture.providerBodies.last).last['content'],
        '已核对目录',
      );
      expect(jsonEncode(fixture.providerBodies), isNot(contains(_secret)));
      expect(jsonEncode(fixture.disk.loadSync()), isNot(contains(_secret)));
      expect(chat.messages, hasLength(2));

      fixture.app.setMcpServerEnabled(config.id, false);
      expect(fixture.view(reply)?.status, OxChatMcpConnectionStatus.disabled);
      fixture.app.removeMcpServer(config.id);
      expect(fixture.view(reply)?.status, OxChatMcpConnectionStatus.revoked);
    }, _LocalHttp()),
  );

  test(
    '连接列表和现有连接 ID 受原 Agent 授权限制',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final fixture = await _Fixture.start(
        (_, round) => round == 1
            ? {
                'tool_calls': [
                  _call('list', OxMcpConnectTool.name, {'action': 'list'}),
                  _call('foreign', OxMcpConnectTool.name, {
                    'action': 'connect',
                    'connection_id': 'foreign',
                  }, index: 1),
                ],
              }
            : {'content': '处理完成。'},
      );
      for (final (id, name, agent) in [
        ('mine', '本机目录', _agent),
        ('foreign', '另一位的文件', _other),
      ]) {
        expect(
          await fixture.app.saveMcpServer(
            fixture.config(id, name, agent),
            approveLaunch: true,
          ),
          isTrue,
        );
      }
      await fixture.chat
          .sendMessageWithActiveConfig('查看连接。')
          .timeout(_deadline);
      expect(fixture.chat.pendingMcpConnection, isNull);
      final output = _toolResponses(fixture.providerBodies.last).toList();
      expect(output.map((record) => record['tool_call_id']), [
        'list',
        'foreign',
      ]);
      final listed = jsonDecode(output.first['content'] as String) as Map;
      expect((listed['presets'] as List).map((row) => row['id']), [
        'github',
        'gmail',
        'slack',
      ]);
      expect(listed['connections'], [
        {'id': 'mine', 'name': '本机目录', 'connected': true},
      ]);
      expect(output.last['content'], contains('没有对应的已授权'));
      expect(jsonEncode(output), isNot(contains('另一位的文件')));
      expect(jsonEncode(output), isNot(contains(_secret)));
    }, _LocalHttp()),
  );

  test(
    '其他会话、过期按钮与停止后的授权回调不能领取连接提议',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final fixture = await _Fixture.start(
        (_, round) => round.isOdd
            ? {
                'tool_calls': [
                  _call('propose-$round', OxMcpConnectTool.name, {
                    'action': 'connect',
                    if (round == 1) 'connection_id': 'directory',
                    if (round == 3) 'preset_id': 'github',
                  }),
                ],
              }
            : {'content': '已结束。'},
      );
      expect(
        await fixture.app.saveMcpServer(
          fixture.config('directory', '目录服务', _agent),
          approveLaunch: true,
        ),
        isTrue,
      );
      final chat = fixture.chat;
      final origin = chat.activeSessionId;
      final sent = chat.sendMessageWithActiveConfig('请连接。');
      final first = await fixture.pending();
      final presence = fixture.app.agentPresence;
      final request = presence.requestsFor(_agent).single;
      expect(request.subject, '目录服务');
      expect(
        await fixture.app.saveMcpServer(
          fixture.app.mcpServers.single.copyWith(name: '项目目录'),
        ),
        isTrue,
      );
      expect(presence.requestsFor(_agent).single.subject, '项目目录');
      expect(presence.requestsFor(_agent).single.task, request.task);
      final previous = chat.sessionSelectionRevision;
      var opens = 0;
      Future<OxMcpServerConfig?> open(bool Function() current) async {
        opens++;
        return null;
      }

      for (final owner in [_agent, _other]) {
        chat.createSession('新会话', agentId: owner);
        expect(chat.pendingMcpConnection, isNull);
        expect(
          await chat.connectMcpFromChat(
            first,
            selectionRevision: chat.sessionSelectionRevision,
            authorize: open,
          ),
          isFalse,
        );
      }
      chat.switchSession(origin);
      expect(chat.pendingMcpConnection, same(first));
      expect(
        await chat.connectMcpFromChat(
          first,
          selectionRevision: previous,
          authorize: open,
        ),
        isFalse,
      );
      expect(opens, 0);
      expect(
        chat.cancelMcpFromChat(
          first,
          selectionRevision: chat.sessionSelectionRevision,
        ),
        isTrue,
      );
      await sent.timeout(_deadline);
      expect(
        jsonDecode(
          _toolResponses(fixture.providerBodies.last).single['content']
              as String,
        ),
        {'status': 'cancelled'},
      );

      final again = chat.sendMessageWithActiveConfig('再次连接。');
      final second = await fixture.pending();
      expect(presence.requestsFor(_agent).single.subject, 'GitHub');
      final response = Completer<OxMcpServerConfig?>();
      late bool Function() stillCurrent;
      final connected = chat.connectMcpFromChat(
        second,
        selectionRevision: chat.sessionSelectionRevision,
        authorize: (check) {
          stillCurrent = check;
          return response.future;
        },
      );
      expect(stillCurrent(), isTrue);
      chat.stopStream();
      expect(stillCurrent(), isFalse);
      response.complete(fixture.config('late', '过期连接', _agent));
      expect(await connected.timeout(_deadline), isFalse);
      await again.timeout(_deadline);
      expect(fixture.providerBodies, hasLength(3));
      expect(fixture.app.mcpServers.single.id, 'directory');
      expect(chat.pendingMcpConnection, isNull);
      expect(
        fixture.view(chat.messages.last)?.status,
        OxChatMcpConnectionStatus.cancelled,
      );
    }, _LocalHttp()),
  );
}
