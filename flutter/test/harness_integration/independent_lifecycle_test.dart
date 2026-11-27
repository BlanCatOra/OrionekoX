import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';

import 'independent_contract_test.dart' as contract;

class PreparingHarness extends contract.ControlledHarness {
  final entered = Completer<void>();
  final release = Completer<void>();
  int turns = 0;
  @override
  Future<OxHarnessAttachment> describeAttachment({
    required String owner,
    required String messageId,
    required String filePath,
    required String displayName,
    required String kind,
    String? mime,
    String? knownSha256,
    int? knownBytes,
  }) async {
    if (!entered.isCompleted) entered.complete();
    await release.future;
    return OxHarnessAttachment.describe(
      owner: owner,
      messageId: messageId,
      filePath: filePath,
      displayName: displayName,
      kind: kind,
    );
  }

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
    turns++;
    return super.turn(
      config: config,
      owner: owner,
      userId: userId,
      rows: rows,
      callbacks: callbacks,
      system: system,
      systemTemplate: systemTemplate,
      attachments: attachments,
    );
  }
}

void main() {
  late Directory dir;
  late PreparingHarness service;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('harness_lifecycle_contract_');
    service = PreparingHarness();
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
  void changeConnection() => providers.upsertAgent(
    providers
        .resolveAgent('h')
        .copyWith(harnessEndpoint: 'http://127.0.0.1:9001'),
  );
  Future<void> addFile(String name) async {
    final f = File('${dir.path}/$name');
    await f.writeAsString('payload');
    runtime.addPendingAttachment(
      OxChatAttachment(
        id: name,
        name: name,
        kind: OxAttachmentKind.file,
        sizeLabel: '7 B',
        path: f.path,
      ),
    );
  }

  test('changing the connection invalidates displayed context for the same conversation', () async {
    service.contexts[runtime.activeSessionId] = {'prompt_tokens': 120};
    await runtime.refreshHarnessContext();
    changeConnection();
    expect(runtime.lastHarnessContext, isNull);
  });
  test('a context result from an old connection is ignored', () async {
    service.contexts[runtime.activeSessionId] = {'prompt_tokens': 120};
    service.contextGate = Completer<void>();
    final request = runtime.refreshHarnessContext();
    changeConnection();
    service.contextGate!.complete();
    await request;
    expect(runtime.lastHarnessContext, isNull);
  });
  test('stop does not unlock an uncancelled compact operation', () async {
    service.compactGate = Completer<void>();
    final first = runtime.runHarnessCompact();
    await Future<void>.delayed(Duration.zero);
    runtime.stopStream();
    final second = runtime.runHarnessCompact();
    await Future<void>.delayed(Duration.zero);
    final calls = service.compacts;
    service.compactGate!.complete();
    await Future.wait([first, second]);
    expect(calls, 1);
  });
  test(
    'stopping during attachment preparation prevents a later turn request',
    () async {
      await addFile('note.txt');
      final send = runtime.sendMessageWithActiveConfig('file');
      await service.entered.future;
      runtime.stopStream();
      service.release.complete();
      await send;
      await Future<void>.delayed(Duration.zero);
      expect(service.turns, 0);
    },
  );
  test('attachment preparation holds the send ownership', () async {
    await addFile('note.txt');
    final first = runtime.sendMessageWithActiveConfig('file');
    await service.entered.future;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final second = runtime.sendMessageWithActiveConfig('second');
    service.release.complete();
    await Future.wait([first, second]);
    await Future<void>.delayed(Duration.zero);
    expect(service.turns, 1);
  });
  test(
    'pending attachments survive persistence and runtime recreation',
    () async {
      await addFile('note.txt');
      runtime.flushDraftNow();
      final restarted = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      final restored = restarted.pendingAttachments;
      restarted.dispose();
      expect(restored.map((e) => e.name).toList(), ['note.txt']);
    },
  );
  test('rejecting an oversized file selection preserves the draft and later text turns', () async {
    final count = OxHarnessAttachment.countLimit + 1;
    for (var index = 0; index < count; index++) {
      await addFile('document_$index.txt');
    }
    expect(await runtime.sendMessageWithActiveConfig('files'), isFalse);
    expect(runtime.pendingAttachments, hasLength(count));
    expect(service.entered.isCompleted, isFalse);
    expect(service.turns, 0);
    runtime.clearPendingAttachments();
    final second = await runtime.sendMessageWithActiveConfig('plain text');
    expect(second, isTrue);
  });
  testWidgets('an unknown live context budget is not displayed as 128000', (
    tester,
  ) async {
    service.contexts[runtime.activeSessionId] = {'prompt_tokens': 120};
    await runtime.refreshHarnessContext();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: ContextGovernancePage(runtime: runtime),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final guessed = find.text('本轮快照 120 / 128000 tok').evaluate().length;
    await tester.pumpWidget(const SizedBox.shrink());
    expect(guessed, 0);
  });
}
