import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('Harness 通过已有宿主上下文发送已匹配的块，角色位置回退且不重复用户输入', () async {
    final dir = Directory.systemTemp.createTempSync('profile_harness_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final creates = <Map<String, dynamic>>[], turns = <Map<String, dynamic>>[];
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      if (req.uri.path == '/v1/sessions') {
        creates.add(jsonDecode(raw) as Map<String, dynamic>);
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          '{"ok":true,"session":{"session_id":"oxs_0000000000000001"}}',
        );
      } else if (req.uri.path == '/v1/sessions/oxs_0000000000000001/turns') {
        turns.add(jsonDecode(raw) as Map<String, dynamic>);
        req.response.headers.contentType = ContentType(
          'application',
          'x-ndjson',
          charset: 'utf-8',
        );
        req.response.writeln('{"type":"text","text":"已整理"}');
        req.response.writeln('{"type":"done","text":"已整理"}');
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
    final app = OxAppProviders(harnessService: OxHarnessService.withRoot(dir));
    addTearDown(app.dispose);
    final lib = OxPromptProfiles.fromJson({
      'enabled': true,
      'profiles': [
        {
          'id': 'bound',
          'name': '装帧',
          'version': 4,
          'blocks': [
            {
              'key': 'system',
              'content': '优先校对馆藏编号。',
              'position': 'before_system',
            },
            {
              'key': 'examples',
              'content': '保留纸本藏书印。',
              'role': 'assistant',
              'position': 'before_user',
            },
            {'key': 'user', 'enabled': true},
          ],
        },
      ],
      'rules': [
        {
          'profile_id': 'bound',
          'provider': 'generic',
          'model_pattern': 'catalog-*',
          'source': 'chat',
        },
      ],
    });
    final owner = OxAgentSummary(
      id: 'a',
      name: '藏书员',
      harness: 'generic',
      harnessEndpoint: 'http://127.0.0.1:${server.port}',
      harnessAuthType: 'none',
      harnessModel: 'catalog-bound',
      systemPrompt: '记录版次。',
      promptProfiles: lib,
    );
    app.upsertAgent(owner);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('藏书', agentId: 'a');
    final finished = Completer<void>();
    chat.addListener(() {
      if (!finished.isCompleted &&
          chat.messages.lastOrNull?.text == '已整理' &&
          chat.messages.last.deliveryState == 'sent') {
        finished.complete();
      }
    });
    expect(await chat.sendMessageWithActiveConfig('核对首版'), isTrue);
    await finished.future.timeout(const Duration(seconds: 5));
    expect(creates, hasLength(1));
    final system = creates.single['system'] as String;
    expect(system, contains('保留纸本藏书印。'));
    expect(system, contains('记录版次。'));
    expect(system.indexOf('优先校对馆藏编号。'), lessThan(system.indexOf('记录版次。')));
    expect(system, isNot(contains('核对首版')));
    expect(turns, hasLength(1));
    expect(turns.single['text'], contains('核对首版'));
    expect(app.previewSystemPrompt(owner).notes.join(), contains('随宿主系统上下文发送'));
    final reply = chat.messages.last;
    expect(reply.hasPromptProfileDetails, isTrue);
    final receipt = reply.firstPromptProfile!;
    expect(receipt.hostContext, isTrue);
    expect(receipt.profile, (
      id: 'bound',
      name: '装帧',
      version: 4,
      source: 'exact',
    ));
    expect(receipt.enabledBlocks, ['system', 'examples']);
    expect(receipt.placements, [
      (key: 'system', role: 'system', position: 'before_system'),
      (key: 'examples', role: 'system', position: 'before_user'),
    ]);
    expect(jsonEncode(receipt.toJson()), isNot(contains('保留纸本藏书印')));
    expect(turns.single, isNot(contains('prompt_profile')));
  });
  test('从磁盘恢复的旧式配置按真实模型与 xhigh 匹配，进入普通聊天', () async {
    const profile = {
      'format_version': 1,
      'id': 'index',
      'name': '索引',
      'version': 3,
      'blocks': [
        {
          'key': 'persona',
          'content': '按实际版本编号整理。',
          'enabled': true,
          'token_budget': 40,
        },
      ],
      'params': {'temperature': '0.15'},
      'memory_binding': '',
      'tool_binding': '',
      'guard_binding': '',
      'injection_position': 'after_system',
      'plugins': [],
    };
    final owner = <String, dynamic>{
      'id': 'owner',
      'name': '目录员',
      'providerId': 'local',
      'systemPrompt': '保留作者名。',
      'promptProfiles': {
        'format_version': 1,
        'enabled': true,
        'profiles': [profile],
        'rules': [
          {
            'profile_id': 'index',
            'provider': 'local',
            'model_pattern': 'catalog-*',
            'reasoning_level': 'xhigh',
            'source': 'chat',
            'priority': 5,
            'provider_default': false,
          },
        ],
      },
    };
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, dynamic>>[];
    server.listen((req) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>,
      );
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      req.response.write(
        'data: {"choices":[{"delta":{"content":"已录"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      );
      await req.response.close();
    });
    final provider = OxProviderConfig(
      id: 'local',
      name: '本机目录',
      endpoint: 'http://127.0.0.1:${server.port}/v1',
      models: const ['catalog-1'],
      selectedModel: 'catalog-1',
      reasoningEffort: 'xhigh',
      temperature: 0.63,
    );
    final dir = Directory.systemTemp.createTempSync('profile_first_chat_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final state = File('${dir.path}/state.json');
    state.writeAsStringSync(
      jsonEncode({
        'agents': [owner],
        'providers': [provider.toJson()],
        'activeProviderId': 'local',
        'agentId': 'owner',
      }),
    );
    final providers =
        OxAppProviders(persistence: OxPersistenceService(filePath: state.path))
          ..restoreFromDisk()
          ..ensureBuiltinTools();
    addTearDown(providers.dispose);
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('编目', agentId: 'owner');
    Future<void> send(String message) async {
      final done = Completer<void>();
      final previous = chat.messages.length;
      void completed() {
        if (!done.isCompleted &&
            chat.messages.length > previous &&
            chat.messages.lastOrNull?.text == '已录' &&
            chat.messages.last.deliveryState == 'sent') {
          done.complete();
        }
      }

      chat.addListener(completed);
      try {
        expect(await chat.sendMessageWithActiveConfig(message), isTrue);
        await done.future.timeout(const Duration(seconds: 5));
      } finally {
        chat.removeListener(completed);
      }
    }

    await send('整理这本书。');
    final wire = requests.single;
    final messages = wire['messages'] as List;
    expect(
      messages.map((m) => m['content']).join('\n'),
      contains('按实际版本编号整理。'),
    );
    expect(messages.map((m) => m['content']).join('\n'), contains('保留作者名。'));
    expect(wire['temperature'], 0.63);
    expect(wire['reasoning_effort'], 'xhigh');
    expect(messages.first['content'], contains('ox-tools.md'));
    expect(jsonEncode(wire['tools']), contains('desk_list'));
    final agent = providers.resolveAgent('owner');
    final preview = providers.buildAgentOxMdContext(
      agent,
      includeWorkspaceCounts: true,
    );
    providers.homeAppsStore.add(
      OxHomeApp.create(type: OxHomeAppType.note, title: '待校对'),
    );
    expect(
      providers.buildAgentOxMdContext(agent, includeWorkspaceCounts: true),
      isNot(preview),
    );
    await send('核对装帧。');
    expect(requests, hasLength(2));
    final next = requests.last;
    final nextMessages = next['messages'] as List;
    expect(nextMessages.take(messages.length), messages);
    expect(next['tools'], wire['tools']);
    expect(
      providers.resolveAgent('owner').toJson()['promptProfiles'],
      isNotNull,
    );
  });
}
