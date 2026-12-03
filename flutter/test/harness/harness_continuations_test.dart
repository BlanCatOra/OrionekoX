import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness.dart';

const bridge = 'oxs_1234567890abcdef';
const native = 'ses_printroom';
const owner = 'proof-session';
const initial = OxHarnessHistoryRow(id: 'u0', role: 'user', content: '核对页码。');
const initialReply = OxHarnessHistoryRow(
  id: 'a0',
  role: 'assistant',
  content: '第七页。',
  turn: 'u0',
  finalRow: true,
);

Map<String, dynamic> turn(
  int seq, {
  String status = 'completed',
  String? user,
  String? assistant,
}) => {
  'seq': seq,
  'turn_id': seq.toRadixString(16).padLeft(32, '0'),
  'status': status,
  'created_at': 1700000000 + seq,
  'finished_at': status == 'running' ? null : 1700000001 + seq,
  'user_text': user ?? '电脑请求 $seq',
  'assistant_text': assistant ?? (status == 'completed' ? '电脑答复 $seq' : ''),
};

Map<String, dynamic> receipt(
  List<Map<String, dynamic>> turns, {
  int retained = 0,
  int? next,
  bool more = false,
}) => {
  'ok': true,
  'session_id': bridge,
  'harness': 'opencode',
  'retained_after': retained,
  'next_after':
      next ??
      (turns.where((t) => t['status'] != 'running').lastOrNull?['seq'] ??
          retained),
  'has_more': more,
  'continuations': turns,
};

void respond(HttpRequest request, Object data, [int status = 200]) {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(data));
  unawaited(request.response.close());
}

class _Host {
  late final HttpServer server;
  late final OxHarnessConnectionConfig config;
  final paths = <String>[];
  final headers = <String?>[];
  Map<String, dynamic> session = {
    'session_id': bridge,
    'native_session': native,
    'harness': 'opencode',
  };
  int sessionStatus = 200;
  String? sessionRedirect;
  late void Function(HttpRequest) continuation;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = OxHarnessConnectionConfig(
      harness: 'opencode',
      endpoint: 'http://127.0.0.1:${server.port}',
      token: 'local-fixture',
    );
    continuation = (r) =>
        respond(r, receipt([turn(1), turn(2, status: 'running')]));
    server.listen((request) {
      paths.add(request.uri.toString());
      headers.add(request.headers.value(HttpHeaders.authorizationHeader));
      if (request.uri.path == '/v1/sessions/$bridge') {
        if (sessionRedirect != null) {
          request.response.statusCode = 302;
          request.response.headers.set('location', sessionRedirect!);
          unawaited(request.response.close());
        } else {
          respond(request, {'ok': true, 'session': session}, sessionStatus);
        }
      } else if (request.uri.path == '/v1/sessions/$bridge/continuations') {
        continuation(request);
      } else {
        respond(request, {'ok': false}, 404);
      }
    });
  }
}

Future<void> bind(
  OxHarnessService service,
  OxHarnessConnectionConfig config, {
  String who = owner,
}) async {
  final prepared = await service.sessions.prepare(
    owner: who,
    config: config,
    rows: [initial],
    userId: initial.id,
    system: '',
  );
  await service.sessions.bind(
    owner: who,
    config: config,
    userId: initial.id,
    attempt: prepared.attempt,
    bridge: bridge,
    nativeSession: native,
  );
  await service.sessions.generated(
    owner: who,
    config: config,
    userId: initial.id,
    attempt: prepared.attempt,
    bridge: bridge,
    text: initialReply.content,
  );
}

OxHarnessHistoryRow imported(
  String id,
  String role,
  String text, {
  String? edited,
  String sourceBridge = bridge,
}) => OxHarnessHistoryRow(
  id: id,
  role: role,
  content: edited ?? text,
  continuationBridge: sourceBridge,
  continuationDigest: OxHarnessHistoryRow(
    id: id,
    role: role,
    content: text,
  ).digest,
);

