import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _model = 'fixture-shared-model';
const _agentId = 'fixture-routing-agent';

Future<OxProviderConfig> _openProvider(
  String id,
  List<Map<String, Object?>> requests,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() async => server.close(force: true));
  server.listen((request) async {
    final encoded = await utf8.decoder.bind(request).join();
    requests.add({
      'method': request.method,
      'path': request.uri.path,
      'payload': jsonDecode(encoded),
    });
    final response = request.response;
    response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    response.write(
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {'content': 'fixture reply from $id'},
          },
        ],
      })}\n\ndata: [DONE]\n\n',
    );
    await response.close();
  });
  return OxProviderConfig(
    id: id,
    name: 'Fixture $id',
    endpoint: 'http://127.0.0.1:${server.port}/v1',
    models: const [_model],
    selectedModel: _model,
    protocol: 'openai',
    authType: 'none',
    supportsTools: false,
    supportsVision: false,
    isCustom: true,
  );
}

void main() {
  test('删除指定服务后保留会话，重新选择前不向默认服务发送历史', () async {
    final root = Directory.systemTemp.createTempSync('ox-routing-');
    addTearDown(() => root.deleteSync(recursive: true));
    final firstRequests = <Map<String, Object?>>[];
    final secondRequests = <Map<String, Object?>>[];
    final first = await _openProvider('fixture-provider-a', firstRequests);
    final second = await _openProvider('fixture-provider-b', secondRequests);
    final persistence = OxPersistenceService(
      filePath: '${root.path}/state.json',
    );
    final providers = OxAppProviders(persistence: persistence)
      ..upsertProvider(first)
      ..upsertProvider(second)
      ..setActiveProvider(second.id)
      ..upsertAgent(
        OxAgentSummary(
          id: _agentId,
          name: 'Routing fixture',
          providerId: first.id,
          model: _model,
        ),
      );
    addTearDown(providers.dispose);
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: persistence,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    addTearDown(runtime.dispose);
    final session = runtime.createSession('Routing fixture', agentId: _agentId);

    expect(
      await runtime.sendMessageWithActiveConfig('fixture initial content'),
      isTrue,
    );
    expect(
      runtime.messagesOf(session.id).last.text,
      'fixture reply from fixture-provider-a',
    );
    expect(firstRequests, hasLength(1));
    expect(secondRequests, isEmpty);

    expect(providers.providerRemovalMessage(first), contains('Routing fixture'));
    providers.removeProvider(first.id);
    expect(await runtime.sendMessageWithActiveConfig('still private'), isFalse);
    expect(secondRequests, isEmpty);
    expect(runtime.messagesOf(session.id), hasLength(2));
    expect(providers.activeAgentById(_agentId)?.providerId, first.id);
    providers.upsertAgent(providers.activeAgentById(_agentId)!.copyWith(
      providerId: second.id,
    ));
    expect(
      await runtime.sendMessageWithActiveConfig('fixture follow-up content'),
      isTrue,
    );
    expect(runtime.activeSessionId, session.id);
    expect(
      runtime.messagesOf(session.id).last.text,
      'fixture reply from fixture-provider-b',
    );
    expect(firstRequests, hasLength(1));
    final transferred = secondRequests.single;
    expect(transferred['method'], 'POST');
    expect(transferred['path'], '/v1/chat/completions');
    final payload = transferred['payload'] as Map<String, Object?>;
    final textByRole = jsonEncode(payload['messages']);
    expect(payload['model'], _model);
    expect(textByRole, contains('fixture initial content'));
    expect(textByRole, contains('fixture reply from fixture-provider-a'));
    expect(textByRole, contains('fixture follow-up content'));
  });
}
