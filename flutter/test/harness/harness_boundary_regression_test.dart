import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_sessions.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

/// 可编排的本地桥接替身：按路径与阶段控制响应时机。
class _Bridge {
  _Bridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_Bridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _Bridge(server);
  }

  final HttpServer _server;

  /// 建会话响应是否挂起。
  bool holdCreate = false;

  /// 读会话（GET /v1/sessions/{id}）响应是否挂起。
  bool holdReadSession = false;

  /// 附件回执查询（GET .../attachments/{id}）是否挂起。
  bool holdReceipt = false;

  /// 上传响应是否挂起。
  bool holdUpload = false;

  /// 轮次流在首个事件后是否挂起。
  bool holdStream = false;

  /// 普通响应正文是否挂起（用于验证正文读取超时）。
  bool holdBody = false;

  /// 已上传附件的回执，按附件标识存放。
  final Map<String, Map<String, dynamic>> receipts = <String, Map<String, dynamic>>{};

  /// 回执里是否省略 bytes。
  bool omitReceiptBytes = false;

  /// 回执里是否把 bytes 写成字符串。
  bool stringifyReceiptBytes = false;

  final Completer<void> createReached = Completer<void>();
  final Completer<void> readSessionReached = Completer<void>();
  final Completer<void> receiptReached = Completer<void>();
  final Completer<void> uploadReached = Completer<void>();
  final Completer<void> streamReached = Completer<void>();
  final Completer<void> bodyReached = Completer<void>();
  final Completer<void> release = Completer<void>();

  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async {
    if (!release.isCompleted) release.complete();
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final raw = await request.fold<List<int>>(
      <int>[],
      (buffer, chunk) => buffer..addAll(chunk),
    );
    final path = request.uri.path;

    if (path == '/v1/sessions' && request.method == 'POST') {
      if (!createReached.isCompleted) createReached.complete();
      if (holdCreate) await release.future;
      _counter += 1;
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': 'oxs_${_counter.toString().padLeft(16, '0')}',
          'native_session': '',
        },
      });
      return;
    }

    final attachment = RegExp(
      r'^/v1/sessions/([^/]+)/attachments/([0-9a-f]{64})$',
    ).firstMatch(path);
    if (attachment != null) {
      final id = attachment.group(2)!;
      if (request.method == 'GET') {
        if (!receiptReached.isCompleted) receiptReached.complete();
        if (holdReceipt) await release.future;
        final existing = receipts[id];
        if (existing == null) {
          _json(request, 404, <String, dynamic>{'ok': false});
          return;
        }
        _json(request, 200, <String, dynamic>{
          'ok': true,
          'attachment': _withBytes(existing),
        });
        return;
      }
      if (!uploadReached.isCompleted) uploadReached.complete();
      if (holdUpload) await release.future;
      final record = <String, dynamic>{
        'id': id,
        'sha256': request.headers.value('x-ox-sha256'),
        'bytes': raw.length,
        'source': request.headers.value('x-ox-source'),
        'name': Uri.decodeComponent(request.headers.value('x-ox-name') ?? ''),
        'mime': request.headers.value('x-ox-mime'),
        'kind': request.headers.value('x-ox-kind'),
      };
      receipts[id] = record;
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'attachment': _withBytes(record),
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final sessionId = turn.group(1)!;
      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'text',
          'session_id': sessionId,
          'text': '首段',
        })}\n',
      );
      await request.response.flush();
      if (!streamReached.isCompleted) streamReached.complete();
      if (holdStream) await release.future;
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': sessionId,
          'text': '首段',
          'native_session': 'native-1',
        })}\n',
      );
      await request.response.close();
      return;
    }

    final session = RegExp(r'^/v1/sessions/([^/]+)$').firstMatch(path);
    if (session != null) {
      if (!readSessionReached.isCompleted) readSessionReached.complete();
      if (holdReadSession) await release.future;
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': session.group(1),
          'native_session': '',
        },
      });
      return;
    }

    final context = RegExp(r'^/v1/sessions/([^/]+)/context$').firstMatch(path);
    if (context != null) {
      if (!bodyReached.isCompleted) bodyReached.complete();
      if (holdBody) await release.future;
      _json(request, 200, <String, dynamic>{
        'context': <String, dynamic>{'prompt_tokens': 5, 'context_budget': 10},
      });
      return;
    }

    _json(request, 404, <String, dynamic>{'ok': false, 'error': 'not found'});
  }

  Map<String, dynamic> _withBytes(Map<String, dynamic> record) {
    final out = Map<String, dynamic>.from(record);
    if (omitReceiptBytes) {
      out.remove('bytes');
    } else if (stringifyReceiptBytes) {
      out['bytes'] = '${out['bytes']}';
    }
    return out;
  }

  void _json(HttpRequest request, int code, Map<String, dynamic> payload) {
    request.response.statusCode = code;
    request.response.headers.contentType =
        ContentType('application', 'json', charset: 'utf-8');
    request.response.write(jsonEncode(payload));
    request.response.close();
  }
}

