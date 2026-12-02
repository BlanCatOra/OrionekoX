import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_ndjson.dart';
import 'package:orionekox/core/services/harness/harness_sessions.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

class _FailedSocketConnection extends HttpOverrides {
  _FailedSocketConnection(this.error);

  final Exception error;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (_, _, _) => Future.error(error);
    return client;
  }
}

/// 一次被记录下来的请求。
class _RecordedRequest {
  _RecordedRequest({
    required this.method,
    required this.path,
    required this.headers,
    required this.body,
  });

  final String method;
  final String path;
  final Map<String, String> headers;
  final String body;

  Map<String, dynamic> get json =>
      body.isEmpty ? <String, dynamic>{} : jsonDecode(body) as Map<String, dynamic>;
}

/// 本地 HTTP 桥接替身：按真实桥接的路由与 NDJSON 行为应答。
class _FakeBridge {
  _FakeBridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_FakeBridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _FakeBridge(server);
  }

  final HttpServer _server;
  final List<_RecordedRequest> requests = <_RecordedRequest>[];

  /// 每个会话标识对应的轮次正文，用于验证不串台。
  final Map<String, List<String>> turnTexts = <String, List<String>>{};

  /// 会话是否已失效（返回 404）。
  final Set<String> expiredSessions = <String>{};

  /// 是否在 done 之后保持连接不关闭。
  bool keepConnectionAfterDone = false;

  /// 是否在 done 之前断开。
  bool truncateBeforeDone = false;

  final turnConflicts = <String>[];
  void Function()? onTurnConflict;

  /// 事件之间的人为延迟，用于取消测试。
  Duration eventDelay = Duration.zero;

  /// 是否返回 401。
  bool rejectAuth = false;
  bool cliFound = true;
  String cliVersion = '1.2.3';
  Map<String, dynamic>? cliStartup;
  Object? cliAuthentication;
  Map<String, Object?>? kiroHealth;

  List<Object> workspaces = [];
  int workspaceStatus = 200;
  int backendListStatus = 404;
  List<Object> backendList = [];
  Object? backendDiagnostics;

  /// 上传回执是否故意不一致。
  bool corruptUploadReceipt = false;
  Map<String, dynamic>? cachedUploadReceipt;
  Future<void>? uploadReceiptGate;
  String sessionHarness = 'claude';
  String? sessionTransport;
  bool? sessionInteractivePermissions;
  String? readbackSessionId;

  int _sessionCounter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final rawBytes = await request.fold<List<int>>(
      <int>[],
      (buffer, chunk) => buffer..addAll(chunk),
    );
    final body = utf8.decode(rawBytes, allowMalformed: true);
    final recorded = _RecordedRequest(
      method: request.method,
      path: request.uri.path,
      headers: <String, String>{
        for (final name in <String>[
          'authorization',
          'x-inventory-key',
          'accept',
          'content-type',
          'x-ox-health-harness',
          'x-ox-health-auth',
          'x-ox-backend-diagnostics',
          'x-ox-sha256',
          'x-ox-name',
          'x-ox-mime',
          'x-ox-kind',
          'x-ox-source',
          'x-ox-gui-owner-turn',
          'x-ox-turn-request-id',
        ])
          if (request.headers.value(name) != null)
            name: request.headers.value(name)!,
      },
      body: body,
    );
    requests.add(recorded);

    if (rejectAuth) {
      _json(request, 401, <String, dynamic>{'ok': false, 'error': 'unauthorized'});
      return;
    }

    final path = request.uri.path;
    if (path == '/v1/workspaces') {
      _json(request, workspaceStatus, {'ok': true, 'workspaces': workspaces});
      return;
    }
    if (path == '/v1/backends') {
      if (backendListStatus == 302) {
        request.response.headers.set(HttpHeaders.locationHeader, '/v1/health');
      }
      _json(request, backendListStatus, {
        'ok': true,
        'backends': backendList,
        if (backendDiagnostics != null) 'diagnostics': backendDiagnostics,
      });
      return;
    }
    if (path == '/v1/health' && !request.uri.hasQuery) {
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'bridge': 'orionekox-harness-bridge',
        'version': '0.60.0',
        'protocol': 1,
        'harnesses': <String, dynamic>{
          'claude': <String, dynamic>{
            'label': 'Claude Code',
            'found': cliFound,
            'version': cliVersion,
            if (cliStartup != null) 'startup': cliStartup,
            if (cliAuthentication != null) 'authentication': cliAuthentication,
            'transport': 'print-session',
            'protocolVersion': '1',
            'capabilities': <String, dynamic>{
              'compact': true,
              'resume': true,
              'nonTextEvents': true,
            },
          },
          'fake': <String, dynamic>{
            'label': 'Fake (tests)',
            'found': true,
            'version': '',
            'transport': 'in-process',
          },
          'dsh': <String, dynamic>{
            'label': 'DeepSeek Harness',
            'found': false,
            'version': '',
            'transport': 'acp-stdio',
          },
          if (kiroHealth != null) 'kiro': kiroHealth,
        },
      });
      return;
    }

    if (path == '/v1/sessions' && request.method == 'POST') {
      _sessionCounter += 1;
      final id = 'oxs_${_sessionCounter.toString().padLeft(16, '0')}';
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': id,
          'harness': sessionHarness,
          if (sessionTransport != null) 'transport': sessionTransport,
          'interactivePermissions': ?sessionInteractivePermissions,
          'native_session': 'native-$_sessionCounter',
          'cwd': '/work',
          'model': '',
          'agent': '',
          'turn_count': 0,
        },
      });
      return;
    }

    final attachmentMatch = RegExp(
      r'^/v1/sessions/([^/]+)/attachments/([0-9a-f]{64})$',
    ).firstMatch(path);
    if (attachmentMatch != null) {
      final sessionId = attachmentMatch.group(1)!;
      final attachmentId = attachmentMatch.group(2)!;
      if (expiredSessions.contains(sessionId)) {
        _json(request, 404, <String, dynamic>{'ok': false, 'error': 'session not found'});
        return;
      }
      if (request.method == 'GET') {
        final receipt = cachedUploadReceipt;
        if (receipt == null) {
          _json(request, 404, {'ok': false, 'error': 'attachment not found'});
        } else {
          _json(request, 200, {'ok': true, 'attachment': receipt});
        }
        return;
      }
      await uploadReceiptGate;
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'attachment': <String, dynamic>{
          'id': attachmentId,
          'sha256': corruptUploadReceipt
              ? '0' * 64
              : request.headers.value('x-ox-sha256'),
          'bytes': rawBytes.length,
          'source': request.headers.value('x-ox-source'),
          'name': Uri.decodeComponent(
            request.headers.value('x-ox-name') ?? '',
          ),
          'mime': request.headers.value('x-ox-mime'),
          'kind': request.headers.value('x-ox-kind'),
        },
      });
      return;
    }

    final contextMatch =
        RegExp(r'^/v1/sessions/([^/]+)/context$').firstMatch(path);
    if (contextMatch != null) {
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'session_id': contextMatch.group(1),
        'context': <String, dynamic>{
          'prompt_tokens': 120,
          'context_budget': 1000,
          'should_compact': false,
        },
      });
      return;
    }

    final compactMatch =
        RegExp(r'^/v1/sessions/([^/]+)/compact$').firstMatch(path);
    if (compactMatch != null) {
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'result': 'fake compaction completed',
      });
      return;
    }

    final turnMatch =
        RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turnMatch != null) {
      final sessionId = turnMatch.group(1)!;
      if (expiredSessions.contains(sessionId)) {
        _json(request, 404, <String, dynamic>{'ok': false, 'error': 'session not found'});
        return;
      }
      if (turnConflicts.isNotEmpty) {
        _json(request, 409, {'ok': false, 'code': turnConflicts.removeAt(0)});
        onTurnConflict?.call();
        return;
      }
      final payload = recorded.json;
      final text = payload['text']?.toString() ?? '';
      turnTexts.putIfAbsent(sessionId, () => <String>[]).add(text);
      await _streamTurn(request, sessionId, text);
      return;
    }

    final sessionMatch = RegExp(r'^/v1/sessions/([^/]+)$').firstMatch(path);
    if (sessionMatch != null) {
      final sessionId = sessionMatch.group(1)!;
      if (expiredSessions.contains(sessionId)) {
        _json(request, 404, <String, dynamic>{'ok': false, 'error': 'session not found'});
        return;
      }
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': readbackSessionId ?? sessionId,
          'harness': sessionHarness,
          if (sessionTransport != null) 'transport': sessionTransport,
          'interactivePermissions': ?sessionInteractivePermissions,
          'native_session': 'native-1',
        },
      });
      return;
    }

    _json(request, 404, <String, dynamic>{'ok': false, 'error': 'not found'});
  }

  Future<void> _streamTurn(
    HttpRequest request,
    String sessionId,
    String text,
  ) async {
    // 桥接按行推送；服务端必须不缓冲，否则事件会攒到连接关闭才到达。
    request.response.bufferOutput = false;
    request.response.statusCode = 200;
    request.response.headers.contentType =
        ContentType('application', 'x-ndjson', charset: 'utf-8');
    final events = <Map<String, dynamic>>[
      <String, dynamic>{
        'type': 'session',
        'session_id': sessionId,
        'native_session': 'native-$sessionId',
      },
      <String, dynamic>{
        'type': 'status',
        'state': 'thinking',
        'session_id': sessionId,
      },
      <String, dynamic>{
        'type': 'text',
        'text': '回显：$text',
        'session_id': sessionId,
      },
      <String, dynamic>{
        'type': 'tool_call',
        'name': 'echo',
        'arguments': jsonEncode(<String, dynamic>{'text': text}),
        'session_id': sessionId,
      },
      <String, dynamic>{
        'type': 'tool_result',
        'name': 'echo',
        'content': 'echo:$text',
        'is_error': false,
        'session_id': sessionId,
      },
    ];
    for (final event in events) {
      if (eventDelay > Duration.zero) await Future<void>.delayed(eventDelay);
      request.response.write('${jsonEncode(event)}\n');
      await request.response.flush();
    }

    if (truncateBeforeDone) {
      await request.response.close();
      return;
    }

    final done = <String, dynamic>{
      'type': 'done',
      'text': '回显：$text',
      'native_session': 'native-$sessionId',
      'session_id': sessionId,
      'context': <String, dynamic>{
        'prompt_tokens': text.length,
        'context_budget': 1000,
        'should_compact': false,
      },
    };
    request.response.write('${jsonEncode(done)}\n');
    await request.response.flush();

    if (keepConnectionAfterDone) {
      // 对端保持连接：客户端必须按 done 立即完成，不能等连接关闭。
      await Future<void>.delayed(const Duration(seconds: 5));
    }
    await request.response.close();
  }

  void _json(HttpRequest request, int code, Map<String, dynamic> payload) {
    request.response.statusCode = code;
    request.response.headers.contentType =
        ContentType('application', 'json', charset: 'utf-8');
    request.response.write(jsonEncode(payload));
    request.response.close();
  }
}

