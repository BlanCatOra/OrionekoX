import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_agent_accounts_tool.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _sampleToken = 'synthetic-stargazer-access';
const _rotatedToken = 'synthetic-stargazer-replacement';
const _otherIdentityToken = 'synthetic-astronomer-access';
const _post = 'The sky cleared over the observatory.';
const _draft = 'The observatory opens at seven this evening.';

class _Social implements OxAgentSocialClient {
  var verifications = 0;
  var publishes = 0;
  final readTokens = <String>[];
  Future<void> Function()? beforeRead;
  final posting = Completer<void>();
  final finishPost = Completer<void>();

  int get reads => readTokens.length;

  @override
  Future<OxAgentSocialIdentity> verify(
    Uri origin,
    String accessToken, {
    void Function()? checkCurrent,
  }) async {
    expect(origin.toString(), 'https://social.example');
    checkCurrent?.call();
    verifications++;
    if (accessToken == _otherIdentityToken) {
      return const OxAgentSocialIdentity(remoteId: '203', handle: 'astronomer');
    }
    expect(accessToken, anyOf(_sampleToken, _rotatedToken));
    return const OxAgentSocialIdentity(remoteId: '101', handle: 'stargazer');
  }

  @override
  Future<List<OxAgentPublicPost>> readHome(
    Uri origin,
    String accessToken, {
    required int limit,
    void Function()? checkCurrent,
  }) async {
    await beforeRead?.call();
    checkCurrent?.call();
    expect(accessToken, anyOf(_sampleToken, _rotatedToken));
    expect(limit, 6);
    readTokens.add(accessToken);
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
    checkCurrent?.call();
    expect(accessToken, _sampleToken);
    expect(text, _draft);
    expect(visibility, OxAgentPostVisibility.followers);
    expect(idempotencyKey, hasLength(64));
    publishes++;
    posting.complete();
    await finishPost.future;
    return '103';
  }
}

Map<String, Object> _call(String id, Map<String, Object> args) => {
  'tool_calls': [
    {
      'index': 0,
      'id': id,
      'type': 'function',
      'function': {
        'name': OxAgentAccountsTool.name,
        'arguments': jsonEncode(args),
      },
    },
  ],
};

Map _lastMessage(Map<String, dynamic> body) =>
    (body['messages'] as List).last as Map;

