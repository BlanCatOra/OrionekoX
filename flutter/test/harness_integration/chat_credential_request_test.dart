import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_agent_accounts_tool.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _owner = 'reader';
const _other = 'editor';
const _model = 'observatory-model';
const _instance = 'https://social.example';
const _secret = 'synthetic-observatory-grant';
const _post = 'The sky cleared over the observatory.';
const _draft = 'The observatory opens at seven.';
const _requestTool = 'request_credential';
const _credentialCall = 'credentials';
const _prompt = '请处理今天的观测记录。';
const _done = '已处理观测记录。';
const _timeout = Duration(seconds: 5);

class _Social implements OxAgentSocialClient {
  int checks = 0;
  int reads = 0;
  int publishes = 0;

  @override
  Future<OxAgentSocialIdentity> verify(
    Uri origin,
    String accessToken, {
    void Function()? checkCurrent,
  }) async {
    expect(origin.toString(), _instance);
    expect(accessToken, _secret);
    checkCurrent?.call();
    checks++;
    return const OxAgentSocialIdentity(remoteId: '101', handle: 'observer');
  }

  @override
  Future<List<OxAgentPublicPost>> readHome(
    Uri origin,
    String accessToken, {
    required int limit,
    void Function()? checkCurrent,
  }) async {
    expect(origin.toString(), _instance);
    expect(accessToken, _secret);
    expect(limit, 6);
    checkCurrent?.call();
    reads++;
    return const [
      OxAgentPublicPost(
        id: '102',
        author: 'observatory',
        text: _post,
        createdAt: '2026-04-09T13:00:00Z',
      ),
    ];
  }

  @override
  Future<String> publish(
    Uri origin,
    String accessToken, {
    required String text,
    required OxAgentPostVisibility visibility,
    required String idempotencyKey,
    void Function()? checkCurrent,
  }) async {
    publishes++;
    throw StateError('The model cannot publish a post.');
  }
}

class _PauseFollowUp extends HttpOverrides {
  final connecting = Completer<void>();
  final resume = Completer<void>();
  int connections = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (uri, proxyHost, proxyPort) async {
      expect(uri.host, '127.0.0.1');
      if (++connections == 2) {
        connecting.complete();
        await resume.future;
      }
      return Socket.startConnect(uri.host, uri.port);
    };
    return client;
  }
}

Map<String, Object> _toolCall(
  String id,
  String name,
  Map<String, Object> args, {
  int index = 0,
}) => {
  'index': index,
  'id': id,
  'type': 'function',
  'function': {'name': name, 'arguments': jsonEncode(args)},
};

Map<String, Object> _requestCredential(String purpose) => {
  'tool_calls': [
    _toolCall(_credentialCall, _requestTool, {
      'service': 'mastodon',
      'purpose': purpose,
    }),
  ],
};

List<Map> _messages(Map<String, dynamic> body) =>
    (body['messages'] as List).cast<Map>();

Map _toolOutput(Map<String, dynamic> body, String id) => _messages(body)
    .singleWhere((row) => row['role'] == 'tool' && row['tool_call_id'] == id);

Map _result(Map<String, dynamic> body, String id) =>
    jsonDecode(_toolOutput(body, id)['content'] as String) as Map;

Iterable<String> _toolNames(Map<String, dynamic> body) =>
    (body['tools'] as List? ?? const []).map(
      (row) => row['function']['name'] as String,
    );

Map<String, Object> Function(Map<String, dynamic>) _modelFor(
  String purpose, {
  bool applyGrant = false,
}) => (body) {
  final last = _messages(body).last;
  if (last['role'] != 'tool') return _requestCredential(purpose);
  if (applyGrant && last['tool_call_id'] == _credentialCall) {
    final result = _result(body, _credentialCall);
    if (result['status'] == 'authorized') {
      return {
        'tool_calls': [
          _toolCall('account-operation', OxAgentAccountsTool.name, {
            'action': purpose == 'read_home' ? 'home' : 'draft',
            'account_id': result['account_id'] as String,
            if (purpose == 'draft') 'text': _draft,
          }),
        ],
      };
    }
  }
  return {'content': _done};
};

class _Fixture {
  _Fixture(
    this.host,
    this.disk,
    this.app,
    this.accounts,
    this.social,
    this.chat,
  );

  final HttpServer host;
  final OxPersistenceService disk;
  final OxAppProviders app;
  final OxAgentAccountsService accounts;
  final _Social social;
  final OxChatRuntimeController chat;
  final requests = <({String path, Map<String, dynamic> body})>[];