/// 收集一轮回调。
class _TurnRecorder {
  _TurnRecorder({this.onAttachmentProgress});

  final void Function(OxHarnessAttachmentProgress)? onAttachmentProgress;
  final List<String> texts = <String>[];
  final List<String> toolCalls = <String>[];
  final List<String> toolResults = <String>[];
  final List<String> statuses = <String>[];
  final List<Map<String, dynamic>> contexts = <Map<String, dynamic>>[];
  final List<String> errors = <String>[];
  final List<String> dones = <String>[];
  final Completer<void> finished = Completer<void>();

  OxHarnessTurnCallbacks get callbacks => OxHarnessTurnCallbacks(
        onText: texts.add,
        onToolCall: (name, args) => toolCalls.add('$name|$args'),
        onToolResult: (name, content, isError, {String? outcome}) =>
            toolResults.add('$name|$content|$isError'),
        onStatus: (state, message) => statuses.add('$state|$message'),
        onContext: contexts.add,
        onAttachmentProgress: onAttachmentProgress,
        onError: (message) {
          errors.add(message);
          if (!finished.isCompleted) finished.complete();
        },
        onDone: (text, native) {
          dones.add('$text|$native');
          if (!finished.isCompleted) finished.complete();
        },
      );
}

OxHarnessHistoryRow _row(String id, String role, String content) =>
    OxHarnessHistoryRow(id: id, role: role, content: content);

