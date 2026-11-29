import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _agent = 'archivist';
const _provider = 'catalogue';
const _read = 'agent_diary_read_shared';
const _sharedTitle = '傍晚巡查';
const _private = '未分享的园地记录。';
const _ack = {'content': '我已查阅这篇日记。'};

class _Loopback extends HttpOverrides {}

class _App extends OxAppProviders {
  _App(this._diary, OxPersistenceService disk) : super(persistence: disk);

  final OxAgentDiaryStore _diary;

  @override
  OxAgentDiaryStore get agentDiaryStore => _diary;
}

class _Fixture {
  _Fixture(this.app, this.chat, this.disk);

  final _App app;
  final OxChatRuntimeController chat;
  final OxPersistenceService disk;
  final requests = <Map<String, dynamic>>[];
  late Map<String, Object> Function(Map<String, dynamic>) answer;

  static Future<_Fixture> create() async {
    final directory = await Directory.systemTemp.createTemp(
      'ox_shared_diary_chat_',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await directory.delete(recursive: true);
    });
    final path = '${directory.path}/state.json';
    final vault = SyntheticKeyedVault();
    final disk = OxPersistenceService(filePath: path, vaultClient: vault);
    final diary = OxAgentDiaryStore(
      path,
      vault: vault,
      canAuthenticate: () async => true,
      authenticate: () async => true,
    );
    final app = _App(diary, disk)..ensureBuiltinTools();
    app.upsertProvider(
      OxProviderConfig(
        id: _provider,
        name: 'Catalogue',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        selectedModel: 'research',
        models: const ['research'],
      ),
    );
    app.upsertAgent(
      const OxAgentSummary(
        id: _agent,
        name: 'Archivist',
        model: 'research',
        providerId: _provider,
      ),
    );
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..createSession('公园巡查', agentId: _agent);
    addTearDown(() {
      chat.dispose();
      app.dispose();
    });
    final fixture = _Fixture(app, chat, disk);
    server.listen((request) async {
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      fixture.requests.add(body);
      final delta = fixture.answer(body);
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

  OxAgentDiaryStore get diary => app.agentDiaryStore;
  OxAgentDiaryShareScope get scope =>
      app.diaryShareScope(_agent, chat.activeSessionId)!;

  Future<bool> send(String prompt) => HttpOverrides.runWithHttpOverrides(
    () => chat.sendMessageWithActiveConfig(prompt),
    _Loopback(),
  ).timeout(const Duration(seconds: 8));

  Future<OxAgentDiaryAccess> share(String markdown) async {
    await diary.append(
      agentId: _agent,
      id: 'chosen',
      title: _sharedTitle,
      markdown: markdown,
    );
    await diary.append(
      agentId: _agent,
      id: 'closed',
      title: '独立记录',
      markdown: _private,
    );
    expect(await diary.setProtected(_agent, true), isTrue);
    final access = (await diary.open(_agent))!;
    await access.shareEntry('chosen', scope: scope);
    return access;
  }
}

bool _offered(Map<String, dynamic> request) =>
    ((request['tools'] as List?) ?? []).whereType<Map>().any(
      (row) => (row['function'] as Map?)?['name'] == _read,
    );

Map<String, Object> _call(String id, Map<String, Object> arguments) => {
  'tool_calls': [
    {
      'id': id,
      'index': 0,
      'type': 'function',
      'function': {'name': _read, 'arguments': jsonEncode(arguments)},
    },
  ],
};

Map<String, dynamic> _result(Map<String, dynamic> request) {
  final last = (request['messages'] as List).last as Map;
  if (last['role'] != 'tool') return const {};
  return jsonDecode(last['content'] as String) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('未开放的会话没有读日记工具，已分享条目可分段读取且工具记录只有回执', () async {
    final fixture = await _Fixture.create();
    final source = fixture.chat.activeSessionId;
    final firstPage = '${'风' * 4095}🌿';
    const end = '廊下记事。';
    final access = await fixture.share('$firstPage$end');
    access.close();
    expect(
      await fixture.diary.open(_agent, requestAuthentication: false),
      isNull,
    );
    fixture.chat.createSession('另一次巡查', agentId: _agent);
    fixture.answer = (_) => _ack;
    expect(await fixture.send('能看到其他会话的日记吗'), isTrue);
    expect(_offered(fixture.requests.single), isFalse);

    fixture.chat.switchSession(source);
    fixture.requests.clear();
    fixture.answer = (_) => switch (fixture.requests.length) {
      1 => _call('catalogue', {'action': 'list'}),
      2 => _call('chosen', {'entry_id': 'chosen'}),
      3 => _call('chosen-next', {'entry_id': 'chosen', 'offset': 4096}),
      _ => _ack,
    };
    expect(await fixture.send('和我聊聊这篇日记'), isTrue);
    expect(fixture.requests, hasLength(4));
    expect(_offered(fixture.requests.first), isTrue);
    final listed = _result(fixture.requests[1]);
    expect(listed['status'], 'listed');
    expect(
      (listed['entries'] as List).single,
      containsPair('title', _sharedTitle),
    );
    expect((listed['entries'] as List).single, isNot(contains('markdown')));
    expect(_result(fixture.requests[2]), containsPair('markdown', firstPage));
    expect(_result(fixture.requests[2]), containsPair('next_offset', 4096));
    expect(_result(fixture.requests[3]), containsPair('markdown', end));
    expect(jsonEncode(fixture.requests), isNot(contains(_private)));
    final traces = fixture.chat.messages.last.toolChain;
    expect(traces, hasLength(3));
    expect(traces.map((row) => row.outputSummary).toSet(), {'已查阅共享日记'});
    expect(traces.every((row) => row.argsSummary.isEmpty), isTrue);
    expect(jsonEncode(fixture.disk.loadSync()), isNot(contains(_sharedTitle)));
    expect(jsonEncode(fixture.disk.loadSync()), isNot(contains(end)));
  });

  for (final change in ['撤回分享', '更换 Provider 凭据']) {
    test('$change后，已经读取的正文不会发出', () async {
      final fixture = await _Fixture.create();
      const markdown = '东门边保存的巡查记录。';
      final access = await fixture.share(markdown);
      final scope = fixture.scope;
      final changed = Completer<void>();
      fixture.answer = (_) =>
          fixture.requests.length == 1 ? _call('chosen', {}) : _ack;
      var changing = false;
      fixture.chat.addListener(() {
        final trace = fixture.chat.messages.lastOrNull?.toolChain.lastOrNull;
        if (changing || trace?.outputSummary != '已查阅共享日记') return;
        changing = true;
        if (change == '撤回分享') {
          fixture.diary.addListener(() {
            if (!changed.isCompleted) changed.complete();
          });
          unawaited(access.revokeEntry('chosen', scope: scope));
        } else {
          final provider = fixture.app.activeProvider!;
          fixture.app.upsertProvider(
            provider.copyWith(apiKey: 'alternate-fixture'),
          );
          changed.complete();
        }
      });
      await fixture.send('请读一下刚分享的日记');
      await changed.future.timeout(const Duration(seconds: 2));
      expect(fixture.requests, hasLength(1));
      expect(_offered(fixture.requests.single), isTrue);
      expect(jsonEncode(fixture.requests), isNot(contains(markdown)));
      expect(fixture.chat.messages.last.deliveryState, 'failed');
    });
  }
}
