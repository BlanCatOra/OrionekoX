import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 长内容场景。
///
/// 与成功、失败、取消、切换、重启、恢复、异步晚回、空态、权限、大字号
/// 并列的边界场景之一。
///
/// 审计发现「长内容」是 11 类里唯一没有测试文件的。这组补上。
///
/// 验证长草稿的完整保存与恢复，以及长消息的真实发送。
void main() {
  late _LongBridge bridge;
  late Directory tempDir;
  late OxAppProviders providers;

  setUp(() async {
    bridge = await _LongBridge.start();
    tempDir = await Directory.systemTemp.createTemp('long_content_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
      harnessService: OxHarnessService.fromStatePath(
        '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
    );
    // 配一个可用的 harness，让发送真的走网络。
    providers.upsertAgent(
      OxAgentSummary(
        id: 'ox',
        name: '长内容助手',
        harness: 'generic',
        harnessEndpoint: bridge.baseUrl,
        harnessAuthType: 'none',
      ),
    );
    providers.completeOnboarding();
  });

  tearDown(() async {
    providers.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  OxChatRuntimeController build() {
    final c = OxChatRuntimeController(
      appProviders: providers,
      persistence: providers.persistence,
      seedInitialDemo: false,
    );
    c.createSession('长内容会话');
    return c;
  }

  group('草稿长度', () {
    test('草稿可保留 8500 字符', () {
      final c = build();
      addTearDown(c.dispose);
      c.saveDraft('x' * 8500);
      expect(c.currentDraft.length, 8500);
    });

    test('刚好 8000 字符不被截断', () {
      final c = build();
      addTearDown(c.dispose);
      c.saveDraft('y' * 8000);
      expect(c.currentDraft.length, 8000);
    });

    test('8001 字符保留到末尾', () {
      final c = build();
      addTearDown(c.dispose);
      c.saveDraft('z' * 8001);
      expect(c.currentDraft.length, 8001);
    });

    test('旧长度边界后的文字保留', () {
      final c = build();
      addTearDown(c.dispose);
      final head = 'A' * 8000;
      c.saveDraft('${head}TAIL');
      expect(
        c.currentDraft == '${head}TAIL',
        isTrue,
        reason: '原草稿和尾标均保持完整',
      );
    });

    test('10 万字符完整保留', () {
      final c = build();
      addTearDown(c.dispose);
      expect(() => c.saveDraft('q' * 100000), returnsNormally);
      expect(c.currentDraft.length, 100000);
    });

    test('空串清空草稿', () {
      final c = build();
      addTearDown(c.dispose);
      c.saveDraft('some draft');
      expect(c.currentDraft, isNotEmpty);
      c.saveDraft('');
      expect(c.currentDraft, isEmpty);
    });

    test('纯空白视为空串', () {
      final c = build();
      addTearDown(c.dispose);
      c.saveDraft('   \n\t  ');
      expect(c.currentDraft, isEmpty);
    });
  });

  group('长草稿持久化', () {
    test('长草稿写入后能读回', () async {
      final c = build();
      addTearDown(c.dispose);
      final draft = 'L' * 8000;
      c.saveDraft(draft);
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reloaded = OxPersistenceService(
        filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
      ).loadSync();
      final drafts = reloaded['chatDrafts'] as Map<String, dynamic>?;
      expect(drafts, isNotNull);
      // createSession 生成的 id 不是 s_main，要按 activeSessionId 读。
      expect(
        drafts![c.activeSessionId] == draft,
        isTrue,
        reason: '定时保存写下完整草稿',
      );
    });

    test('保存 20000 字符时尾部保持完整', () async {
      final c = build();
      addTearDown(c.dispose);
      final draft = '${'M' * 19994}尾标TAIL';
      c.saveDraft(draft);
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reloaded = OxPersistenceService(
        filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
      ).loadSync();
      final drafts = reloaded['chatDrafts'] as Map<String, dynamic>?;
      expect(drafts![c.activeSessionId] == draft, isTrue, reason: '定时保存写下尾标');
    });

    test('退出时仍在等待定时保存的长草稿可冷读', () {
      final c1 = build();
      final draft = '${'R' * 7999}👨‍👩‍👧‍👦尾';
      c1.saveDraft(draft);
      c1.dispose();

      final c2 = OxChatRuntimeController(
        appProviders: providers,
        persistence: OxPersistenceService(
          filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
        ),
        seedInitialDemo: false,
      );
      addTearDown(c2.dispose);
      expect(
        c2.currentDraft == draft,
        isTrue,
        reason: '退出前完整写下组合表情和尾字',
      );
    });
  });

  group('长内容真实发送', () {
    test('5000 字符消息能发出并收到回复', () async {
      final c = build();
      addTearDown(c.dispose);
      final prompt = '长' * 5000;

      final sent = await c.sendMessageWithActiveConfig(prompt);
      expect(sent, isTrue, reason: 'lastError=${c.lastErrorMessage}');

      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (c.messages.length >= 2 &&
            c.messages.last.deliveryState == 'sent') {
          break;
        }
      }

      expect(c.messages, hasLength(2));
      expect(c.messages.first.text.length, 5000);
      expect(c.messages.last.deliveryState, 'sent',
          reason: 'lastError=${c.lastErrorMessage}');
      // 桥接收到的文本与发送的一致。
      expect(bridge.lastTurnText.length, 5000);
    });

    test('多行长内容保留换行', () async {
      final c = build();
      addTearDown(c.dispose);
      final multiline =
          List<String>.generate(300, (i) => '第 $i 行内容').join('\n');

      final sent = await c.sendMessageWithActiveConfig(multiline);
      expect(sent, isTrue, reason: 'lastError=${c.lastErrorMessage}');

      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (c.messages.length >= 2) break;
      }

      expect(c.messages.first.text.split('\n'), hasLength(300));
      expect(c.messages.first.text, contains('第 0 行内容'));
      expect(c.messages.first.text, contains('第 299 行内容'));
    });

    test('含特殊字符的长内容不崩', () async {
      final c = build();
      addTearDown(c.dispose);
      final special = '${'<>&"\'`' * 500}\n\t${'中文' * 500}';

      final sent = await c.sendMessageWithActiveConfig(special);
      expect(sent, isTrue, reason: 'lastError=${c.lastErrorMessage}');

      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (c.messages.length >= 2) break;
      }

      expect(c.messages.first.text, special);
    });

    test('发送后草稿被清空', () async {
      final c = build();
      addTearDown(c.dispose);
      c.saveDraft('长' * 3000);

      await c.sendMessageWithActiveConfig('长' * 3000);
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (c.messages.length >= 2) break;
      }

      expect(c.currentDraft, isEmpty);
    });
  });
}

