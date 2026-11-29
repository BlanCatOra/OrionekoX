import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  final archive = Platform.environment['OX_BGE_TEST_ZIP'];
  test(
    '模型工具按发起 Agent 查询，语义候选需要独立得分与领先幅度',
    () async {
      final root = Directory.systemTemp.createTempSync('bge-tool-');
      addTearDown(() => root.deleteSync(recursive: true));
      final app = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${root.path}/state.json'),
      );
      addTearDown(app.dispose);
      app.ensureBuiltinTools();
      final model = OxBgePackage(
        '${File(app.memoryStore.markdownPath!).parent.path}/recall',
      );
      await model.install(archivePath: archive!);
      app.setEmbeddingModel(OxBgePackage.model);
      final report = <String, Object>{};
      var call = 0;
      for (final name in ['development', 'heldout']) {
        final bytes = File('test/fixtures/memory/bge_tool_$name.json')
            .readAsBytesSync();
        final suite = jsonDecode(utf8.decode(bytes)) as Map;
        for (final row in suite['records']) {
          final note = OxMemoryRecord(
            id: row['id'],
            agentId: name,
            layer: OxMemoryLayer.l2,
            content: row['content'],
            sourceSession: 'sample',
          );
          app.memoryStore.upsert(note);
        }
        app.memoryStore.upsert(
          const OxMemoryRecord(
            id: 'foreign',
            agentId: 'outside',
            layer: OxMemoryLayer.l2,
            content: '跨库查询哨兵',
            sourceSession: 'sample',
          ),
        );
        final counts = <String, Map<String, int>>{};
        final records = <Map>[];
        for (final q in suite['queries']) {
          final text = q['query'] as String, relevant = q['relevant'] as List;
          final response = await app.toolExecutor.execute(
            callId: 'query-${++call}',
            toolName: 'memory_search',
            arguments: {'query': text, 'limit': 6},
            confirmed: true,
            context: (agentId: name, sessionId: 'local'),
          );
          expect(response.ok, isTrue, reason: response.error);
          final hits = response.output.startsWith('[')
              ? jsonDecode(response.output) as List
              : [];
          for (final hit in hits) {
            expect(hit['id'], isNot('foreign'));
          }
          final stats = counts.putIfAbsent(
            q['kind'],
            () => {'queries': 0, 'correct': 0, 'falseHit': 0, 'empty': 0},
          );
          stats['queries'] = stats['queries']! + 1;
          final correct = hits.any((h) => relevant.contains(h['id']));
          final key = hits.isEmpty
              ? 'empty'
              : correct
              ? 'correct'
              : 'falseHit';
          stats[key] = stats[key]! + 1;
          records.add({...q, 'hits': hits});
        }
        expect(counts['exact']!['correct'], 12);
        expect(
          records
              .where((r) => r['kind'] == 'paraphrase')
              .any(
                (r) => (r['hits'] as List).any((h) => h['match'] == 'semantic'),
              ),
          isTrue,
        );
        report[name] = {
          'sha256': sha256.convert(bytes).toString(),
          'groups': counts,
          'records': records,
        };
      }
      final output = Platform.environment['OX_BGE_TOOL_OUT'];
      if (output != null) {
        File(
          output,
        ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
    skip: archive == null
        ? 'Set OX_BGE_TEST_ZIP to run the model tool evaluation.'
        : false,
  );
  void chatToolTest(String label, String? path, {bool custom = false}) => test(
    '$label 普通聊天在模型调用记忆工具后向已配置的服务返回匹配原文',
    () async {
      final root = await Directory.systemTemp.createTemp('ox-bge-chat-');
      addTearDown(() => root.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Map>[];
      const question = '调糖霜前糖粉需要怎么处理？';
      const note = '制作糖霜先把细糖粉过筛两遍。';
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        requests.add(body);
        final called = (body['messages'] as List).last['role'] == 'tool';
        final delta = called
            ? {'content': '已读原文'}
            : {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'search-note',
                    'type': 'function',
                    'function': {
                      'name': 'memory_search',
                      'arguments': jsonEncode({'query': question}),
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
              {'delta': delta, 'finish_reason': called ? 'stop' : 'tool_calls'},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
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
          id: 'local',
          name: '本机测试',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: ['reader'],
          selectedModel: 'reader',
        ),
      );
      app.upsertAgent(
        const OxAgentSummary(id: 'kitchen', name: '厨房', providerId: 'local'),
      );
      final data = OxBgePackage(
        '${File(app.memoryStore.markdownPath!).parent.path}/recall',
      );
      if (custom) {
        final model = await data.installCustomArchive(path!);
        expect(data.installed, isFalse);
        app.setEmbeddingModel(model.id);
      } else {
        await data.install(archivePath: path!);
        app.setEmbeddingModel(OxBgePackage.model);
      }
      app.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'sift',
          agentId: 'kitchen',
          layer: OxMemoryLayer.l2,
          content: note,
        ),
      );
      app.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'cup',
          agentId: 'kitchen',
          layer: OxMemoryLayer.l2,
          content: '白瓷茶杯放在玻璃柜左侧。',
        ),
      );
      app.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'outside',
          agentId: 'other',
          layer: OxMemoryLayer.l2,
          content: '另外的 Agent 使用黄色筛子。',
        ),
      );
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      chat.createSession('核对用量', agentId: 'kitchen');
      final finished = Completer<void>();
      void check() {
        final answer = chat.messages.lastOrNull;
        if (!finished.isCompleted &&
            answer != null &&
            !answer.isUser &&
            answer.deliveryState == 'sent') {
          finished.complete();
        }
      }

      chat.addListener(check);
      try {
        expect(await chat.sendMessageWithActiveConfig(question), isTrue);
        check();
        await finished.future.timeout(const Duration(seconds: 10));
      } finally {
        chat.removeListener(check);
      }
      expect(requests, hasLength(2));
      expect(jsonEncode(requests.first), isNot(contains(note)));
      final tool = (requests.last['messages'] as List).last as Map;
      expect(tool['tool_call_id'], 'search-note');
      final hit = (jsonDecode(tool['content']) as List).single;
      expect(hit['id'], 'sift');
      expect(hit['match'], 'semantic');
      expect(hit['snippet'], note);
      expect(
        hit['cosine_similarity'],
        greaterThanOrEqualTo(OxBgePackage.toolMinSimilarity),
      );
      expect(jsonEncode(requests), isNot(contains('黄色筛子')));
      expect(chat.messages.last.text, '已读原文');
    },
    skip: path == null ? '请提供对应的 BGE 模型 ZIP。' : false,
  );
  chatToolTest('官方模型', archive);
  chatToolTest(
    '自定义模型',
    Platform.environment['OX_CUSTOM_BGE_TEST_ZIP'],
    custom: true,
  );
}
