import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/harness/harness_sessions.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

OxHarnessHistoryRow _row(
  String id,
  String role,
  String content, {
  String turn = '',
  bool finalRow = false,
}) =>
    OxHarnessHistoryRow(
      id: id,
      role: role,
      content: content,
      turn: turn,
      finalRow: finalRow,
    );

void main() {
  group('SHA-256 与原生实现一致', () {
    test('空串与已知向量', () {
      expect(
        OxHarnessDigest.sha256Hex(''),
        'e3b0c44298fc1c149afbf4c8996fb924'
        '27ae41e4649b934ca495991b7852b855',
      );
      expect(
        OxHarnessDigest.sha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223'
        'b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        OxHarnessDigest.sha256Hex('中文归属'),
        OxHarnessDigest.sha256HexBytes(utf8.encode('中文归属')),
      );
    });

    test('增量摘要与一次性摘要结果一致', () {
      final data = utf8.encode('分片喂入的附件内容' * 40);
      final incremental = OxHarnessDigest.createIncremental();
      for (var i = 0; i < data.length; i += 7) {
        final end = i + 7 > data.length ? data.length : i + 7;
        incremental.add(data.sublist(i, end));
      }
      expect(incremental.hex, OxHarnessDigest.sha256HexBytes(data));
    });

    test('跨块边界的长度也能正确摘要', () {
      for (final length in <int>[0, 1, 55, 56, 63, 64, 65, 127, 128, 1000]) {
        final data = List<int>.generate(length, (i) => i & 0xff);
        final incremental = OxHarnessDigest.createIncremental();
        incremental.add(data);
        expect(
          incremental.hex,
          OxHarnessDigest.sha256HexBytes(data),
          reason: '长度 $length',
        );
      }
    });
  });

  group('连接指纹', () {
    test('尾部斜杠不影响指纹，协议头属于地址的一部分', () {
      const withSlash = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787/',
        token: 't',
      );
      const withoutSlash = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
      );
      // 与原生实现一致：只去掉尾部斜杠，地址原文参与指纹。
      expect(withSlash.binding, withoutSlash.binding);
      expect(withSlash.binding, matches(RegExp(r'^[a-f0-9]{64}$')));

      const bare = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: '127.0.0.1:8787',
        token: 't',
      );
      expect(bare.binding, isNot(withSlash.binding));
      // 请求前缀仍会补齐协议头。
      expect(bare.normalizedEndpoint, 'http://127.0.0.1:8787');
    });

    test('后端、令牌、工作目录、模型或 agent 变化都会换指纹', () {
      const base = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
        cwd: '/work',
        model: 'm',
        agent: 'a',
      );
      final variants = <OxHarnessConnectionConfig>[
        const OxHarnessConnectionConfig(
          harness: 'opencode',
          endpoint: 'http://127.0.0.1:8787',
          token: 't',
          cwd: '/work',
          model: 'm',
          agent: 'a',
        ),
        const OxHarnessConnectionConfig(
          harness: 'claude',
          endpoint: 'http://127.0.0.1:8787',
          token: 't2',
          cwd: '/work',
          model: 'm',
          agent: 'a',
        ),
        const OxHarnessConnectionConfig(
          harness: 'claude',
          endpoint: 'http://127.0.0.1:8787',
          token: 't',
          cwd: '/other',
          model: 'm',
          agent: 'a',
        ),
        const OxHarnessConnectionConfig(
          harness: 'claude',
          endpoint: 'http://127.0.0.1:8787',
          token: 't',
          cwd: '/work',
          model: 'm2',
          agent: 'a',
        ),
        const OxHarnessConnectionConfig(
          harness: 'claude',
          endpoint: 'http://127.0.0.1:8787',
          token: 't',
          cwd: '/work',
          model: 'm',
          agent: 'a2',
        ),
      ];
      for (final variant in variants) {
        expect(variant.binding, isNot(base.binding));
      }
    });
  });

  group('鉴权头', () {
    test('bearer / header / custom / none 四种方式', () {
      const bearer = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'h',
        token: 'abc',
      );
      expect(bearer.authHeaders(), <String, String>{
        'Authorization': 'Bearer abc',
      });

      const header = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'h',
        token: 'abc',
        authType: 'header',
        headerName: 'X-API-Key',
      );
      expect(header.authHeaders(), <String, String>{'X-API-Key': 'abc'});

      const custom = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'h',
        authType: 'custom',
        customHeaders: <String, String>{'X-Token': 'v'},
      );
      expect(custom.authHeaders(), <String, String>{'X-Token': 'v'});

      const none = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'h',
        token: 'abc',
        authType: 'none',
      );
      expect(none.authHeaders(), isEmpty);
    });

    test('key 池按顺序轮换', () {
      const pooled = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'h',
        keyPool: <String>['k1', 'k2'],
      );
      expect(pooled.authHeaders(rotationIndex: 0)['Authorization'],
          'Bearer k1');
      expect(pooled.authHeaders(rotationIndex: 1)['Authorization'],
          'Bearer k2');
      expect(pooled.authHeaders(rotationIndex: 2)['Authorization'],
          'Bearer k1');
    });
  });

  group('会话游标', () {
    test('首轮把整段历史作为上下文发送', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      final prompt = conversation.prepare(
        rows: <OxHarnessHistoryRow>[
          _row('m1', 'user', '第一问'),
          _row('m2', 'assistant', '第一答', turn: 'm1', finalRow: true),
          _row('m3', 'user', '第二问'),
        ],
        userId: 'm3',
        system: '系统提示',
      );

      expect(prompt, contains('[OrionekoX 宿主上下文'));
      final envelope = _envelopeOf(prompt);
      expect(envelope['current_user'], '第二问');
      expect(envelope['history'], hasLength(2));
      expect(conversation.inputRows, <String>['m1', 'm2', 'm3']);
      expect(conversation.pending, isNotNull);
      expect(conversation.pendingAttempt, isNotEmpty);
    });

    test('当前输入不在持久历史中时拒绝发送', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      expect(
        () => conversation.prepare(
          rows: <OxHarnessHistoryRow>[_row('m1', 'user', '问')],
          userId: 'missing',
          system: '',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('重复历史标识被拒绝', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      expect(
        () => conversation.prepare(
          rows: <OxHarnessHistoryRow>[
            _row('m1', 'user', '问'),
            _row('m1', 'user', '问'),
          ],
          userId: 'm1',
          system: '',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('已确认的历史不重复发送，只发当前输入', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      conversation.acknowledged = <String, String>{
        'm1': _row('m1', 'user', '第一问').digest,
        'm2': _row('m2', 'assistant', '第一答', turn: 'm1', finalRow: true)
            .digest,
      };
      conversation.systemHash = OxHarnessDigest.sha256Hex('系统提示');

      final prompt = conversation.prepare(
        rows: <OxHarnessHistoryRow>[
          _row('m1', 'user', '第一问'),
          _row('m2', 'assistant', '第一答', turn: 'm1', finalRow: true),
          _row('m3', 'user', '第二问'),
        ],
        userId: 'm3',
        system: '系统提示',
      );

      expect(prompt, '第二问');
      expect(conversation.inputRows, <String>['m3']);
    });

    test('历史被改写时丢弃旧会话并记录到 previous', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      conversation.nativeSession = 'native-1';
      conversation.acknowledged = <String, String>{
        'm1': _row('m1', 'user', '原始问题').digest,
      };

      conversation.prepare(
        rows: <OxHarnessHistoryRow>[
          _row('m1', 'user', '被编辑过的问题'),
          _row('m2', 'user', '第二问'),
        ],
        userId: 'm2',
        system: '',
      );

      expect(conversation.bridge, isEmpty);
      expect(conversation.nativeSession, isEmpty);
      expect(conversation.previous, hasLength(1));
      expect(conversation.previous.first['bridge'], 'oxs_aaaaaaaaaaaaaaaa');
    });

    test('上一轮已确认完成时把回执并入已确认集合', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      final rows = <OxHarnessHistoryRow>[
        _row('m1', 'user', '第一问'),
        _row('m2', 'assistant', '第一答', turn: 'm1', finalRow: true),
        _row('m3', 'user', '第二问'),
      ];
      conversation.prepare(rows: rows.sublist(0, 2), userId: 'm1', system: '');
      conversation.pending!['generated'] =
          OxHarnessDigest.sha256Hex('assistant\u0000第一答');

      final prompt = conversation.prepare(
        rows: rows,
        userId: 'm3',
        system: '',
      );

      expect(conversation.pending, isNotNull);
      expect(conversation.acknowledged.containsKey('m2'), isTrue);
      // 历史已全部确认、system 未变、无未确认轮次，因此只发当前输入。
      expect(prompt, '第二问');
      expect(conversation.inputRows, <String>['m3']);
    });

    test('未确认的上一轮会带上恢复提示', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      conversation.prepare(
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '第一问')],
        userId: 'm1',
        system: '',
      );

      final prompt = conversation.prepare(
        rows: <OxHarnessHistoryRow>[
          _row('m1', 'user', '第一问'),
          _row('m2', 'user', '第二问'),
        ],
        userId: 'm2',
        system: '',
      );

      final envelope = _envelopeOf(prompt);
      expect(envelope['recovery_notice'], contains('可能已经执行工具'));
    });

    test('旧版会话清空 system 时更换原生会话', () {
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      conversation.acknowledged = <String, String>{
        'm1': _row('m1', 'user', '第一问').digest,
      };
      conversation.systemHash = OxHarnessDigest.sha256Hex('旧提示');

      final prompt = conversation.prepare(
        rows: <OxHarnessHistoryRow>[
          _row('m1', 'user', '第一问'),
          _row('m2', 'user', '第二问'),
        ],
        userId: 'm2',
        system: '',
      );

      final envelope = _envelopeOf(prompt);
      expect(envelope['host_context_update'], isNull);
      expect(envelope['history'], [{'role': 'user', 'content': '第一问'}]);
      expect(conversation.bridge, isEmpty);
      expect(conversation.previous.single['bridge'], 'oxs_aaaaaaaaaaaaaaaa');
    });

    test('模板未变时更新渲染变量，并继续原生会话', () {
      const template = '日期 {{current_date}}';
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64)
            ..bridge = 'oxs_aaaaaaaaaaaaaaaa'
            ..systemHash = OxHarnessDigest.sha256Hex('日期 2026-11-26')
            ..systemRevision = OxHarnessDigest.sha256Hex(template);
      final prompt = conversation.prepare(
        rows: [_row('m1', 'user', '今天')],
        userId: 'm1',
        system: '日期 2026-11-27',
        systemTemplate: template,
      );
      expect(_envelopeOf(prompt)['host_context_update'], '日期 2026-11-27');
      expect(conversation.bridge, 'oxs_aaaaaaaaaaaaaaaa');
      expect(conversation.previous, isEmpty);
    });

    test('升级提示词版本指纹时，相同系统消息继续原生会话', () {
      const current = '为读者整理资料，日期 2026-11-27';
      const revision = '为读者整理资料，日期 {{current_date}}';
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'b' * 64)
            ..bridge = 'oxs_aaaaaaaaaaaaaaaa'
            ..systemHash = OxHarnessDigest.sha256Hex(current)
            ..systemRevision = OxHarnessDigest.sha256Hex(
              '为{{user_nickname}}整理资料，日期 {{current_date}}',
            );

      final prompt = conversation.prepare(
        rows: [_row('m1', 'user', '继续')],
        userId: 'm1',
        system: current,
        systemTemplate: revision,
      );
      expect(prompt, '继续');
      expect(conversation.bridge, 'oxs_aaaaaaaaaaaaaaaa');
      expect(conversation.systemRevision, OxHarnessDigest.sha256Hex(revision));
    });
  });

  group('远端回放记录', () {
    const turn = '0123456789abcdef0123456789abcdef';
    const request = 'abcdef0123456789abcdef0123456789';
    final legacy = <String, dynamic>{
      'owner': 'conversation',
      'agent': 'agent',
      'user': 'question',
      'reply': 'answer',
      'bridge': 'bridge-42',
      'attempt': 'attempt',
      'connection': 'a' * 64,
      'turn': turn,
      'seen': 7,
    };

    test('保留旧回放形状与互斥的轮次标识', () {
      final replay = OxHarnessReplay.fromJson(legacy)!;
      expect(replay.lastSyncedAtMs, isNull);
      expect(replay.toJson(), legacy);

      final waiting = <String, dynamic>{
        ...legacy,
        'request_id': request,
        'seen': 0,
      }..remove('turn');
      final pending = OxHarnessReplay.fromJson(waiting)!;
      expect(pending.turn, isEmpty);
      expect(pending.requestId, request);
      expect(pending.lastSyncedAtMs, isNull);
      expect(pending.toJson(), waiting);
      expect(OxHarnessReplay.fromJson({...waiting, 'turn': turn}), isNull);
      expect(OxHarnessReplay.fromJson({...waiting, 'seen': 1}), isNull);
      expect(
        OxHarnessReplay.fromJson({...waiting}..remove('request_id')),
        isNull,
      );
    });

    test('同步时间往返持久化，不能读取的时间保留未知状态', () {
      const time = 1780000000000;
      final saved = <String, dynamic>{...legacy, 'last_synced_at_ms': time};
      final replay = OxHarnessReplay.fromJson(jsonDecode(jsonEncode(saved)))!;
      expect(replay.lastSyncedAtMs, time);
      expect(replay.toJson(), saved);

      for (final bad in [
        null,
        0,
        -1,
        '$time',
        time.toDouble(),
        true,
        8640000000000001,
      ]) {
        final restored = OxHarnessReplay.fromJson({
          ...legacy,
          'last_synced_at_ms': bad,
        })!;
        expect(restored.lastSyncedAtMs, isNull, reason: '$bad');
        expect(restored.toJson(), legacy);
      }
    });

    test('同步时间只接受正数并且单调前进，连接回绑保留已有时间', () {
      final replay = OxHarnessReplay(
        owner: 'conversation',
        agent: 'agent',
        user: 'question',
        reply: 'answer',
        bridge: 'bridge-42',
        turn: turn,
        attempt: 'attempt',
        connection: 'a' * 64,
        watchSourceBinding: 'local-source',
        seen: 7,
      );
      replay.noteSync(DateTime.fromMillisecondsSinceEpoch(-1));
      replay.noteSync(DateTime.fromMillisecondsSinceEpoch(0));
      expect(replay.lastSyncedAtMs, isNull);
      final later = DateTime.utc(2026, 6, 1);
      replay.noteSync(later);
      replay.noteSync(later.subtract(const Duration(seconds: 5)));
      expect(replay.lastSyncedAtMs, later.millisecondsSinceEpoch);

      final rebound = replay.rebind('d' * 64);
      expect(rebound.watchSourceBinding, isEmpty);
      expect(rebound.toJson(), {...replay.toJson(), 'connection': 'd' * 64});
      final newest = later.add(const Duration(milliseconds: 1));
      rebound.noteSync(newest);
      expect(rebound.lastSyncedAtMs, newest.millisecondsSinceEpoch);
      expect(replay.lastSyncedAtMs, later.millisecondsSinceEpoch);
    });
  });

  group('会话记录持久化', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ox_harness_sessions_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('文件存储按归属分目录并可重新读取', () async {
      final store = OxHarnessFileConversationStore(tempDir);
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'c' * 64);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      conversation.nativeSession = 'native-9';
      conversation.systemRevision = OxHarnessDigest.sha256Hex('日期 {{current_date}}');
      await store.write(conversation);

      final reloaded = await store.read('chat-1', 'c' * 64);
      expect(reloaded.bridge, 'oxs_aaaaaaaaaaaaaaaa');
      expect(reloaded.nativeSession, 'native-9');
      expect(reloaded.systemRevision, conversation.systemRevision);

      final files = await tempDir
          .list(recursive: true)
          .where((entity) => entity is File)
          .toList();
      expect(files, hasLength(1));
      expect(files.first.path, endsWith('${'c' * 64}.json'));
    });

    test('不同对话的游标互不影响', () async {
      final store = OxHarnessFileConversationStore(tempDir);
      final first = OxHarnessConversation(owner: 'chat-1', binding: 'd' * 64);
      first.bridge = 'oxs_1111111111111111';
      final second = OxHarnessConversation(owner: 'chat-2', binding: 'd' * 64);
      second.bridge = 'oxs_2222222222222222';
      await store.write(first);
      await store.write(second);

      expect((await store.read('chat-1', 'd' * 64)).bridge,
          'oxs_1111111111111111');
      expect((await store.read('chat-2', 'd' * 64)).bridge,
          'oxs_2222222222222222');
    });

    test('不同对话各自落在自己的目录，互不读取', () async {
      final store = OxHarnessFileConversationStore(tempDir);
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'e' * 64);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      await store.write(conversation);

      // 另一对话读同一指纹：目录不同，得到空记录而不是别人的游标。
      final other = await store.read('chat-2', 'e' * 64);
      expect(other.bridge, isEmpty);
    });

    test('记录归属被改写后读取失败', () async {
      final store = OxHarnessFileConversationStore(tempDir);
      final conversation =
          OxHarnessConversation(owner: 'chat-1', binding: 'f' * 64);
      await store.write(conversation);

      // 把记录内容改成另一个归属，模拟文件被替换。
      final ownerDirectory = Directory(
        '${tempDir.path}${Platform.pathSeparator}'
        '${OxHarnessDigest.sha256Hex('chat-1')}',
      );
      final file = File(
        '${ownerDirectory.path}${Platform.pathSeparator}${'f' * 64}.json',
      );
      final tampered = jsonDecode(await file.readAsString())
          as Map<String, dynamic>;
      tampered['owner'] = 'chat-9';
      await file.writeAsString(jsonEncode(tampered));

      expect(
        () => store.read('chat-1', 'f' * 64),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('会话门面完成绑定、回执、失效与原生标识更新', () async {
      final store = OxHarnessMemoryConversationStore();
      final sessions = OxHarnessSessions(store);
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
      );
      final rows = <OxHarnessHistoryRow>[_row('m1', 'user', '问')];

      final prepared = await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: rows,
        userId: 'm1',
        system: '',
      );
      expect(prepared.bridge, isEmpty);

      await sessions.bind(
        owner: 'chat-1',
        config: config,
        userId: 'm1',
        attempt: prepared.attempt,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        nativeSession: 'native-1',
      );
      expect(await sessions.read('chat-1', config).then((c) => c.bridge),
          'oxs_aaaaaaaaaaaaaaaa');

      await sessions.generated(
        owner: 'chat-1',
        config: config,
        userId: 'm1',
        attempt: prepared.attempt,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        text: '答',
      );
      final afterGenerated = await sessions.read('chat-1', config);
      expect(afterGenerated.pending!['generated'], isNotNull);

      await sessions.nativeId(
        owner: 'chat-1',
        config: config,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        nativeSession: 'native-2',
      );
      expect((await sessions.read('chat-1', config)).nativeSession, 'native-2');

      await sessions.expired(
        owner: 'chat-1',
        config: config,
        expected: 'oxs_aaaaaaaaaaaaaaaa',
      );
      final afterExpired = await sessions.read('chat-1', config);
      expect(afterExpired.bridge, isEmpty);
      expect(afterExpired.previous, hasLength(1));
    });

    test('绑定时的任务归属不符会被拒绝', () async {
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
      );
      await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '问')],
        userId: 'm1',
        system: '',
      );

      expect(
        () => sessions.bind(
          owner: 'chat-1',
          config: config,
          userId: 'm1',
          attempt: 'wrong-attempt',
          bridge: 'oxs_aaaaaaaaaaaaaaaa',
          nativeSession: '',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('非法桥接会话标识被拒绝', () async {
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
      );
      final prepared = await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '问')],
        userId: 'm1',
        system: '',
      );

      expect(
        () => sessions.bind(
          owner: 'chat-1',
          config: config,
          userId: 'm1',
          attempt: prepared.attempt,
          bridge: '../escape',
          nativeSession: '',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });
  });
}

/// 从宿主上下文信封里取出结构化部分。
Map<String, dynamic> _envelopeOf(String prompt) {
  final index = prompt.indexOf('\n');
  final json = index < 0 ? prompt : prompt.substring(index + 1);
  return jsonDecode(json) as Map<String, dynamic>;
}
