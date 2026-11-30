import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_group_conversation_store.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/group_chat_controller.dart';

const _alpha = OxGroupMember(agentId: 'alpha', name: '甲成员');
const _beta = OxGroupMember(agentId: 'beta', name: '乙成员');
const _first = '请整理资料目录。';
const _second = '请据前一轮补充建议。';
const _alphaFirst = '甲成员的首轮建议';
const _betaFirst = '乙成员的首轮建议';
const _alphaSecond = '甲成员的第二轮建议';
const _partial = '乙成员上次收到的部分内容';
const _retried = '乙成员重试后的建议';

typedef _Request = ({
  String path,
  Map<String, dynamic> body,
  List<dynamic> diskGroups,
});

void main() {
  test('群聊实际请求按成员隔离，冷启动后只重试失败成员', () async {
    final folder = await Directory.systemTemp.createTemp('ox-group-wire-');
    addTearDown(() => folder.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final statePath = '${folder.path}/state.json';
    final disk = OxPersistenceService(filePath: statePath);
    final requests = <_Request>[];
    final counts = <String, int>{};
    server.listen((request) async {
      final path = request.uri.path;
      requests.add((
        path: path,
        body: jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>,
        diskGroups:
            disk.loadSync()[OxPersistenceService.groupConversationsKey]
                as List? ??
            const [],
      ));
      final count = counts.update(
        path,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
      final result = switch ((path, count)) {
        ('/alpha/v1/chat/completions', 1) => (_alphaFirst, 'stop'),
        ('/beta/v1/chat/completions', 1) => (_betaFirst, 'stop'),
        ('/alpha/v1/chat/completions', 2) => (_alphaSecond, 'stop'),
        ('/beta/v1/chat/completions', 2) => (_partial, 'content_filter'),
        ('/beta/v1/chat/completions', 3) => (_retried, 'stop'),
        _ => null,
      };
      final response = request.response;
      if (result == null) {
        response.statusCode = HttpStatus.badRequest;
      } else {
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final (text, finish) = result;
        final chunk = {
          'choices': [
            {
              'index': 0,
              'delta': {'content': text},
              'finish_reason': finish,
            },
          ],
        };
        response.write('data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n');
      }
      await response.close();
    });

    final app = OxAppProviders(persistence: disk)..ensureBuiltinTools();
    addTearDown(app.dispose);
    app.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    const members = [_alpha, _beta];
    final privateText = <String>[];
    for (final member in members) {
      final id = member.agentId;
      app.upsertProvider(
        OxProviderConfig(
          id: 'provider-$id',
          name: '测试端点 $id',
          endpoint: 'http://127.0.0.1:${server.port}/$id/v1',
          models: ['model-$id'],
          selectedModel: 'model-$id',
          protocol: 'openai',
        ),
      );
      final agent = OxAgentSummary(
        id: id,
        name: member.name,
        providerId: 'provider-$id',
        model: 'model-$id',
      );
      app.upsertAgent(agent);
      final memory = 'private-core-$id';
      privateText.addAll([memory, 'private-answer-$id', 'private-draft-$id']);
      app.memoryStore.upsert(
        OxMemoryRecord(
          id: 'memory-$id',
          agentId: id,
          layer: OxMemoryLayer.l3,
          content: memory,
        ),
      );
      expect(app.composeModularSystemPrompt(agent), contains(memory));
    }
    final privateState = {
      'sessionId': 'private-alpha',
      'agentId': _alpha.agentId,
      'chatSessions': [
        for (final member in members)
          OxChatSessionMeta(
            id: 'private-${member.agentId}',
            agentId: member.agentId,
            title: member.name,
            updatedAt: '刚刚',
          ).toJson(),
      ],
      'chatMessages': {
        for (final member in members)
          'private-${member.agentId}': [
            OxChatMessage(
              id: 'answer-${member.agentId}',
              isUser: false,
              text: 'private-answer-${member.agentId}',
            ).toJson(),
          ],
      },
      'chatDrafts': {
        for (final member in members)
          'private-${member.agentId}': 'private-draft-${member.agentId}',
      },
    };
    disk.saveSync({...disk.loadSync(), ...privateState});
    final privateChat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(privateChat.dispose);

    var groupChat = OxGroupChatController(app);
    addTearDown(() => groupChat.dispose());
    final group = groupChat.create(title: '资料讨论组', members: members);
    Future<void> send(String text) => _waitForRun(groupChat, group.id, () {
      final draft = OxGroupDraft(text: text);
      groupChat.saveDraft(group.id, draft);
      groupChat.send(group.id, draft);
    });

    await send(_first);
    expect(requests.map((row) => row.path), [
      '/alpha/v1/chat/completions',
      '/beta/v1/chat/completions',
    ]);
    expect(_dialog(requests[0]), [('user', _first)]);
    expect(_dialog(requests[1]), [('user', _first)]);
    final first = groupChat.store.byId(group.id)!.runs.single;
    expect(first.members.map((member) => member.reply?['text']), [
      _alphaFirst,
      _betaFirst,
    ]);

    await send(_second);
    expect(requests.map((row) => row.body['model']), [
      'model-alpha',
      'model-beta',
      'model-alpha',
      'model-beta',
    ]);
    expect(_dialog(requests[2]), [
      ('user', _first),
      ('assistant', _alphaFirst),
      ('user', '[群成员「乙成员」的历史发言]\n$_betaFirst'),
      ('user', _second),
    ]);
    final expectedBeta = [
      ('user', _first),
      ('user', '[群成员「甲成员」的历史发言]\n$_alphaFirst'),
      ('assistant', _betaFirst),
      ('user', _second),
    ];
    expect(_dialog(requests[3]), expectedBeta);
    final second = groupChat.store.byId(group.id)!.runs.last;
    expect(second.members.map((member) => member.state), [
      OxGroupMemberState.complete,
      OxGroupMemberState.failed,
    ]);
    expect(second.members.last.reply?['text'], _partial);
    expect(groupChat.store.byId(group.id)!.draft.text, isEmpty);

    groupChat.dispose();
    groupChat = OxGroupChatController(app);
    final reopened = groupChat.store.byId(group.id)!;
    expect(reopened.runs.map((run) => run.id), [first.id, second.id]);
    expect(reopened.runs.last.members.last.reply?['text'], _partial);
    expect(requests, hasLength(4));
    await _waitForRun(
      groupChat,
      group.id,
      () => groupChat.retry(group.id, second.id),
    );
    expect(requests, hasLength(5));
    expect(requests.last.path, '/beta/v1/chat/completions');
    expect(_dialog(requests.last), expectedBeta);

    final coldDisk = OxPersistenceService(filePath: statePath).loadSync();
    final cold = OxGroupConversationStore()..restoreSync(coldDisk);
    final completed = cold.byId(group.id)!.runs.last;
    expect(completed.members.map((member) => member.id), [
      for (final member in second.members) member.id,
    ]);
    expect(completed.members.map((member) => member.attempt), [1, 2]);
    expect(
      completed.members.map((member) => member.state),
      everyElement(OxGroupMemberState.complete),
    );
    expect(completed.members.map((member) => member.reply?['text']), [
      _alphaSecond,
      _retried,
    ]);
    expect(completed.members.last.previousReplies.single['text'], _partial);

    final sending = [
      (_first, _alpha.agentId, 1),
      (_first, _beta.agentId, 1),
      (_second, _alpha.agentId, 1),
      (_second, _beta.agentId, 1),
      (_second, _beta.agentId, 2),
    ];
    for (final (index, request) in requests.indexed) {
      expect(request.body['stream'], isTrue);
      final recorded = (request.diskGroups.single['runs'] as List).last;
      final claimed = (recorded['members'] as List)
          .where((member) => member['state'] == 'sending')
          .single;
      expect((
        recorded['text'],
        claimed['agentId'],
        claimed['attempt'],
      ), sending[index]);
      final body = jsonEncode(request.body);
      for (final text in privateText) {
        expect(body, isNot(contains(text)));
      }
      expect(body, isNot(contains('"name":"memory_search"')));
    }
    for (final entry in privateState.entries) {
      expect(coldDisk[entry.key], entry.value, reason: entry.key);
    }
    expect(privateChat.activeSessionId, 'private-alpha');
    expect(app.currentSessionId, 'private-alpha');
    expect(app.currentAgentId, _alpha.agentId);
  });

  test('Harness 群成员使用独立宿主会话，停止后保留已收到的正文', () async {
    final folder = await Directory.systemTemp.createTemp('ox-group-host-');
    addTearDown(() => folder.delete(recursive: true));
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final releaseLate = Completer<void>();
    addTearDown(() async {
      if (!releaseLate.isCompleted) releaseLate.complete();
      await host.close(force: true);
    });
    final stop = Completer<String>();
    final lateSent = Completer<void>();
    const stoppedTurnId = '0123456789abcdef0123456789abcdef';
    const privateQuestion = '私聊查询样例';
    const privateReply = '私聊回复样例';
    const visible = '停止前已显示的部分';
    const late = '停止后的迟到正文';
    var sessionCount = 0;
    final turns = <({String bridge, String text})>[];
    host.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final path = request.uri.path;
      final response = request.response;
      if (path == '/v1/sessions' && request.method == 'POST') {
        final bridge = 'oxs_${(++sessionCount).toString().padLeft(16, '0')}';
        response
          ..statusCode = HttpStatus.created
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'ok': true,
              'session': {
                'session_id': bridge,
                'native_session': 'native-$bridge',
              },
            }),
          );
        await response.close();
        return;
      }
      if (path.endsWith('/turns/$stoppedTurnId') &&
          request.method == 'DELETE') {
        response.headers.contentType = ContentType.json;
        response.write('{"ok":true}');
        await response.close();
        if (!stop.isCompleted) stop.complete(path);
        return;
      }
      final target = RegExp(r'^/v1/sessions/(oxs_[0-9]{16})/turns$')
          .firstMatch(path);
      if (target == null || request.method != 'POST' || turns.length >= 4) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final bridge = target.group(1)!;
      turns.add((
        bridge: bridge,
        text: (jsonDecode(body) as Map)['text'] as String,
      ));
      final holding = turns.length == 4;
      if (holding) response.headers.set('x-ox-turn-id', stoppedTurnId);
      response
        ..bufferOutput = false
        ..headers.contentType = ContentType(
          'application',
          'x-ndjson',
          charset: 'utf-8',
        );
      final reply = [
        privateReply,
        _alphaFirst,
        _betaFirst,
        visible,
      ][turns.length - 1];
      void event(String type, String text, int sequence) {
        response.writeln(
          jsonEncode({
            'type': type,
            'session_id': bridge,
            'text': text,
            if (holding) 'event_seq': sequence,
            if (type == 'done') 'native_session': 'native-$bridge',
          }),
        );
      }

      event('text', reply, 1);
      if (holding) {
        await response.flush();
        await releaseLate.future;
        try {
          event('text', late, 2);
          event('done', '$reply$late', 3);
          await response.close();
        } on IOException {
          // 客户端先关闭事件流时，Host 仍完成迟到分片的尝试。
        } finally {
          lateSent.complete();
        }
      } else {
        event('done', reply, 2);
        await response.close();
      }
    });

    final statePath = '${folder.path}/state.json';
    final disk = OxPersistenceService(filePath: statePath);
    final harness = OxHarnessService.fromStatePath(statePath);
    final app = OxAppProviders(persistence: disk, harnessService: harness);
    addTearDown(app.dispose);
    const members = [_alpha, _beta];
    for (final member in members) {
      app.upsertAgent(
        OxAgentSummary(
          id: member.agentId,
          name: member.name,
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:${host.port}',
          harnessAuthType: 'none',
          harnessModel: 'bridge-model',
        ),
      );
    }
    final config = app.resolveHarnessConfig(
      app.activeAgentById(_alpha.agentId)!,
    );
    final privateChat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      seedCardGreeting: false,
    )..createSession('私聊样例', agentId: _alpha.agentId);
    addTearDown(privateChat.dispose);
    final privateOwner = privateChat.activeSessionId;
    expect(
      await privateChat.sendMessageWithActiveConfig(privateQuestion),
      isTrue,
    );
    await _until(
      privateChat,
      () =>
          privateChat.messages.last.text == privateReply &&
          privateChat.messages.last.deliveryState == 'sent',
    );
    final beforeGroup = disk.loadSync()['chatMessages'];

    final groupChat = OxGroupChatController(app);
    addTearDown(groupChat.dispose);
    final group = groupChat.create(title: '宿主讨论组', members: members);
    OxGroupRun lastRun() => groupChat.store.byId(group.id)!.runs.last;
    final owners = <String, String>{};
    groupChat.addListener(() {
      final run = groupChat.store.byId(group.id)!.runs.lastOrNull;
      for (final slot in run?.members ?? const <OxGroupMemberRun>[]) {
        if (groupChat.activeMember(group.id, slot.id) case final runtime?) {
          owners[slot.agentId] = runtime.activeSessionId;
        }
      }
    });
    await _waitForRun(groupChat, group.id, () {
      groupChat.send(group.id, const OxGroupDraft(text: _first));
    });
    expect(turns.map((turn) => turn.text), [privateQuestion, _first, _first]);
    expect({privateOwner, ...owners.values}, hasLength(3));
    expect(turns.map((turn) => turn.bridge).toSet(), hasLength(3));
    for (final (index, member) in members.indexed) {
      final slot = lastRun().members[index];
      final owner = owners[member.agentId]!;
      final bridge = turns[index + 1].bridge;
      final record = await harness.store.read(owner, config.binding);
      expect((record.owner, record.bridge), (owner, bridge));
      expect(record.nativeSession, 'native-$bridge');
      expect(slot.state, OxGroupMemberState.complete);
      expect(slot.reply?['nativeSession'], record.nativeSession);
    }
    expect(await harness.bridgeOf(privateOwner, config), turns.first.bridge);

    groupChat.send(group.id, const OxGroupDraft(text: _second));
    final held = lastRun();
    final member = held.members.first;
    await _until(
      groupChat,
      () =>
          groupChat.activeMember(group.id, member.id)?.messages.last.text ==
          visible,
    );
    expect(turns.last.bridge, turns[1].bridge);
    final envelope = jsonDecode(turns.last.text.split('\n').last) as Map;
    expect(envelope['current_user'], _second);
    expect(envelope['history'], [
      {'role': 'user', 'content': '[群成员「乙成员」的历史发言]\n$_betaFirst'},
    ]);

    groupChat.cancel(group.id, held.id);
    expect(
      await stop.future.timeout(const Duration(seconds: 8)),
      '/v1/sessions/${turns[1].bridge}/turns/$stoppedTurnId',
    );
    releaseLate.complete();
    await lateSent.future.timeout(const Duration(seconds: 8));
    await _until(groupChat, () => !groupChat.isRunning(group.id));
    final coldDisk = disk.loadSync();
    final cold = OxGroupConversationStore()..restoreSync(coldDisk);
    final cancelled = cold.byId(group.id)!.runs.last;
    expect(
      cancelled.members.map((slot) => slot.state),
      everyElement(OxGroupMemberState.cancelled),
    );
    expect(cancelled.members.first.reply?['text'], visible);
    expect(cancelled.members.last.reply, isNull);
    expect(turns, hasLength(4));
    expect(sessionCount, 3);
    expect(coldDisk['chatMessages'], beforeGroup);
    expect(privateChat.activeSessionId, privateOwner);
  });
}

List<(Object?, Object?)> _dialog(_Request request) => [
  for (final row in (request.body['messages'] as List).cast<Map>())
    if (row['role'] != 'system') (row['role'], row['content']),
];

Future<void> _until(ChangeNotifier notifier, bool Function() ready) async {
  final observed = Completer<void>();
  void check() {
    if (!observed.isCompleted && ready()) observed.complete();
  }

  notifier.addListener(check);
  try {
    check();
    await observed.future.timeout(const Duration(seconds: 8));
  } finally {
    notifier.removeListener(check);
  }
}

Future<void> _waitForRun(
  OxGroupChatController chat,
  String id,
  void Function() run,
) async {
  final settled = Completer<void>();
  var started = false;
  void observe() {
    if (chat.isRunning(id)) {
      started = true;
    } else if (started && !settled.isCompleted) {
      settled.complete();
    }
  }

  chat.addListener(observe);
  try {
    run();
    observe();
    expect(started, isTrue);
    await settled.future.timeout(const Duration(seconds: 8));
    expect(chat.problem(id), isNull);
  } finally {
    chat.removeListener(observe);
  }
}
