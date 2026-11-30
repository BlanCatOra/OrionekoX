import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/harness/harness.dart';

const _shareId = 'oxg_0123456789abcdef0123456789abcdef';
const _receipt = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFG';
const _token = 'oxdt_$_receipt';
const _share = OxGuiShare(
  id: _shareId,
  title: '共享对话',
  harness: 'claude',
  model: '',
  receipt: _receipt,
  after: 2,
  expiresIn: 3600,
);
const _startedAt = 1785580710123;
const _updatedAt = _startedAt + 12;

Map<String, Object> _turn(int sequence, String status) => {
  'turn_id': sequence.toRadixString(16).padLeft(32, '0'),
  'sequence': sequence,
  'status': status,
  'started_at_ms': _startedAt,
  'updated_at_ms': _updatedAt,
  'can_approve': status == 'waiting_for_approval',
};

Map<String, Object> _snapshot([List<Object> turns = const []]) => {
  'ok': true,
  'session_id': _shareId,
  'revision': 'a' * 64,
  'turns': turns,
};

Future<void> _reply(
  HttpRequest request,
  Object body, {
  int status = HttpStatus.ok,
}) async {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(body));
  await request.response.close();
}

void main() {
  late HttpServer server;
  late OxHarnessConnectionConfig config;
  late OxHarnessService service;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: 'http://127.0.0.1:${server.port}',
      token: _token,
    );
    service = OxHarnessService();
  });

  tearDown(() => server.close(force: true));

  test('配对凭据和共享回执同原会话，长等待使用独立的响应头预算', () async {
    const statuses = <String, OxGuiActivityStatus>{
      'running': OxGuiActivityStatus.running,
      'waiting_for_approval': OxGuiActivityStatus.waitingForApproval,
      'stopping': OxGuiActivityStatus.stopping,
      'completed': OxGuiActivityStatus.completed,
      'failed': OxGuiActivityStatus.failed,
      'stopped': OxGuiActivityStatus.stopped,
    };
    service = OxHarnessService(
      transport: OxHarnessTransport(
        requestReadTimeout: const Duration(milliseconds: 150),
      ),
    );
    final requestData =
        Completer<({String method, Uri uri, String? auth, Object? body})>();
    server.listen((request) async {
      requestData.complete((
        method: request.method,
        uri: request.uri,
        auth: request.headers.value(HttpHeaders.authorizationHeader),
        body: jsonDecode(await utf8.decoder.bind(request).join()),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _reply(
        request,
        _snapshot([
          for (final (index, name) in statuses.keys.indexed)
            _turn(index + 2, name),
        ]),
      );
    });

    final snapshot = await service.readGuiActivity(
      config,
      _share,
      known: 'b' * 64,
      wait: const Duration(seconds: 15),
    );
    final sent = await requestData.future;
    expect(sent.method, 'POST');
    expect(sent.uri.path, '/v1/sessions/$_shareId/gui-activity');
    expect(sent.uri.hasQuery, isFalse);
    expect(sent.auth, 'Bearer $_token');
    expect(sent.body, {
      'receipt': _receipt,
      'known': 'b' * 64,
      'wait_ms': 15000,
    });
    expect(snapshot.sessionId, _shareId);
    expect(snapshot.revision, 'a' * 64);
    expect(snapshot.turns.map((turn) => turn.status), statuses.values);
    for (final (index, turn) in snapshot.turns.indexed) {
      expect(turn.turnId, (index + 2).toRadixString(16).padLeft(32, '0'));
      expect(turn.sequence, index + 2);
      expect(turn.startedAtMs, _startedAt);
      expect(turn.updatedAtMs, _updatedAt);
      expect(
        turn.canApprove,
        turn.status == OxGuiActivityStatus.waitingForApproval,
      );
    }
    expect(() => snapshot.turns.clear(), throwsUnsupportedError);
  });

  test('即时快照支持空列表并省略等待参数', () async {
    final sent = Completer<Object?>();
    server.listen((request) async {
      sent.complete(jsonDecode(await utf8.decoder.bind(request).join()));
      await _reply(request, _snapshot());
    });
    final snapshot = await service.readGuiActivity(config, _share);
    expect(await sent.future, {'receipt': _receipt});
    expect(snapshot.turns, isEmpty);
  });

  test('共享运行只接收已知阶段，保留旧主机和非运行状态', () async {
    server.listen((request) async {
      await request.drain<void>();
      await _reply(
        request,
        _snapshot([
          {..._turn(1, 'running'), 'stage': 'thinking'},
          {..._turn(2, 'running'), 'stage': 'tool'},
          {..._turn(3, 'running'), 'stage': 'responding'},
          _turn(4, 'running'),
          {..._turn(5, 'waiting_for_approval'), 'stage': 'tool'},
          {..._turn(6, 'completed'), 'stage': 'responding'},
          {..._turn(7, 'running'), 'stage': '未识别的阶段'},
          {
            ..._turn(8, 'running'),
            'stage': {'name': 'tool'},
          },
        ]),
      );
    });

    final snapshot = await service.readGuiActivity(config, _share);
    expect(snapshot.turns.map((turn) => turn.stage), [
      OxAgentTaskStage.thinking,
      OxAgentTaskStage.tool,
      OxAgentTaskStage.responding,
      null,
      null,
      null,
      null,
      null,
    ]);
    expect(snapshot.turns[4].status, OxGuiActivityStatus.waitingForApproval);
    expect(snapshot.turns[4].canApprove, isTrue);
    expect(snapshot.turns[5].status, OxGuiActivityStatus.completed);
  });

  test('区分旧主机、共享撤回、配对撤回和服务故障', () async {
    final replies = [
      (404, {'ok': false, 'error': 'not found'}),
      (404, {'ok': false, 'code': 'gui_share_unavailable'}),
      (401, {'ok': false, 'error': 'unauthorized'}),
      (403, {'ok': false, 'error': 'not found'}),
      (503, {'ok': false, 'error': 'unavailable'}),
    ].iterator;
    server.listen((request) async {
      await request.drain<void>();
      replies.moveNext();
      final (status, body) = replies.current;
      await _reply(request, body, status: status);
    });

    await expectLater(
      service.readGuiActivity(config, _share),
      throwsA(isA<OxGuiActivityUnsupported>()),
    );
    for (var index = 0; index < 3; index++) {
      await expectLater(
        service.readGuiActivity(config, _share),
        throwsA(isA<OxGuiShareAccessDenied>()),
      );
    }
    await expectLater(
      service.readGuiActivity(config, _share),
      throwsA(
        isA<OxGuiConnectionInterrupted>().having(
          (error) => error.message,
          'message',
          '暂时无法联系到电脑。',
        ),
      ),
    );
  });

  test('主机断开时报告连接故障', () async {
    server.listen((request) async {
      await request.drain<void>();
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.destroy();
    });
    await expectLater(
      service.readGuiActivity(config, _share),
      throwsA(
        isA<OxHarnessException>().having(
          (error) => error.message,
          'message',
          '无法连接主机，请检查项目共享。',
        ),
      ),
    );
  });

  test('拒绝跨会话、重复轮次和格式无效的活动', () async {
    final valid = _turn(2, 'running');
    final replies = [
      {..._snapshot(), 'session_id': 'oxg_${'b' * 32}'},
      {..._snapshot(), 'revision': 'A' * 64},
      {..._snapshot(), 'turns': 'running'},
      _snapshot([
        for (var index = 1; index <= 9; index++) _turn(index, 'running'),
      ]),
      _snapshot([
        valid,
        {...valid, 'sequence': 3},
      ]),
      _snapshot([
        valid,
        {..._turn(3, 'running'), 'sequence': 2},
      ]),
      _snapshot([
        {...valid, 'turn_id': 'another turn'},
      ]),
      _snapshot([
        {...valid, 'sequence': 0},
      ]),
      _snapshot([
        {...valid, 'status': 'unknown'},
      ]),
      _snapshot([
        {...valid, 'started_at_ms': 0},
      ]),
      _snapshot([
        {...valid, 'updated_at_ms': 1},
      ]),
      _snapshot([
        {...valid, 'can_approve': 1},
      ]),
      _snapshot([
        {...valid, 'can_approve': true},
      ]),
    ];
    final pending = replies.iterator;
    server.listen((request) async {
      await request.drain<void>();
      pending.moveNext();
      await _reply(request, pending.current);
    });
    for (final _ in replies) {
      await expectLater(
        service.readGuiActivity(config, _share),
        throwsA(
          isA<OxHarnessException>().having(
            (error) => error.message,
            'message',
            '主机返回的对话活动无效。',
          ),
        ),
      );
    }
  });

  test('活动读取受响应大小上限约束', () async {
    server.listen((request) async {
      await request.drain<void>();
      await _reply(request, {..._snapshot(), 'padding': 'x' * 8192});
    });
    await expectLater(
      service.readGuiActivity(config, _share),
      throwsA(
        isA<OxHarnessException>().having(
          (error) => error.message,
          'message',
          '主机返回的对话活动超过读取上限。',
        ),
      ),
    );
  });

  test('等待主机快照时可取消', () async {
    final reachedHost = Completer<void>();
    server.listen((request) async {
      await request.drain<void>();
      reachedHost.complete();
    });
    final call = OxHarnessCall();
    final result = expectLater(
      service.readGuiActivity(
        config,
        _share,
        known: 'a' * 64,
        wait: const Duration(seconds: 15),
        call: call,
      ),
      throwsA(isA<OxHarnessCancelledException>()),
    );
    await reachedHost.future;
    call.cancel();
    await result.timeout(const Duration(seconds: 2));
  });

  test('已收到响应头后仍能取消正文读取', () async {
    final startedBody = Completer<void>();
    server.listen((request) async {
      await request.drain<void>();
      request.response.bufferOutput = false;
      request.response.write('{"ok":true,');
      await request.response.flush();
      startedBody.complete();
    });
    final call = OxHarnessCall();
    final result = expectLater(
      service.readGuiActivity(config, _share, call: call),
      throwsA(isA<OxHarnessCancelledException>()),
    );
    await startedBody.future;
    call.cancel();
    await result.timeout(const Duration(seconds: 2));
  });

  test('无效版本、等待参数和已取消请求不会到达主机', () async {
    server.listen((request) => fail('不应发送活动请求'));
    final badRequests = [
      service.readGuiActivity(config, _share, known: 'not-a-revision'),
      service.readGuiActivity(
        config,
        _share,
        wait: const Duration(milliseconds: -1),
      ),
      service.readGuiActivity(
        config,
        _share,
        wait: const Duration(milliseconds: 15001),
      ),
    ];
    await Future.wait([
      for (final request in badRequests)
        expectLater(request, throwsA(isA<OxHarnessException>())),
      expectLater(
        service.readGuiActivity(
          config,
          _share,
          call: OxHarnessCall()..cancel(),
        ),
        throwsA(isA<OxHarnessCancelledException>()),
      ),
    ]);
  });
}