  static Future<_Fixture> start(
    Map<String, Object> Function(Map<String, dynamic> body) model,
  ) async {
    final dir = await Directory.systemTemp.createTemp('ox-credential-chat-');
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final vault = SyntheticKeyedVault();
    final disk = OxPersistenceService(
      filePath: '${dir.path}/state.json',
      vaultClient: vault,
    );
    final social = _Social();
    late final OxAppProviders app;
    final accounts = OxAgentAccountsService(
      OxAgentAccountStore(
        disk.filePath,
        vault: vault,
        resolveDirectory: () async => '${dir.path}/accounts',
      ),
      client: social,
      isAgentActive: (agent) => app.activeAgentById(agent) != null,
    );
    app = OxAppProviders(persistence: disk, providedAgentAccounts: accounts)
      ..ensureBuiltinTools();
    final chat = OxChatRuntimeController(
      appProviders: app,
      persistence: disk,
      seedInitialDemo: false,
      seedCardGreeting: false,
    );
    final fixture = _Fixture(host, disk, app, accounts, social, chat);
    for (final agent in [_owner, _other]) {
      app.upsertProvider(fixture.provider(agent));
      app.upsertAgent(
        OxAgentSummary(
          id: agent,
          name: agent,
          providerId: 'fixture-$agent',
          model: _model,
        ),
      );
    }
    chat.createSession('观测记录', agentId: _owner);
    addTearDown(() async {
      chat.dispose();
      app.dispose();
      await host.close(force: true);
      await dir.delete(recursive: true);
    });
    host.listen((request) async {
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      fixture.requests.add((path: request.uri.path, body: body));
      final delta = model(body);
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final chunk = {
        'choices': [
          {
            'index': 0,
            'delta': delta,
            'finish_reason': delta.containsKey('tool_calls')
                ? 'tool_calls'
                : 'stop',
          },
        ],
      };
      request.response.write('data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n');
      await request.response.close();
    });
    return fixture;
  }

  OxProviderConfig provider(String agent, {String? route}) => OxProviderConfig(
    id: 'fixture-$agent',
    name: 'Local fixture',
    endpoint: 'http://127.0.0.1:${host.port}/${route ?? agent}/v1',
    models: const [_model],
    selectedModel: _model,
    protocol: 'openai',
  );

  Future<OxPendingCredentialRequest> pending() async {
    final found = Completer<OxPendingCredentialRequest>();
    void check() {
      if (chat.pendingCredentialRequest case final pending?
          when !found.isCompleted) {
        found.complete(pending);
      }
    }

    chat.addListener(check);
    try {
      check();
      return await found.future.timeout(_timeout);
    } finally {
      chat.removeListener(check);
    }
  }

  Future<({OxAgentAccount account, OxAgentCredential credential})> grant({
    String agent = _owner,
    String purpose = 'read_home',
    bool Function()? stillCurrent,
  }) async {
    void check() {
      if (stillCurrent?.call() == false) {
        throw const OxAgentAccountException('授权窗口已关闭。');
      }
    }

    final credential = await accounts.createMastodonCredential(
      agentId: agent,
      label: '观测站凭据',
      instance: _instance,
      accessToken: _secret,
      checkCurrent: check,
    );
    final account = await accounts.connectWithCredential(
      agentId: agent,
      credential: credential,
      label: '观测站账号',
      allowRead: purpose == 'read_home',
      allowDrafts: purpose == 'draft',
      allowAutomation: false,
      checkCurrent: check,
    );
    return (account: account, credential: credential);
  }

  void expectReceipt(String status, String purpose, {String? accountId}) {
    final result = _result(requests[1].body, _credentialCall);
    expect(result, {
      'status': status,
      'service': 'mastodon',
      'purpose': purpose,
      'account_id': ?accountId,
    });
    expect(
      requests.map((entry) => entry.path),
      everyElement('/$_owner/v1/chat/completions'),
    );
    expect(
      jsonEncode(requests.map((entry) => entry.body).toList()),
      isNot(contains(_secret)),
    );
    expect(jsonEncode(disk.loadSync()), isNot(contains(_secret)));
  }
}

