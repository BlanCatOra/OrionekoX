import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _timeout = Duration(seconds: 5);
const _agent = 'cataloguer';

void _configure(OxAppProviders app, HttpServer server) {
  app.upsertProvider(
    OxProviderConfig(
      id: 'catalogue-api',
      name: '目录模型',
      endpoint: 'http://127.0.0.1:${server.port}/v1',
      authType: 'none',
      models: const ['catalogue'],
      selectedModel: 'catalogue',
    ),
  );
  app.upsertAgent(
    const OxAgentSummary(id: _agent, name: '目录员', providerId: 'catalogue-api'),
  );
}

Map<String, Object> _add(
  int index,
  String content, {
  String? id,
  String layer = 'L2',
}) => {
  'index': index,
  'id': ?id,
  'type': 'function',
  'function': {
    'name': 'memory_add',
    'arguments': jsonEncode({
      'content': content,
      'layer': layer,
      'sourceSession': 'another-session',
      'sourceTurnId': 'another-message',
    }),
  },
};

Future<void> _reply(
  HttpRequest request,
  List<Map<String, Object>> calls,
) async {
  final chunk = {
    'choices': [
      {
        'delta': calls.isEmpty ? {'content': '目录已核对。'} : {'tool_calls': calls},
        'finish_reason': calls.isEmpty ? 'stop' : 'tool_calls',
      },
    ],
  };
  request.response.headers.contentType = ContentType(
    'text',
    'event-stream',
    charset: 'utf-8',
  );
  request.response.write('data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n');
  await request.response.close();
}

