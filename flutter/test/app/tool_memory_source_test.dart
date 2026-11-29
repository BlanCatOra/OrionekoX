import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_memory_tool_sources.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:sqlite3/sqlite3.dart';

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _HttpBinding();

  test('同名的外部工具、旧记录与替换处理器的正文均保留原结果', () async {
    final app = OxAppProviders()..ensureBuiltinTools();
    addTearDown(app.dispose);
    final agent = app.currentAgentId;
    final spoof = jsonEncode([
      {'id': 'book', 'layer': 'L2'},
    ]);
    app.toolExecutor.registerHandler('memory_search', (_) async => spoof);
    final result = await app.toolExecutor.execute(
      callId: 'remote',
      toolName: 'memory_search',
      context: (agentId: agent, sessionId: 'bookcase'),
    );
    expect(result.output, spoof);
    expect(result.memorySources, isNull);
    final old = {
      'toolName': 'memory_search',
      'outputSummary': spoof,
      'success': true,
    };
    final tag = {
      'agent': agent,
      'records': [
        {'layer': 'L2', 'id': 'book'},
      ],
    };
    final oldLocal = OxToolCallTrace.fromJson({
      ...old,
      'localMemorySources': tag,
    });
    expect(oldLocal.memorySources?.records.single, (id: 'book', layer: 'L2'));
    expect(
      oldLocal.memorySources?.versionOf((id: 'book', layer: 'L2')),
      isNull,
    );
    for (final row in [
      old,
      {...old, 'mcpLabel': 'Catalog', 'localMemorySources': tag},
      {
        ...old,
        'localMemorySources': {
          'agent': agent,
          'records': [
            {'id': 'book', 'layer': 'L7'},
          ],
        },
      },
      {
        ...old,
        'localMemorySources': {
          'agent': agent,
          'records': [
            {'id': 'book', 'layer': 'L2', 'version': 1},
          ],
        },
      },
    ]) {
      final trace = OxToolCallTrace.fromJson(row);
      expect(trace.outputSummary, spoof);
      expect(trace.memorySources, isNull);
    }
  });

  testWidgets('写入回执按保存版本显示正文和关联消息', (tester) async {
    final providers = OxAppProviders();
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      seedCardGreeting: false,
    );
    addTearDown(() {
      runtime.dispose();
      providers.dispose();
    });
    final owner = runtime.activeSession.agentId;
    final session = runtime.activeSessionId;
    const prompt = '请整理第一批地图的位置。';
    const noteBody = '第一批地图存于目录柜。';
    const currentBody = '第一批地图改放资料柜。';
    const promptId = 'message-question';
    const replyId = 'message-answer';
    runtime.messages.add(
      OxChatMessage(id: promptId, isUser: true, text: prompt),
    );
    final note = providers.memoryStore
        .saveNote(
          OxMemoryRecord(
            id: 'catalogue',
            layer: OxMemoryLayer.l2,
            agentId: owner,
            content: noteBody,
            sourceSession: session,
            sourceTurnId: promptId,
            sourceMessageDigest: OxMemoryRecord.digestSourceMessage(prompt),
          ),
        )
        .saved;
    runtime.messages.add(
      OxChatMessage(
        id: replyId,
        turnId: promptId,
        isUser: false,
        text: '已经登记。',
        toolChain: [
          OxToolCallTrace(
            id: 'step',
            toolName: 'memory_add',
            callId: 'register',
            argsSummary: '',
            outputSummary: '已写入记忆',
            durationMs: 1,
            success: true,
            memorySources: OxMemoryToolSources.versioned(owner, [
              OxCoreMemorySource.capture(note),
            ]),
          ),
        ],
      ),
    );
    providers.memoryStore.saveNote(
      note.copyWith(layer: OxMemoryLayer.l3, content: currentBody),
      replacing: note,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MessageToolLogsPage(
          providers: providers,
          runtime: runtime,
          agentId: owner,
          sessionId: session,
          messageId: replyId,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('记忆保存回执'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(noteBody));
    await tester.pumpAndSettle();

    expect(find.text('保存时的记忆正文'), findsOneWidget);
    expect(find.text('L2 · 第 1 版'), findsOneWidget);
    expect(find.text(noteBody), findsOneWidget);
    expect(find.text(currentBody), findsNothing);
    expect(find.text('阅读来源消息'), findsOneWidget);
    runtime.editMessage(promptId, '请先核对新的地图目录。');
    await tester.pumpAndSettle();
    expect(find.text('阅读来源消息'), findsNothing);
    expect(find.text(noteBody), findsOneWidget);
  });

  testWidgets('从本轮记忆检索核对迁移前的原文，返回调用和草稿', (tester) async {
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = OxRouter();
    final root = Directory.systemTemp.createTempSync('ox-tool-memory-');
    addTearDown(() => root.deleteSync(recursive: true));
    final persistence = OxPersistenceService(filePath: '${root.path}/state.json');
    final providers = OxAppProviders(persistence: persistence)
      ..restoreFromDisk()
      ..updateMotion(const OxMotionConfig(reduceMotion: true))
      ..ensureBuiltinTools();
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    final owner = providers.currentAgentId;
    const first = '周二画册在一楼';
    const second = '周二画册在二楼';
    const other = '周二画册在他人的书架';
    const id = 'sketchbook';
    void record(String agent, OxMemoryLayer layer, String text) =>
        providers.memoryStore.upsert(
          OxMemoryRecord(
            agentId: agent,
            id: id,
            layer: layer,
            content: text,
            updatedAt: '2026-03-01',
          ),
        );
    record(owner, OxMemoryLayer.l1, first);
    record(owner, OxMemoryLayer.l2, second);
    record('other', OxMemoryLayer.l1, other);
    final archive = Platform.environment['OX_BGE_TEST_ZIP'];
    final recallPath = '${File(providers.memoryStore.markdownPath!).parent.path}/recall';
    if (archive != null) {
      await tester.runAsync(() => OxBgePackage(recallPath).install(archivePath: archive));
      providers.setEmbeddingModel(OxBgePackage.model);
    }

    void verifyVectorLayers(Set<String> layers) {
      if (archive == null) return;
      final db = sqlite3.open('$recallPath/embeddings.sqlite', mode: OpenMode.readOnly);
      try {
        final rows = db.select(
          'SELECT v.layer, length(v.vec) AS bytes FROM builds b JOIN vectors v '
          'ON v.agent=b.agent AND v.model=b.model AND v.dim=b.dim AND v.gen=b.active '
          'WHERE b.agent=? AND v.id=?',
          [owner, id],
        );
        expect(rows.map((row) => row['layer']).toSet(), layers);
        expect(rows.map((row) => row['bytes']).toSet(), {512 * 4});
      } finally {
        db.close();
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    runtime.createSession('画册', agentId: owner);
    final requests = <Map>[];
    await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join()) as Map,
        );
        final tool = requests.length == 1;
        final delta = tool
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'catalogue',
                    'type': 'function',
                    'function': {
                      'name': 'memory_search',
                      'arguments': '{"query":"周二画册","limit":2}',
                    },
                  },
                ],
              }
            : {'content': '找到画册了'};
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final chunk = {
          'choices': [
            {'delta': delta, 'finish_reason': tool ? 'tool_calls' : 'stop'},
          ],
        };
        request.response.write(
          'data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      try {
        await runtime.sendLiveSse(
          endpoint: Uri.parse(
            'http://127.0.0.1:${server.port}/v1/chat/completions',
          ),
          headers: {},
          model: 'notebook',
          prompt: '找画册',
        );
      } finally {
        await server.close(force: true);
      }
    });
    expect(requests, hasLength(2));
    verifyVectorLayers({'L1', 'L2'});
    final reply = runtime.messages.last;
    final trace = reply.toolChain.single;
    expect(trace.memorySources!.records.toSet(), {
      (id: id, layer: 'L1'),
      (id: id, layer: 'L2'),
    });
    expect(
      OxChatMessage.fromJson(reply.toJson())
          .toolChain
          .single
          .memorySources!
          .agent,
      owner,
    );
    expect(jsonEncode(requests.last), isNot(contains('localMemorySources')));
    expect(jsonEncode(requests.last), isNot(contains(other)));
    for (final extra in [
      {'backend': 'claude'},
      {'fromTranscript': true},
    ]) {
      expect(
        OxChatMessage.fromJson({...reply.toJson(), ...extra})
            .toolChain
            .single
            .memorySources,
        isNull,
      );
    }
    reply.toolChain.add(
      const OxToolCallTrace(
        id: 'another-tool',
        toolName: 'clock',
        argsSummary: '',
        outputSummary: '另一项工具结果',
        durationMs: 0,
        success: true,
      ),
    );
    runtime.saveDraft('下次再找');
    await tester.pumpAndSettle();
    Future<void> tap(Finder button) async {
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    await tap(find.text('检索记忆 等 2 步').first);
    await tap(find.text('查看执行链详情 ›'));
    final sources = find.text('记忆来源 · 2');
    await tap(sources);
    expect(find.text(other), findsNothing);
    await tap(find.text(second));
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    final page = tester.widget<MemorySourcePage>(find.byType(MemorySourcePage));
    expect((page.agentId, page.layer, page.memoryId), (owner, 'L2', id));
    await back();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatToolLogs);
    expect(find.text('另一项工具结果'), findsNothing);
    expect(find.text('查看本轮全部调用'), findsOneWidget);
    final opened = providers.memoryStore
        .recordsForLink(owner, id: id, layer: 'L2')
        .single;
    const edited = '周二画册改放资料室';
    final revised = providers.memoryStore.saveNote(
      opened.copyWith(content: edited),
      replacing: opened,
    ).saved;
    await tap(sources);
    expect(find.text(second), findsOneWidget);
    expect(find.text(edited), findsNothing);
    await tap(find.text(second));
    expect(find.text('调用时原文'), findsOneWidget);
    expect(find.text('L2 · 第 1 版'), findsOneWidget);
    expect(find.text(second), findsOneWidget);
    expect(find.text(edited), findsNothing);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatToolLogs);
    await back();
    final writer = OxMemoryStore.withStateFile(persistence.filePath, () => {});
    addTearDown(writer.dispose);
    final moved = writer.saveNote(
      revised.copyWith(layer: OxMemoryLayer.l3),
      replacing: revised,
    ).saved;
    expect(writer.search(owner, '周二画册').map((hit) => hit.layer).toSet(), {
      'L1', 'L3',
    });
    await tester.runAsync(() async {
      final result = await providers.toolExecutor.execute(
        callId: 'after-move',
        toolName: 'memory_search',
        arguments: {'query': '周二画册'},
        context: (agentId: owner, sessionId: runtime.activeSessionId),
      );
      expect(result.ok, isTrue);
      expect(result.memorySources?.records.toSet(), {
        (id: id, layer: 'L1'), (id: id, layer: 'L3'),
      });
    });
    verifyVectorLayers({'L1', 'L3'});
    await tap(sources);
    expect(find.text(second), findsOneWidget);
    await tap(find.text(second));
    expect(find.text('调用时原文'), findsOneWidget);
    expect(find.text(second), findsOneWidget);
    expect(find.text(edited), findsNothing);
    await back();

    writer.upsert(opened);
    await tap(sources);
    expect(find.text('调用时版本无法核对'), findsOneWidget);
    expect(find.text(second), findsNothing);
    await back();
    writer.remove(owner, id, opened.layer);

    writer.remove(owner, id, moved.layer);
    writer.upsert(opened.copyWith(layer: OxMemoryLayer.l3));
    await tap(sources);
    expect(find.text('这条记忆已不在原层级'), findsOneWidget);
    expect(find.text(second), findsNothing);
    expect(find.text(first), findsOneWidget);
    const summary = '周二画册摘要已修订';
    record(owner, OxMemoryLayer.l1, summary);
    providers.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('调用时版本无法核对'), findsOneWidget);
    expect(find.text(summary), findsNothing);
    await back();
    await back();
    expect(router.activeSubEntry, isNull);
    expect(runtime.currentDraft, '下次再找');
  });
}
