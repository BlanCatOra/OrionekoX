import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'independent_contract_test.dart' as contract;

class FailingStorage extends OxPersistenceService {
  FailingStorage(String path) : super(filePath: path);
  bool fail = false;
  @override
  void saveSync(Map<String, dynamic> state) {
    if (fail) throw const FileSystemException('storage unavailable');
    super.saveSync(state);
  }
}

class CompletingStream extends OxChatStreamService {
  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required void Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    onDelta(sessionId, 'answer');
    onDone(sessionId);
  }
}

void main() {
  for (final backend in ['api', 'claude']) {
    test(
      '$backend releases ownership after a storage write fails before sending',
      () async {
        final dir = await Directory.systemTemp.createTemp('storage_failure_');
        final storage = FailingStorage('${dir.path}/state.json');
        final providers = OxAppProviders(
          persistence: storage,
          harnessService: contract.ControlledHarness(),
        );
        providers.upsertProvider(
          const OxProviderConfig(
            id: 'p',
            name: 'Test',
            endpoint: 'http://127.0.0.1:9000/v1',
            models: ['test'],
            selectedModel: 'test',
          ),
        );
        providers.upsertAgent(
          OxAgentSummary(
            id: 'a',
            name: 'Agent',
            providerId: 'p',
            model: 'test',
            harness: backend,
            harnessEndpoint: 'http://127.0.0.1:9000',
          ),
        );
        final runtime = OxChatRuntimeController(
          appProviders: providers,
          streamService: CompletingStream(),
          seedInitialDemo: false,
        );
        runtime.updateActiveSessionBinding(agentId: 'a');
        addTearDown(() async {
          storage.fail = false;
          runtime.dispose();
          providers.dispose();
          await dir.delete(recursive: true);
        });
        storage.fail = true;
        try {
          await runtime.sendMessageWithActiveConfig('first');
        } on FileSystemException {
          // 预期失败：存储不可写时发送必须抛出，不能静默成功。
        }
        storage.fail = false;
        final tokenAfterFailure = runtime.activeOperationToken;
        final retryAccepted = await runtime.sendMessageWithActiveConfig(
          'retry',
        );
        await Future<void>.delayed(Duration.zero);
        expect(tokenAfterFailure, isNull);
        expect(retryAccepted, isTrue);
      },
    );
  }
}