void main() {
  test('API 写入保存可核对的版本，调用重放复用记忆，重启后核对编辑或删除的来源', () async {
    final dir = await Directory.systemTemp.createTemp('ox-memory-write-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final beforeReplay = Completer<void>();
    final releaseReplay = Completer<void>();
    final beforeFinal = Completer<void>();
    final releaseFinal = Completer<void>();
    const prompt = '先在目录中为每份地图补上位置。';
    const coreBody = '地图目录按架号编排。';
    const noteBody = '周二将第二份地图移至东侧书架。';
    const removedBody = '借用柜台另备一套目录。';
    const secondTurn = '补充第三份地图的位置。';
    const secondBody = '第三份地图在下层抽屉。';
    final overBudget = '地图保存记录。' * 2000;
    final requests = <Map<String, dynamic>>[];
    server.listen((request) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>,
      );
      if (requests.length == 2) {
        beforeReplay.complete();
        await releaseReplay.future;
      } else if (requests.length == 3) {
        beforeFinal.complete();
        await releaseFinal.future;
      }
      await _reply(request, switch (requests.length) {
        1 => [
          _add(0, coreBody, id: 'catalogue', layer: 'L3'),
          _add(1, noteBody, id: 'map'),
          _add(2, overBudget, layer: 'L3'),
          _add(3, removedBody, id: 'removed'),
        ],
        2 => [
          _add(0, '重复调用中的不同正文。', id: 'catalogue', layer: 'L3'),
          _add(2, '制图日期记在封面。'),
          _add(3, removedBody, id: 'removed'),
        ],
        4 => [_add(0, secondBody, id: 'catalogue')],
        _ => [],
      });
    });

    final statePath = '${dir.path}/state.json';
    OxAppProviders openApp() =>
        OxAppProviders(persistence: OxPersistenceService(filePath: statePath))
          ..restoreFromDisk()
          ..ensureBuiltinTools();
    var app = openApp();
    _configure(app, server);
    expect(await app.saveCoreMemoryBudget(_agent, 2000), isTrue);
    var chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: _agent);
    addTearDown(() async {
      if (!releaseReplay.isCompleted) releaseReplay.complete();
      if (!releaseFinal.isCompleted) releaseFinal.complete();
      chat.dispose();
      app.dispose();
      await server.close(force: true);
      await dir.delete(recursive: true);
    });

    final session = chat.activeSessionId;
    final sending = chat.sendMessageWithActiveConfig(prompt);
    await beforeReplay.future.timeout(_timeout);
    final removed = app.memoryStore
        .readCurrentRecords(_agent)
        .singleWhere((note) => note.content == removedBody);
    app.memoryStore.remove(_agent, removed.id, removed.layer, opened: removed);
    releaseReplay.complete();
    await beforeFinal.future.timeout(_timeout);
    final reply = chat.messages.last;
    final question = chat.messages.singleWhere((row) => row.id == reply.turnId);
    final digest = OxMemoryRecord.digestSourceMessage(prompt);
    final saved = app.memoryStore.readCurrentRecords(_agent);
    expect(
      saved.map((note) => note.content),
      unorderedEquals([coreBody, noteBody, overBudget, '制图日期记在封面。']),
    );
    expect(
      saved.where((note) => note.layer == OxMemoryLayer.l3).map((note) => note.content),
      unorderedEquals([coreBody, overBudget]),
    );
    for (final note in saved) {
      expect(
        (note.sourceSession, note.sourceTurnId, note.sourceMessageDigest),
        (session, question.id, digest),
      );
    }
    final markdown = File(app.memoryStore.markdownPath!).readAsStringSync();
    expect(markdown, contains('MessageDigest: $digest'));
    expect(markdown, contains(coreBody));
    expect(markdown, isNot(contains('another-message')));
    final disk = jsonDecode(File(statePath).readAsStringSync()) as Map;
    final diskReply = ((disk['chatMessages'] as Map)[session] as List).last;
    expect(
      OxChatMessage.fromJson(diskReply as Map<String, dynamic>).toolChain
          .map((trace) => trace.memorySources?.records.single.layer),
      ['L3', 'L2', 'L3', 'L2', 'L3', 'L2', 'L2'],
    );
    final replay = reply.toolChain[4];
    expect(replay.outputSummary, contains('此调用已保存记忆'));
    expect(
      replay.memorySources!.toJson(),
      reply.toolChain.first.memorySources!.toJson(),
    );
    expect(reply.toolChain.last.outputSummary, contains('这条记忆已删除'));
    expect(reply.toolChain.last.memorySources!.records.single.id, removed.id);
    expect(jsonEncode(requests.last), isNot(contains('localMemorySources')));
    releaseFinal.complete();
    expect(await sending.timeout(_timeout), isTrue);
    expect(reply.text, '目录已核对。');
    await app.flushPersistence(throwOnError: true);

    chat.dispose();
    app.dispose();
    app = openApp();
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    final restored = chat
        .messagesOf(session)
        .singleWhere((row) => row.id == reply.id);
    expect(restored.toolChain.last.success, isTrue);
    final core = saved.singleWhere((note) => note.content == coreBody);
    final read = app.memoryStore.readCurrentRecords(_agent);
    final sources = restored.toolChain.first.memorySources!;
    expect(sources.agent, _agent);
    final reference = sources.versionOf((id: core.id, layer: 'L3'))!;
    expect(reference.locateHistorical(_agent, read)?.version.content, coreBody);
    expect(
      chat
          .locateMessageForReading(
            agentId: _agent,
            sessionId: session,
            messageId: question.id,
          )
          ?.message
          .text,
      prompt,
    );

    final firstNote = read.singleWhere((note) => note.content == noteBody);
    app.memoryStore.saveNote(
      firstNote.copyWith(layer: OxMemoryLayer.l3, content: '第二份地图移至资料室。'),
      replacing: firstNote,
    );
    final noteSources = restored.toolChain[1].memorySources!;
    final noteVersion = noteSources.versionOf(noteSources.records.single)!;
    final historical = noteVersion.locateHistorical(
      _agent,
      app.memoryStore.readCurrentRecords(_agent),
    );
    expect(historical?.record.layer, OxMemoryLayer.l3);
    expect(historical?.version.content, noteBody);
    expect(historical?.version.sourceMessageDigest, digest);

    expect(
      await chat.sendMessageWithActiveConfig(secondTurn).timeout(_timeout),
      isTrue,
    );
    expect(requests, hasLength(5));
    final newMessages = requests[3]['messages'] as List;
    final newSystem = newMessages
        .whereType<Map>()
        .where((message) => message['role'] == 'system')
        .map((message) => message['content'])
        .join('\n');
    expect(newSystem, contains(coreBody));
    expect(newSystem, isNot(contains(overBudget)));
    final all = app.memoryStore.readCurrentRecords(_agent);
    final newNote = all.singleWhere((note) => note.content == secondBody);
    expect(newNote.id, isNot(core.id));
    expect(newNote.sourceTurnId, isNot(question.id));

    Future<Set<String>> recalled() async {
      final result = await app.toolExecutor.execute(
        callId: 'read-saved',
        toolName: 'memory_search',
        context: (agentId: _agent, sessionId: session),
      );
      expect(result.ok, isTrue);
      return {for (final row in result.memorySources?.records ?? []) row.id};
    }

    expect(await recalled(), all.map((note) => note.id).toSet());
    chat.editMessage(question.id, '第一份地图已移出目录。');
    expect(await recalled(), {newNote.id});
    chat.deleteMessage(newNote.sourceTurnId);
    expect(await recalled(), isEmpty);
    expect(
      app.memoryStore.readCurrentRecords(_agent).map((note) => note.id),
      all.map((note) => note.id),
    );
    expect(
      restored.toolChain.first.memorySources!.versionOf((
        id: core.id,
        layer: 'L3',
      )),
      isNotNull,
    );
  });

  test('审批前修改原消息时不写入旧对话的记忆', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var requests = 0;
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      await _reply(
        request,
        ++requests == 1 ? [_add(0, '旧目录。', id: 'catalogue')] : [],
      );
    });
    final app = OxAppProviders()..ensureBuiltinTools();
    _configure(app, server);
    app.toolRegistry.setPolicy('memory_add', OxToolPolicy.ask);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: _agent);
    addTearDown(() async {
      chat.dispose();
      app.dispose();
      await server.close(force: true);
    });
    await chat.sendMessageWithActiveConfig('保存旧目录。').timeout(_timeout);
    final reply = chat.messages.last;
    expect(reply.approvalStatus, OxApprovalStatus.pending);
    chat.editMessage(reply.turnId, '请等新目录。');
    final finished = Completer<void>();
    chat.addListener(() {
      if (!finished.isCompleted &&
          reply.text == '目录已核对。' &&
          chat.phase == OxStreamPhase.idle) {
        finished.complete();
      }
    });
    chat.resolveApproval(reply.id, OxApprovalStatus.approved);
    await finished.future.timeout(_timeout);
    final trace = reply.toolChain.single;
    expect(trace.resolvedOutcome, OxToolCallOutcome.failed);
    expect(trace.outputSummary, contains('关联消息无法核对'));
    expect(trace.memorySources, isNull);
    expect(app.memoryStore.readCurrentRecords(_agent), isEmpty);
  });
}
