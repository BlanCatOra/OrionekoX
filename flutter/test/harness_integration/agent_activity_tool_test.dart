import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _activity = 'agent_activity';
const _share = 'share_agent_artifact';
const _owner = 'archivist';
const _other = 'cartographer';
const _timeout = Duration(seconds: 6);
const _acknowledgement = {'content': '已核对记录。'};

class _LoopbackOverrides extends HttpOverrides {}

class _Providers extends OxAppProviders {
  _Providers(
    this._diary, {
    required super.persistence,
    required super.providedAgentAccounts,
  });

  final OxAgentDiaryStore _diary;

  @override
  OxAgentDiaryStore get agentDiaryStore => _diary;
}

class _ChatFixture {
  _ChatFixture(this.app, this.chat, this.disk, this.accounts);

  final OxAppProviders app;
  final OxChatRuntimeController chat;
  final OxPersistenceService disk;
  final OxAgentAccountStore accounts;
  final requests = <Map<String, dynamic>>[];
  late FutureOr<Map<String, Object>> Function(Map<String, dynamic>) model;
  bool _disposed = false;

  static Future<_ChatFixture> open({DateTime Function()? accountClock}) async {
    final root = await Directory.systemTemp.createTemp('ox_agent_activity_');
    addTearDown(() => root.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final path = '${root.path}/state.json';
    final vault = SyntheticKeyedVault();
    final disk = OxPersistenceService(filePath: path, vaultClient: vault);
    final accounts = OxAgentAccountStore(path, vault: vault, now: accountClock);
    late final OxAppProviders app;
    app = _Providers(
      OxAgentDiaryStore(path, vault: vault),
      persistence: disk,
      providedAgentAccounts: OxAgentAccountsService(
        accounts,
        isAgentActive: (id) => app.activeAgentById(id) != null,
      ),
    )..ensureBuiltinTools();
    app.upsertProvider(
      OxProviderConfig(
        id: 'reading-room',
        name: 'Reading room',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['catalogue'],
        selectedModel: 'catalogue',
      ),
    );
    for (final id in [_owner, _other]) {
      app.upsertAgent(
        OxAgentSummary(
          id: id,
          name: id,
          providerId: 'reading-room',
          model: 'catalogue',
        ),
      );
    }
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..createSession('阅览室', agentId: _owner);
    final fixture = _ChatFixture(app, chat, disk, accounts);
    addTearDown(fixture.dispose);
    server.listen((request) async {
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      fixture.requests.add(body);
      final delta = await fixture.model(body);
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
    return fixture;
  }

  Future<bool> send(String prompt) =>
      _loopback(() => chat.sendMessageWithActiveConfig(prompt));

  Future<bool> sendWorkflow(String prompt, OxChatTaskRef task) =>
      _loopback(() => chat.sendWorkflowMessage(prompt, task));

  Future<bool> _loopback(Future<bool> Function() send) =>
      HttpOverrides.runWithHttpOverrides(
        send,
        _LoopbackOverrides(),
      ).timeout(_timeout);

  Future<OxWorkspaceFile> publish(
    String path,
    String content, {
    String owner = _owner,
    required String session,
  }) => app.saveWorkspaceFile(
    OxWorkspacePublish.prepare(
      {'name': path, 'content': content},
      agentId: owner,
      sessionId: session,
      messageId: 'reply-$path',
      turnId: 'turn-$path',
      sourceMessageDigest: 'catalogue',
      callId: 'publish',
    ),
    newCopy: true,
    reuseArtifactSource: true,
  );

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    chat.dispose();
    app.dispose();
  }
}

Map<String, Object> _calls(
  List<(String, String, Map<String, Object?>)> calls,
) => {
  'tool_calls': [
    for (final (index, (id, name, arguments)) in calls.indexed)
      {
        'index': index,
        'id': id,
        'type': 'function',
        'function': {'name': name, 'arguments': jsonEncode(arguments)},
      },
  ],
};

List<Map<String, dynamic>> _messages(Map<String, dynamic> request) =>
    (request['messages'] as List).cast<Map<String, dynamic>>();

List<String> _toolNames(Map<String, dynamic> request) => [
  for (final tool in request['tools'] as List? ?? const [])
    tool['function']['name'] as String,
];

String _toolOutput(Map<String, dynamic> request, String call) =>
    _messages(request).singleWhere(
          (message) =>
              message['role'] == 'tool' && message['tool_call_id'] == call,
        )['content']
        as String;

DateTime _publishedAt(OxWorkspaceFile file) =>
    DateTime.fromMillisecondsSinceEpoch(file.publication!.publishedAtMs);

String _day(DateTime time) => time.toIso8601String().split('T').first;

Map<String, Object> _artifactEvent(OxWorkspaceFile file) => {
  'type': 'artifact',
  'artifact_id': file.publication!.id,
  'path': file.path,
  'occurred_at': _publishedAt(file).toUtc().toIso8601String(),
};

void main() {
  testWidgets('切换会话后查询仍归发起 Agent，重启后的卡片打开原作品', (tester) async {
    const title = '旧桥巡检';
    final restored = (await tester.runAsync(() async {
      final f = await _ChatFixture.open();
      final origin = f.chat.activeSessionId;
      f.chat.createSession('旧桥巡检记录', agentId: _owner);
      final publicationSession = f.chat.activeSessionId;
      f.chat.createSession('渡口地图', agentId: _other);
      final otherSession = f.chat.activeSessionId;
      final work = await f.publish(
        'Bridge inspection.md',
        '# $title',
        session: publicationSession,
      );
      final otherWork = await f.publish(
        'Ferry schedule.md',
        '# 渡口排期',
        owner: _other,
        session: otherSession,
      );
      await f.app.saveWorkspaceFile(
        const OxWorkspaceFile(path: 'Notes.md', content: '阅览室备忘'),
      );
      f.chat.switchSession(origin);

      final entered = Completer<void>();
      final continueModel = Completer<void>();
      f.model = (request) async {
        switch (_messages(request).last['tool_call_id']) {
          case 'lookup':
            final result = jsonDecode(_toolOutput(request, 'lookup')) as Map;
            final event = (result['events'] as List).single as Map;
            return _calls([
              ('attach', _share, {'artifact_id': event['artifact_id']}),
            ]);
          case 'attach':
            return _acknowledgement;
          default:
            entered.complete();
            await continueModel.future.timeout(_timeout);
            return _calls([
              (
                'lookup',
                _activity,
                {'date': _day(_publishedAt(work)), 'kind': 'artifact'},
              ),
            ]);
        }
      };
      final response = f.send('把这次巡检的作品发到聊天。');
      try {
        await entered.future.timeout(_timeout);
        f.chat.switchSession(otherSession);
      } finally {
        continueModel.complete();
      }
      expect(await response, isTrue);
      expect(f.requests, hasLength(3));
      expect(_toolNames(f.requests.first), containsAll([_activity, _share]));
      final overview = jsonDecode(_toolOutput(f.requests[1], 'lookup')) as Map;
      expect(overview['date'], _day(_publishedAt(work)));
      expect(overview['events'], [_artifactEvent(work)]);
      expect(overview['has_more'], isFalse);
      final link = {'id': work.publication!.id, 'path': work.path};
      expect(jsonDecode(_toolOutput(f.requests.last, 'attach')), link);
      expect(f.chat.activeSessionId, otherSession);
      expect(f.chat.messagesOf(otherSession), isEmpty);
      final reply = f.chat.messagesOf(origin).last;
      expect(reply.deliveryState, 'sent');
      expect(reply.toolChain.first.workspaceArtifact, isNull);
      expect(reply.toolChain.last.workspaceArtifact?.toJson(), link);
      expect(
        OxToolCallTrace.fromJson(
          reply.toolChain.last.toJson(),
          allowLocalSources: false,
        ).workspaceArtifact,
        isNull,
      );
      final replacement = await f.publish(
        'Bridge checklist.md',
        '# 下次巡检清单',
        session: publicationSession,
      );
      await f.disk.flush();
      f.dispose();

      final app = OxAppProviders(
        persistence: OxPersistenceService(filePath: f.disk.filePath),
      )..restoreFromDisk();
      addTearDown(app.dispose);
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      chat.switchSession(origin);
      expect(
        chat.messages.last.toolChain.last.workspaceArtifact?.toJson(),
        link,
      );
      return (
        app: app,
        chat: chat,
        work: work,
        replacement: replacement,
        other: otherWork,
      );
    }))!;

    await tester.pumpWidget(
      MaterialApp(
        home: OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeHost(
            controller: restored.app.themeController,
            child: Scaffold(
              body: ChatWorkbenchPage(
                providers: restored.app,
                runtime: restored.chat,
                showTopBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.descendant(
      of: find.byKey(ValueKey(('artifact', restored.work.publication!.id))),
      matching: find.text(restored.work.path),
    );
    Future<void> openCard() async {
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
    }

    await openCard();
    expect(find.text(title, findRichText: true), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    restored.app.workspaceStore
      ..remove(restored.work.path)
      ..upsert(restored.replacement.copyWith(path: restored.work.path));
    await openCard();
    expect(find.text('作品已移除。'), findsOneWidget);
    expect(find.text('下次巡检清单', findRichText: true), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    restored.app.workspaceStore.upsert(
      restored.other.copyWith(
        path: restored.work.path,
        publication: OxWorkspacePublication(
          id: restored.work.publication!.id,
          publishedAtMs: restored.other.publication!.publishedAtMs,
          versionDigest: restored.other.publication!.versionDigest,
        ),
      ),
    );
    await openCard();
    expect(find.text('作品已移除。'), findsOneWidget);
    expect(find.text('渡口排期', findRichText: true), findsNothing);
    expect(find.text('在工作区编辑'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('工作流只接收所属 Agent 的活动字段，工具记录仅保存摘要', () async {
    late DateTime recordedAt;
    final f = await _ChatFixture.open(accountClock: () => recordedAt);
    final origin = f.chat.activeSessionId;
    final work = await f.publish('Index.md', '# 阅览目录', session: origin);
    recordedAt = _publishedAt(work);
    f.chat.createSession('渡口值班', agentId: _other);
    final selected = f.chat.activeSessionId;
    final otherWork = await f.publish(
      'Map.md',
      '# 渡口地图',
      owner: _other,
      session: selected,
    );
    const accountLabel = '社团内部账号别名';
    const diaryTitle = '仅在日记中阅读的记录';
    const diaryBody = '巡查路线变更的完整原因。';
    await f.app.agentDiaryStore.append(
      agentId: _owner,
      id: 'notebook-record',
      title: diaryTitle,
      markdown: diaryBody,
    );
    final account = await f.accounts.saveAccount(
      agentId: _owner,
      origin: Uri.parse('https://reading.example'),
      label: accountLabel,
      identity: const OxAgentSocialIdentity(remoteId: '16', handle: 'reader'),
      accessToken: 'fixture-reading-access',
      allowRead: true,
      allowDrafts: false,
      allowAutomation: true,
    );
    await f.accounts.recordHome(
      account,
      actor: OxAgentAccountActor.workflow,
      sessionId: origin,
      result: OxAgentAccountResult.succeeded,
      detail: 'read_count=2',
    );

    f.model = (request) => _messages(request).last['role'] == 'tool'
        ? _acknowledgement
        : _calls([
            ('workflow-lookup', _activity, {'date': _day(recordedAt)}),
          ]);
    expect(
      await f.sendWorkflow('核对阅览室工作记录。', (
        agent: _owner,
        session: origin,
        message: 'activity-workflow-reply',
        turn: 'activity-workflow-turn',
      )),
      isTrue,
    );
    expect(f.requests, hasLength(2));
    expect(_toolNames(f.requests.first), containsAll([_activity, _share]));
    final output =
        jsonDecode(_toolOutput(f.requests.last, 'workflow-lookup')) as Map;
    expect(output['date'], _day(recordedAt));
    expect(output['has_more'], isFalse);
    expect(output['community_available'], isTrue);
    expect(
      output['events'],
      unorderedEquals([
        _artifactEvent(work),
        {
          'type': 'community',
          'action': 'home',
          'result': 'succeeded',
          'actor': 'workflow',
          'occurred_at': recordedAt.toUtc().toIso8601String(),
        },
      ]),
    );
    final wire = jsonEncode(f.requests);
    for (final text in [
      otherWork.path,
      diaryTitle,
      diaryBody,
      accountLabel,
      '返回 2 条帖子。',
    ]) {
      expect(wire, isNot(contains(text)));
    }
    expect(f.chat.activeSessionId, selected);
    expect(f.chat.messagesOf(selected), isEmpty);
    final reply = f.chat.messagesOf(origin).last;
    final trace = reply.toolChain.single;
    expect(trace.resolvedOutcome, OxToolCallOutcome.success);
    expect(trace.argsSummary, isEmpty);
    expect(trace.outputSummary, '已查看个人空间');
    await f.disk.flush();
    final saved = jsonDecode(await File(f.disk.filePath).readAsString()) as Map;
    final row = (saved['chatMessages'][origin] as List).last as Map;
    final savedTrace = (row['toolChain'] as List).single as Map;
    expect(savedTrace['argsSummary'], isEmpty);
    expect(savedTrace['outputSummary'], '已查看个人空间');
    final persistedReply = jsonEncode(row);
    expect(persistedReply, isNot(contains(work.publication!.id)));
    expect(persistedReply, isNot(contains(work.path)));
    expect(persistedReply, isNot(contains('occurred_at')));

    f.chat.switchSession(origin);
    f.model = (_) => _acknowledgement;
    expect(await f.send('继续记录。'), isTrue);
    expect(f.requests, hasLength(3));
    expect(jsonEncode(f.requests.last), isNot(contains(work.publication!.id)));
  });

  test('伪造归属、其他 Agent 的作品 ID 和停用的工具无法添加卡片', () async {
    final f = await _ChatFixture.open();
    final origin = f.chat.activeSessionId;
    final work = await f.publish('Index.md', '# 阅览目录', session: origin);
    f.chat.createSession('渡口值班', agentId: _other);
    final otherWork = await f.publish(
      'Map.md',
      '# 渡口地图',
      owner: _other,
      session: f.chat.activeSessionId,
    );
    f.chat.switchSession(origin);
    f.model = (request) => _messages(request).last['role'] == 'tool'
        ? _acknowledgement
        : _calls([
            ('override-owner', _activity, {'agent_id': _other}),
            ('foreign', _share, {'artifact_id': otherWork.publication!.id}),
            ('missing', _share, {'artifact_id': '0' * 64}),
            (
              'override-path',
              _share,
              {'artifact_id': work.publication!.id, 'path': otherWork.path},
            ),
          ]);
    expect(await f.send('检查几个引用。'), isTrue);
    expect(f.requests, hasLength(2));
    final result = f.requests.last;
    expect(_toolOutput(result, 'foreign'), '该作品当前不可用。');
    expect(_toolOutput(result, 'missing'), _toolOutput(result, 'foreign'));
    expect(
      _toolOutput(result, 'override-path'),
      '请填写 agent_activity 返回的 artifact_id。',
    );
    final traces = f.chat.messages.last.toolChain;
    expect(traces, hasLength(4));
    for (final trace in traces) {
      expect(trace.resolvedOutcome, OxToolCallOutcome.failed);
      expect(trace.workspaceArtifact, isNull);
    }
    expect(jsonEncode(result), isNot(contains(otherWork.content)));

    f.app.upsertAgent(
      f.app.activeAgentById(_owner)!.copyWith(disabledTools: {_share}),
    );
    f.model = (request) => _messages(request).last['role'] == 'tool'
        ? _acknowledgement
        : _calls([
            ('blocked', _share, {'artifact_id': work.publication!.id}),
          ]);
    expect(await f.send('打开阅览目录。'), isTrue);
    expect(f.requests, hasLength(4));
    expect(_toolNames(f.requests[2]), isNot(contains(_share)));
    final blocked = f.chat.messages.last.toolChain.single;
    expect(blocked.resolvedOutcome, OxToolCallOutcome.denied);
    expect(blocked.workspaceArtifact, isNull);
  });

  test('回传前停用活动工具，后续模型请求不携带活动明细', () async {
    final f = await _ChatFixture.open();
    final work = await f.publish(
      'Index.md',
      '# 阅览目录',
      session: f.chat.activeSessionId,
    );
    f.model = (request) => _messages(request).last['role'] == 'tool'
        ? _acknowledgement
        : _calls([
            (
              'read',
              _activity,
              {'date': _day(_publishedAt(work)), 'kind': 'artifact'},
            ),
          ]);
    var revoked = false;
    void revoke() {
      final trace = f.chat.messages.lastOrNull?.toolChain.lastOrNull;
      if (!revoked &&
          trace?.toolName == _activity &&
          trace?.resolvedOutcome == OxToolCallOutcome.success) {
        revoked = true;
        f.app.toolRegistry.setPolicy(_activity, OxToolPolicy.deny);
      }
    }

    f.chat.addListener(revoke);
    try {
      await f.send('读取活动记录。');
    } finally {
      f.chat.removeListener(revoke);
    }
    expect(revoked, isTrue);
    expect(_toolNames(f.requests.first), contains(_activity));
    final wire = jsonEncode(f.requests);
    expect(wire, isNot(contains(work.publication!.id)));
    expect(wire, isNot(contains(work.path)));
  });
}