/// 记录终态回调顺序。
class _Outcomes {
  final List<String> values = <String>[];

  OxHarnessTurnCallbacks get callbacks => OxHarnessTurnCallbacks(
        onDone: (_, _) => values.add('done'),
        onError: (_) => values.add('error'),
      );
}

/// 回执写入时抛受控异常的存储。
class _RejectGeneratedStore extends OxHarnessMemoryConversationStore {
  @override
  Future<void> write(OxHarnessConversation conversation) {
    if (conversation.pending?['generated'] != null) {
      throw const FileSystemException('回执写入被拒绝');
    }
    return super.write(conversation);
  }
}

/// 原生会话标识写入时抛受控异常的存储。
class _RejectNativeStore extends OxHarnessMemoryConversationStore {
  @override
  Future<void> write(OxHarnessConversation conversation) {
    if (conversation.nativeSession.isNotEmpty) {
      throw const FileSystemException('原生会话标识写入被拒绝');
    }
    return super.write(conversation);
  }
}

List<OxHarnessHistoryRow> _rows(String id) => <OxHarnessHistoryRow>[
      OxHarnessHistoryRow(id: id, role: 'user', content: '内容'),
    ];

OxHarnessConnectionConfig _configOf(_Bridge bridge) =>
    OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: bridge.baseUrl,
      authType: 'none',
    );

