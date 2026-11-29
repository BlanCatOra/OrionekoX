import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('API 回执可核对消息校订和常驻记忆，来源变动后退出召回', () async {
    final directory = Directory.systemTemp.createTempSync('sent-memory-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final state = File('${directory.path}/orionekox_state.json');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, dynamic>>[];
    server.listen((request) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>,
      );
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"目录复核完成。"},'
        '"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });

    OxAppProviders openProviders() =>
        OxAppProviders(persistence: OxPersistenceService(filePath: state.path))
          ..restoreFromDisk()
          ..ensureBuiltinTools();
    OxChatRuntimeController openRuntime(OxAppProviders app) =>
        OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    var providers = openProviders();
    var runtime = openRuntime(providers);
    addTearDown(() {
      runtime.dispose();
      providers.dispose();
    });

    providers.upsertProvider(
      OxProviderConfig(
        id: 'source-api',
        name: '目录模型',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        authType: 'none',
        models: const ['catalog'],
        selectedModel: 'catalog',
      ),
    );
    final agent = OxAgentSummary(
      id: 'catalog-agent',
      name: '目录员',
      providerId: 'source-api',
      promptProfiles: const OxPromptProfiles(
        enabled: true,
        includeRecall: true,
        profiles: [
          OxPromptProfile(
            id: 'catalog-recall',
            name: '目录复核',
            memoryBinding: 'query',
            blocks: [
              OxProfileBlock(key: 'memory_top', content: '', budget: 12),
            ],
          ),
        ],
      ).setFallback('catalog-recall'),
    );
    providers.upsertAgent(agent);
    runtime.createSession('纸本目录', agentId: agent.id);
    final sourceSession = runtime.activeSessionId;
    runtime.messages.add(
      OxChatMessage(id: 'catalog-original', isUser: true, text: '借阅登记由馆藏组核对。'),
    );
    const correction = '纸本目录已移至 B28。';
    runtime.messages.add(
      OxChatMessage(id: 'catalog-correction', isUser: true, text: correction),
    );
    runtime.createSession('目录回执', agentId: agent.id);
    final replySession = runtime.activeSessionId;

    final original = OxMemoryRecord(
      id: 'shelf-note',
      layer: OxMemoryLayer.l2,
      agentId: agent.id,
      sourceSession: sourceSession,
      sourceTurnId: 'catalog-original',
      content: 'atlas 🗃️ 纸本目录位于 A17，受理窗口只录入纸本借阅编号。',
    );
    final core = OxMemoryRecord(
      id: 'catalog-rule',
      layer: OxMemoryLayer.l3,
      agentId: agent.id,
      content: '闭馆后保存一份纸本备份。',
    );
    var store = providers.memoryStore;
    store.upsert(original);
    store.upsert(core);

    Future<OxChatMessage> send() async {
      final previous = runtime.messages.lastOrNull;
      final done = Completer<OxChatMessage>();
      void observe() {
        final reply = runtime.messages.lastOrNull;
        if (reply != null &&
            reply != previous &&
            !reply.isUser &&
            reply.deliveryState == 'sent' &&
            !done.isCompleted) {
          done.complete(reply);
        }
      }

      runtime.addListener(observe);
      try {
        expect(await runtime.sendMessageWithActiveConfig('atlas'), isTrue);
        return await done.future.timeout(const Duration(seconds: 5));
      } finally {
        runtime.removeListener(observe);
      }
    }

    String sentRecall() => (requests.last['messages'] as List)
        .map((row) => row['content'])
        .whereType<String>()
        .singleWhere((text) => text.startsWith('- atlas '))
        .substring(2);

    final first = await send();
    final firstExcerpt = sentRecall();
    expect(firstExcerpt, isNot(original.content));
    expect(original.content, startsWith(firstExcerpt));
    expect(
      runtime.inspectFirstRecallMemory(first)!.single.sent?.text,
      firstExcerpt,
    );
    expect(
      runtime.inspectFirstCoreMemory(first)!.single.sent?.text,
      core.content,
    );

    final edited = store
        .saveNote(
          original.copyWith(
            content: 'atlas 📓 目录已移至 B28，受理后交由馆藏组签注。',
            sourceTurnId: 'catalog-correction',
            sourceMessageDigest: OxMemoryRecord.digestSourceMessage(correction),
          ),
          replacing: original,
        )
        .saved;
    final editedCore = store
        .saveNote(core.copyWith(content: '闭馆后确认两份备份的登记号。'), replacing: core)
        .saved;
    expect(
      runtime.inspectFirstRecallMemory(first)!.single.sent?.origin?.session,
      sourceSession,
    );
    expect(
      runtime.inspectFirstRecallMemory(first)!.single.current?.content,
      edited.content,
    );

    final second = await send();
    final secondExcerpt = sentRecall();
    expect(secondExcerpt, isNot(firstExcerpt));
    expect(
      runtime.inspectFirstRecallMemory(second)!.single.sent?.text,
      secondExcerpt,
    );
    Future<String?> lookupCorrectedMemory() async {
      final result = await providers.toolExecutor.execute(
        callId: 'read-corrected-note',
        toolName: 'memory_search',
        arguments: {'query': 'B28'},
        context: (agentId: agent.id, sessionId: replySession),
      );
      expect(result.ok, isTrue);
      return result.memorySources?.records.single.id;
    }

    expect(await lookupCorrectedMemory(), edited.id);
    runtime.switchSession(sourceSession);
    runtime.editMessage('catalog-correction', '目录位置正在核对。');
    runtime.switchSession(replySession);
    expect(runtime.inspectFirstRecallMemory(second)!.single.state, '来源不可用');
    expect(await lookupCorrectedMemory(), isNull);
    final withoutCorrectedSource = await send();
    expect(runtime.inspectFirstRecallMemory(withoutCorrectedSource), isNull);
    expect(
      jsonEncode(requests.last['messages']),
      isNot(contains(secondExcerpt)),
    );
    runtime.switchSession(sourceSession);
    runtime.editMessage('catalog-correction', correction);
    runtime.switchSession(replySession);
    store.restoreVersion(edited, 1);
    store.restoreVersion(editedCore, 1);
    OxMemoryRecord move(OxMemoryRecord original, OxMemoryLayer layer) {
      final current = store
          .recordsForLink(agent.id, id: original.id, layer: original.layer.key)
          .single;
      return store
          .saveNote(current.copyWith(layer: layer), replacing: current)
          .saved;
    }

    final promoted = move(original, OxMemoryLayer.l3);
    move(core, OxMemoryLayer.l2);
    final markdown = File(store.markdownPath!).readAsStringSync();
    expect(markdown, contains('- LayerChanges:'));
    providers.persistNow();
    await providers.flushPersistence(throwOnError: true);
    final savedState = state.readAsStringSync();
    for (final body in [
      original.content,
      edited.content,
      core.content,
      editedCore.content,
      firstExcerpt,
      secondExcerpt,
    ]) {
      expect(savedState, isNot(contains(body)));
    }

    runtime.dispose();
    providers.dispose();
    providers = openProviders();
    runtime = openRuntime(providers);
    store = providers.memoryStore;
    expect(runtime.activeSessionId, replySession);
    final restoredFirst = runtime.messages.singleWhere((r) => r.id == first.id);
    final restored = runtime.messages.singleWhere((r) => r.id == second.id);
    final previous = runtime.inspectFirstRecallMemory(restoredFirst)!.single;
    final row = runtime.inspectFirstRecallMemory(restored)!.single;
    final coreRow = runtime.inspectFirstCoreMemory(restored)!.single;
    expect(previous.sent?.text, firstExcerpt);
    expect(previous.sent?.origin?.turn, 'catalog-original');
    expect(row.source.excerpt, isTrue);
    expect(row.source.version, 2);
    expect(row.sent?.text, secondExcerpt);
    expect(row.sent?.origin?.session, sourceSession);
    expect(row.sent?.origin?.turn, 'catalog-correction');
    expect(row.current?.version, 3);
    expect(row.current?.layer, OxMemoryLayer.l3);
    expect(row.state, '已移至 L3');
    expect(row.current?.content, original.content);
    expect(coreRow.source.version, 2);
    expect(coreRow.sent?.text, editedCore.content);
    expect(coreRow.current?.content, core.content);
    expect(coreRow.current?.version, 3);
    expect(coreRow.current?.layer, OxMemoryLayer.l2);
    expect(coreRow.state, '已移至 L2');

    runtime.switchSession(sourceSession);
    runtime.deleteMessage('catalog-correction');
    runtime.switchSession(replySession);
    final unlinked = runtime.inspectFirstRecallMemory(restored)!.single;
    expect(unlinked.sentUnavailable, '发送时版本 · 来源不可用');
    expect(unlinked.sent, isNull);
    expect(unlinked.current?.content, original.content);

    providers.upsertAgent(
      agent.copyWith(
        promptProfiles: agent.promptProfiles.change(includeRecall: false),
      ),
    );
    expect(runtime.inspectFirstRecallMemory(restored), isNull);
    expect(
      runtime.inspectFirstCoreMemory(restored)!.single.sent?.text,
      editedCore.content,
    );
    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.deny);
    expect(runtime.inspectFirstCoreMemory(restored), isNull);
    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    providers.upsertAgent(agent);

    store.remove(agent.id, promoted.id, promoted.layer);
    store.upsert(original.copyWith(agentId: 'other-agent'));
    final removed = runtime.inspectFirstRecallMemory(restored)!.single;
    expect(removed.state, '已删除或移出 L2');
    expect(removed.current, isNull);
    expect(removed.sent, isNull);
  });
}
