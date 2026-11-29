import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_sessions.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';

const _agent = 'agent';
const _owner = 's_local';
const _turn = '0123456789abcdef0123456789abcdef';
const _done = '本轮完成';
const _timeout = Duration(seconds: 6);
const _first = OxHarnessHistoryRow(id: 'm1', role: 'user', content: 'orchid');
const _reply = OxHarnessHistoryRow(
  id: 'r1',
  role: 'assistant',
  content: _done,
  turn: 'm1',
  finalRow: true,
);
const _second = OxHarnessHistoryRow(id: 'm2', role: 'user', content: 'orchid');
const _short = OxMemoryRecord(
  id: 'source_short',
  layer: OxMemoryLayer.l0,
  agentId: _agent,
  sourceSession: _owner,
  sourceTurnId: 'original',
  content: 'orchid 在窗台上',
);
final _long = OxMemoryRecord(
  id: 'source_long',
  layer: OxMemoryLayer.l2,
  agentId: _agent,
  sourceSession: _owner,
  content: 'orchid 在暖房。${'养护' * 1200}',
  history: const [
    (
      number: 2,
      content: 'orchid 在房间。',
      sourceSession: _owner,
      sourceTurnId: '',
      sourceMessageDigest: '',
      updatedAt: '',
      dreaming: null,
    ),
  ],
);

OxHarnessMemorySnapshot _selection(Iterable<OxMemoryRecord> records) =>
    OxHarnessMemory.select(
      agentId: _agent,
      sessionId: _owner,
      scope: OxHarnessMemoryScope.session,
      query: 'orchid',
      records: records,
      allowedTurns: const {
        _owner: {'original'},
      },
      conversationText: const {},
    );

class _RejectCompletionStore extends OxHarnessFileConversationStore {
  _RejectCompletionStore(super.rootDirectory);

  @override
  Future<void> write(OxHarnessConversation conversation) async {
    if (conversation.pending?['generated'] != null) {
      throw const FileSystemException('回执保存失败');
    }
    await super.write(conversation);
  }
}

