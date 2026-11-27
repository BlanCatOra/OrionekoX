import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('API 聊天把所选索引的召回结果送回发起工具调用的模型', () async {
    final root = await Directory.systemTemp.createTemp('model_memory_');
    final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => root.delete(recursive: true));
    addTearDown(() => api.close(force: true));
    var query = 'metro';
    var readPages = false;
    final requests = <Map>[];
    api.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      requests.add(body);
      final prompt = (body['messages'] as List).last as Map;
      Map<String, dynamic>? arguments;
      if (prompt['role'] != 'tool') {
        arguments = {'query': query};
      } else if (readPages) {
        final result = jsonDecode(prompt['content'] as String);
        if (result is List) {
          final hit = result.first as Map;
          arguments = {'record_id': hit['id'], 'layer': hit['layer']};
        } else if (result is Map && result['next_cursor'] != null) {
          arguments = {
            'record_id': result['id'],
            'layer': result['layer'],
            'cursor': result['next_cursor'],
          };
        }
      }
      final delta = arguments == null
          ? <String, Object>{'content': '已收到检索结果 ${requests.length}'}
          : <String, Object>{
              'tool_calls': [
                {
                  'id': 'read-${requests.length}',
                  'type': 'function',
                  'index': 0,
                  'function': {
                    'name': 'memory_search',
                    'arguments': jsonEncode(arguments),
                  },
                },
              ],
            };
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: ${jsonEncode({
          'choices': [
            {'delta': delta},
          ],
        })}\n\n',
      );
      final usage = {
        'choices': [],
        'usage': {
          'prompt_tokens': prompt['role'] == 'tool' ? 60 : 20,
          'completion_tokens': prompt['role'] == 'tool' ? 6 : 5,
        },
      };
      for (var i = 0; i < 2; i++) {
        request.response.write('data: ${jsonEncode(usage)}\n\n');
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${root.path}/state.json'),
    );
    addTearDown(app.dispose);
    app.ensureBuiltinTools();
    app.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    app.upsertProvider(
      OxProviderConfig(
        id: 'library',
        name: '样本书库',
        endpoint: 'http://127.0.0.1:${api.port}/v1',
        models: ['reader'],
        selectedModel: 'reader',
      ),
    );
    app.upsertAgent(
      const OxAgentSummary(id: 'rail', name: '铁路', providerId: 'library'),
    );
    for (final (i, text) in [
      'train station',
      'train rail commute',
      'station metro',
      'rail metro',
      'passenger track',
      'station track passenger',
      'passenger commute',
      'orchid petal',
    ].indexed) {
      app.memoryStore.upsert(
        OxMemoryRecord(
          id: 'n$i',
          agentId: 'rail',
          layer: OxMemoryLayer.l2,
          content: text,
        ),
      );
    }
    app.memoryStore.upsert(
      const OxMemoryRecord(
        id: 'n2',
        agentId: 'orchard',
        layer: OxMemoryLayer.l2,
        content: 'metro orchard private',
      ),
    );
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    Future<Map<String, Map>> turn(String name, {int toolRounds = 1}) async {
      chat.createSession(name, agentId: 'rail');
      final count = requests.length;
      final done = Completer<void>();
      void check() {
        final answer = chat.messages.lastOrNull;
        if (!done.isCompleted &&
            answer != null &&
            !answer.isUser &&
            answer.deliveryState == 'sent') {
          done.complete();
        }
      }

      chat.addListener(check);
      try {
        expect(await chat.sendMessageWithActiveConfig('查找地铁相关记忆'), isTrue);
        check();
        await done.future.timeout(const Duration(seconds: 5));
      } finally {
        chat.removeListener(check);
      }
      expect(requests.length, count + toolRounds + 1);
      final declarations = (requests[count]['tools'] as List).map(
        (t) => t['function']['name'],
      );
      expect(declarations, contains('memory_search'));
      final tool = (requests[count + 1]['messages'] as List).last as Map;
      expect(tool['role'], 'tool');
      expect(tool['tool_call_id'], 'read-${count + 1}');
      expect(chat.messages.last.text, '已收到检索结果 ${requests.length}');
      expect(chat.messages.last.toolChain.length, toolRounds);
      expect(chat.messages.last.toolChain.every((step) => step.success), isTrue);
      expect(chat.messages.last.inputTokens, 20 + 60 * toolRounds);
      expect(chat.messages.last.outputTokens, 5 + 6 * toolRounds);
      expect(tool['content'], isNot(contains('orchard private')));
      final rows = jsonDecode(tool['content'] as String) as List;
      return {for (final row in rows.cast<Map>()) row['id'] as String: row};
    }

    final semantic = await turn('本地语义');
    expect(semantic['n2']?['snippet'], 'station [metro]');
    expect(semantic['n2']?['match'], 'full_text');
    expect(semantic['n4']?['snippet'], 'passenger track');
    expect(semantic['n4']?['match'], 'semantic');
    expect(semantic['n4']?['cosine_similarity'], closeTo(0.577350269, 1e-6));
    app.setEmbeddingModel(oxFullTextModel);
    final lexical = await turn('全文检索');
    expect(lexical['n2']?['snippet'], 'station [metro]');
    expect(lexical.containsKey('n4'), isFalse);

    const core = OxMemoryRecord(
      id: 'core-rail',
      agentId: 'rail',
      layer: OxMemoryLayer.l3,
      content: 'Use a distinct planning notebook.',
    );
    final store = app.memoryStore;
    store.upsert(core);
    final metro = store.recordsOf('rail').singleWhere((r) => r.id == 'n2');
    var at = requests.length;
    await turn('暂停前核对常驻记忆');
    expect(jsonEncode(requests[at]['messages']), contains(core.content));
    final pausedCore = store.setRecallPaused(core, paused: true);
    final pausedMetro = store.setRecallPaused(metro, paused: true);
    at = requests.length;
    final paused = await turn('暂停后核对请求与检索');
    expect(jsonEncode(requests[at]['messages']), isNot(contains(core.content)));
    expect(paused.keys, contains('n3'));
    expect(paused.keys, isNot(contains('n2')));
    final page = await app.toolExecutor.execute(
      callId: 'paused-page',
      toolName: 'memory_search',
      arguments: const {'record_id': 'n2', 'layer': 'l2'},
      context: const (agentId: 'rail', sessionId: 'page-check'),
    );
    expect(page.ok, isFalse);
    final recent = await app.toolExecutor.execute(
      callId: 'paused-recent',
      toolName: 'memory_search',
      arguments: const {'limit': 50},
      context: const (agentId: 'rail', sessionId: 'recent-check'),
    );
    expect(recent.ok, isTrue);
    expect(recent.output, isNot(contains('station metro')));
    expect(recent.output, isNot(contains(core.content)));
    store.setRecallPaused(pausedCore, paused: false);
    store.setRecallPaused(pausedMetro, paused: false);
    at = requests.length;
    final resumed = await turn('恢复召回后核对请求');
    expect(jsonEncode(requests[at]['messages']), contains(core.content));
    expect(resumed.keys, contains('n2'));

    query = 'route42';
    for (final (id, content) in [
      ('full', "route42 ${'z' * 2400}"),
      ('part', "开头标志${'İ🌙' * 1000}MyRoute42V2${'p' * 1000}末尾标志"),
    ]) {
      app.memoryStore.upsert(OxMemoryRecord(
        id: id, agentId: 'rail', layer: OxMemoryLayer.l2, content: content,
      ));
    }
    final mixed = await turn('检索长记录中的标识符');
    expect(mixed.keys.toList(), ['full', 'part']);
    expect(mixed['full']?['snippet'], contains('route42'));
    expect((mixed['full']?['snippet'] as String).length, lessThan(320));
    final excerpt = mixed['part']!['content'] as String;
    expect(mixed['part']!['match'], 'substring');
    expect(excerpt, contains('MyRoute42V2'));
    expect(excerpt.length, lessThan(240));
    expect(excerpt, isNot(contains('标志')));
    expect(utf8.decode(utf8.encode(excerpt)), excerpt);

    final source = "行车细则 northbound\r\n${'山' * 4090}🍵\r\n末页原文";
    app.memoryStore.upsert(OxMemoryRecord(
      id: 'rules', agentId: 'rail', layer: OxMemoryLayer.l2, content: source,
    ));
    readPages = true;
    query = 'northbound';
    final begin = requests.length;
    await turn('分页核对原文', toolRounds: 3);
    final tools = requests[begin]['tools'] as List;
    final schema = tools.singleWhere((e) => e['function']['name'] == 'memory_search')['function']['parameters'];
    expect(schema['properties'].keys, containsAll(['record_id', 'layer', 'cursor']));
    final pages = [
      for (final request in requests.skip(begin + 2))
        jsonDecode((request['messages'] as List).last['content'] as String),
    ];
    expect(pages.first['next_cursor'], isA<String>());
    expect(pages.last.containsKey('next_cursor'), isFalse);
    expect(pages.map((part) => part['content']).join(), source);
  });
}
