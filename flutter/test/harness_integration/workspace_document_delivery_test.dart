import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _owner = 'document-reader';
const _marker = 'OXR-DOC-FAKE-51427';
const _timeout = Duration(seconds: 10);

class _LoopbackOverrides extends HttpOverrides {}

Map<String, Object> _toolCall(
  int index,
  String id,
  String name,
  Map<String, Object> args,
) => {
  'index': index,
  'id': id,
  'type': 'function',
  'function': {'name': name, 'arguments': jsonEncode(args)},
};

Future<void> _respond(
  HttpResponse response,
  List<Map<String, Object>>? calls, {
  required bool responses,
  required int round,
}) async {
  response.headers.contentType = ContentType(
    'text',
    'event-stream',
    charset: 'utf-8',
  );
  if (responses) {
    final items = [
      for (final call in calls ?? const <Map<String, Object>>[])
        {
          'type': 'function_call',
          'id': 'fc_${call['id']}',
          'call_id': call['id'],
          'status': 'completed',
          ...(call['function'] as Map<String, String>),
        },
    ];
    final snapshot = {
      'id': 'resp_workspace_$round',
      'object': 'response',
      'model': 'gpt-5.4',
      'previous_response_id': round == 1 ? null : 'resp_workspace_${round - 1}',
      'store': true,
    };
    void event(String type, Map<String, Object?> data) {
      response.write(
        'event: $type\ndata: ${jsonEncode({'type': type, ...data})}\n\n',
      );
    }

    event('response.created', {
      'response': {...snapshot, 'status': 'in_progress', 'output': []},
    });
    for (final (index, item) in items.indexed) {
      event('response.output_item.done', {'output_index': index, 'item': item});
    }
    if (calls == null) event('response.output_text.delta', {'delta': '已结束。'});
    event('response.completed', {
      'response': {...snapshot, 'status': 'completed', 'output': items},
    });
  } else {
    response.write(
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': calls == null ? {'content': '已结束。'} : {'tool_calls': calls},
            'finish_reason': calls == null ? 'stop' : 'tool_calls',
          },
        ],
      })}\n\ndata: [DONE]\n\n',
    );
  }
  await response.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final scenario in [
    'keep',
    'remove',
    'revoke',
    'replay',
    'responses-keep',
    'responses-remove',
    'responses-replay',
  ]) {
    test('工作区结果在聊天回传前复核来源与授权（$scenario）', () async {
      final responses = scenario.startsWith('responses-');
      final model = responses ? 'gpt-5.4' : 'catalogue';
      final holdingTool = responses ? 'workspace_list' : 'desk_list';
      final root = await Directory.systemTemp.createTemp('ox-doc-delivery-');
      addTearDown(() => root.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final app = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: '${root.path}/state.json',
          vaultClient: SyntheticKeyedVault(),
        ),
      )..ensureBuiltinTools();
      addTearDown(() async {
        try {
          // 等待移除文件后排入队列的索引清理，再释放测试目录。
          await app.workspaceDocumentIndex!.search(const [], _marker);
          await app.flushPersistence(throwOnError: true);
        } finally {
          app.dispose();
        }
      });
      app.upsertProvider(
        OxProviderConfig(
          id: 'catalogue-api',
          name: '目录 API',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          authType: 'none',
          protocol: responses ? 'openai-responses' : 'openai',
          responsesToolSearch: responses,
          models: [model],
          selectedModel: model,
        ),
      );
      app.upsertAgent(
        const OxAgentSummary(
          id: _owner,
          name: '阅读者',
          providerId: 'catalogue-api',
        ),
      );
      app.toolRegistry.setPolicy(holdingTool, OxToolPolicy.ask);
      final body = utf8.encode('原件独有正文 $_marker');
      final archive = Archive()..add(ArchiveFile.bytes('leaf.txt', body));
      final input = File('${root.path}/packet.zip');
      await input.writeAsBytes(ZipEncoder().encodeBytes(archive));
      final file = await app.importWorkspaceOriginal(
        path: input.path,
        name: 'packet.zip',
        ownerId: _owner,
      );
      final useSearch = scenario == 'revoke';
      final toolName = useSearch ? 'workspace_search' : 'workspace_read';
      final read = _toolCall(0, 'call_document', toolName, {
        'scope': 'agent',
        if (useSearch) 'query': '原件独有正文' else 'path': file.path,
      });
      final replay = scenario.endsWith('replay');
      final approval = _toolCall(replay ? 0 : 1, 'call_hold', holdingTool, {});
      final requests = <String>[];
      server.listen((request) async {
        requests.add(await utf8.decoder.bind(request).join());
        final calls = switch (requests.length) {
          1 => [read, if (!replay) approval],
          2 when replay => [approval],
          _ => null,
        };
        await _respond(
          request.response,
          calls,
          responses: responses,
          round: requests.length,
        );
      });

      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      )..createSession('工作区回传', agentId: _owner);
      addTearDown(chat.dispose);
      await HttpOverrides.runWithHttpOverrides(() async {
        expect(await chat.sendMessageWithActiveConfig('请检查工作区文档。'), isTrue);
        final reply = chat.messages.last;
        expect(reply.approvalStatus, OxApprovalStatus.pending);
        expect(
          reply.toolChain.first.resolvedOutcome,
          OxToolCallOutcome.success,
        );
        expect(requests, hasLength(replay ? 2 : 1));
        expect(requests.first, isNot(contains(_marker)));
        if (replay) expect(requests.last, contains(_marker));
        if (responses)
          expect(requests.first, contains(r'"type":"tool_search"'));
        final sentBeforeApproval = requests.length;
        if (scenario.endsWith('remove') || replay)
          await app.removeWorkspaceFile(file);
        if (scenario == 'revoke') {
          app.toolRegistry.setPolicy(toolName, OxToolPolicy.deny);
        }
        final done = Completer<void>();
        void observe() {
          if (reply.deliveryState != 'streaming' && !done.isCompleted) {
            done.complete();
          }
        }

        chat.addListener(observe);
        try {
          chat.resolveApproval(reply.id, OxApprovalStatus.approved);
          await done.future.timeout(_timeout);
        } finally {
          chat.removeListener(observe);
        }
        if (scenario.endsWith('keep')) {
          expect(requests, hasLength(sentBeforeApproval + 1));
          expect(requests.last, contains(_marker));
          expect(reply.deliveryState, 'sent');
          if (responses) {
            expect(
              (jsonDecode(requests.last) as Map)['previous_response_id'],
              'resp_workspace_1',
            );
          }
        } else {
          final laterRequests = requests.skip(sentBeforeApproval).toList();
          expect(
            laterRequests.any((request) => request.contains(_marker)),
            isFalse,
            reason: '出站请求携带失效原件的正文',
          );
          if (responses) expect(laterRequests, isEmpty);
          if (laterRequests.isEmpty) {
            expect(reply.deliveryState, 'failed');
          } else {
            final request = jsonDecode(laterRequests.single) as Map;
            final messages = (request['messages'] as List).cast<Map>();
            final receipt = messages.singleWhere(
              (message) => message['tool_call_id'] == 'call_document',
            );
            expect(
              receipt['content'],
              isA<String>().having((text) => text.trim(), '失效回执', isNotEmpty),
            );
          }
        }
      }, _LoopbackOverrides()).timeout(_timeout);
    });
  }
}
