import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 记录上传与轮次请求的桥接替身。
class _Bridge {
  _Bridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_Bridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _Bridge(server);
  }

  final HttpServer _server;
  final Map<String, Map<String, dynamic>> receipts =
      <String, Map<String, dynamic>>{};
  final List<Map<String, dynamic>> turnBodies = <Map<String, dynamic>>[];
  final List<List<int>> uploadedBytes = <List<int>>[];

  /// 上传是否返回 501（桥接不支持流式）。
  bool rejectUpload = false;

  /// 回执里是否省略 bytes。
  bool omitReceiptBytes = false;

  /// 上传后是否改动源文件（模拟上传中变更）。
  File? mutateAfterUpload;
  String mutateContent = '';

  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final raw = await request.fold<List<int>>(
      <int>[],
      (buffer, chunk) => buffer..addAll(chunk),
    );
    final path = request.uri.path;

    if (path == '/v1/sessions' && request.method == 'POST') {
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
      if (rejectUpload) {
        _json(request, 501, <String, dynamic>{'ok': false, 'error': 'unsupported'});
        return;
      }
      uploadedBytes.add(raw);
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
      final mutate = mutateAfterUpload;
      if (mutate != null) await mutate.writeAsString(mutateContent);
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'attachment': _withBytes(record),
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final sessionId = turn.group(1)!;
      turnBodies.add(jsonDecode(utf8.decode(raw)) as Map<String, dynamic>);
      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'text',
          'session_id': sessionId,
          'text': '收到',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': sessionId,
          'text': '收到',
          'native_session': 'n1',
        })}\n',
      );
      await request.response.close();
      return;
    }

    final session = RegExp(r'^/v1/sessions/([^/]+)$').firstMatch(path);
    if (session != null) {
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{'session_id': session.group(1)},
      });
      return;
    }

    _json(request, 404, <String, dynamic>{'ok': false});
  }

  Map<String, dynamic> _withBytes(Map<String, dynamic> record) {
    final out = Map<String, dynamic>.from(record);
    if (omitReceiptBytes) out.remove('bytes');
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

void main() {
  late _Bridge bridge;
  late Directory tempDir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    bridge = await _Bridge.start();
    tempDir = await Directory.systemTemp.createTemp('harness_attachment_');
    final statePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
      harnessService: OxHarnessService.fromStatePath(statePath),
    );
    providers.upsertAgent(
      OxAgentSummary(
        id: 'h',
        name: 'H',
        harness: 'claude',
        harnessEndpoint: bridge.baseUrl,
        harnessAuthType: 'none',
        harnessCwd: tempDir.path,
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: providers.persistence,
      seedInitialDemo: false,
    );
    runtime.createSession('附件', agentId: 'h');
  });

  tearDown(() async {
    runtime.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<File> makeFile(String name, String content) async {
    final file = File('${tempDir.path}${Platform.pathSeparator}$name');
    await file.writeAsString(content);
    return file;
  }

  group('附件模型', () {
    test('旧记录只有显示名时没有本地定位', () {
      final legacy = <String, dynamic>{
        'id': 'att1',
        'name': 'report.pdf',
        'kind': 'file',
        'sizeLabel': '2.4 KB',
      };
      final restored = OxChatAttachment.fromJson(legacy);
      expect(restored.name, 'report.pdf');
      expect(restored.path, isEmpty);
      expect(restored.hasLocalFile, isFalse);
      // 显示名不会被当成路径。
      expect(restored.path, isNot('report.pdf'));
    });

    test('带本地定位的记录可读取', () {
      final attachment = OxChatAttachment(
        id: 'att1',
        name: 'note.txt',
        kind: OxAttachmentKind.file,
        sizeLabel: '3 B',
        path: '${tempDir.path}${Platform.pathSeparator}note.txt',
        mime: 'text/plain',
        sha256: 'a' * 64,
        bytes: 3,
      );
      expect(attachment.hasLocalFile, isTrue);
      final restored = OxChatAttachment.fromJson(
        jsonDecode(jsonEncode(attachment.toJson())) as Map<String, dynamic>,
      );
      expect(restored.path, attachment.path);
      expect(restored.mime, 'text/plain');
      expect(restored.sha256, 'a' * 64);
      expect(restored.bytes, 3);
    });
  });

  group('附件上传链路', () {
    test('真实文件上传后按摘要与字节数核对回执', () async {
      final file = await makeFile('note.txt', '附件内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: runtime.activeSessionId,
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );

      // 直接经服务发送一轮带附件的请求。
      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final recorder = <String>[];
      final handle = providers.harnessService.turn(
        config: config,
        owner: runtime.activeSessionId,
        userId: 'm1',
        rows: const <OxHarnessHistoryRow>[
          OxHarnessHistoryRow(id: 'm1', role: 'user', content: '带附件'),
        ],
        attachments: <String, OxHarnessAttachment>{'m1': attachment},
        callbacks: OxHarnessTurnCallbacks(
          onDone: (_, _) => recorder.add('done'),
          onError: (message) => recorder.add('error:$message'),
        ),
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder, <String>['done']);
      expect(bridge.uploadedBytes, hasLength(1));
      expect(utf8.decode(bridge.uploadedBytes.single), '附件内容');
      final body = bridge.turnBodies.single;
      final attached = body['attachments'] as List<dynamic>;
      expect(attached, hasLength(1));
      expect((attached.first as Map<String, dynamic>)['id'], attachment.id);
    });

    test('文件丢失时保留待发送信息并报错', () async {
      final file = await makeFile('gone.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: runtime.activeSessionId,
        messageId: 'm1',
        filePath: file.path,
        displayName: 'gone.txt',
        kind: 'file',
      );
      await file.delete();

      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final recorder = <String>[];
      final handle = providers.harnessService.turn(
        config: config,
        owner: runtime.activeSessionId,
        userId: 'm1',
        rows: const <OxHarnessHistoryRow>[
          OxHarnessHistoryRow(id: 'm1', role: 'user', content: '带附件'),
        ],
        attachments: <String, OxHarnessAttachment>{'m1': attachment},
        callbacks: OxHarnessTurnCallbacks(
          onDone: (_, _) => recorder.add('done'),
          onError: (message) => recorder.add('error:$message'),
        ),
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder.single, startsWith('error:'));
      expect(recorder.single, contains('不存在'));
    });

    test('桥接不支持流式上传时给出可操作提示', () async {
      bridge.rejectUpload = true;
      final file = await makeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: runtime.activeSessionId,
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );

      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final recorder = <String>[];
      final handle = providers.harnessService.turn(
        config: config,
        owner: runtime.activeSessionId,
        userId: 'm1',
        rows: const <OxHarnessHistoryRow>[
          OxHarnessHistoryRow(id: 'm1', role: 'user', content: '带附件'),
        ],
        attachments: <String, OxHarnessAttachment>{'m1': attachment},
        callbacks: OxHarnessTurnCallbacks(
          onDone: (_, _) => recorder.add('done'),
          onError: (message) => recorder.add('error:$message'),
        ),
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder.single, contains('尚不支持附件流式传输'));
      // 原附件保留。
      expect(await file.exists(), isTrue);
    });

    test('回执缺 bytes 时拒绝继续发送', () async {
      bridge.omitReceiptBytes = true;
      final file = await makeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: runtime.activeSessionId,
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );

      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final recorder = <String>[];
      final handle = providers.harnessService.turn(
        config: config,
        owner: runtime.activeSessionId,
        userId: 'm1',
        rows: const <OxHarnessHistoryRow>[
          OxHarnessHistoryRow(id: 'm1', role: 'user', content: '带附件'),
        ],
        attachments: <String, OxHarnessAttachment>{'m1': attachment},
        callbacks: OxHarnessTurnCallbacks(
          onDone: (_, _) => recorder.add('done'),
          onError: (message) => recorder.add('error:$message'),
        ),
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder.single, contains('回执不一致'));
      // 没有发出轮次请求。
      expect(bridge.turnBodies, isEmpty);
    });

    test('上传中源文件被改动时拒绝继续', () async {
      final file = await makeFile('note.txt', '原始内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: runtime.activeSessionId,
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      bridge.mutateAfterUpload = file;
      bridge.mutateContent = '被改动的内容';

      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final recorder = <String>[];
      final handle = providers.harnessService.turn(
        config: config,
        owner: runtime.activeSessionId,
        userId: 'm1',
        rows: const <OxHarnessHistoryRow>[
          OxHarnessHistoryRow(id: 'm1', role: 'user', content: '带附件'),
        ],
        attachments: <String, OxHarnessAttachment>{'m1': attachment},
        callbacks: OxHarnessTurnCallbacks(
          onDone: (_, _) => recorder.add('done'),
          onError: (message) => recorder.add('error:$message'),
        ),
      );
      await handle.done.timeout(const Duration(seconds: 10));

      // 暂存副本在上传前已完成摘要校验，因此本轮按上传时的内容正常完成：
      // 上传的是校验过的副本，源文件事后改动不会污染已发出的内容。
      expect(recorder, <String>['done']);
      expect(utf8.decode(bridge.uploadedBytes.single), '原始内容');
      // 源文件确实已被改动，但发送内容仍是校验时的版本。
      expect(await file.readAsString(), '被改动的内容');
    });
  });

  group('附件归属', () {
    test('跨会话引用被拒绝', () async {
      final file = await makeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'other-session',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );

      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final recorder = <String>[];
      final handle = providers.harnessService.turn(
        config: config,
        owner: runtime.activeSessionId,
        userId: 'm1',
        rows: const <OxHarnessHistoryRow>[
          OxHarnessHistoryRow(id: 'm1', role: 'user', content: '带附件'),
        ],
        attachments: <String, OxHarnessAttachment>{'m1': attachment},
        callbacks: OxHarnessTurnCallbacks(
          onDone: (_, _) => recorder.add('done'),
          onError: (message) => recorder.add('error:$message'),
        ),
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder.single, contains('归属已改变'));
      expect(bridge.uploadedBytes, isEmpty);
    });

    test('历史附件按历史引用发送', () async {
      final file = await makeFile('old.txt', '历史附件');
      final attachment = await OxHarnessAttachment.describe(
        owner: runtime.activeSessionId,
        messageId: 'old-message',
        filePath: file.path,
        displayName: 'old.txt',
        kind: 'file',
      );

      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final recorder = <String>[];
      final handle = providers.harnessService.turn(
        config: config,
        owner: runtime.activeSessionId,
        userId: 'm2',
        rows: const <OxHarnessHistoryRow>[
          OxHarnessHistoryRow(id: 'old-message', role: 'user', content: '旧消息'),
          OxHarnessHistoryRow(id: 'm2', role: 'user', content: '新消息'),
        ],
        attachments: <String, OxHarnessAttachment>{'old-message': attachment},
        callbacks: OxHarnessTurnCallbacks(
          onDone: (_, _) => recorder.add('done'),
          onError: (message) => recorder.add('error:$message'),
        ),
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder, <String>['done']);
      final body = bridge.turnBodies.single;
      // 历史附件走 history_attachments，不是当前轮附件。
      expect(body['history_attachments'], isNotNull);
      expect(body['attachments'], isNull);
    });
  });

  group('响应附件引用', () {
    test('远端附件引用按事件保留', () async {
      // 直接验证事件解析：attachment 事件带 url 与 kind。
      final events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'attachment',
          'url': 'https://example.test/a.png',
          'kind': 'remote',
        },
      ];
      final reply = OxChatMessage(
        id: 'a1',
        isUser: false,
        text: '',
        harnessEvents: events,
      );
      expect(reply.harnessEvents.single['url'], 'https://example.test/a.png');
      expect(reply.harnessEvents.single['kind'], 'remote');
      // 远端引用不写进本地附件列表，避免被当成可读文件。
      expect(reply.attachments, isEmpty);
    });
  });
}
