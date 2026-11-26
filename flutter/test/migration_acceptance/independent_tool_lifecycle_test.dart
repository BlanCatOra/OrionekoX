import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  for (final scenario in [
    'multiple rounds',
    'cancel during tool',
    'approval resume',
    'invalid arguments',
  ]) {
    test('chat tool lifecycle: $scenario', () async {
      final dir = await Directory.systemTemp.createTemp('tool_lifecycle_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      var invocations = 0;
      final started = Completer<void>();
      final release = Completer<void>();
      server.listen((request) async {
        requests++;
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        final toolRound =
            requests == 1 || (scenario == 'multiple rounds' && requests == 2);
        final delta = toolRound
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'call-$requests',
                    'type': 'function',
                    'function': {
                      'name': 'lookup',
                      'arguments': scenario == 'invalid arguments'
                          ? '{bad'
                          : '{"query":"hello"}',
                    },
                  },
                ],
              }
            : {'content': 'completed'};
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          })}\n\n',
        );
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      providers.upsertProvider(
        OxProviderConfig(
          id: 'p',
          name: 'Test',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['test'],
          selectedModel: 'test',
        ),
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a',
          name: 'Agent',
          providerId: 'p',
          model: 'test',
        ),
      );
      providers.toolRegistry.upsert(
        OxToolSpec(
          name: 'lookup',
          description: 'Lookup',
          source: OxToolSource.builtin,
          policy: scenario == 'approval resume'
              ? OxToolPolicy.ask
              : OxToolPolicy.auto,
        ),
      );
      providers.toolExecutor.registerHandler('lookup', (args) async {
        invocations++;
        if (!started.isCompleted) started.complete();
        if (scenario == 'cancel during tool') await release.future;
        return 'found';
      });
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: 'a');
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        runtime.dispose();
        providers.dispose();
        await server.close(force: true);
        await dir.delete(recursive: true);
      });
      final sending = runtime.sendMessageWithActiveConfig('lookup');
      if (scenario == 'cancel during tool') {
        await started.future.timeout(const Duration(seconds: 5));
        runtime.stopStream();
        release.complete();
      }
      await sending;
      if (scenario == 'multiple rounds') {
        expect(invocations, 2, reason: 'both model tool rounds must execute');
        expect(requests, 3);
        expect(runtime.messages.last.text, 'completed');
      } else if (scenario == 'cancel during tool') {
        expect(
          requests,
          1,
          reason: 'stopped turn must not send a continuation',
        );
        expect(runtime.messages.last.deliveryState, 'interrupted');
      } else if (scenario == 'approval resume') {
        final reply = runtime.messages.last;
        runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(
          invocations,
          1,
          reason: 'approval must execute the pending tool',
        );
        expect(requests, 2);
      } else {
        expect(
          invocations,
          0,
          reason: 'malformed arguments must retain an error instead of executing with empty arguments',
        );
      }
    });
  }

  test('会话切换和审批期间的记忆工具保持原始 Agent 归属', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final initialRequest = Completer<void>();
    final releaseFirst = Completer<void>();
    final followUp = Completer<Map<String, dynamic>>();
    var requestCount = 0;
    server.listen((request) async {
      final index = ++requestCount;
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      if (index == 1) {
        initialRequest.complete();
        await releaseFirst.future;
      } else if (!followUp.isCompleted) {
        followUp.complete(body);
      }
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      final delta = index == 1
          ? {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'search-1',
                  'type': 'function',
                  'function': {
                    'name': 'memory_search',
                    'arguments': '{"query":"beacon","agentId":"a2"}',
                  },
                },
                {
                  'index': 1,
                  'id': 'remember-1',
                  'type': 'function',
                  'function': {
                    'name': 'memory_add',
                    'arguments': '{"content":"new note","agentId":"a2"}',
                  },
                },
              ],
            }
          : {'content': 'completed'};
      request.response.write(
        'data: ${jsonEncode({
          'choices': [
            {'delta': delta},
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    final providers = OxAppProviders()..ensureBuiltinTools();
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local-test',
        name: 'Test',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['test-model'],
        selectedModel: 'test-model',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'a1',
        name: 'First agent',
        providerId: 'local-test',
        model: 'test-model',
      ),
    );
    providers.upsertAgent(const OxAgentSummary(id: 'a2', name: 'Second agent'));
    providers.toolRegistry.setPolicy('memory_add', OxToolPolicy.ask);
    providers.memoryStore.upsert(
      const OxMemoryRecord(
        id: 'shared',
        layer: OxMemoryLayer.l2,
        content: 'beacon orchard',
        agentId: 'a1',
      ),
    );
    providers.memoryStore.upsert(
      const OxMemoryRecord(
        id: 'shared',
        layer: OxMemoryLayer.l2,
        content: 'beacon mountain',
        agentId: 'a2',
      ),
    );
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: 'a1');
    final originSession = runtime.activeSessionId;
    addTearDown(() async {
      if (!releaseFirst.isCompleted) releaseFirst.complete();
      runtime.dispose();
      providers.dispose();
      await server.close(force: true);
    });
    const timeout = Duration(seconds: 5);
    final send = runtime.sendMessageWithActiveConfig('look up and remember');
    await initialRequest.future.timeout(timeout);
    runtime.createSession('Other conversation', agentId: 'a2');
    expect(providers.currentAgentId, 'a2');
    releaseFirst.complete();
    expect(await send.timeout(timeout), isTrue);
    final reply = runtime.messagesOf(originSession).last;
    expect(reply.approvalStatus, OxApprovalStatus.pending);
    expect(providers.memoryStore.recordsOf('a1'), hasLength(1));
    expect(providers.memoryStore.recordsOf('a2'), hasLength(1));

    final finished = Completer<void>();
    runtime.addListener(() {
      if (reply.text == 'completed' &&
          runtime.phase == OxStreamPhase.idle &&
          !finished.isCompleted) {
        finished.complete();
      }
    });
    runtime.switchSession(originSession);
    providers.setAgent('a2');
    runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
    final request = await followUp.future.timeout(timeout);
    await finished.future.timeout(timeout);
    final toolOutput = (request['messages'] as List)
        .where((message) => message['role'] == 'tool')
        .map((message) => message['content'])
        .join('\n');
    expect(toolOutput, contains('orchard'));
    expect(toolOutput, isNot(contains('mountain')));
    final added = providers.memoryStore.recordsOf('a1').last;
    expect(added.content, 'new note');
    expect(added.sourceSession, originSession);
    expect(
      providers.memoryStore.recordsOf('a2').single.content,
      'beacon mountain',
    );
  });
}
