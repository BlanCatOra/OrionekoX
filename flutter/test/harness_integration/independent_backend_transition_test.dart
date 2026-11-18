import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'independent_contract_test.dart' as contract;

void main() {
  late Directory dir;
  late HttpServer server;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  late contract.ControlledHarness harness;
  var returnError = false;
  var requests = 0;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('backend_transition_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    returnError = false;
    requests = 0;
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      if (returnError) {
        request.response.statusCode = 500;
      } else {
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"answer"}}]}\n\ndata: [DONE]\n\n',
        );
      }
      await request.response.close();
    });
    harness = contract.ControlledHarness();
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      harnessService: harness,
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
        id: 'api',
        name: 'API',
        providerId: 'p',
        model: 'test',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'h',
        name: 'Harness',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:9000',
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    runtime.updateActiveSessionBinding(agentId: 'api');
  });
  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });
  test(
    'successful API chat releases ownership before switching to Harness',
    () async {
      expect(await runtime.sendMessageWithActiveConfig('api first'), isTrue);
      expect(requests, 1);
      expect(runtime.phase, OxStreamPhase.idle);
      runtime.updateActiveSessionBinding(agentId: 'h');
      final accepted = await runtime.sendMessageWithActiveConfig(
        'harness next',
      );
      await Future<void>.delayed(Duration.zero);
      expect(accepted, isTrue);
    },
  );
  test(
    'failed API chat releases ownership before switching to Harness',
    () async {
      returnError = true;
      await runtime.sendMessageWithActiveConfig('api failure');
      expect(requests, 1);
      expect(runtime.messages.last.deliveryState, 'failed');
      runtime.updateActiveSessionBinding(agentId: 'h');
      final accepted = await runtime.sendMessageWithActiveConfig(
        'harness next',
      );
      await Future<void>.delayed(Duration.zero);
      expect(accepted, isTrue);
    },
  );
  test('switching to API keeps the running compact mutual exclusion', () async {
    runtime.updateActiveSessionBinding(agentId: 'h');
    harness.compactGate = Completer<void>();
    final compact = runtime.runHarnessCompact();
    await Future<void>.delayed(Duration.zero);
    runtime.updateActiveSessionBinding(agentId: 'api');
    final accepted = await runtime.sendMessageWithActiveConfig(
      'during compact',
    );
    harness.compactGate!.complete();
    await compact;
    expect(accepted, isFalse);
    expect(requests, 0);
  });
}