void main() {
  late HttpServer server;
  late Directory root;
  late OxHarnessFileConversationStore store;
  late OxHarnessSessions sessions;
  late OxHarnessConnectionConfig config;
  late OxHarnessMemorySnapshot selection;
  late List<Map<String, dynamic>> bodies;
  late List<String> bridges;
  late int replays;
  late int created;
  late int capability;
  late bool sequenced;
  FutureOr<bool> Function(int count)? shouldExpire;

  void event(
    HttpResponse response,
    String bridge,
    String type,
    String text,
    int seq,
  ) {
    response.writeln(
      jsonEncode({
        'type': type,
        'session_id': bridge,
        'text': text,
        if (sequenced) 'event_seq': seq,
      }),
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox_harness_receipts_');
    store = OxHarnessFileConversationStore(root);
    sessions = OxHarnessSessions(store);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: 'http://127.0.0.1:${server.port}',
      authType: 'none',
    );
    selection = _selection([_short, _long]);
    bodies = [];
    bridges = [];
    replays = 0;
    created = 0;
    capability = 1;
    sequenced = false;
    shouldExpire = null;
    server.listen((request) async {
      final input = await utf8.decoder.bind(request).join();
      final path = request.uri.path;
      final response = request.response;
      if (path == '/v1/health') {
        response.write(
          jsonEncode({
            'version': 'test',
            'memory_context': capability,
            'harnesses': {
              'claude': {'found': true, 'version': '1'},
            },
          }),
        );
      } else if (path == '/v1/sessions') {
        response.statusCode = 201;
        response.write(
          jsonEncode({
            'session': {'session_id': 'oxs_${++created}'},
          }),
        );
      } else if (path.endsWith('/turns')) {
        final bridge = request.uri.pathSegments[2];
        bridges.add(bridge);
        bodies.add(jsonDecode(input) as Map<String, dynamic>);
        if (await shouldExpire?.call(bodies.length) ?? false) {
          response.statusCode = 404;
        } else if (sequenced) {
          response.headers.set('x-ox-turn-id', _turn);
          event(response, bridge, 'text', '部分正文', 1);
        } else {
          event(response, bridge, 'done', _done, 0);
        }
      } else if (path.endsWith('/turns/$_turn')) {
        final bridge = request.uri.pathSegments[2];
        replays++;
        response.headers.set('x-ox-turn-id', _turn);
        if (request.uri.queryParameters['after'] == '0') {
          event(response, bridge, 'text', '部分正文', 1);
        }
        event(response, bridge, 'done', _done, 2);
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  OxHarnessTurnHandle send(
    List<OxHarnessHistoryRow> rows,
    List<Object> outcomes, {
    void Function(
      String bridge,
      String turn,
      String attempt,
      String connection,
    )?
    onReplay,
    void Function(int sequence)? onSequence,
    Future<void> Function(OxHarnessCall)? prepareMemory,
  }) => OxHarnessTransport().turn(
    config: config,
    sessions: sessions,
    owner: _owner,
    userId: rows.last.id,
    rows: rows,
    callbacks: OxHarnessTurnCallbacks(
      prepareMemory: prepareMemory,
      provideMemory: () => selection,
      onMemoryReceipt: outcomes.add,
      onDone: (_, _) => outcomes.add('done'),
      onError: outcomes.add,
      onReplayConfirmed: onReplay,
      onSequence: onSequence,
    ),
  );

  test('实际发送的原文版本随成功回执保存，已确认的摘录不重复', () async {
    final outcomes = <Object>[];
    await send([_first], outcomes).done.timeout(_timeout);
    expect(outcomes, [isA<OxHarnessMemoryReceipt>(), 'done']);
    final receipt = outcomes.first as OxHarnessMemoryReceipt;
    expect(receipt.owner, _agent);
    expect(receipt.scope, OxHarnessMemoryScope.session);
    expect(bodies.single['memory_context'], {
      'records': [
        for (final excerpt in selection.excerpts)
          {
            'id': excerpt.id,
            'layer': excerpt.layer,
            'content': excerpt.content,
          },
      ],
    });
    expect(
      receipt.sources.map((source) => source.id),
      selection.excerpts.map((excerpt) => excerpt.id),
    );
    final sources = {for (final source in receipt.sources) source.id: source};
    for (final record in [_short, _long]) {
      final source = sources[record.id]!;
      expect(source.matches(record), isTrue);
      expect(source.excerpt, record == _long);
    }
    final conversation = await sessions.read(_owner, config);
    expect(conversation.pending!['generated'], isA<String>());
    expect(conversation.pending!['memory_receipt'], receipt.toJson());
    final stored =
        await root
                .list(recursive: true)
                .where((entry) => entry is File && entry.path.endsWith('.json'))
                .single
            as File;
    final json = await stored.readAsString();
    for (final excerpt in selection.excerpts) {
      expect(json, isNot(contains(excerpt.content)));
    }
    expect(json, isNot(contains(_long.content)));

    outcomes.clear();
    await send([_first, _reply, _second], outcomes).done.timeout(_timeout);
    expect(bridges.toSet(), hasLength(1));
    expect(bodies.last, isNot(contains('memory_context')));
    expect(outcomes, ['done']);
  });

  for (final legacy in [false, true]) {
    test('冷恢复读取同一尝试的回执（旧记录：$legacy）', () async {
      sequenced = true;
      final outcomes = <Object>[];
      late OxHarnessReplay replay;
      late final OxHarnessTurnHandle initial;
      initial = send(
        [_first],
        outcomes,
        onReplay: (bridge, turn, attempt, connection) {
          replay = OxHarnessReplay(
            owner: _owner,
            agent: _agent,
            user: _first.id,
            reply: _reply.id,
            bridge: bridge,
            turn: turn,
            attempt: attempt,
            connection: connection,
          );
        },
        onSequence: (sequence) {
          replay.seen = sequence;
          initial.detach();
        },
      );
      await initial.done.timeout(_timeout);
      expect(outcomes, isEmpty);
      final original = selection.receiptFor(selection.excerpts)!.toJson();
      if (legacy) {
        final record = await sessions.read(_owner, config);
        await store.write(record..pending!.remove('memory_receipt'));
      }

      final restored = OxHarnessReplay.fromJson(
        jsonDecode(jsonEncode(replay)),
      )!;
      final reloaded = OxHarnessSessions(OxHarnessFileConversationStore(root));
      final handle = OxHarnessTransport().resume(
        config: config,
        sessions: reloaded,
        replay: restored,
        stillOwned: () => true,
        callbacks: OxHarnessTurnCallbacks(
          provideMemory: () => throw StateError('从原轮次恢复'),
          onMemoryReceipt: (receipt) => outcomes.add(receipt.toJson()),
          onDone: (_, _) => outcomes.add('done'),
          onError: outcomes.add,
        ),
      );
      await handle.done.timeout(_timeout);
      expect(replays, 1);
      expect(bodies, hasLength(1));
      expect(outcomes, [if (!legacy) original, 'done']);
    });
  }

  test('实时断流续接后回执仍对应首次发送的来源', () async {
    sequenced = true;
    final outcomes = <Object>[];
    await send([_first], outcomes).done.timeout(_timeout);
    expect(bodies, hasLength(1));
    expect(replays, 1);
    expect(outcomes, [isA<OxHarnessMemoryReceipt>(), 'done']);
    expect(
      (outcomes.first as OxHarnessMemoryReceipt).toJson(),
      selection.receiptFor(selection.excerpts)!.toJson(),
    );
  });

  test('404 后只为重新发送并完成的来源交付回执', () async {
    shouldExpire = (count) {
      if (count != 1) return false;
      selection = _selection([_short]);
      return true;
    };
    final outcomes = <Object>[];
    await send([_first], outcomes).done.timeout(_timeout);
    expect(bridges.toSet(), hasLength(2));
    expect((bodies.first['memory_context']['records'] as List), hasLength(2));
    expect((bodies.last['memory_context']['records'] as List), hasLength(1));
    expect(outcomes, [isA<OxHarnessMemoryReceipt>(), 'done']);
    final receipt = outcomes.first as OxHarnessMemoryReceipt;
    expect(receipt.sources.single.id, _short.id);
  });

  test('旧轮迟到的 404 不清除同一桥接上的新轮回执', () async {
    final outcomes = <Object>[];
    final memory = selection;
    selection = memory.withoutSharing();
    await send([_first], outcomes).done.timeout(_timeout);
    selection = memory;

    final reached = Completer<void>();
    final release = Completer<void>();
    shouldExpire = (count) async {
      if (count != 2) return false;
      reached.complete();
      await release.future;
      return true;
    };
    final previous = <Object>[];
    final old = send([_first, _reply, _second], previous);
    const third = OxHarnessHistoryRow(
      id: 'm3',
      role: 'user',
      content: 'orchid',
    );
    try {
      await reached.future.timeout(_timeout);
      outcomes.clear();
      await send([
        _first,
        _reply,
        _second,
        third,
      ], outcomes).done.timeout(_timeout);
      expect(outcomes, [isA<OxHarnessMemoryReceipt>(), 'done']);
    } finally {
      release.complete();
    }
    await old.done.timeout(_timeout);
    expect(previous, ['Harness 任务归属已改变']);
    expect(bodies, hasLength(3));
    expect(bridges.toSet(), hasLength(1));
    final conversation = await sessions.read(_owner, config);
    expect(conversation.pendingUser, third.id);
    final receipt = outcomes.first as OxHarnessMemoryReceipt;
    expect(conversation.pending!['memory_receipt'], receipt.toJson());
  });

  test('完成摘要保存失败时不交付记忆回执', () async {
    sessions = OxHarnessSessions(_RejectCompletionStore(root));
    final outcomes = <Object>[];
    await send([_first], outcomes).done.timeout(_timeout);
    expect(bodies.single, contains('memory_context'));
    expect(outcomes, [contains('回执保存失败')]);
  });

  test('桥接缺少记忆能力或本轮关闭授权时仅交付完成事件', () async {
    final outcomes = <Object>[];
    Future<void> prepare(OxHarnessCall _) async => fail('该轮无法共享记忆');
    capability = 0;
    await send(
      [_first],
      outcomes,
      prepareMemory: prepare,
    ).done.timeout(_timeout);
    capability = 1;
    selection = selection.withoutSharing();
    await send(
      [_first, _reply, _second],
      outcomes,
      prepareMemory: prepare,
    ).done.timeout(_timeout);
    expect(bodies, hasLength(2));
    expect(bodies, everyElement(isNot(contains('memory_context'))));
    expect(outcomes, ['done', 'done']);
  });

  test('停止时取消本地记忆准备，本轮尚未建立远端会话', () async {
    final entered = Completer<void>();
    final cancelled = Completer<void>();
    final outcomes = <Object>[];
    final handle = send(
      [_first],
      outcomes,
      prepareMemory: (call) async {
        final token = call.attachCancelHook(cancelled.complete);
        entered.complete();
        try {
          await cancelled.future;
        } finally {
          call.detachCancelHook(token);
        }
      },
    );
    await entered.future.timeout(_timeout);
    handle.cancel();
    await handle.done.timeout(_timeout);
    expect(cancelled.isCompleted, isTrue);
    expect(created, 0);
    expect(bodies, isEmpty);
    expect(outcomes, isEmpty);
  });
}