void main() {
  for (final purpose in ['read_home', 'draft']) {
    test('审批 $purpose 后沿原 SSE 轮次调用所授权的账号', () async {
      final fixture = await _Fixture.start(
        _modelFor(purpose, applyGrant: true),
      );
      final chat = fixture.chat;
      final session = chat.activeSessionId;
      final sent = chat.sendMessageWithActiveConfig(_prompt);
      final request = await fixture.pending();
      final reply = chat.activeStreamingReply!;
      expect(
        (request.agentId, request.sessionId, request.replyId, request.callId),
        (_owner, session, reply.id, _credentialCall),
      );
      expect(
        request.purpose.name,
        purpose == 'read_home' ? 'readHome' : 'draft',
      );
      final presence = fixture.app.agentPresence.requestsFor(_owner).single;
      expect(presence.kind, OxAgentRequestKind.credential);
      expect(presence.subject, 'Mastodon');
      expect(presence.task, (
        agent: _owner,
        session: session,
        message: reply.id,
        turn: reply.turnId,
      ));
      expect(fixture.app.agentPresence.requestsFor(_other), isEmpty);
      expect(fixture.requests, hasLength(1));
      expect(_toolNames(fixture.requests.single.body), contains(_requestTool));
      expect(fixture.social.checks, 0);
      expect(await fixture.accounts.credentialsFor(_owner), isEmpty);
      expect(await fixture.accounts.credentialsFor(_other), isEmpty);

      late OxAgentAccount granted;
      final started = Completer<void>();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final authorized = chat.authorizeCredentialFromChat(
        request,
        selectionRevision: chat.sessionSelectionRevision,
        authorize: (current) async {
          expect(current(), isTrue);
          started.complete();
          await release.future;
          final approval = await fixture.grant(
            purpose: purpose,
            stillCurrent: current,
          );
          granted = approval.account;
          return granted;
        },
      );
      await started.future.timeout(_timeout);
      expect(fixture.app.agentPresence.requestsFor(_owner), isEmpty);
      expect(fixture.requests, hasLength(1));
      expect(fixture.social.reads, 0);
      release.complete();
      expect(await authorized.timeout(_timeout), isTrue);
      expect(await sent.timeout(_timeout), isTrue);
      expect(fixture.requests, hasLength(3));
      fixture.expectReceipt('authorized', purpose, accountId: granted.id);
      expect(chat.pendingCredentialRequest, isNull);
      expect(fixture.app.agentPresence.requestsFor(_owner), isEmpty);
      expect(chat.messages, hasLength(2));
      expect(chat.messages.last, same(reply));
      expect((reply.deliveryState, reply.text), ('sent', _done));
      final trace = reply.toolChain.singleWhere(
        (step) => step.toolName == _requestTool,
      );
      expect(trace.argsSummary, isEmpty);
      expect(
        chat.credentialRequestViewFor(reply, trace)?.status,
        OxChatCredentialRequestStatus.authorized,
      );
      for (final providerRequest in fixture.requests) {
        final user = _messages(providerRequest.body)
            .singleWhere((row) => row['role'] == 'user');
        expect(user['content'], _prompt);
      }
      final dashboard = await fixture.accounts.dashboard(_owner);
      final action = purpose == 'read_home'
          ? OxAgentAccountAction.home
          : OxAgentAccountAction.draft;
      final event = dashboard.activity.singleWhere(
        (row) => row.action == action,
      );
      expect(
        (event.sessionId, event.actor, event.result),
        (session, OxAgentAccountActor.agent, OxAgentAccountResult.succeeded),
      );
      final result = _result(fixture.requests.last.body, 'account-operation');
      if (purpose == 'read_home') {
        expect(fixture.social.reads, 1);
        expect(jsonEncode(result), contains(_post));
        expect(dashboard.drafts, isEmpty);
      } else {
        expect(fixture.social.reads, 0);
        final draft = dashboard.drafts.single;
        expect(
          (draft.agentId, draft.accountId, draft.state),
          (_owner, granted.id, OxAgentDraftState.pending),
        );
        expect(result['draft_id'], draft.id);
        expect(
          (await fixture.accounts.reviewDraft(_owner, draft.id)).text,
          _draft,
        );
      }
      final other = await fixture.accounts.dashboard(_other);
      expect(other.accounts, isEmpty);
      expect(other.drafts, isEmpty);
      expect(fixture.social.publishes, 0);
    });
  }

  test('其他会话和过期按钮不能领取请求，返回原会话后可以取消', () async {
    final fixture = await _Fixture.start(_modelFor('read_home'));
    final chat = fixture.chat;
    final origin = chat.activeSessionId;
    final sent = chat.sendMessageWithActiveConfig(_prompt);
    final request = await fixture.pending();
    final revision = chat.sessionSelectionRevision;
    var opens = 0;
    Future<OxAgentAccount?> open(bool Function() current) async {
      opens++;
      return null;
    }

    for (final agent in [_owner, _other]) {
      chat.createSession('新观测记录', agentId: agent);
      expect(chat.pendingCredentialRequest, isNull);
      expect(
        await chat.authorizeCredentialFromChat(
          request,
          selectionRevision: chat.sessionSelectionRevision,
          authorize: open,
        ),
        isFalse,
      );
      expect(
        chat.cancelCredentialFromChat(
          request,
          selectionRevision: chat.sessionSelectionRevision,
        ),
        isFalse,
      );
    }
    expect(
      fixture.app.agentPresence.requestsFor(_owner).single.task.session,
      origin,
    );
    expect(fixture.app.agentPresence.requestsFor(_other), isEmpty);
    chat.switchSession(origin);
    expect(chat.pendingCredentialRequest, same(request));
    expect(
      await chat.authorizeCredentialFromChat(
        request,
        selectionRevision: revision,
        authorize: open,
      ),
      isFalse,
    );
    expect(
      chat.cancelCredentialFromChat(request, selectionRevision: revision),
      isFalse,
    );
    expect(opens, 0);
    expect(
      chat.cancelCredentialFromChat(
        request,
        selectionRevision: chat.sessionSelectionRevision,
      ),
      isTrue,
    );
    expect(await sent.timeout(_timeout), isTrue);
    expect(fixture.requests, hasLength(2));
    fixture.expectReceipt('cancelled', 'read_home');
    expect(chat.pendingCredentialRequest, isNull);
    expect(fixture.social.checks, 0);
  });

  for (final interruption in ['switch', 'stop', 'recipient']) {
    test('授权回调跨越 $interruption 时隔离迟到的有效账号', () async {
      final fixture = await _Fixture.start(_modelFor('draft'));
      final chat = fixture.chat;
      final previous = await fixture.grant(purpose: 'draft');
      final origin = chat.activeSessionId;
      final sent = chat.sendMessageWithActiveConfig(_prompt);
      final request = await fixture.pending();
      final opened = Completer<bool Function()>();
      final release = Completer<OxAgentAccount?>();
      addTearDown(() {
        if (!release.isCompleted) release.complete(null);
      });
      final authorization = chat.authorizeCredentialFromChat(
        request,
        selectionRevision: chat.sessionSelectionRevision,
        authorize: (current) {
          opened.complete(current);
          return release.future;
        },
      );
      final current = await opened.future.timeout(_timeout);
      expect(current(), isTrue);
      switch (interruption) {
        case 'switch':
          chat.createSession('另一账号的观测记录', agentId: _other);
        case 'stop':
          chat.stopStream();
        case 'recipient':
          fixture.app.upsertProvider(
            fixture.provider(_owner, route: 'replacement'),
          );
      }
      expect(current(), isFalse);
      release.complete(previous.account);
      expect(await authorization.timeout(_timeout), isFalse);
      await sent.timeout(_timeout);
      expect(chat.pendingCredentialRequest, isNull);
      expect(fixture.app.agentPresence.requestsFor(_owner), isEmpty);
      if (interruption == 'switch') {
        expect(chat.activeSessionId, isNot(origin));
        expect(chat.activeSession.agentId, _other);
        expect(chat.messages, isEmpty);
        expect(chat.messagesOf(origin).last.text, _done);
        expect(fixture.requests, hasLength(2));
        fixture.expectReceipt('expired', 'draft');
      } else {
        expect(fixture.requests, hasLength(1));
      }
      expect((await fixture.accounts.dashboard(_owner)).drafts, isEmpty);
      expect((await fixture.accounts.dashboard(_other)).drafts, isEmpty);
    });
  }

  for (final invalid in ['foreign', 'revoked', 'changed', 'wrong purpose']) {
    test('用户流程返回 $invalid 账号时原轮只收到失败状态', () async {
      final fixture = await _Fixture.start(_modelFor('read_home'));
      final chat = fixture.chat;
      final sent = chat.sendMessageWithActiveConfig(_prompt);
      final request = await fixture.pending();
      late OxAgentAccount refused;
      expect(
        await chat
            .authorizeCredentialFromChat(
              request,
              selectionRevision: chat.sessionSelectionRevision,
              authorize: (current) async {
                expect(current(), isTrue);
                final grant = await fixture.grant(
                  agent: invalid == 'foreign' ? _other : _owner,
                  purpose: invalid == 'wrong purpose' ? 'draft' : 'read_home',
                  stillCurrent: current,
                );
                refused = grant.account;
                if (invalid == 'revoked') {
                  await fixture.accounts.revokeCredential(grant.credential);
                } else if (invalid == 'changed') {
                  await fixture.accounts.updatePermissions(
                    grant.account,
                    allowRead: true,
                    allowDrafts: true,
                    allowAutomation: false,
                  );
                }
                return refused;
              },
            )
            .timeout(_timeout),
        isFalse,
      );
      expect(await sent.timeout(_timeout), isTrue);
      expect(fixture.requests, hasLength(2));
      fixture.expectReceipt('failed', 'read_home');
      expect(
        jsonEncode(fixture.requests.last.body),
        isNot(contains(refused.id)),
      );
      expect(chat.pendingCredentialRequest, isNull);
      expect(fixture.social.reads, 0);
      expect(fixture.social.publishes, 0);
    });
  }

  test('确认后请求真正写入前撤回凭据，会拦下原授权结果', () async {
    final pause = _PauseFollowUp();
    await HttpOverrides.runWithHttpOverrides(() async {
      final fixture = await _Fixture.start(
        _modelFor('read_home', applyGrant: true),
      );
      addTearDown(() {
        if (!pause.resume.isCompleted) pause.resume.complete();
      });
      final chat = fixture.chat;
      final sent = chat.sendMessageWithActiveConfig(_prompt);
      final request = await fixture.pending();
      final grant = await fixture.grant();
      expect(
        await chat.authorizeCredentialFromChat(
          request,
          selectionRevision: chat.sessionSelectionRevision,
          authorize: (_) async => grant.account,
        ),
        isTrue,
      );
      try {
        await pause.connecting.future.timeout(_timeout);
        expect(fixture.requests, hasLength(1));
        await fixture.accounts.revokeCredential(grant.credential);
      } finally {
        pause.resume.complete();
      }
      await sent.timeout(_timeout);
      expect(fixture.requests, hasLength(1));
      expect(fixture.social.reads, 0);
      expect(chat.pendingCredentialRequest, isNull);
    }, pause);
  });

  test('模型传入未支持的用途、服务或额外身份字段时不会打开凭据卡', () async {
    const badArgs = [
      {'service': 'mastodon', 'purpose': 'publish'},
      {'service': 'other', 'purpose': 'draft'},
      {'service': 'mastodon', 'purpose': 'read_home', 'agent_id': _other},
      {
        'service': 'mastodon',
        'purpose': 'draft',
        'access_token': 'model-test-value',
      },
    ];
    final fixture = await _Fixture.start((body) {
      if (_messages(body).last['role'] == 'tool') return {'content': _done};
      return {
        'tool_calls': [
          for (final (index, args) in badArgs.indexed)
            _toolCall('invalid-$index', _requestTool, args, index: index),
        ],
      };
    });
    expect(
      await fixture.chat.sendMessageWithActiveConfig(_prompt).timeout(_timeout),
      isTrue,
    );
    expect(fixture.chat.pendingCredentialRequest, isNull);
    expect(fixture.app.agentPresence.requestsFor(_owner), isEmpty);
    expect(fixture.social.checks, 0);
    expect(fixture.requests, hasLength(2));
    for (var index = 0; index < badArgs.length; index++) {
      final result =
          _toolOutput(fixture.requests.last.body, 'invalid-$index')['content']
              as String;
      for (final blocked in ['authorized', 'account_id', 'model-test-value']) {
        expect(result, isNot(contains(blocked)));
      }
    }
  });

  test('工作流不提供交互授权，模型自行声明调用也不会生成待授权请求', () async {
    final fixture = await _Fixture.start(_modelFor('read_home'));
    final session = fixture.chat.activeSessionId;
    expect(
      await fixture.chat
          .sendWorkflowMessage(_prompt, (
            agent: _owner,
            session: session,
            message: 'workflow-reply',
            turn: 'workflow-turn',
          ))
          .timeout(_timeout),
      isTrue,
    );
    expect(fixture.requests, isNotEmpty);
    expect(
      _toolNames(fixture.requests.first.body),
      isNot(contains(_requestTool)),
    );
    for (final request in fixture.requests.skip(1)) {
      expect(
        _toolOutput(request.body, _credentialCall)['content'],
        isNot(contains('account_id')),
      );
    }
    expect(fixture.chat.pendingCredentialRequest, isNull);
    expect(fixture.app.agentPresence.requestsFor(_owner), isEmpty);
    expect(fixture.social.checks, 0);
  });
}
