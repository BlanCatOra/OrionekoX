import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class ControlledHarness extends OxHarnessService {
  List<Map<String, dynamic>> events = [];
  final Map<String, Map<String, dynamic>> contexts = {};
  Completer<void>? contextGate;
  Completer<void>? compactGate;
  int compacts = 0;
  @override
  OxHarnessTurnHandle turn({
    required OxHarnessConnectionConfig config,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    String system = '',
    String? systemTemplate,
    Map<String, OxHarnessAttachmentsForRow> attachments = const {},
  }) {
    final call = OxHarnessCall();
    final done = Completer<void>();
    scheduleMicrotask(() {
      for (final raw in events) {
        callbacks.onEvent?.call(OxHarnessEvent(raw));
        if (raw['type'] == 'tool_call') {
          callbacks.onToolCall?.call(raw['name'] as String, '{}');
        } else if (raw['type'] == 'tool_result') {
          callbacks.onToolResult?.call(
            raw['name'] as String,
            raw['content'] as String,
            false,
          );
        }
      }
      callbacks.onDone('answer', 'native');
      done.complete();
    });
    return OxHarnessTurnHandle(call, done.future);
  }

  @override
  Future<OxHarnessContextResult> context(
    OxHarnessConnectionConfig config,
    String owner,
  ) async {
    if (contextGate != null) await contextGate!.future;
    return OxHarnessContextResult(
      ok: true,
      message: '',
      context: contexts[owner] ?? {},
    );
  }

  @override
  Future<String> compact(OxHarnessConnectionConfig config, String owner) async {
    compacts++;
    if (compactGate != null) await compactGate!.future;
    return '原生压缩完成';
  }
}

void main() {
  late Directory dir;
  late ControlledHarness service;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('harness_contract_');
    service = ControlledHarness();
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      harnessService: service,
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
    runtime.updateActiveSessionBinding(agentId: 'h');
  });
  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    await dir.delete(recursive: true);
  });
  testWidgets('actual application agent detail exposes the connection entry', (
    tester,
  ) async {
    final router = OxRouter()..pushSubRoute(OxSubRouteId.agentDetail);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final count = find.text('Harness 连接').evaluate().length;
    await tester.pumpWidget(const SizedBox.shrink());
    expect(count, 1);
  });
  test('a new same-name tool call keeps its own identifier after an earlier result', () async {
    service.events = [
      {'type': 'tool_call', 'name': 'shell', 'id': 'one'},
      {'type': 'tool_result', 'name': 'shell', 'id': 'one', 'content': 'first'},
      {'type': 'tool_call', 'name': 'shell', 'id': 'two'},
      {
        'type': 'tool_result',
        'name': 'shell',
        'id': 'two',
        'content': 'second',
      },
    ];
    await runtime.sendMessageWithActiveConfig('tools');
    await Future<void>.delayed(Duration.zero);
    expect(runtime.messages.last.toolChain.map((e) => e.callId).toList(), [
      'one',
      'two',
    ]);
  });
  test(
    'switching conversations restores the corresponding displayed context',
    () async {
      final first = runtime.activeSessionId;
      service.contexts[first] = {'prompt_tokens': 120};
      await runtime.refreshHarnessContext();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      runtime.createSession('second', agentId: 'h');
      service.contexts[runtime.activeSessionId] = {'prompt_tokens': 950};
      await runtime.refreshHarnessContext();
      runtime.switchSession(first);
      expect(runtime.lastHarnessContext?['prompt_tokens'], 120);
    },
  );
  test(
    'a delayed context response does not overwrite another conversation',
    () async {
      final first = runtime.activeSessionId;
      service.contexts[first] = {'prompt_tokens': 120};
      service.contextGate = Completer<void>();
      final request = runtime.refreshHarnessContext();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      runtime.createSession('second', agentId: 'h');
      service.contextGate!.complete();
      await request;
      expect(runtime.lastHarnessContext, isNull);
    },
  );
  test('compact rejects another compact while the first is waiting', () async {
    service.compactGate = Completer<void>();
    final first = runtime.runHarnessCompact();
    await Future<void>.delayed(Duration.zero);
    final second = runtime.runHarnessCompact();
    await Future<void>.delayed(Duration.zero);
    final count = service.compacts;
    service.compactGate!.complete();
    await Future.wait([first, second]);
    expect(count, 1);
  });
  test('sending remains blocked until compact finishes', () async {
    service.compactGate = Completer<void>();
    final compact = runtime.runHarnessCompact();
    await Future<void>.delayed(Duration.zero);
    final accepted = await runtime.sendMessageWithActiveConfig(
      'during compact',
    );
    service.compactGate!.complete();
    await compact;
    await Future<void>.delayed(Duration.zero);
    expect(accepted, isFalse);
  });
}