void main() {
  const first = 'reader';
  const second = 'writer';
  const timeout = Duration(seconds: 5);
  late Directory dir;
  late HttpServer api;
  late OxAppProviders app;
  late OxChatRuntimeController chat;
  late OxAgentAccountsService accounts;
  late _Social social;
  final sent = <Map<String, dynamic>>[];
  late Map<String, Object> Function(Map<String, dynamic> body) model;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox_account_tools_');
    api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    sent.clear();
    api.listen((request) async {
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      sent.add(body);
      final delta = model(body);
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: ${jsonEncode({
          'choices': [
            {'delta': delta, 'finish_reason': delta.containsKey('tool_calls') ? 'tool_calls' : 'stop'},
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    social = _Social();
    final state = '${dir.path}/state.json';
    accounts = OxAgentAccountsService(
      OxAgentAccountStore(
        state,
        vault: SyntheticKeyedVault(),
        resolveDirectory: () async => '${dir.path}/accounts',
      ),
      client: social,
      isAgentActive: (id) => app.activeAgentById(id) != null,
    );
    app = OxAppProviders(
      persistence: OxPersistenceService(filePath: state),
      providedAgentAccounts: accounts,
    )..ensureBuiltinTools();
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: 'Local model',
        endpoint: 'http://127.0.0.1:${api.port}/v1',
        models: const ['research'],
        selectedModel: 'research',
      ),
    );
    for (final id in [first, second]) {
      app.upsertAgent(
        OxAgentSummary(
          id: id,
          name: id,
          providerId: 'local',
          model: 'research',
        ),
      );
    }
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false)
      ..createSession('Observatory', agentId: first);
  });

  tearDown(() async {
    if (!social.finishPost.isCompleted) social.finishPost.complete();
    chat.dispose();
    app.dispose();
    await api.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<OxAgentAccount> connect({bool automation = false}) => accounts.connect(
    agentId: first,
    instance: 'https://social.example',
    label: 'Observatory',
    accessToken: _sampleToken,
    allowRead: true,
    allowDrafts: true,
    allowAutomation: automation,
  );

  Future<OxAgentCredential> createCredential() =>
      accounts.createMastodonCredential(
        agentId: first,
        label: 'Observatory credential',
        instance: 'https://social.example',
        accessToken: _sampleToken,
      );

  Future<OxAgentAccount> bindCredential(
    OxAgentCredential credential, {
    String agentId = first,
  }) => accounts.connectWithCredential(
    agentId: agentId,
    credential: credential,
    label: 'Observatory',
    allowRead: true,
    allowDrafts: true,
    allowAutomation: false,
  );

  test('API Agent 能读关注流和留草稿，只有人审的完整草稿可发布一次', () async {
    final account = await connect();
    model = (body) => switch (_lastMessage(body)['tool_call_id']) {
      'list' => _call('home', {'action': 'home', 'account_id': account.id}),
      'home' => _call('draft', {
        'action': 'draft',
        'account_id': account.id,
        'text': _draft,
      }),
      'draft' => {'content': '草稿已保存。'},
      _ => _call('list', {'action': 'list'}),
    };
    expect(
      await chat.sendMessageWithActiveConfig('查看近况并准备开放通知。').timeout(timeout),
      isTrue,
    );
    expect(sent, hasLength(4));
    expect(
      (sent.first['tools'] as List).map((spec) => spec['function']['name']),
      contains(OxAgentAccountsTool.name),
    );
    final listed =
        jsonDecode(_lastMessage(sent[1])['content'] as String) as Map;
    expect((listed['accounts'] as List).single, containsPair('id', account.id));
    expect(_lastMessage(sent[2])['content'], contains(_post));
    expect(jsonEncode(sent), isNot(contains(_sampleToken)));
    expect(social.reads, 1);
    expect(social.publishes, 0);

    final reply = chat.messages.last;
    expect(reply.deliveryState, 'sent');
    expect(reply.toolChain.map((call) => call.outputSummary), [
      '找到 1 个已授权账号',
      '已读取 1 条帖子',
      '草稿待确认',
    ]);
    expect(reply.toolChain.every((call) => call.argsSummary.isEmpty), isTrue);
    await app.persistence!.flush();
    final state = await File('${dir.path}/state.json').readAsString();
    for (final value in [_sampleToken, _post, _draft]) {
      expect(state, isNot(contains(value)));
    }

    final dashboard = await accounts.dashboard(first);
    final saved = dashboard.drafts.single;
    expect(saved.state, OxAgentDraftState.pending);
    expect((await accounts.dashboard(second)).drafts, isEmpty);
    await expectLater(
      accounts.reviewDraft(second, saved.id),
      throwsA(isA<OxAgentAccountException>()),
    );
    final stale = await accounts.reviewDraft(first, saved.id);
    expect(stale.text, _draft);
    await accounts.updatePermissions(
      account,
      allowRead: false,
      allowDrafts: true,
      allowAutomation: false,
    );
    await expectLater(
      accounts.publish(stale),
      throwsA(isA<OxAgentAccountException>()),
    );
    expect(social.publishes, 0);

    final current = await accounts.reviewDraft(first, saved.id);
    final publication = accounts.publish(current);
    await social.posting.future.timeout(timeout);
    await expectLater(
      accounts.publish(current),
      throwsA(isA<OxAgentAccountException>()),
    );
    await accounts.setPaused(current.account!, true);
    social.finishPost.complete();
    final result = await publication;
    expect(social.publishes, 1);
    expect(result.state, OxAgentDraftState.published);
    expect(result.remoteId, '103');
    final activity = (await accounts.dashboard(first)).activity;
    expect(
      activity
          .singleWhere((entry) => entry.action == OxAgentAccountAction.publish)
          .remoteId,
      '103',
    );
    expect(
      activity
          .singleWhere((entry) => entry.action == OxAgentAccountAction.home)
          .actor,
      OxAgentAccountActor.agent,
    );
  });

  test('工作流单独复核账号自动授权和会话归属', () async {
    final account = await connect();
    model = (body) => _lastMessage(body)['role'] == 'tool'
        ? {'content': '已查看结果。'}
        : _call('home', {'action': 'home', 'account_id': account.id});
    final ownerSession = chat.activeSessionId;
    chat.createSession('另一份笔记', agentId: second);
    final opened = chat.activeSessionId;

    Future<bool> run(String id, String agent, String session) => chat
        .sendWorkflowMessage('定时阅读社区关注流。', (
          agent: agent,
          session: session,
          message: 'reply-$id',
          turn: 'turn-$id',
        ))
        .timeout(timeout);

    expect(await run('before-grant', first, ownerSession), isTrue);
    expect(_lastMessage(sent.last)['content'], contains('关注流及工作流授权'));
    expect(social.reads, 0);
    await accounts.updatePermissions(
      account,
      allowRead: true,
      allowDrafts: true,
      allowAutomation: true,
    );
    expect(await run('other-agent', second, opened), isTrue);
    expect(_lastMessage(sent.last)['content'], contains('找不到当前 Agent 的账号'));
    expect(social.reads, 0);

    expect(await run('after-grant', first, ownerSession), isTrue);
    expect(_lastMessage(sent.last)['content'], contains(_post));
    expect(social.reads, 1);
    expect(chat.activeSessionId, opened);
    final read = (await accounts.dashboard(first)).activity.singleWhere(
      (item) =>
          item.action == OxAgentAccountAction.home &&
          item.result == OxAgentAccountResult.succeeded,
    );
    expect(read.actor, OxAgentAccountActor.workflow);
    expect(read.sessionId, ownerSession);
    expect(
      (await accounts.dashboard(first)).activity.any(
        (item) =>
            item.action == OxAgentAccountAction.home &&
            item.result == OxAgentAccountResult.rejected,
      ),
      isTrue,
    );
    expect(social.publishes, 0);
  });

  test('社区账号选用自己的凭据并跟随更新，工具只收到操作内容', () async {
    final credential = await createCredential();
    expect(await accounts.credentialsFor(second), isEmpty);
    await expectLater(
      bindCredential(credential, agentId: second),
      throwsA(isA<OxAgentAccountException>()),
    );
    expect(social.verifications, 1);
    final account = await bindCredential(credential);
    expect(account.credentialId, credential.id);
    expect(account.credentialLabel, credential.label);
    model = (body) => _lastMessage(body)['role'] == 'tool'
        ? {'content': '已查看结果。'}
        : _call('home', {'action': 'home', 'account_id': account.id});

    Future<String> read() async {
      expect(
        await chat.sendMessageWithActiveConfig('查看关注流。').timeout(timeout),
        isTrue,
      );
      return _lastMessage(sent.last)['content'] as String;
    }

    expect(await read(), contains(_post));
    await expectLater(
      accounts.rotateMastodonCredential(credential, _otherIdentityToken),
      throwsA(isA<OxAgentAccountException>()),
    );
    final rotated = await accounts.rotateMastodonCredential(
      credential,
      _rotatedToken,
    );
    expect(rotated.id, credential.id);
    expect(rotated.revision, greaterThan(credential.revision));
    expect(await read(), contains(_post));
    expect(social.readTokens, [_sampleToken, _rotatedToken]);
    for (final secret in [_sampleToken, _rotatedToken, _otherIdentityToken]) {
      expect(jsonEncode(sent), isNot(contains(secret)));
    }

    await accounts.setCredentialPaused(rotated, true);
    expect(await accounts.available(first, OxAgentAccountActor.agent), isEmpty);
    final paused = (await accounts.credentialsFor(first)).single;
    expect(paused.paused, isTrue);
    await accounts.setCredentialPaused(paused, false);
    expect(
      (await accounts.available(first, OxAgentAccountActor.agent)).single.id,
      account.id,
    );

    final current = (await accounts.credentialsFor(first)).single;
    await accounts.revokeCredential(current);
    expect(await accounts.credentialsFor(first), isEmpty);
    final disconnected = (await accounts.dashboard(first)).accounts.single;
    expect(disconnected.credentialAvailable, isFalse);
    expect(await read(), contains('凭据不可用'));
    expect(social.readTokens, [_sampleToken, _rotatedToken]);

    final reconnected = await accounts.connect(
      agentId: first,
      instance: account.origin.toString(),
      label: account.label,
      accessToken: _sampleToken,
      allowRead: true,
      allowDrafts: true,
      allowAutomation: false,
      replace: disconnected,
    );
    expect(reconnected.id, account.id);
    expect(reconnected.credentialId, isNull);
    expect(await read(), contains(_post));
    expect(social.readTokens, [_sampleToken, _rotatedToken, _sampleToken]);
  });

  test('撤回凭据使等待发送的关注流操作失效', () async {
    final credential = await createCredential();
    final account = await bindCredential(credential);
    final ready = Completer<void>();
    final release = Completer<void>();
    social.beforeRead = () {
      ready.complete();
      return release.future;
    };
    final operation = accounts.readHome(
      agentId: first,
      accountId: account.id,
      sessionId: chat.activeSessionId,
      actor: OxAgentAccountActor.agent,
      limit: 6,
      checkCurrent: () {},
    );
    final rejected = expectLater(
      operation,
      throwsA(isA<OxAgentAccountException>()),
    );
    try {
      await ready.future.timeout(timeout);
      await accounts.revokeCredential(credential);
    } finally {
      release.complete();
    }
    await rejected;
    expect(social.readTokens, isEmpty);
    final activity = (await accounts.dashboard(first)).activity;
    expect(
      activity
          .singleWhere((item) => item.action == OxAgentAccountAction.home)
          .result,
      OxAgentAccountResult.rejected,
    );
  });
}