void main() {
  late _FakeBridge bridge;
  late Directory tempDir;

  setUp(() async {
    bridge = await _FakeBridge.start();
    tempDir = await Directory.systemTemp.createTemp('ox_harness_transport_');
  });

  tearDown(() async {
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  OxHarnessConnectionConfig configFor({String token = 'secret'}) =>
      OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: bridge.baseUrl,
        token: token,
        cwd: '/work',
      );

  test('会话创建仅向桌面 Host 发送选定的 Provider 配置', () async {
    final transport = OxHarnessTransport(
      resolveDesktop: (_) async => (endpoint: bridge.baseUrl, token: 'desktop'),
      resolveContainer: () async => (endpoint: bridge.baseUrl, token: 'container'),
    );
    const desktop = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: oxDesktopHarnessEndpoint,
      cwd: '/work',
    );
    final official = desktop.copyWith(providerProfile: 'official');
    final work = desktop.copyWith(providerProfile: 'work');
    final copied = work.copyWith(model: 'test-model');
    expect(official.binding, desktop.binding);
    expect(official.memoryBinding, desktop.memoryBinding);
    expect(work.binding, isNot(desktop.binding));
    expect(work.memoryBinding, isNot(desktop.memoryBinding));
    expect(copied.providerProfile, 'work');

    for (final (config, profile) in [
      (copied, 'work'),
      (desktop, null),
      (official, null),
      (work.copyWith(endpoint: oxContainerHarnessEndpoint), null),
      (work.copyWith(endpoint: bridge.baseUrl), null),
    ]) {
      await transport.createSession(config);
      final request = bridge.requests.last;
      expect(request.method, 'POST');
      expect(request.path, '/v1/sessions');
      expect(request.json.containsKey('provider_profile'), profile != null);
      expect(request.json['provider_profile'], profile);
    }
  });

  test('列出已配置的主机工作目录，保留各平台路径与响应顺序', () async {
    final transport = OxHarnessTransport();
    final paths = ['/srv/图册 2026', r'F:\My Project', r'\\office\shared', '/tmp/trailing '];
    bridge.workspaces = [...paths, paths.first];
    Future<List<String>?> load() =>
        transport.workspaces(configFor(), call: OxHarnessCall());
    expect(await load(), paths);
    expect(bridge.requests.single.method, 'GET');
    expect(bridge.requests.single.headers['authorization'], 'Bearer secret');
    for (final value in [42, 'relative/folder', '/path\nspoof']) {
      bridge.workspaces = [paths.first, value];
      await expectLater(load(), throwsA(isA<OxHarnessException>()));
    }
    bridge.workspaces = [];
    expect(await load(), isEmpty);
    bridge.workspaceStatus = 404;
    expect(await load(), isNull);
    bridge.rejectAuth = true;
    await expectLater(load(), throwsA(isA<OxHarnessException>().having(
      (error) => error.message, '鉴权', contains('401'),
    )));
  });

  group('CLI 清单', () {
    test('主机限流时提示稍后重试', () async {
      bridge.backendListStatus = HttpStatus.tooManyRequests;
      await expectLater(
        OxHarnessTransport().discoverBackends(configFor()),
        throwsA(isA<OxHarnessException>().having(
          (error) => error.message, '提示', '主机正忙，请稍后重试。',
        )),
      );
    });

    test('按需读取启动诊断并保留旧清单格式', () async {
      final transport = OxHarnessTransport();
      bridge.backendListStatus = 200;
      bridge.backendList = ['codex', 'opencode'];
      final old = await transport.discoverBackends(configFor());
      expect(old?.backends, ['opencode', 'codex']);
      expect(old?.diagnostics, isEmpty);
      expect(bridge.requests.single.headers['x-ox-backend-diagnostics'], '1');

      bridge.backendDiagnostics = [
        {
          'backend': 'kiro',
          'state': 'unsupported_version',
          'version': '2.35.9',
          'minimumVersion': '2.36.0',
        },
        {
          'backend': 'codex',
          'state': 'login_required',
          'version': '/fixture/private',
          'reason': '/fixture/private',
        },
        {'backend': 'kiro', 'state': 'startup_failed'},
        {'backend': 'opencode', 'state': 'startup_failed', 'reason': 'not_executable'},
        {'backend': 'unknown', 'state': 'startup_failed'},
        {'backend': 'pi', 'state': 'unknown'},
      ];
      final discovered = (await transport.discoverBackends(configFor()))!;
      expect(discovered.backends, ['opencode', 'codex']);
      expect(discovered.diagnostics.map((row) => row.backend), ['kiro', 'codex', 'opencode']);
      expect(discovered.diagnostics.first.version, '2.35.9');
      expect(discovered.diagnostics.first.minimumVersion, '2.36.0');
      expect(discovered.diagnostics[1].version, isEmpty);
      expect(discovered.diagnostics[1].reason, isEmpty);
      expect(discovered.diagnostics.last.reason, 'not_executable');

      expect(await transport.installedBackends(configFor()), ['opencode', 'codex']);
      expect(bridge.requests.last.headers['x-ox-backend-diagnostics'], isNull);
    });

    test('仅接受受支持的启动原因与合法数字', () async {
      bridge.backendListStatus = 200;
      bridge.backendList = ['opencode', 'codex', 'claude', 'hermes', 'pi'];
      bridge.backendDiagnostics = [
        {
          'backend': 'opencode',
          'state': 'startup_failed',
          'reason': 'exit',
          'exitCode': 127,
          'signal': 9,
        },
        {
          'backend': 'claude',
          'state': 'startup_failed',
          'reason': 'signal',
          'signal': 6,
          'exitCode': -6,
        },
        {
          'backend': 'codex',
          'state': 'startup_failed',
          'reason': '/fixture/private',
          'exitCode': 1,
        },
        {
          'backend': 'hermes',
          'state': 'startup_failed',
          'reason': 'signal',
          'signal': 128,
        },
        {
          'backend': 'pi',
          'state': 'startup_failed',
          'reason': 'exit',
          'exitCode': '127',
        },
        {
          'backend': 'codebuddy',
          'state': 'startup_failed',
          'reason': 'shell_launcher',
          'exitCode': 1,
          'signal': 9,
        },
      ];

      final discovery = (await OxHarnessTransport().discoverBackends(configFor()))!;
      expect(discovery.backends, isNot(contains('codebuddy')));
      expect(
        discovery.diagnostics.map((row) => (row.backend, row.reason, row.exitCode, row.signal)),
        [
          ('opencode', 'exit', 127, null),
          ('claude', 'signal', null, 6),
          ('codex', '', null, null),
          ('hermes', 'signal', null, null),
          ('pi', 'exit', null, null),
          ('codebuddy', 'shell_launcher', null, null),
        ],
      );
    });

    test('Kiro 只出现在报告其可用的桌面和远端 Host 清单', () async {
      final transport = OxHarnessTransport(
        resolveDesktop: (_) async => (endpoint: bridge.baseUrl, token: 'local'),
        resolveContainer: () async =>
            (endpoint: bridge.baseUrl, token: 'container'),
      );
      bridge.backendListStatus = 200;
      bridge.backendList = ['opencode', 'kiro'];
      for (final config in [
        configFor(),
        configFor().copyWith(endpoint: oxDesktopHarnessEndpoint),
        configFor().copyWith(endpoint: oxContainerHarnessEndpoint),
      ]) {
        expect(await transport.installedBackends(config), [
          'opencode',
          if (!config.usesContainer) 'kiro',
        ]);
      }
      bridge.backendList = ['opencode'];
      expect(await transport.installedBackends(configFor()), ['opencode']);
    });

    test('复用自定义鉴权，只接受已知的 CLI 标识', () async {
      bridge.backendListStatus = 200;
      bridge.backendList = [
        'pi', 'fake', 'hermes', 'codex', 'dsh', 'pi', 'generic', 'unknown',
      ];
      final config = configFor().copyWith(
        harness: 'api',
        authType: 'custom',
        customHeaders: {'X-Inventory-Key': 'fixture'},
      );
      expect(await OxHarnessTransport().installedBackends(config), [
        'codex',
        'hermes',
        'dsh',
        'pi',
      ]);
      final request = bridge.requests.single;
      expect(request.path, '/v1/backends');
      expect(request.headers['x-inventory-key'], 'fixture');
      expect(request.headers['x-ox-health-harness'], isNull);
      expect(request.headers['authorization'], isNull);
    });

    test('旧主机、鉴权失败、异常响应和重定向分别处理', () async {
      final transport = OxHarnessTransport();
      expect(await transport.installedBackends(configFor()), isNull);
      bridge.rejectAuth = true;
      await expectLater(
        transport.installedBackends(configFor()),
        throwsA(
          isA<OxHarnessException>().having(
            (e) => e.message,
            '鉴权',
            contains('401'),
          ),
        ),
      );
      bridge.rejectAuth = false;
      bridge.backendListStatus = 302;
      await expectLater(
        transport.installedBackends(configFor()),
        throwsA(
          isA<OxHarnessException>().having(
            (e) => e.message,
            '重定向',
            contains('302'),
          ),
        ),
      );
      bridge.backendListStatus = 200;
      bridge.backendList = [42];
      await expectLater(
        transport.installedBackends(configFor()),
        throwsA(
          isA<OxHarnessException>().having(
            (e) => e.message,
            '清单',
            contains('格式无效'),
          ),
        ),
      );
      expect(bridge.requests.map((r) => r.path), everyElement('/v1/backends'));
    });

    test('本机 Ubuntu 在每次读取时解析回环地址，只发送容器令牌', () async {
      final restarted = await _FakeBridge.start();
      addTearDown(restarted.close);
      final hosts = [bridge, restarted];
      for (final host in hosts) {
        host.backendListStatus = 200;
      }
      restarted.backendList = ['pi'];
      var n = 0;
      final transport = OxHarnessTransport(
        resolveContainer: () async =>
            (endpoint: hosts[n++].baseUrl, token: 'local-token'),
      );
      final config = configFor().copyWith(
        harness: 'api',
        endpoint: oxContainerHarnessEndpoint,
        authType: 'custom',
        keyPool: ['remote-token'],
        customHeaders: {'X-Inventory-Key': 'remote'},
      );
      expect(await transport.installedBackends(config), isEmpty);
      expect(await transport.installedBackends(config), ['pi']);
      for (final host in hosts) {
        final headers = host.requests.single.headers;
        expect(headers['authorization'], 'Bearer local-token');
        expect(headers['x-inventory-key'], isNull);
      }
    });
  });

  group('健康探测', () {
    test('Kiro 版本、启动、登录和审批状态按 Host 回执显示', () async {
      final transport = OxHarnessTransport();
      final config = configFor().copyWith(harness: 'kiro');
      const report = {
        'found': true,
        'version': '2.36.0',
        'startup': {'state': 'ready'},
        'transport': 'acp-stdio',
        'protocolVersion': '1',
        'capabilities': {
          'interactivePermissions': true,
          'nonTextEvents': true,
          'resume': false,
          'compact': false,
        },
      };

      bridge.kiroHealth = {...report, 'authentication': 'signed_out'};
      final signedOut = await transport.health(config);
      expect(signedOut.ok, isFalse);
      expect(
        signedOut.capability.authentication,
        OxHarnessAuthentication.signedOut,
      );
      expect(signedOut.capability.interactivePermissions, isFalse);
      expect(signedOut.message, contains('kiro-cli login'));

      bridge.kiroHealth = report;
      final discovered = await transport.health(config);
      expect(discovered.ok, isFalse);
      expect(discovered.capability.state, OxHarnessCapabilityState.discovered);
      expect(discovered.capability.interactivePermissions, isFalse);

      bridge.kiroHealth = {...report, 'authentication': 'signed_in'};
      final ready = await transport.health(config);
      expect(ready.ok, isTrue);
      expect(ready.capability.authentication, OxHarnessAuthentication.signedIn);
      expect(ready.capability.interactivePermissions, isTrue);
      expect(ready.capability.resume, isFalse);
      expect(ready.capability.compact, 'none');

      bridge.kiroHealth = {
        ...report,
        'found': false,
        'startup': {
          'state': 'failed',
          'reason': 'unsupported_version',
          'minimumVersion': '2.36.0',
        },
      };
      final unsupported = await transport.health(config);
      expect(unsupported.ok, isFalse);
      expect(unsupported.message, contains('2.36.0'));
      expect(unsupported.capability.interactivePermissions, isFalse);

      bridge.kiroHealth = {
        ...report,
        'found': false,
        'startup': {'state': 'missing'},
      };
      expect((await transport.health(config)).message, contains('PATH'));

      bridge.kiroHealth = {
        ...report,
        'transport': 'unknown',
        'authentication': 'signed_in',
      };
      final unsupportedTransport = await transport.health(config);
      expect(unsupportedTransport.ok, isFalse);
      expect(unsupportedTransport.capability.interactivePermissions, isFalse);
    });

    test('桥接明确关闭 compact 时不展示压缩能力', () {
      final result = OxHarnessCapability.ready('grok', {
        'protocolVersion': '1',
        'supportsCompact': true,
        'capabilities': {'compact': false, 'resume': true},
      });
      expect(result.compact, 'none');
      expect(result.summary, contains('Grok Build'));
      expect(result.summary, contains('可续聊'));
      expect(result.summary, isNot(contains('compact')));
    });

    test('请求当前后端并从旧版桥接的完整响应读取其能力', () async {
      final transport = OxHarnessTransport();
      final result = await transport.health(configFor());

      expect(result.ok, isTrue);
      expect(result.capability.state, OxHarnessCapabilityState.ready);
      expect(result.capability.compact, 'harness');
      expect(result.capability.resume, isTrue);
      expect(result.capability.nonTextEvents, isTrue);
      expect(result.message, contains('0.60.0'));
      expect(result.message, contains('1.2.3'));

      final request = bridge.requests.single;
      expect(request.path, '/v1/health');
      expect(request.headers['authorization'], 'Bearer secret');
      expect(request.headers['accept'], contains('application/x-ndjson'));
      expect(request.headers['x-ox-health-harness'], 'claude');
      expect(request.headers['x-ox-health-auth'], 'status');
      expect(result.capability.authentication, OxHarnessAuthentication.unknown);
    });

    test('登录状态只采纳选定 CLI 的已知回执', () async {
      final transport = OxHarnessTransport();
      for (final (report, expected) in <(Object, OxHarnessAuthentication)>[
        ('signed_in', OxHarnessAuthentication.signedIn),
        ('signed_out', OxHarnessAuthentication.signedOut),
        ('api_key', OxHarnessAuthentication.apiKey),
        ('token', OxHarnessAuthentication.token),
        ('external', OxHarnessAuthentication.external),
        ('unrecognized', OxHarnessAuthentication.unknown),
        ({'account': 'test'}, OxHarnessAuthentication.unknown),
      ]) {
        bridge.cliAuthentication = report;
        final result = await transport.health(configFor());
        expect(result.capability.authentication, expected);
        expect(result.capability.usable, isTrue);
      }
      expect(
        OxHarnessCapability.ready('agy', {'authentication': 'signed_in'}).authentication,
        OxHarnessAuthentication.unknown,
      );
    });

    test('版本检查区分 CLI 已启动、仅发现和确定的启动错误', () async {
      final transport = OxHarnessTransport();
      Future<OxHarnessHealthResult> probe(Map<String, dynamic>? report) {
        bridge.cliStartup = report;
        return transport.health(configFor());
      }

      bridge.cliVersion = '';
      final ready = await probe({'state': 'ready'});
      expect(ready.capability.usable, isTrue);
      for (final report in [
        null,
        {'state': 'unconfirmed', 'exitCode': 2},
        {'state': 'found'},
      ]) {
        final found = await probe(report);
        expect(found.capability.state, OxHarnessCapabilityState.discovered);
        expect(found.capability.usable, isFalse);
        expect(found.message, contains('已发现'));
      }
      for (final (report, message) in [
        ({'state': 'failed', 'reason': 'exit', 'exitCode': 134}, '退出码 134'),
        ({'state': 'failed', 'reason': 'signal', 'signal': 6}, '信号 6'),
        ({'state': 'failed', 'reason': 'timeout'}, '超时'),
        ({'state': 'failed', 'reason': 'cannot_start'}, '无法启动'),
        ({'state': 'failed', 'reason': 'not_executable'}, '无法执行'),
      ]) {
        final result = await probe(report);
        expect(result.ok, isFalse);
        expect(result.capability.state, OxHarnessCapabilityState.failed);
        expect(result.capability.error, contains(message));
      }
    });

    test('发现 Windows 启动脚本时提示补全现有 CLI 安装', () async {
      bridge.cliFound = false;
      bridge.cliVersion = '';
      bridge.cliStartup = {'state': 'failed', 'reason': 'shell_launcher'};

      final result = await OxHarnessTransport().health(configFor());

      expect(result.ok, isFalse);
      expect(result.capability.state, OxHarnessCapabilityState.failed);
      expect(
        result.message,
        'Claude Code 仅找到 Windows 启动脚本（.cmd、.bat 或 .ps1）。'
        '请在主机修复 CLI 安装，补全程序文件后重试。',
      );
      expect(result.capability.error, result.message);
    });

    test('未配置地址时不发请求', () async {
      final transport = OxHarnessTransport();
      final result = await transport.health(
        const OxHarnessConnectionConfig(harness: 'claude', endpoint: ''),
      );

      expect(result.ok, isFalse);
      expect(result.capability.state, OxHarnessCapabilityState.unconfigured);
      expect(bridge.requests, isEmpty);
    });

    test('本机 Ubuntu 换端口后使用新连接并保留原配置身份', () async {
      final restarted = await _FakeBridge.start();
      addTearDown(restarted.close);
      var endpoint = bridge.baseUrl;
      final transport = OxHarnessTransport(
        resolveContainer: () async => (endpoint: endpoint, token: 'local-token'),
      );
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: oxContainerHarnessEndpoint,
        authType: 'none',
        token: 'remote-token',
        keyPool: ['remote-token'],
      );
      final binding = config.binding;

      expect((await transport.health(config)).ok, isTrue);
      endpoint = restarted.baseUrl;
      expect((await transport.health(config)).ok, isTrue);
      expect(config.binding, binding);
      expect(bridge.requests.single.headers['authorization'], 'Bearer local-token');
      expect(restarted.requests.single.headers['authorization'], 'Bearer local-token');
    });

    test('本机 Ubuntu 拒绝非回环地址', () async {
      final transport = OxHarnessTransport(
        resolveContainer: () async =>
            (endpoint: 'http://localhost:8765', token: 'local-token'),
      );
      final result = await transport.health(
        const OxHarnessConnectionConfig(
          harness: 'claude',
          endpoint: oxContainerHarnessEndpoint,
        ),
      );
      expect(result.ok, isFalse);
      expect(result.message, contains('无效的桥接地址'));
      expect(bridge.requests, isEmpty);
    });

    test('连接失败时分别提示主机名解析、HTTPS 证书和网络错误', () async {
      final transport = OxHarnessTransport();
      for (final (error, expected) in [
        (const SocketException("Failed host lookup: 'host.invalid'"), 'DNS'),
        (const HandshakeException('CERTIFICATE_VERIFY_FAILED'), '证书'),
        (const SocketException('Connection refused'), '地址和网络'),
      ]) {
        final result = await HttpOverrides.runWithHttpOverrides(
          () => transport.health(configFor()),
          _FailedSocketConnection(error),
        );
        expect(result.ok, isFalse);
        expect(result.capability.error, contains(expected));
        expect(result.message, result.capability.error);
      }
      expect((await transport.health(configFor())).ok, isTrue);
    });

    test('401 明确报令牌被拒', () async {
      bridge.rejectAuth = true;
      final transport = OxHarnessTransport();
      final result = await transport.health(configFor());

      expect(result.ok, isFalse);
      expect(result.capability.state, OxHarnessCapabilityState.failed);
      expect(result.message, contains('401'));
    });

    test('后端未安装时报告未安装', () async {
      final transport = OxHarnessTransport();
      final result = await transport.health(
        OxHarnessConnectionConfig(
          harness: 'dsh',
          endpoint: bridge.baseUrl,
          token: 'secret',
        ),
      );

      expect(result.ok, isFalse);
      expect(result.message, contains('未安装'));
      expect(bridge.requests.single.headers['x-ox-health-harness'], 'dsh');
    });

    test('桥接不认识该后端时明确说明', () async {
      final transport = OxHarnessTransport();
      final result = await transport.health(
        OxHarnessConnectionConfig(
          harness: 'hermes',
          endpoint: bridge.baseUrl,
          token: 'secret',
        ),
      );

      expect(result.ok, isFalse);
      expect(result.message, contains('不认识'));
    });

    test('地址不可达时按失败上报，不伪装成功', () async {
      final transport = OxHarnessTransport(
        connectTimeout: const Duration(milliseconds: 300),
        healthReadTimeout: const Duration(milliseconds: 300),
      );
      final result = await transport.health(
        const OxHarnessConnectionConfig(
          harness: 'claude',
          endpoint: 'http://127.0.0.1:1',
          token: 't',
        ),
      );

      expect(result.ok, isFalse);
      expect(result.capability.state, OxHarnessCapabilityState.failed);
    });
  });

  group('Ubuntu 停止后续发', () {
    const container = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: oxContainerHarnessEndpoint,
    );
    const sid = 'oxs_0123456789abcdef';
    late OxHarnessSessions sessions;

    setUp(() async {
      final store = OxHarnessMemoryConversationStore();
      sessions = OxHarnessSessions(store);
      await store.write(
        OxHarnessConversation(owner: 'chat', binding: container.binding)
          ..bridge = sid
          ..nativeSession = 'native-$sid',
      );
    });

    OxHarnessTurnHandle send(
      OxHarnessTransport transport,
      _TurnRecorder recorder, {
      OxHarnessConnectionConfig? config,
    }) => transport.turn(
      config: config ?? container,
      sessions: sessions,
      owner: 'chat',
      userId: 'next',
      rows: [_row('next', 'user', '继续核对书单')],
      callbacks: recorder.callbacks,
    );

    OxHarnessTransport local() => OxHarnessTransport(
      resolveContainer: () async => (endpoint: bridge.baseUrl, token: 'local'),
    );

    test('桥接清理上一轮后只执行一次下一条消息', () async {
      bridge.turnConflicts.addAll(['session_busy', 'session_busy']);
      final recorder = _TurnRecorder();
      await send(local(), recorder).done;

      expect(recorder.errors, isEmpty);
      expect(recorder.dones, ['回显：继续核对书单|native-$sid']);
      expect(bridge.turnTexts, {
        sid: ['继续核对书单'],
      });
      expect(bridge.requests, hasLength(3));
      expect(bridge.requests.map((r) => r.path).toSet(), {
        '/v1/sessions/$sid/turns',
      });
      expect(bridge.requests.map((r) => r.body).toSet(), hasLength(1));
      expect(
        bridge.requests.every(
          (r) => !r.json.containsKey('resume_event_stream'),
        ),
        isTrue,
      );
      expect(
        (await sessions.read('chat', container)).nativeSession,
        'native-$sid',
      );
    });

    test('等待时取消可立即结束本轮', () async {
      bridge.turnConflicts.add('session_busy');
      final rejected = Completer<void>();
      bridge.onTurnConflict = rejected.complete;
      final recorder = _TurnRecorder();
      final handle = send(local(), recorder);
      await rejected.future;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      handle.cancel();
      await handle.done.timeout(const Duration(milliseconds: 180));

      expect(recorder.errors, isEmpty);
      expect(recorder.dones, isEmpty);
      expect(bridge.requests, hasLength(1));
      expect(bridge.turnTexts, isEmpty);
    });

    test('桥接一直忙时结束等待并报告失败', () async {
      bridge.turnConflicts.addAll(List.filled(10, 'session_busy'));
      final recorder = _TurnRecorder();
      await send(local(), recorder).done.timeout(const Duration(seconds: 6));

      expect(recorder.errors.single, contains('此会话正在执行另一项操作'));
      expect(recorder.dones, isEmpty);
      expect(bridge.requests, hasLength(5));
      expect(bridge.turnTexts, isEmpty);
    });

    test('等待时桥接地址更改，本轮请求与令牌不会发往新地址', () async {
      final replacement = await _FakeBridge.start();
      addTearDown(replacement.close);
      var host = bridge;
      final recorder = _TurnRecorder();
      bridge.turnConflicts.add('session_busy');
      bridge.onTurnConflict = () => host = replacement;
      final transport = OxHarnessTransport(
        resolveContainer: () async => (endpoint: host.baseUrl, token: 'local'),
      );
      await send(transport, recorder).done;

      expect(recorder.errors.single, contains('Ubuntu 桥接已更改'));
      expect(recorder.dones, isEmpty);
      expect(bridge.requests.single.headers['authorization'], 'Bearer local');
      expect(replacement.requests, isEmpty);
    });

    test('其他冲突和远端会话忙仍只提交一次', () async {
      bridge.turnConflicts.add('another_conflict');
      final localRecorder = _TurnRecorder();
      await send(local(), localRecorder).done;
      expect(localRecorder.errors.single, contains('another_conflict'));
      expect(bridge.requests, hasLength(1));

      bridge.requests.clear();
      bridge.turnConflicts.add('session_busy');
      final remoteRecorder = _TurnRecorder();
      await send(
        OxHarnessTransport(),
        remoteRecorder,
        config: configFor(),
      ).done;
      expect(remoteRecorder.errors.single, contains('此会话正在执行另一项操作'));
      expect(
        bridge.requests.where((r) => r.path.endsWith('/turns')),
        hasLength(1),
      );
      expect(bridge.turnTexts, isEmpty);
    });

    test('桥接确认接收后断流时不再提交消息', () async {
      bridge.truncateBeforeDone = true;
      final recorder = _TurnRecorder();
      await send(local(), recorder).done;

      expect(recorder.errors.single, contains('在 done 之前结束'));
      expect(recorder.dones, isEmpty);
      expect(bridge.requests, hasLength(1));
      expect(bridge.turnTexts, {
        sid: ['继续核对书单'],
      });
    });
  });

  group('轮次与 done 边界', () {
    test('Kiro 校验 ACP 工具审批回执，桥接失效时保留原会话', () async {
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor().copyWith(harness: 'kiro');
      const owner = 'kiro-chat';
      const first = OxHarnessHistoryRow(
        id: 'm1',
        role: 'user',
        content: '读取文档',
      );
      const second = OxHarnessHistoryRow(id: 'm2', role: 'user', content: '继续');
      bridge.sessionHarness = 'kiro';
      bridge.sessionTransport = 'acp-stdio';

      Future<_TurnRecorder> send(List<OxHarnessHistoryRow> rows) async {
        final recorder = _TurnRecorder();
        await transport
            .turn(
              config: config,
              sessions: sessions,
              owner: owner,
              userId: rows.last.id,
              rows: rows,
              callbacks: recorder.callbacks,
            )
            .done;
        return recorder;
      }

      expect((await send([first])).errors.single, contains('ACP 工具审批'));
      expect(bridge.requests.single.path, '/v1/sessions');
      expect(
        bridge.requests.single.json.containsKey('permission_mode'),
        isFalse,
      );

      bridge.sessionInteractivePermissions = true;
      final done = await send([first]);
      expect(done.errors, isEmpty);
      expect(bridge.requests.last.json['interactive_permissions'], isTrue);
      final saved = await sessions.read(owner, config);
      final history = [
        first,
        OxHarnessHistoryRow(
          id: 'a1',
          role: 'assistant',
          turn: first.id,
          content: done.dones.single.split('|').first,
          finalRow: true,
        ),
        second,
      ];

      bridge.sessionTransport = 'unknown';
      expect((await send(history)).errors.single, contains('ACP 工具审批'));
      expect(bridge.requests.last.path, '/v1/sessions/${saved.bridge}');
      expect(bridge.requests.last.method, 'GET');

      bridge.sessionTransport = 'acp-stdio';
      bridge.expiredSessions.add(saved.bridge);
      expect((await send(history)).errors.single, contains('请新建会话'));
      expect(bridge.requests.last.path, '/v1/sessions/${saved.bridge}');
      expect(
        bridge.requests.where((r) => r.path == '/v1/sessions'),
        hasLength(2),
      );
      final retained = await sessions.read(owner, config);
      expect(retained.bridge, saved.bridge);
      expect(retained.nativeSession, saved.nativeSession);
    });

    test('Hermes 和 DeepSeek Harness 的聊天轮次请求工具审批', () async {
      final transport = OxHarnessTransport();
      for (final backend in ['hermes', 'dsh']) {
        bridge.sessionHarness = backend;
        final recorder = _TurnRecorder();
        await transport.turn(
          config: configFor().copyWith(harness: backend),
          sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
          owner: 'chat-$backend',
          userId: 'm1',
          rows: [_row('m1', 'user', '读取文件')],
          callbacks: recorder.callbacks,
        ).done;
        expect(recorder.errors, isEmpty);
        expect(bridge.requests.last.json['interactive_permissions'], isTrue);
      }
    });

    test('本机审批在创建和复用会话时都要求 Host 确认 ACP', () async {
      final transport = OxHarnessTransport(
        resolveContainer: () async => (endpoint: bridge.baseUrl, token: 'local'),
      );
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      const config = OxHarnessConnectionConfig(
        harness: 'opencode',
        endpoint: oxContainerHarnessEndpoint,
        openCodeApprovalOwner: 'agent-a',
      );
      final acceptedRows = <OxHarnessHistoryRow>[];
      Future<_TurnRecorder> send(String id) async {
        final recorder = _TurnRecorder();
        final user = _row(id, 'user', '读取文档');
        await transport.turn(
          config: config,
          sessions: sessions,
          owner: 'chat',
          userId: id,
          rows: [...acceptedRows, user],
          callbacks: recorder.callbacks,
        ).done;
        if (recorder.dones.isNotEmpty) {
          acceptedRows.addAll([
            user,
            OxHarnessHistoryRow(
              id: 'reply-$id',
              role: 'assistant',
              turn: id,
              content: recorder.dones.single,
              finalRow: true,
            ),
          ]);
        }
        return recorder;
      }
      Iterable<_RecordedRequest> turns() =>
          bridge.requests.where((r) => r.path.endsWith('/turns'));
      bridge.sessionHarness = 'opencode';
      expect((await send('m1')).errors.single, contains('未确认'));
      expect(turns(), isEmpty);
      expect(bridge.requests.single.json['permission_mode'], oxOpenCodeApprovalMode);
      bridge.sessionTransport = 'acp';
      expect((await send('m2')).errors, isEmpty);
      expect(turns(), hasLength(1));
      for (final receipt in [null, 'run-session']) {
        bridge.sessionTransport = receipt;
        expect((await send('m3')).errors.single, contains('未确认'));
        expect(turns(), hasLength(1));
        expect(bridge.requests.last.method, 'GET');
      }
      bridge.sessionTransport = 'acp';
      bridge.readbackSessionId = 'another-session';
      expect((await send('m3')).errors.single, contains('未确认'));
      expect(turns(), hasLength(1));
      bridge.readbackSessionId = null;
      bridge.sessionHarness = 'codex';
      expect((await send('m3')).errors.single, contains('未确认'));
      expect(turns(), hasLength(1));
    });

    test('首轮创建会话并完整投影事件', () async {
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final recorder = _TurnRecorder();
      final config = configFor();

      final handle = transport.turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm1',
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '你好')],
        callbacks: recorder.callbacks,
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder.errors, isEmpty);
      expect(recorder.texts, <String>['回显：你好']);
      expect(recorder.toolCalls, hasLength(1));
      expect(recorder.toolResults, <String>['echo|echo:你好|false']);
      expect(recorder.dones, hasLength(1));
      expect(recorder.dones.first, contains('回显：你好'));
      expect(recorder.contexts, hasLength(1));
      expect(recorder.contexts.first['prompt_tokens'], isNotNull);

      final created = bridge.requests
          .firstWhere((request) => request.path == '/v1/sessions');
      expect(created.method, 'POST');
      expect(created.json['harness'], 'claude');
      expect(created.json['cwd'], '/work');

      final turn = bridge.requests
          .firstWhere((request) => request.path.endsWith('/turns'));
      expect(turn.method, 'POST');
      expect(turn.json['timeout'], 600);
      expect(turn.json['text'], contains('你好'));

      final conversation = await sessions.read('chat-1', config);
      expect(conversation.bridge, isNotEmpty);
      expect(conversation.nativeSession, isNotEmpty);
      expect(conversation.pending!['generated'], isNotNull);
    });

    test('只有电脑 Host 的对话提交携带共享主人标记', () async {
      final transport = OxHarnessTransport(
        resolveDesktop: (_) async =>
            (endpoint: bridge.baseUrl, token: 'owner-token'),
        resolveContainer: () async =>
            (endpoint: bridge.baseUrl, token: 'container-token'),
      );
      final configs = [
        configFor().copyWith(endpoint: oxDesktopHarnessEndpoint),
        configFor().copyWith(
          authType: 'custom',
          customHeaders: const {
            'Authorization': 'Bearer remote-token',
            'X-Ox-Gui-Owner-Turn': '1',
          },
        ),
        configFor().copyWith(endpoint: oxContainerHarnessEndpoint),
      ];
      for (final config in configs) {
        bridge.requests.clear();
        final recorder = _TurnRecorder();
        final handle = transport.turn(
          config: config,
          sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
          owner: 'chat',
          userId: 'm1',
          rows: [_row('m1', 'user', '你好')],
          callbacks: recorder.callbacks,
        );
        await handle.done.timeout(const Duration(seconds: 10));

        expect(recorder.errors, isEmpty);
        expect(recorder.dones, hasLength(1));
        final posted = bridge.requests.singleWhere(
          (request) => request.path.endsWith('/turns'),
        );
        expect(posted.method, 'POST');
        expect(
          posted.headers['x-ox-gui-owner-turn'],
          config.usesDesktop ? '1' : null,
        );
        expect(
          posted.headers['x-ox-turn-request-id'],
          config.usesContainer ? isNull : matches(r'^[0-9a-f]{32}$'),
        );
        for (final request in bridge.requests.where((row) => row != posted)) {
          expect(request.headers, isNot(contains('x-ox-gui-owner-turn')));
        }
      }
    });

    test('done 之后对端保持连接时仍立即完成', () async {
      bridge.keepConnectionAfterDone = true;
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final recorder = _TurnRecorder();

      final stopwatch = Stopwatch()..start();
      final handle = transport.turn(
        config: configFor(),
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm1',
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '保持连接')],
        callbacks: recorder.callbacks,
      );
      await handle.done.timeout(const Duration(seconds: 3));
      stopwatch.stop();

      expect(recorder.dones, hasLength(1));
      expect(recorder.errors, isEmpty);
      // 对端还要 5 秒才关闭连接；客户端按 done 完成，远早于它。
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('done 之前断流时上报失败', () async {
      bridge.truncateBeforeDone = true;
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final recorder = _TurnRecorder();

      final handle = transport.turn(
        config: configFor(),
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm1',
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '断流')],
        callbacks: recorder.callbacks,
      );
      await handle.done.timeout(const Duration(seconds: 10));

      expect(recorder.dones, isEmpty);
      expect(recorder.errors, <String>['Harness 事件流在 done 之前结束']);
    });

    test('会话过期后自动重建一次并重发', () async {
      final transport = OxHarnessTransport();
      final store = OxHarnessMemoryConversationStore();
      final sessions = OxHarnessSessions(store);
      final config = configFor();

      // 第一轮建立会话。
      final first = _TurnRecorder();
      await transport
          .turn(
            config: config,
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm1',
            rows: <OxHarnessHistoryRow>[_row('m1', 'user', '第一问')],
            callbacks: first.callbacks,
          )
          .done
          .timeout(const Duration(seconds: 10));
      final bridgeId = (await sessions.read('chat-1', config)).bridge;
      expect(bridgeId, isNotEmpty);

      // 服务端把该会话标记为过期。
      bridge.expiredSessions.add(bridgeId);

      final second = _TurnRecorder();
      await transport
          .turn(
            config: config,
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm2',
            rows: <OxHarnessHistoryRow>[
              _row('m1', 'user', '第一问'),
              _row('m2', 'user', '第二问'),
            ],
            callbacks: second.callbacks,
          )
          .done
          .timeout(const Duration(seconds: 10));

      expect(second.errors, isEmpty);
      expect(second.dones, hasLength(1));
      final rebuilt = (await sessions.read('chat-1', config)).bridge;
      expect(rebuilt, isNotEmpty);
      expect(rebuilt, isNot(bridgeId));
      // 旧会话被记入 previous。
      final conversation = await sessions.read('chat-1', config);
      expect(
        conversation.previous.any((item) => item['bridge'] == bridgeId),
        isTrue,
      );
    });

    test('桥接地址未配置时直接失败', () async {
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final recorder = _TurnRecorder();

      await transport
          .turn(
            config: const OxHarnessConnectionConfig(
              harness: 'claude',
              endpoint: '',
            ),
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm1',
            rows: <OxHarnessHistoryRow>[_row('m1', 'user', '问')],
            callbacks: recorder.callbacks,
          )
          .done
          .timeout(const Duration(seconds: 5));

      expect(recorder.errors, <String>['Harness 桥接地址未配置']);
      expect(recorder.dones, isEmpty);
    });
  });

  group('取消与并发隔离', () {
    test('取消后不再上报结果，取消后可重新发送', () async {
      bridge.eventDelay = const Duration(milliseconds: 120);
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor();

      final cancelled = _TurnRecorder();
      final handle = transport.turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm1',
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '会被取消')],
        callbacks: cancelled.callbacks,
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      handle.cancel();
      await handle.done.timeout(const Duration(seconds: 5));

      expect(handle.isCancelled, isTrue);
      expect(cancelled.dones, isEmpty);
      expect(cancelled.errors, isEmpty);

      // 取消后重发同一轮：必须真正完成。
      bridge.eventDelay = Duration.zero;
      final retried = _TurnRecorder();
      await transport
          .turn(
            config: config,
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm1',
            rows: <OxHarnessHistoryRow>[_row('m1', 'user', '会被取消')],
            callbacks: retried.callbacks,
          )
          .done
          .timeout(const Duration(seconds: 10));

      expect(retried.errors, isEmpty);
      expect(retried.dones, hasLength(1));
      expect(retried.dones.first, contains('会被取消'));
    });

    test('取消后不把断流当成错误上报', () async {
      bridge.eventDelay = const Duration(milliseconds: 150);
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final recorder = _TurnRecorder();

      final handle = transport.turn(
        config: configFor(),
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm1',
        rows: <OxHarnessHistoryRow>[_row('m1', 'user', '取消中')],
        callbacks: recorder.callbacks,
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      handle.cancel();
      await handle.done.timeout(const Duration(seconds: 5));
      // 给残留回调留出时间：取消后不应再有任何上报。
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(recorder.dones, isEmpty);
      expect(recorder.errors, isEmpty);
    });

    test('两个对话各自持有会话，晚回结果不串台', () async {
      bridge.eventDelay = const Duration(milliseconds: 40);
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor();

      final firstRecorder = _TurnRecorder();
      final secondRecorder = _TurnRecorder();

      final firstHandle = transport.turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'a1',
        rows: <OxHarnessHistoryRow>[_row('a1', 'user', '会话一')],
        callbacks: firstRecorder.callbacks,
      );
      final secondHandle = transport.turn(
        config: config,
        sessions: sessions,
        owner: 'chat-2',
        userId: 'b1',
        rows: <OxHarnessHistoryRow>[_row('b1', 'user', '会话二')],
        callbacks: secondRecorder.callbacks,
      );
      await Future.wait(<Future<void>>[
        firstHandle.done,
        secondHandle.done,
      ]).timeout(const Duration(seconds: 15));

      expect(firstRecorder.errors, isEmpty);
      expect(secondRecorder.errors, isEmpty);
      expect(firstRecorder.dones.single, contains('会话一'));
      expect(secondRecorder.dones.single, contains('会话二'));
      expect(
        firstRecorder.dones.single.contains('会话二'),
        isFalse,
        reason: '会话一不应收到会话二的内容',
      );

      final firstBridge = (await sessions.read('chat-1', config)).bridge;
      final secondBridge = (await sessions.read('chat-2', config)).bridge;
      expect(firstBridge, isNotEmpty);
      expect(secondBridge, isNotEmpty);
      expect(firstBridge, isNot(secondBridge));

      // 每个会话只收到自己的正文。
      expect(bridge.turnTexts[firstBridge]!.single, contains('会话一'));
      expect(bridge.turnTexts[secondBridge]!.single, contains('会话二'));
    });
  });

  group('上下文与 compact', () {
    test('上下文查询返回摘要与实际数据', () async {
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor();

      final recorder = _TurnRecorder();
      await transport
          .turn(
            config: config,
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm1',
            rows: <OxHarnessHistoryRow>[_row('m1', 'user', '问')],
            callbacks: recorder.callbacks,
          )
          .done
          .timeout(const Duration(seconds: 10));
      final bridgeId = (await sessions.read('chat-1', config)).bridge;

      final result = await transport.context(config, bridgeId);
      expect(result.ok, isTrue);
      expect(result.message, contains('120 / 1000 tok'));
      expect(result.context['prompt_tokens'], 120);
    });

    test('没有会话时上下文查询给出可操作提示', () async {
      final transport = OxHarnessTransport();
      final result = await transport.context(configFor(), '');
      expect(result.ok, isFalse);
      expect(result.message, contains('先发一条消息'));
    });

    test('compact 走真实端点并返回结果', () async {
      final transport = OxHarnessTransport();
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor();
      final recorder = _TurnRecorder();
      await transport
          .turn(
            config: config,
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm1',
            rows: <OxHarnessHistoryRow>[_row('m1', 'user', '问')],
            callbacks: recorder.callbacks,
          )
          .done
          .timeout(const Duration(seconds: 10));
      final bridgeId = (await sessions.read('chat-1', config)).bridge;

      final result = await transport.compact(config, bridgeId);
      expect(result, contains('原生压缩完成'));
      expect(result, contains('fake compaction completed'));
    });

    test('不支持桥接的后端不发起 compact', () async {
      final transport = OxHarnessTransport();
      final result = await transport.compact(
        const OxHarnessConnectionConfig(
          harness: 'api',
          endpoint: 'http://127.0.0.1:1',
        ),
        'oxs_aaaaaaaaaaaaaaaa',
      );
      expect(result, 'transport-not-connected');
    });
  });

  group('附件上传', () {
    test('上传按传输字节报告进度，核对回执后就绪', () async {
      final transport = OxHarnessTransport(stagingDirectory: tempDir);
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor();

      final file = File('${tempDir.path}${Platform.pathSeparator}note.txt');
      final contents = '附件内容' * 24000;
      await file.writeAsString(contents);
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );

      final receiptGate = Completer<void>();
      bridge.uploadReceiptGate = receiptGate.future;
      final awaitingReceipt = Completer<void>();
      final updates = <OxHarnessAttachmentProgress>[];
      final recorder = _TurnRecorder(
        onAttachmentProgress: (update) {
          updates.add(update);
          if (update.stage == OxHarnessAttachmentStage.awaitingReceipt) {
            awaitingReceipt.complete();
          }
        },
      );
      final handle = transport.turn(
        config: config,
        sessions: sessions,
        owner: 'chat-1',
        userId: 'm1',
        rows: [_row('m1', 'user', '带附件')],
        callbacks: recorder.callbacks,
        attachments: {
          'm1': () => [attachment],
        },
      );
      try {
        await awaitingReceipt.future.timeout(const Duration(seconds: 5));
        expect(updates.first.stage, OxHarnessAttachmentStage.checking);
        expect(updates.last.stage, OxHarnessAttachmentStage.awaitingReceipt);
        expect(updates.last.sentBytes, attachment.bytes);
        final sent = updates
            .where((update) => update.stage == OxHarnessAttachmentStage.sending)
            .map((update) => update.sentBytes)
            .toList();
        expect(sent.first, 0);
        expect(sent.last, attachment.bytes);
        expect(sent.length, greaterThan(2));
        expect(sent, [...sent]..sort());
        expect(
          updates
              .map(
                (update) => (
                  update.name,
                  update.index,
                  update.count,
                  update.totalBytes,
                ),
              )
              .toSet(),
          {('note.txt', 1, 1, attachment.bytes)},
        );
        expect(
          bridge.requests.any((request) => request.path.endsWith('/turns')),
          isFalse,
        );
      } finally {
        receiptGate.complete();
      }
      await handle.done.timeout(const Duration(seconds: 5));

      expect(recorder.errors, isEmpty);
      expect(recorder.dones, hasLength(1));
      expect(
        updates.where(
          (update) => update.stage == OxHarnessAttachmentStage.ready,
        ),
        [updates.last],
      );

      final upload = bridge.requests.firstWhere(
        (request) =>
            request.method == 'PUT' && request.path.contains('/attachments/'),
      );
      expect(upload.headers['x-ox-sha256'], attachment.sha256);
      expect(upload.headers['x-ox-source'], attachment.source);
      expect(upload.headers['x-ox-kind'], 'file');
      expect(upload.body, contents);

      final turn = bridge.requests.firstWhere(
        (request) => request.path.endsWith('/turns'),
      );
      final attached = turn.json['attachments'] as List<dynamic>;
      expect(attached, hasLength(1));
      expect((attached.first as Map<String, dynamic>)['id'], attachment.id);
    });

    test('只复用校验通过的附件回执', () async {
      final transport = OxHarnessTransport(stagingDirectory: tempDir);
      final file = File('${tempDir.path}${Platform.pathSeparator}note.txt');
      await file.writeAsString('附件内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      await file.delete();

      final updates = <OxHarnessAttachmentProgress>[];
      Future<_TurnRecorder> send() async {
        final recorder = _TurnRecorder(onAttachmentProgress: updates.add);
        await transport
            .turn(
              config: configFor(),
              sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
              owner: 'chat-1',
              userId: 'm1',
              rows: [_row('m1', 'user', '带附件')],
              callbacks: recorder.callbacks,
              attachments: {
                'm1': () => [attachment],
              },
            )
            .done
            .timeout(const Duration(seconds: 5));
        return recorder;
      }

      bridge.cachedUploadReceipt = attachment.toManifest();
      expect((await send()).dones, hasLength(1));
      expect(updates.map((update) => (update.stage, update.sentBytes)), [
        (OxHarnessAttachmentStage.checking, 0),
        (OxHarnessAttachmentStage.ready, 0),
      ]);

      updates.clear();
      bridge.cachedUploadReceipt!['bytes'] = '${attachment.bytes}';
      expect((await send()).errors.single, contains('回执不一致'));
      expect(updates.single.stage, OxHarnessAttachmentStage.checking);
      expect(
        bridge.requests.where((request) => request.path.endsWith('/turns')),
        hasLength(1),
      );
      expect(
        bridge.requests.where((request) => request.method == 'PUT'),
        isEmpty,
      );
    });

    test('附件归属与消息不符时拒绝发送', () async {
      final transport = OxHarnessTransport(stagingDirectory: tempDir);
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor();

      final file = File('${tempDir.path}${Platform.pathSeparator}note.txt');
      await file.writeAsString('附件内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'other-message',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );

      final recorder = _TurnRecorder();
      await transport
          .turn(
            config: config,
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm1',
            rows: <OxHarnessHistoryRow>[_row('m1', 'user', '带附件')],
            callbacks: recorder.callbacks,
            attachments: <String, OxHarnessAttachmentsForRow>{'m1': () => [attachment]},
          )
          .done
          .timeout(const Duration(seconds: 10));

      expect(recorder.dones, isEmpty);
      expect(recorder.errors.single, contains('附件消息的对话归属已改变'));
      // 归属不符时不应产生上传请求。
      expect(
        bridge.requests.any((request) => request.method == 'PUT'),
        isFalse,
      );
    });

    test('回执不一致时拒绝继续发送', () async {
      bridge.corruptUploadReceipt = true;
      final transport = OxHarnessTransport(stagingDirectory: tempDir);
      final sessions = OxHarnessSessions(OxHarnessMemoryConversationStore());
      final config = configFor();

      final file = File('${tempDir.path}${Platform.pathSeparator}note.txt');
      await file.writeAsString('附件内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );

      final updates = <OxHarnessAttachmentProgress>[];
      final recorder = _TurnRecorder(onAttachmentProgress: updates.add);
      await transport
          .turn(
            config: config,
            sessions: sessions,
            owner: 'chat-1',
            userId: 'm1',
            rows: <OxHarnessHistoryRow>[_row('m1', 'user', '带附件')],
            callbacks: recorder.callbacks,
            attachments: <String, OxHarnessAttachmentsForRow>{'m1': () => [attachment]},
          )
          .done
          .timeout(const Duration(seconds: 10));

      expect(recorder.dones, isEmpty);
      expect(recorder.errors.single, contains('回执不一致'));
      expect(updates.last.stage, OxHarnessAttachmentStage.awaitingReceipt);
      expect(
        bridge.requests.any((request) => request.path.endsWith('/turns')),
        isFalse,
      );
    });
  });

  test('共享对话在对应轮次确认后报告附件就绪', () async {
    const alias = 'oxg_0123456789abcdef0123456789abcdef';
    const turn = '0123456789abcdef0123456789abcdef';
    final share = OxGuiShare(
      id: alias,
      title: '文稿',
      harness: 'claude',
      model: '',
      receipt: 'a' * 43,
      after: 0,
      expiresIn: 900,
      supportsAttachment: true,
    );
    final payload = utf8.encode('附件内容\u0000' * 12000);
    final source = await File('${tempDir.path}/note.txt').writeAsBytes(payload);
    final attachment = await OxHarnessAttachment.describe(
      owner: alias,
      messageId: turn,
      filePath: source.path,
      displayName: 'note.txt',
      kind: 'file',
    );
    final staging = Directory('${tempDir.path}/staging');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var receiptGate = Completer<void>();
    var received = Completer<void>();
    var responseTurn = turn;
    server.listen((request) async {
      final gate = receiptGate;
      final confirmBody = received;
      final replyTurn = responseTurn;
      expect(request.uri.path, '/v1/sessions/$alias/gui-continuations');
      expect(request.method, 'POST');
      expect(request.headers.value('authorization'), 'Bearer test-device');
      expect(request.headers.contentType?.mimeType, 'application/octet-stream');
      final prefixBytes = int.parse(request.headers.value('x-ox-input-bytes')!);
      final body = await request.fold(
        <int>[],
        (bytes, part) => bytes..addAll(part),
      );
      expect(request.contentLength, prefixBytes + payload.length);
      expect(jsonDecode(utf8.decode(body.sublist(0, prefixBytes))), {
        'receipt': share.receipt,
        'turn_id': turn,
        'after': 0,
        'text': '继续',
        'attachment': attachment.toManifest(),
      });
      expect(body.sublist(prefixBytes), orderedEquals(payload));
      confirmBody.complete();
      await gate.future;
      final response = request.response;
      response.headers.set('x-ox-turn-id', replyTurn);
      response.headers.contentType = ContentType(
        'application',
        'x-ndjson',
        charset: 'utf-8',
      );
      response.writeln(
        jsonEncode({
          'session_id': alias,
          'event_seq': 1,
          'type': 'done',
          'text': '正文',
        }),
      );
      await response.close();
    });
    final config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: 'http://127.0.0.1:${server.port}',
      token: 'test-device',
    );
    final transport = OxHarnessTransport();
    final updates = <OxHarnessAttachmentProgress>[];
    var awaitingReceipt = Completer<void>();
    OxHarnessCall createCall() => OxHarnessCall(
      onAttachmentProgress: (update) {
        updates.add(update);
        if (update.stage == OxHarnessAttachmentStage.awaitingReceipt) {
          awaitingReceipt.complete();
        }
      },
    );
    Future<String> send(OxHarnessCall call) => transport.continueGuiShare(
      config,
      share,
      after: 0,
      turnId: turn,
      text: '继续',
      call: call,
      onText: (_) {},
      attachment: attachment,
      staging: staging,
    );

    const deadline = Duration(seconds: 5);
    final reply = send(createCall());
    try {
      await Future.wait([received.future, awaitingReceipt.future])
          .timeout(deadline);
      expect(updates.first.stage, OxHarnessAttachmentStage.checking);
      expect(
        updates.any(
          (update) =>
              update.stage == OxHarnessAttachmentStage.sending &&
              update.sentBytes > 0 &&
              update.sentBytes < payload.length,
        ),
        isTrue,
      );
      expect(updates.last.stage, OxHarnessAttachmentStage.awaitingReceipt);
      expect(updates.last.sentBytes, payload.length);
    } finally {
      receiptGate.complete();
    }
    expect(await reply.timeout(deadline), '正文');
    expect(updates.last.stage, OxHarnessAttachmentStage.ready);
    expect(updates.last.sentBytes, payload.length);
    expect(await staging.list().toList(), isEmpty);

    updates.clear();
    received = Completer<void>();
    awaitingReceipt = Completer<void>();
    responseTurn = 'f' * 32;
    await expectLater(
      send(createCall()).timeout(deadline),
      throwsA(isA<OxHarnessException>()),
    );
    expect(updates.last.stage, OxHarnessAttachmentStage.awaitingReceipt);
    expect(await staging.list().toList(), isEmpty);

    updates.clear();
    received = Completer<void>();
    awaitingReceipt = Completer<void>();
    receiptGate = Completer<void>();
    responseTurn = turn;
    final call = createCall();
    final cancelled = expectLater(
      send(call),
      throwsA(isA<OxHarnessCancelledException>()),
    );
    try {
      await Future.wait([received.future, awaitingReceipt.future])
          .timeout(deadline);
      call.cancel();
      await cancelled.timeout(deadline);
      expect(updates.last.stage, OxHarnessAttachmentStage.awaitingReceipt);
      expect(await staging.list().toList(), isEmpty);
    } finally {
      receiptGate.complete();
    }
  });

  test('手机接续仅在顺序和别名吻合时交付公开进度', () async {
    const alias = 'oxg_0123456789abcdef0123456789abcdef';
    const turn = '0123456789abcdef0123456789abcdef';
    final share = OxGuiShare(
      id: alias,
      title: '文稿',
      harness: 'claude',
      model: '',
      receipt: List.filled(43, 'a').join(),
      after: 0,
      expiresIn: 900,
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var firstAlias = alias;
    var firstSeq = 1;
    server.listen((request) async {
      await request.drain<void>();
      final reply = request.response;
      reply.headers.set('x-ox-turn-id', turn);
      reply.headers.contentType = ContentType(
        'application',
        'x-ndjson',
        charset: 'utf-8',
      );
      final rows = [
        {'type': 'thinking', 'text': '正在核对', 'system': 'private-profile'},
        {
          'type': 'tool_call',
          'name': 'workspace.读取',
          'arguments': 'private-args',
        },
        {
          'type': 'tool_result',
          'name': 'workspace.读取',
          'is_error': true,
          'content': 'private-result',
        },
        {'type': 'tool_call', 'name': '/private/name', 'id': 'tool-private'},
        {
          'type': 'permission',
          'approval_id': 'private-id',
          'detail': 'private-detail',
        },
        {'type': 'text', 'text': '正文'},
        {'type': 'done', 'text': '正文'},
      ];
      for (final (index, row) in rows.indexed) {
        reply.writeln(
          jsonEncode({
            'session_id': index == 0 ? firstAlias : alias,
            'event_seq': index == 0 ? firstSeq : index + 1,
            ...row,
          }),
        );
      }
      await reply.close();
    });
    final config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: 'http://127.0.0.1:${server.port}',
      token: 'test-device',
    );
    final transport = OxHarnessTransport();
    final events = <OxHarnessEvent>[], texts = <String>[];
    Future<String> send() => transport.continueGuiShare(
      config,
      share,
      after: 0,
      turnId: turn,
      text: '继续',
      call: OxHarnessCall(),
      onText: texts.add,
      onEvent: events.add,
    );
    expect(await send(), '正文');
    expect(texts, ['正文']);
    expect(events.map((event) => event.raw), [
      {'session_id': alias, 'event_seq': 1, 'type': 'thinking', 'text': '正在核对'},
      {
        'session_id': alias,
        'event_seq': 2,
        'type': 'tool_call',
        'name': 'workspace.读取',
      },
      {
        'session_id': alias,
        'event_seq': 3,
        'type': 'tool_result',
        'name': 'workspace.读取',
        'is_error': true,
      },
      {'session_id': alias, 'event_seq': 4, 'type': 'tool_call'},
      {'session_id': alias, 'event_seq': 5, 'type': 'permission'},
    ]);
    events.clear();
    texts.clear();
    firstAlias = 'oxg_other';
    await expectLater(send(), throwsA(isA<OxHarnessException>()));
    firstAlias = alias;
    firstSeq = 2;
    await expectLater(send(), throwsA(isA<OxHarnessException>()));
    expect(events, isEmpty);
    expect(texts, isEmpty);
  });

  group('NDJSON 解析与传输的衔接', () {
    test('分片 UTF-8 在多事件流中保持完整', () async {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      final payload = utf8.encode(
        '${jsonEncode(<String, dynamic>{'type': 'text', 'text': '第一段中文'})}\n'
        '${jsonEncode(<String, dynamic>{'type': 'text', 'text': '第二段中文'})}\n'
        '${jsonEncode(<String, dynamic>{'type': 'done', 'text': '完成'})}\n',
      );
      // 每 3 字节一片，必然切在多字节字符中间。
      for (var i = 0; i < payload.length; i += 3) {
        final end = i + 3 > payload.length ? payload.length : i + 3;
        stream.addBytes(payload.sublist(i, end));
      }

      expect(recorder.texts, <String>['第一段中文', '第二段中文']);
      expect(stream.outcome, OxHarnessStreamOutcome.done);
    });
  });
}

/// 解析测试用的最小记录器。
class _Recorder {
  final List<String> texts = <String>[];
  final List<String> errors = <String>[];
  final List<String> dones = <String>[];

  OxHarnessTurnCallbacks get callbacks => OxHarnessTurnCallbacks(
        onText: texts.add,
        onError: errors.add,
        onDone: (text, native) => dones.add('$text|$native'),
      );
}