/// 按真实桥接协议应答的本地服务器，记录收到的文本。
class _LongBridge {
  _LongBridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_LongBridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _LongBridge(server);
  }

  final HttpServer _server;
  String lastTurnText = '';
  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final raw = await request.fold<List<int>>(
      <int>[],
      (b, chunk) => b..addAll(chunk),
    );
    final path = request.uri.path;

    if (path == '/v1/sessions' && request.method == 'POST') {
      _counter += 1;
      final id = 'oxs_${_counter.toString().padLeft(16, '0')}';
      await _json(request, 201, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': id,
          'native_session': 'native_$id',
        },
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final body = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
      final text = body['text']?.toString() ?? '';
      lastTurnText = text;
      request.response.statusCode = 200;
      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'session',
          'session_id': turn.group(1),
          'native_session': 'native-${turn.group(1)}',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'text',
          'session_id': turn.group(1),
          'text': '收到 ${text.length} 字符',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': turn.group(1),
          'text': '收到 ${text.length} 字符',
        })}\n',
      );
      await request.response.close();
      return;
    }

    await _json(request, 404, <String, dynamic>{'ok': false});
  }

  Future<void> _json(
    HttpRequest request,
    int code,
    Map<String, dynamic> payload,
  ) async {
    request.response.statusCode = code;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(payload));
    await request.response.close();
  }
}