void main() {
  late _Host host;
  late OxHarnessService service;
  late Directory root;
  setUp(() async {
    host = _Host();
    await host.start();
    root = await Directory.systemTemp.createTemp('ox-harness-desktop-');
    service = OxHarnessService.withRoot(root);
    await bind(service, host.config);
  });
  tearDown(() async {
    await host.server.close(force: true);
    await root.delete(recursive: true);
  });
  Future<OxHarnessContinuationPage> read({
    OxHarnessCall? call,
    String expected = native,
  }) => service.readContinuations(
    host.config,
    owner,
    expectedNative: expected,
    call: call,
  );
  Future<OxHarnessConversation> record() =>
      service.sessions.read(owner, host.config);
  final invalid = throwsA(isA<OxHarnessException>());
  test('核对原会话后分页，等待运行中轮次，重复确认和冷启动沿用同一游标', () async {
    final page = await read();
    expect(host.paths, [
      '/v1/sessions/$bridge',
      '/v1/sessions/$bridge/continuations?after=0',
    ]);
    expect(host.headers.toSet(), {'Bearer local-fixture'});
    expect(page.turns.map((r) => r.isTerminal), [true, false]);
    expect(page.turns.first.createdAtMs, 1700000001000);
    expect(page.turns.first.finishedAtMs, 1700000002000);
    expect(page.turns.last.finishedAtMs, isNull);
    expect(page.nextAfter, 1);
    expect((await record()).continuationAfter, 0);
    final user = imported('u1', 'user', page.turns.first.userText);
    final reply = imported('a1', 'assistant', page.turns.first.assistantText);
    final rows = {user.id: user.digest, reply.id: reply.digest};
    final cold = OxHarnessService.withRoot(root);
    await Future.wait(
      [service, cold].map(
        (s) => s.acknowledgeContinuations(
          host.config,
          owner,
          page: page,
          rows: rows,
        ),
      ),
    );
    final current = await cold.sessions.read(owner, host.config);
    expect(current.acknowledged, containsPair(reply.id, reply.digest));
    expect(current.pending?['rows'], containsPair(user.id, user.digest));
    expect(current.continuationAfter, 1);
    host.continuation = (r) => respond(r, receipt([turn(2)], more: true));
    final second = await cold.readContinuations(
      host.config,
      owner,
      expectedNative: native,
    );
    expect(host.paths.last, endsWith('after=1'));
    expect(second.hasMore, true);
    await cold.acknowledgeContinuations(
      host.config,
      owner,
      page: second,
      rows: {},
    );
    await expectLater(
      service.acknowledgeContinuations(
        host.config,
        owner,
        page: page,
        rows: rows,
      ),
      invalid,
    );
    final next = await service.sessions.prepare(
      owner: owner,
      config: host.config,
      rows: [
        initial,
        initialReply,
        user,
        reply,
        const OxHarnessHistoryRow(id: 'u2', role: 'user', content: '继续。'),
      ],
      userId: 'u2',
      system: '',
    );
    expect(next.bridge, bridge);
    expect(next.prompt, '继续。');
  });
  test('正文已落盘且尚未写游标时，原文不再发送，用户编辑后新建桥接', () async {
    final page = await read();
    final user = imported('remote-user', 'user', page.turns.first.userText);
    final reply = imported(
      'remote-assistant',
      'assistant',
      page.turns.first.assistantText,
    );
    const next = OxHarnessHistoryRow(id: 'u2', role: 'user', content: '接着校对。');
    final cold = OxHarnessService.withRoot(root);
    final resumed = await cold.sessions.prepare(
      owner: owner,
      config: host.config,
      rows: [initial, initialReply, user, reply, next],
      userId: next.id,
      system: '',
    );
    expect(resumed.prompt, next.content);
    expect(resumed.bridge, bridge);
    final digest = (await record()).acknowledged[user.id];
    expect(digest, user.continuationDigest);
    final edited = imported(user.id, 'user', user.content, edited: '保留本地修订。');
    const latest = OxHarnessHistoryRow(
      id: 'u3',
      role: 'user',
      content: '重新核对。',
    );
    final changed = await cold.sessions.prepare(
      owner: owner,
      config: host.config,
      rows: [initial, initialReply, edited, reply, next, latest],
      userId: latest.id,
      system: '',
    );
    expect(changed.bridge, isEmpty);
    expect(changed.prompt, contains('保留本地修订。'));
    await expectLater(
      cold.acknowledgeContinuations(
        host.config,
        owner,
        page: page,
        rows: {user.id: user.digest},
      ),
      invalid,
    );
  });
  test('保留缺口只在确认后前移，拒绝错归属、不同鉴权和不属于本页的摘要', () async {
    host.continuation = (r) => respond(r, receipt([], retained: 5, next: 5));
    final page = await read();
    expect(page.hasGap, true);
    expect(page.after, 0);
    expect((await record()).continuationAfter, 0);
    await bind(service, host.config, who: 'other');
    await expectLater(
      service.acknowledgeContinuations(
        host.config,
        'other',
        page: page,
        rows: {},
      ),
      invalid,
    );
    await expectLater(
      service.acknowledgeContinuations(
        host.config.copyWith(authType: 'none'),
        owner,
        page: page,
        rows: {},
      ),
      invalid,
    );
    await expectLater(
      service.acknowledgeContinuations(
        host.config,
        owner,
        page: page,
        rows: {'u': '0' * 64},
      ),
      invalid,
    );
    await service.acknowledgeContinuations(
      host.config,
      owner,
      page: page,
      rows: {},
    );
    expect((await record()).continuationAfter, 5);
    await service.sessions.nativeId(
      owner: owner,
      config: host.config,
      bridge: bridge,
      nativeSession: 'other-native',
    );
    expect((await record()).continuationAfter, 0);
    await expectLater(
      service.acknowledgeContinuations(
        host.config,
        owner,
        page: page,
        rows: {},
      ),
      invalid,
    );
  });
  test('验证每个 GET 的归属、重定向、旧接口、省略的会话和后台错误', () async {
    final side = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => side.close(force: true));
    var redirected = 0;
    side.listen((req) {
      redirected++;
      respond(req, {});
    });
    final target = 'http://127.0.0.1:${side.port}/redirect';
    await expectLater(read(expected: 'other'), invalid);
    expect(host.paths, isEmpty);
    for (final field in ['session_id', 'harness', 'native_session']) {
      final old = host.session[field];
      host.session[field] = 'other';
      await expectLater(read(), invalid);
      host.session[field] = old;
    }
    expect(host.paths.any((p) => p.contains('continuations')), false);
    host.sessionRedirect = target;
    await expectLater(read(), invalid);
    host.sessionRedirect = null;
    host.continuation = (r) {
      r.response.headers.set('location', target);
      respond(r, {}, 302);
    };
    await expectLater(read(), invalid);
    expect(redirected, 0);
    for (final status in [401, 403, 409, 500]) {
      host.continuation = (r) => respond(r, {}, status);
      await expectLater(read(), invalid);
    }
    host.continuation = (r) => respond(r, {'error': 'not found'}, 404);
    final old = await read();
    expect(old.supportsSync, false);
    expect(old.turns, isEmpty);
    await expectLater(
      service.acknowledgeContinuations(host.config, owner, page: old, rows: {}),
      invalid,
    );
    host.continuation = (r) {
      host.sessionStatus = 404;
      respond(r, {}, 404);
    };
    await expectLater(read(), invalid);
  });
  test('取消等待和超限响应不改变游标，非法 UTF-8 拒绝导入', () async {
    final started = Completer<void>();
    host.continuation = (r) {
      started.complete();
    };
    final call = OxHarnessCall();
    final reading = read(call: call);
    final check = expectLater(
      reading,
      throwsA(isA<OxHarnessCancelledException>()),
    );
    await started.future;
    call.cancel();
    await check.timeout(const Duration(seconds: 3));
    host.continuation = (r) {
      r.response.write(jsonEncode(receipt([])));
      r.response.write(' ' * (3 * 1024 * 1024 + 1));
      unawaited(r.response.close());
    };
    await expectLater(read(), invalid);
    host.continuation = (r) {
      r.response.add([0xff, 0xfe]);
      unawaited(r.response.close());
    };
    await expectLater(read(), invalid);
    expect((await record()).continuationAfter, 0);
  });
  test('实时观看入口取自支持该功能的主机当前正在回复的一轮', () {
    const code = 'ABCDEFGHIJKL';
    OxHarnessContinuationPage page(String status, Object value, {bool enabled = true}) {
      final row = {...turn(1, status: status), 'live_view': value};
      return OxHarnessContinuationPage.fromJson(
        {...receipt([row]), if (enabled) 'supports_live_view': true},
        owner: owner, binding: host.config.memoryBinding, bridge: bridge,
        nativeSession: native, harness: 'opencode', after: 0,
      );
    }
    expect(page('running', code).turns.single.liveView, code);
    expect(page('completed', code).turns.single.liveView, isNull);
    expect(page('running', code, enabled: false).turns.single.liveView, isNull);
    expect(page('running', 'invalid').turns.single.liveView, isNull);
    expect(page('running', 12).nextAfter, 0);
  });

  test('成功轮次的历史仍读取有界的工具名与审批状态', () {
    const rows = [
      {
        'kind': 'tool',
        'name': 'terminal',
        'status': 'completed',
        'arguments': 'private command parameters',
        'result': 'private result',
      },
      {'kind': 'approval', 'status': 'denied', 'title': 'private title'},
      {'kind': 'tool', 'name': 'bad\n', 'status': 'completed'},
      {'kind': 'tool', 'name': 'read', 'status': 'approved'},
      {'kind': 'approval', 'status': 'pending'},
    ];
    final wire = receipt([
      {...turn(1), 'activity': rows},
      turn(2),
      {...turn(3, status: 'running'), 'activity': rows},
    ]);
    OxHarnessContinuationPage decode(String nativeSession) =>
        OxHarnessContinuationPage.fromJson(
          wire,
          owner: owner,
          binding: 'linked',
          bridge: bridge,
          nativeSession: nativeSession,
          harness: 'opencode',
          after: 0,
        );
    final page = decode(native);
    expect(page.turns.first.activity.map((entry) => entry.toJson()), [
      {'kind': 'tool', 'name': 'terminal', 'status': 'completed'},
      {'kind': 'approval', 'status': 'denied'},
    ]);
    expect(
      page.turns.skip(1).map((turn) => turn.activity),
      everyElement(isEmpty),
    );
    expect(decode('').turns.first.activity, isEmpty);
    expect(
      OxHarnessContinuationActivity.read(List.filled(60, rows.first)),
      hasLength(32),
    );
  });

  test('失败回执只解码已确认工具并保留整体失败状态', () {
    const activities = [
      {'kind': 'tool', 'name': 'FixtureRead', 'status': 'completed', 'result': 'private'},
      {'kind': 'tool', 'name': 'FixtureCheck', 'status': 'failed', 'arguments': 'private'},
      {'kind': 'tool', 'name': 'FixturePending', 'status': 'unconfirmed'},
      {'kind': 'approval', 'status': 'denied'},
    ];
    final wire = receipt([
      {...turn(1, status: 'failed'), 'activity': activities},
      turn(2, status: 'failed'),
      {...turn(3, status: 'stopped'), 'activity': activities},
      {...turn(4, status: 'failed', user: ''), 'activity': activities},
    ]);
    OxHarnessContinuationPage decode(String source) => OxHarnessContinuationPage.fromJson(
      wire, owner: owner, binding: 'linked', bridge: bridge,
      nativeSession: source, harness: 'opencode', after: 0,
    );

    final page = decode(native);
    expect(page.turns.first.status, 'failed');
    expect(page.turns.first.assistantText, isEmpty);
    expect(page.turns.first.activity.map((entry) => entry.toJson()), [
      {'kind': 'tool', 'name': 'FixtureRead', 'status': 'completed'},
      {'kind': 'tool', 'name': 'FixtureCheck', 'status': 'failed'},
    ]);
    expect(page.turns.skip(1).map((turn) => turn.activity), everyElement(isEmpty));
    expect(decode('').turns.first.activity, isEmpty);
  });

  test('接续附件解码保留正文，只有原会话可携带匹配的本机文件', () {
    final id = 'a' * 64, sha256 = 'b' * 64;
    final file = '.ox-attachments/$bridge/$id/input.png';
    final metadata = {
      'id': id,
      'name': '手机截图 🐈.png',
      'kind': 'image',
      'mime': 'image/png',
      'bytes': 16 * 1024 * 1024,
      'sha256': sha256,
      'file': file,
    };
    OxHarnessContinuation decode(Object? attachment, {bool shared = false}) =>
        OxHarnessContinuationPage.fromJson(
          receipt([
            {...turn(1), 'attachment': ?attachment},
          ]),
          owner: owner,
          binding: host.config.memoryBinding,
          bridge: bridge,
          nativeSession: shared ? '' : native,
          harness: 'opencode',
          after: 0,
          allowSequenceGaps: shared,
        ).turns.single;

    final OxHarnessContinuationAttachment local = decode(metadata).attachment!;
    expect(local.id, id);
    expect(local.name, metadata['name']);
    expect(local.kind, 'image');
    expect(local.mime, 'image/png');
    expect(local.bytes, 16 * 1024 * 1024);
    expect(local.sha256, sha256);
    expect(local.localFile, file);
    expect(decode(metadata, shared: true).attachment?.localFile, isNull);
    for (final invalidPath in [
      '/$file',
      '.ox-attachments/oxs_0000000000000000/$id/input.png',
      '.ox-attachments/$bridge/$sha256/input.png',
      '.ox-attachments/$bridge/$id/input.png/../input.png',
      '.ox-attachments/$bridge/$id/input.png%2f',
      '.ox-attachments/$bridge/$id/input.png\n',
    ]) {
      final decoded = decode({...metadata, 'file': invalidPath});
      expect(decoded.attachment?.id, id);
      expect(decoded.attachment?.localFile, isNull);
      expect(decoded.userText, turn(1)['user_text']);
    }
    for (final malformed in [
      {...metadata, 'id': 'short'},
      {...metadata, 'sha256': 'x' * 64},
      {...metadata, 'name': '../截图.png'},
      {...metadata, 'name': '文件\u2028.png'},
      {...metadata, 'kind': 'audio'},
      {...metadata, 'mime': 'image/png\n'},
      {...metadata, 'bytes': 0},
      {...metadata, 'bytes': 16 * 1024 * 1024 + 1},
      [metadata, metadata],
      null,
    ]) {
      final decoded = decode(malformed);
      expect(decoded.attachment, isNull);
      expect(decoded.assistantText, turn(1)['assistant_text']);
    }
  });

  test('仅本机原会话读取有界且已接收的附件回执，回执无效时保留新正文', () {
    final id = 'a' * 64, digest = 'b' * 64;
    Map<String, Object> projection(int seq) => {
      'seq': seq,
      'turn_id': seq.toRadixString(16).padLeft(32, '0'),
      'user_digest': digest,
      'attachment': {
        'id': id,
        'name': '手机记录.txt',
        'kind': 'file',
        'mime': 'text/plain',
        'bytes': 31,
        'sha256': digest,
        'file': '.ox-attachments/$bridge/$id/input.txt',
      },
    };
    OxHarnessContinuationPage decode(
      Object raw, {
      String? project = '/synthetic-project',
    }) => OxHarnessContinuationPage.fromJson(
      {...receipt([turn(3)]), 'received_attachments': raw},
      owner: owner,
      binding: host.config.memoryBinding,
      bridge: bridge,
      nativeSession: native,
      harness: 'opencode',
      after: 2,
      localProjectDirectory: project,
    );

    final valid = [projection(1), projection(2)];
    final page = decode(valid);
    expect(page.receivedAttachments.map((row) => row.seq), [1, 2]);
    expect(page.receivedAttachments.first.turnId, valid.first['turn_id']);
    expect(page.receivedAttachments.first.userDigest, digest);
    expect(
      page.receivedAttachments.first.attachment.localFile,
      '.ox-attachments/$bridge/$id/input.txt',
    );
    expect(decode(valid, project: null).receivedAttachments, isEmpty);
    for (final invalid in [
      [projection(0)],
      [projection(3)],
      [projection(2), projection(1)],
      [projection(1), projection(1)],
      [{...projection(1), 'user_digest': 'wrong'}],
      List.generate(33, (i) => projection(i + 1)),
      <String, Object>{},
    ]) {
      final decoded = decode(invalid);
      expect(decoded.receivedAttachments, isEmpty);
      expect(decoded.turns.single.userText, turn(3)['user_text']);
      expect(decoded.nextAfter, 3);
    }
  });

  test('拒绝跨序号、错类型、无终帧、重复轮次以及超限正文', () {
    OxHarnessContinuationPage decode(Map<String, dynamic> r) =>
        OxHarnessContinuationPage.fromJson(
          r,
          owner: owner,
          binding: host.config.memoryBinding,
          bridge: bridge,
          nativeSession: native,
          harness: 'opencode',
          after: 0,
        );
    final bad = [
      {...receipt([]), 'ok': false},
      {...receipt([]), 'harness': 'claude'},
      {...receipt([]), 'session_id': 'other'},
      {...receipt([]), 'after': 0.0},
      {...receipt([]), 'retained_after': -1},
      {...receipt([]), 'next_after': 0.5},
      receipt(List.generate(9, (i) => turn(i + 1))),
      receipt([turn(2)]),
      receipt([
        {...turn(1), 'turn_id': 'short'},
      ]),
      receipt([
        turn(1),
        {...turn(2), 'turn_id': turn(1)['turn_id']},
      ]),
      receipt([turn(1, status: 'running'), turn(2)]),
      receipt([turn(1, status: 'running')], more: true),
      receipt([
        {...turn(1), 'finished_at': null},
      ]),
      receipt([
        {...turn(1), 'created_at': -1},
      ]),
      receipt([
        {...turn(1, status: 'running'), 'finished_at': 1700000001},
      ]),
      receipt([turn(1, status: 'failed', assistant: '不完整片段')]),
      receipt([turn(1, status: 'unknown')]),
      receipt([turn(1)], next: 2),
      receipt([], more: true),
      receipt([turn(1, user: '\n' * (256 * 1024))]),
      receipt([turn(1, assistant: '校' * (180 * 1024))]),
    ];
    for (final row in bad) {
      expect(() => decode(row), invalid);
    }
    for (final status in [
      'completed',
      'failed',
      'stopped',
      'interrupted',
      'overflow',
    ]) {
      final page = decode(receipt([turn(1, status: status)]));
      expect(page.turns.single.status, status);
    }
    final legacy = OxHarnessConversation.fromJson(
      {'version': 1, 'owner': owner, 'binding': host.config.binding},
      owner: owner,
      binding: host.config.binding,
    );
    expect(legacy.continuationAfter, 0);
  });
  test('读取中会话到期会拒绝旧页；跨桥接正文与无效来源摘要仍保留在新提示中', () async {
    final entered = Completer<HttpRequest>();
    host.continuation = (request) => entered.complete(request);
    final pendingRead = read();
    final failed = expectLater(pendingRead, invalid);
    final request = await entered.future;
    await service.sessions.expired(
      owner: owner,
      config: host.config,
      expected: bridge,
    );
    respond(request, receipt([turn(1)]));
    await failed;
    await bind(service, host.config);
    final other = imported(
      'other',
      'user',
      '另一桥接的正文',
      sourceBridge: 'oxs_ffffffffffffffff',
    );
    const malformed = OxHarnessHistoryRow(
      id: 'bad',
      role: 'user',
      content: '缺少来源摘要',
      continuationBridge: bridge,
      continuationDigest: 'partial',
    );
    const user = OxHarnessHistoryRow(
      id: 'next',
      role: 'user',
      content: '继续检查。',
    );
    final next = await service.sessions.prepare(
      owner: owner,
      config: host.config,
      rows: [initial, initialReply, other, malformed, user],
      userId: user.id,
      system: '',
    );
    expect(next.prompt, contains(other.content));
    expect(next.prompt, contains(malformed.content));
    expect(next.bridge, bridge);
  });

  test('确认保留本地已登记的正文摘要；同游标的新页不能给历史行改名', () async {
    final first = await read();
    final remote = first.turns.first;
    final saved = imported('remote', 'user', remote.userText);
    await service.acknowledgeContinuations(
      host.config,
      owner,
      page: first,
      rows: {saved.id: saved.digest},
    );
    await expectLater(
      service.acknowledgeContinuations(
        host.config,
        owner,
        page: first,
        rows: {'different-row': saved.digest},
      ),
      invalid,
    );
    host.continuation = (r) => respond(r, receipt([turn(2)]));
    final second = await read();
    final other = imported(saved.id, 'user', second.turns.first.userText);
    await expectLater(
      service.acknowledgeContinuations(
        host.config,
        owner,
        page: second,
        rows: {other.id: other.digest},
      ),
      invalid,
    );
    final still = await record();
    expect(still.continuationAfter, 1);
    expect(still.acknowledged[saved.id], saved.digest);
    expect(still.pending?['rows'][saved.id], saved.digest);
  });
}