void main() {
  late _Bridge bridge;
  late Directory tempDir;

  setUp(() async {
    bridge = await _Bridge.start();
    tempDir = await Directory.systemTemp.createTemp('ox_harness_boundary_');
  });

  tearDown(() async {
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  group('取消覆盖各阶段', () {
    test('等待建会话响应时取消立即结束且不产生终态', () async {
      bridge.holdCreate = true;
      final outcomes = _Outcomes();
      final handle = OxHarnessTransport().turn(
        config: _configOf(bridge),
        sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
        owner: 'chat-1',
        userId: 'm1',
        rows: _rows('m1'),
        callbacks: outcomes.callbacks,
      );
      await bridge.createReached.future;
      handle.cancel();
      await handle.done.timeout(const Duration(seconds: 2));

      expect(handle.isCancelled, isTrue);
      expect(outcomes.values, isEmpty);
    });

    test('等待读会话响应时取消立即结束', () async {
      bridge.holdReadSession = true;
      final outcomes = _Outcomes();
      final store = OxHarnessMemoryConversationStore();
      final sessions = OxHarnessSessions(store);
      final config = _configOf(bridge);

      // 先建立会话，让下一轮走「读会话」分支（有附件时才读）。
      final prepared = await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: _rows('m1'),
        userId: 'm1',
        system: '',
      );
      await sessions.bind(
        owner: 'chat-1',
        config: config,
        userId: 'm1',
        attempt: prepared.attempt,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        nativeSession: '',
      );

      final file = File('${tempDir.path}${Platform.pathSeparator}n.txt');
      await file.writeAsString('附件');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm2',
        filePath: file.path,
        displayName: 'n.txt',
        kind: 'file',
      );

      final handle = OxHarnessTransport(stagingDirectory: tempDir).turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm2',
        rows: <OxHarnessHistoryRow>[
          const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '内容'),
          const OxHarnessHistoryRow(id: 'm2', role: 'user', content: '带附件'),
        ],
        callbacks: outcomes.callbacks,
        attachments: <String, OxHarnessAttachmentsForRow>{'m2': () => [attachment]},
      );
      await bridge.readSessionReached.future;
      handle.cancel();
      await handle.done.timeout(const Duration(seconds: 2));

      expect(outcomes.values, isEmpty);
    });

    test('等待附件回执时取消立即结束', () async {
      bridge.holdReceipt = true;
      final outcomes = _Outcomes();
      final store = OxHarnessMemoryConversationStore();
      final sessions = OxHarnessSessions(store);
      final config = _configOf(bridge);

      final prepared = await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: _rows('m1'),
        userId: 'm1',
        system: '',
      );
      await sessions.bind(
        owner: 'chat-1',
        config: config,
        userId: 'm1',
        attempt: prepared.attempt,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        nativeSession: '',
      );

      final file = File('${tempDir.path}${Platform.pathSeparator}n.txt');
      await file.writeAsString('附件');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm2',
        filePath: file.path,
        displayName: 'n.txt',
        kind: 'file',
      );

      final handle = OxHarnessTransport(stagingDirectory: tempDir).turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm2',
        rows: <OxHarnessHistoryRow>[
          const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '内容'),
          const OxHarnessHistoryRow(id: 'm2', role: 'user', content: '带附件'),
        ],
        callbacks: outcomes.callbacks,
        attachments: <String, OxHarnessAttachmentsForRow>{'m2': () => [attachment]},
      );
      await bridge.receiptReached.future;
      handle.cancel();
      await handle.done.timeout(const Duration(seconds: 2));

      expect(outcomes.values, isEmpty);
    });

    test('等待上传响应时取消立即结束', () async {
      bridge.holdUpload = true;
      final outcomes = _Outcomes();
      final store = OxHarnessMemoryConversationStore();
      final sessions = OxHarnessSessions(store);
      final config = _configOf(bridge);

      final prepared = await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: _rows('m1'),
        userId: 'm1',
        system: '',
      );
      await sessions.bind(
        owner: 'chat-1',
        config: config,
        userId: 'm1',
        attempt: prepared.attempt,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        nativeSession: '',
      );

      final file = File('${tempDir.path}${Platform.pathSeparator}n.txt');
      await file.writeAsString('附件');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm2',
        filePath: file.path,
        displayName: 'n.txt',
        kind: 'file',
      );

      final handle = OxHarnessTransport(stagingDirectory: tempDir).turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm2',
        rows: <OxHarnessHistoryRow>[
          const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '内容'),
          const OxHarnessHistoryRow(id: 'm2', role: 'user', content: '带附件'),
        ],
        callbacks: outcomes.callbacks,
        attachments: <String, OxHarnessAttachmentsForRow>{'m2': () => [attachment]},
      );
      await bridge.uploadReached.future;
      handle.cancel();
      await handle.done.timeout(const Duration(seconds: 2));

      expect(outcomes.values, isEmpty);
    });

    test('旧阶段释放不会清掉新阶段登记的取消资源', () async {
      // 建会话阶段登记后又释放；随后进入轮次阶段，取消仍能断开轮次连接。
      bridge.holdStream = true;
      final outcomes = _Outcomes();
      final handle = OxHarnessTransport().turn(
        config: _configOf(bridge),
        sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
        owner: 'chat-1',
        userId: 'm1',
        rows: _rows('m1'),
        callbacks: outcomes.callbacks,
      );
      await bridge.streamReached.future;
      handle.cancel();
      await handle.done.timeout(const Duration(seconds: 2));

      expect(outcomes.values, isEmpty);
    });
  });

  group('读取超时覆盖正文', () {
    test('事件流空闲超过读取超时后按一次错误终态结束', () async {
      bridge.holdStream = true;
      final outcomes = _Outcomes();
      final handle =
          OxHarnessTransport(turnReadTimeout: const Duration(milliseconds: 80))
              .turn(
        config: _configOf(bridge),
        sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
        owner: 'chat-1',
        userId: 'm1',
        rows: _rows('m1'),
        callbacks: outcomes.callbacks,
      );
      await bridge.streamReached.future;
      await handle.done.timeout(const Duration(seconds: 3));

      expect(outcomes.values, <String>['error']);
    });

    test('普通响应正文空闲超过读取超时后失败', () async {
      bridge.holdBody = true;
      final transport = OxHarnessTransport(
        contextReadTimeout: const Duration(milliseconds: 80),
      );
      final stopwatch = Stopwatch()..start();
      final result = await transport
          .context(_configOf(bridge), 'oxs_aaaaaaaaaaaaaaaa')
          .timeout(const Duration(seconds: 3));
      stopwatch.stop();

      expect(result.ok, isFalse);
      expect(result.message, contains('超时'));
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('持续有有效分片时按读取超时语义继续接收', () async {
      // 服务端不挂起：分片连续到达，读取超时不应误判。
      final outcomes = _Outcomes();
      final handle =
          OxHarnessTransport(turnReadTimeout: const Duration(seconds: 5)).turn(
        config: _configOf(bridge),
        sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
        owner: 'chat-1',
        userId: 'm1',
        rows: _rows('m1'),
        callbacks: outcomes.callbacks,
      );
      await handle.done.timeout(const Duration(seconds: 5));

      expect(outcomes.values, <String>['done']);
    });
  });

  group('终态唯一性', () {
    test('回执写入失败只报一次错误终态', () async {
      final outcomes = _Outcomes();
      final handle = OxHarnessTransport().turn(
        config: _configOf(bridge),
        sessions: OxHarnessSessions(_RejectGeneratedStore()),
        owner: 'chat-1',
        userId: 'm1',
        rows: _rows('m1'),
        callbacks: outcomes.callbacks,
      );
      await handle.done.timeout(const Duration(seconds: 5));

      expect(outcomes.values, <String>['error']);
    });

    test('原生会话标识写入失败只报一次错误终态', () async {
      final outcomes = _Outcomes();
      final handle = OxHarnessTransport().turn(
        config: _configOf(bridge),
        sessions: OxHarnessSessions(_RejectNativeStore()),
        owner: 'chat-1',
        userId: 'm1',
        rows: _rows('m1'),
        callbacks: outcomes.callbacks,
      );
      await handle.done.timeout(const Duration(seconds: 5));

      expect(outcomes.values, <String>['error']);
    });

    test('正常完成只报一次 done', () async {
      final outcomes = _Outcomes();
      final handle = OxHarnessTransport().turn(
        config: _configOf(bridge),
        sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
        owner: 'chat-1',
        userId: 'm1',
        rows: _rows('m1'),
        callbacks: outcomes.callbacks,
      );
      await handle.done.timeout(const Duration(seconds: 5));

      expect(outcomes.values, <String>['done']);
    });
  });

  group('上下文归属隔离', () {
    test('两个对话的上下文与压缩提示互不覆盖', () async {
      final transport = OxHarnessTransport();
      final first = OxHarnessService(transport: transport);
      final second = OxHarnessService(transport: transport);
      final config = _configOf(bridge);

      for (final entry in <MapEntry<OxHarnessService, String>>[
        MapEntry(first, 'a'),
        MapEntry(second, 'b'),
      ]) {
        final prepared = await entry.key.sessions.prepare(
          owner: entry.value,
          config: config,
          rows: _rows('m1'),
          userId: 'm1',
          system: '',
        );
        await entry.key.sessions.bind(
          owner: entry.value,
          config: config,
          userId: 'm1',
          attempt: prepared.attempt,
          bridge: 'oxs_${entry.value.padLeft(16, '0')}',
          nativeSession: '',
        );
        final result = await entry.key.context(config, entry.value);
        expect(result.ok, isTrue);
      }

      // 两个对话各自持有独立缓存键。
      expect(
        transport.contextKey(config, 'a'),
        isNot(transport.contextKey(config, 'b')),
      );
    });

    test('done 携带的上下文按对话归属回写', () async {
      final transport = OxHarnessTransport();
      final config = _configOf(bridge);
      transport.rememberContext(
        config,
        <String, dynamic>{'should_compact': true},
        owner: 'a',
      );
      transport.rememberContext(
        config,
        <String, dynamic>{'should_compact': false},
        owner: 'b',
      );

      expect(transport.shouldCompact(config, owner: 'a'), isTrue);
      expect(transport.shouldCompact(config, owner: 'b'), isFalse);
    });
  });

  group('附件回执大小校验', () {
    Future<OxHarnessAttachment> attachmentOf() async {
      final file = File('${tempDir.path}${Platform.pathSeparator}s.txt');
      await file.writeAsString('abc');
      return OxHarnessAttachment.describe(
        owner: 'o',
        messageId: 'm',
        filePath: file.path,
        displayName: 's.txt',
        kind: 'file',
      );
    }

    test('缺失 bytes 被拒绝', () async {
      final attachment = await attachmentOf();
      final receipt = attachment.toManifest()..remove('bytes');
      expect(
        () => OxHarnessAttachment.verifyReceipt(receipt, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('bytes 为 null 被拒绝', () async {
      final attachment = await attachmentOf();
      final receipt = attachment.toManifest()..['bytes'] = null;
      expect(
        () => OxHarnessAttachment.verifyReceipt(receipt, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('bytes 为字符串被拒绝', () async {
      final attachment = await attachmentOf();
      final receipt = attachment.toManifest()..['bytes'] = '3';
      expect(
        () => OxHarnessAttachment.verifyReceipt(receipt, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('bytes 为浮点被拒绝', () async {
      final attachment = await attachmentOf();
      final receipt = attachment.toManifest()..['bytes'] = 3.0;
      expect(
        () => OxHarnessAttachment.verifyReceipt(receipt, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('bytes 数值不符被拒绝', () async {
      final attachment = await attachmentOf();
      final receipt = attachment.toManifest()..['bytes'] = 999;
      expect(
        () => OxHarnessAttachment.verifyReceipt(receipt, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('回执缺失被拒绝', () async {
      final attachment = await attachmentOf();
      expect(
        () => OxHarnessAttachment.verifyReceipt(null, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('已上传附件的 GET 回执缺 bytes 时拒绝继续发送', () async {
      bridge.omitReceiptBytes = true;
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = _configOf(bridge);
      final prepared = await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: _rows('m1'),
        userId: 'm1',
        system: '',
      );
      await sessions.bind(
        owner: 'chat-1',
        config: config,
        userId: 'm1',
        attempt: prepared.attempt,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        nativeSession: '',
      );

      final file = File('${tempDir.path}${Platform.pathSeparator}n.txt');
      await file.writeAsString('附件');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm2',
        filePath: file.path,
        displayName: 'n.txt',
        kind: 'file',
      );
      // 预置一条缺 bytes 的回执，让 GET 命中它。
      bridge.receipts[attachment.id] = <String, dynamic>{
        'id': attachment.id,
        'sha256': attachment.sha256,
        'source': attachment.source,
        'name': attachment.name,
        'mime': attachment.mime,
        'kind': attachment.kind,
      };

      final outcomes = _Outcomes();
      final handle = OxHarnessTransport(stagingDirectory: tempDir).turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm2',
        rows: <OxHarnessHistoryRow>[
          const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '内容'),
          const OxHarnessHistoryRow(id: 'm2', role: 'user', content: '带附件'),
        ],
        callbacks: outcomes.callbacks,
        attachments: <String, OxHarnessAttachmentsForRow>{'m2': () => [attachment]},
      );
      await handle.done.timeout(const Duration(seconds: 5));

      expect(outcomes.values, <String>['error']);
    });

    test('PUT 上传回执把 bytes 写成字符串时拒绝', () async {
      bridge.stringifyReceiptBytes = true;
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = _configOf(bridge);
      final prepared = await sessions.prepare(
        owner: 'chat-1',
        config: config,
        rows: _rows('m1'),
        userId: 'm1',
        system: '',
      );
      await sessions.bind(
        owner: 'chat-1',
        config: config,
        userId: 'm1',
        attempt: prepared.attempt,
        bridge: 'oxs_aaaaaaaaaaaaaaaa',
        nativeSession: '',
      );

      final file = File('${tempDir.path}${Platform.pathSeparator}n.txt');
      await file.writeAsString('附件');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm2',
        filePath: file.path,
        displayName: 'n.txt',
        kind: 'file',
      );

      final outcomes = _Outcomes();
      final handle = OxHarnessTransport(stagingDirectory: tempDir).turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm2',
        rows: <OxHarnessHistoryRow>[
          const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '内容'),
          const OxHarnessHistoryRow(id: 'm2', role: 'user', content: '带附件'),
        ],
        callbacks: outcomes.callbacks,
        attachments: <String, OxHarnessAttachmentsForRow>{'m2': () => [attachment]},
      );
      await handle.done.timeout(const Duration(seconds: 5));

      expect(outcomes.values, <String>['error']);
    });
  });
}
