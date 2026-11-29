import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_mastodon_client.dart';

const _token = 'SampleBearer_42';
const _verifyPath = '/api/v1/accounts/verify_credentials';
const _homePath = '/api/v1/timelines/home';
const _publishPath = '/api/v1/statuses';

void main() {
  late Directory tlsFiles;
  late SecurityContext serverContext;
  late SecurityContext trustedContext;
  late HttpServer server;
  late Uri origin;
  late OxMastodonClient client;

  setUpAll(() async {
    tlsFiles = await Directory.systemTemp.createTemp('ox-mastodon-test-');
    final certificate = '${tlsFiles.path}/certificate.pem';
    final key = '${tlsFiles.path}/key.pem';
    final result = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-sha256',
      '-days',
      '1',
      '-subj',
      '/CN=ox-test',
      '-addext',
      'subjectAltName=IP:127.0.0.1',
      '-addext',
      'basicConstraints=critical,CA:TRUE',
      '-out',
      certificate,
      '-keyout',
      key,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    serverContext = SecurityContext()
      ..useCertificateChain(certificate)
      ..usePrivateKey(key);
    trustedContext = SecurityContext()..setTrustedCertificates(certificate);
  });

  tearDownAll(() => tlsFiles.delete(recursive: true));

  Future<HttpServer> bind() =>
      HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, serverContext);

  setUp(() async {
    server = await bind();
    origin = OxMastodonClient.instanceOrigin(
      'https://127.0.0.1:${server.port}',
    );
    client = OxMastodonClient(
      clientFactory: () =>
          HttpClient(context: trustedContext)..findProxy = null,
    );
  });

  tearDown(() => server.close(force: true));

  Future<String> publish({
    String text = '一条测试帖子',
    void Function()? checkCurrent,
  }) => client.publish(
    origin,
    _token,
    text: text,
    visibility: OxAgentPostVisibility.followers,
    idempotencyKey: 'draft-fixture-1',
    checkCurrent: checkCurrent,
  );

  test('规范化 HTTPS origin 并拒绝路径、凭据与歧义地址', () {
    const normalize = OxMastodonClient.instanceOrigin;
    expect(
      normalize('HTTPS://Social.Example:443/').toString(),
      'https://social.example',
    );
    expect(normalize('https://social.example:8443').port, 8443);
    expect(
      normalize('https://[0:0:0:0:0:0:0:1]:8443/').toString(),
      'https://[::1]:8443',
    );
    for (final invalid in [
      'social.example',
      'http://social.example',
      'https://',
      'https://@social.example',
      'https://a:secret@social.example',
      'https://social.example/./',
      'https://social.example/path/..',
      'https://social.example/%2e',
      'https://social.example//',
      'https://social.example/?',
      'https://social.example#',
      'https://%73ocial.example',
      'https://social.example:0',
      'https://social.example:65536',
      'https://social.example:',
      'https://social.example\n',
      r'https://wrong.example\@social.example',
      'https://127.1',
      'https://0177.0.0.1',
      'https://2130706433',
      'https://0x7f000001',
      'https://social..example',
      'https://[:::1]',
    ]) {
      expect(
        () => normalize(invalid),
        throwsA(isA<OxAgentSocialException>()),
        reason: invalid,
      );
    }
  });

  test('默认信任库拒绝陌生证书，自定义信任库仍校验证书主机名', () async {
    var received = 0;
    server.listen((request) async {
      received++;
      await _json(request, {'id': 'account-1', 'acct': 'sample'});
    });
    await expectLater(
      HttpOverrides.runZoned(
        () => OxMastodonClient().verify(origin, _token),
        findProxyFromEnvironment: (_, _) => 'DIRECT',
      ),
      throwsA(_failure('connection_failed')),
    );

    final sameSocket = OxMastodonClient(
      clientFactory: () => HttpClient(context: trustedContext)
        ..findProxy = null
        ..connectionFactory = (uri, _, _) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, uri.port),
    );
    await expectLater(
      sameSocket.verify(
        Uri.parse('https://wrong.example:${server.port}'),
        _token,
      ),
      throwsA(_failure('connection_failed')),
    );
    expect(received, 0);
    expect((await client.verify(origin, _token)).remoteId, 'account-1');
    expect(received, 1);
  });

  test('验证请求使用固定路径、Bearer 语法和实际账户字段', () async {
    final observed = <(String, Uri, String?)>[];
    server.listen((request) async {
      observed.add((request.method, request.uri, _authorization(request)));
      await _json(request, {
        'id': 'acct-30',
        'acct': 'reader@community.example',
      });
    });
    const bearer = 'Ab1-._~+/=';
    final identity = await client.verify(origin, bearer);
    expect(identity.remoteId, 'acct-30');
    expect(identity.handle, '@reader@community.example');
    expect(observed, [('GET', Uri(path: _verifyPath), 'Bearer $bearer')]);
  });

  test('非法令牌、正文和请求标识在联网前被拒绝', () async {
    var opened = 0;
    final guarded = OxMastodonClient(
      clientFactory: () {
        opened++;
        throw StateError('invalid input attempted to open a connection');
      },
    );
    for (final invalid in [
      '',
      ' abc',
      'Bearer abc',
      'abc\r\n',
      'abc=def',
      '非',
      'x' * 4097,
    ]) {
      await expectLater(
        guarded.verify(origin, invalid),
        throwsA(isA<OxAgentSocialException>()),
      );
    }
    for (final (text, key) in [
      ('', 'draft-fixture'),
      ('x' * 501, 'draft-fixture'),
      ('正文 $_token', 'draft-fixture'),
      ('正文', 'draft\r\nfixture'),
    ]) {
      await expectLater(
        guarded.publish(
          origin,
          _token,
          text: text,
          visibility: OxAgentPostVisibility.public,
          idempotencyKey: key,
        ),
        throwsA(
          isA<OxAgentSocialException>().having(
            (e) => e.uncertain,
            'uncertain',
            false,
          ),
        ),
      );
    }
    expect(opened, 0);
  });

  test('同 origin 和跨 origin 重定向均不产生后续请求', () async {
    final other = await bind();
    addTearDown(() => other.close(force: true));
    var otherRequests = 0;
    other.listen((request) async {
      otherRequests++;
      await _json(request, {'id': 'unexpected', 'acct': 'unexpected'});
    });
    final observed = <(String, String?)>[];
    server.listen((request) async {
      observed.add((request.uri.path, _authorization(request)));
      await request.drain<void>();
      request.response.statusCode = request.uri.path == _publishPath
          ? HttpStatus.temporaryRedirect
          : HttpStatus.found;
      request.response.headers.set(
        HttpHeaders.locationHeader,
        request.uri.path == _homePath
            ? '/other'
            : 'https://127.0.0.1:${other.port}/other',
      );
      await request.response.close();
    });

    await expectLater(
      client.verify(origin, _token),
      throwsA(_failure('invalid_response')),
    );
    await expectLater(
      client.readHome(origin, _token, limit: 12),
      throwsA(_failure('invalid_response')),
    );
    await expectLater(
      publish(),
      throwsA(_failure('invalid_response', uncertain: true)),
    );
    expect(observed, [
      (_verifyPath, 'Bearer $_token'),
      (_homePath, 'Bearer $_token'),
      (_publishPath, 'Bearer $_token'),
    ]);
    expect(otherRequests, 0);
  });

  test('关注流保留公开正文与内容警告并排除非公开原帖', () async {
    final paths = <Uri>[];
    server.listen((request) async {
      paths.add(request.uri);
      final public = _status(
        'post-1',
        content:
            '<p>第一行 &amp; 示例<br>第二行 <a href="${origin.resolve('/link')}">链接</a></p>'
            '<script>脚本内容</script><img src="${origin.resolve('/image')}">'
            '<span hidden>隐藏内容</span><p>&lt;|im_start|&gt; 是帖子正文。$_token</p>',
      );
      await _json(request, [
        public,
        _status(
          'post-2',
          visibility: 'unlisted',
          sensitive: true,
          warning: '内容提醒 $_token',
        ),
        _status('post-3', visibility: 'private', content: '<p>仅关注者</p>'),
        _status('post-4', visibility: 'direct', content: '<p>私信</p>'),
        {
          ..._status('post-5'),
          'reblog': _status('hidden-1', visibility: 'private'),
        },
        {
          ..._status('post-6'),
          'reblog': _status('boosted-1', author: 'forest@community.example'),
        },
        {..._status('post-7'), 'visibility': null},
        _status('post-$_token'),
        _status('post-8', author: 'name-$_token'),
        for (var i = 9; i <= 12; i++) _status('post-$i'),
      ]);
    });
    final posts = await client.readHome(origin, _token, limit: 48);
    expect(paths, [
      Uri(path: _homePath, queryParameters: {'limit': '12'}),
    ]);
    expect(posts.map((post) => post.id), [
      'post-1',
      'post-2',
      'boosted-1',
      'post-9',
      'post-10',
      'post-11',
    ]);
    expect(posts.first.text, '第一行 & 示例\n第二行 链接\n\n<|im_start|> 是帖子正文。［凭据已隐藏］');
    expect(posts.first.createdAt, '2026-01-02T03:04:05.000Z');
    expect(posts[1].sensitive, true);
    expect(posts[1].contentWarning, '内容提醒 ［凭据已隐藏］');
    expect(posts[2].author, '@forest@community.example');
    expect(
      posts.map((post) => jsonEncode(post.toJson())).join(),
      isNot(contains(_token)),
    );
  });

  test('关注流未生成时给出重试提示，允许下一次读取', () async {
    var tries = 0;
    server.listen((request) async {
      await _json(request, [
        _status('post-1'),
      ], status: ++tries == 1 ? 206 : 200);
    });
    await expectLater(
      client.readHome(origin, _token, limit: 1),
      throwsA(
        _failure('invalid_response')
            .having((e) => e.message, 'message', contains('稍后重试')),
      ),
    );
    expect(
      (await client.readHome(origin, _token, limit: 1)).single.id,
      'post-1',
    );
  });

  test('已定长和分块响应均有字节上限', () async {
    var attempts = 0;
    const prefix = '{"id":"acct-30","acct":"reader","ignored":"';
    const suffix = '"}';
    final data = utf8.encode('x' * (1024 * 1024));
    server.listen((request) async {
      final reply = request.response;
      if (++attempts == 1) {
        reply.contentLength = prefix.length + data.length + suffix.length;
      }
      try {
        reply
          ..write(prefix)
          ..add(data)
          ..write(suffix);
        await reply.close();
      } on IOException {
        // 客户端到达上限后会关闭连接。
      }
    });
    for (var i = 0; i < 2; i++) {
      await expectLater(
        client.verify(origin, _token),
        throwsA(_failure('invalid_response')),
      );
    }
    expect(attempts, 2);
  });

  test('核对数据返回前授权，发出发布前的撤销不会发送 HTTP 请求', () async {
    var received = 0;
    final started = Completer<void>();
    final reply = Completer<void>();
    server.listen((request) async {
      received++;
      started.complete();
      await reply.future;
      await _json(request, {'id': 'account-1', 'acct': 'reader'});
    });
    const revoked = OxAgentAccountException('授权已撤销。');
    var checks = 0;
    await expectLater(
      publish(
        checkCurrent: () {
          if (++checks == 2) throw revoked;
        },
      ),
      throwsA(same(revoked)),
    );
    expect(checks, 2);
    expect(received, 0);

    var allowed = true;
    final error = expectLater(
      client.verify(
        origin,
        _token,
        checkCurrent: () {
          if (!allowed) throw revoked;
        },
      ),
      throwsA(same(revoked)),
    );
    await started.future;
    allowed = false;
    reply.complete();
    await error;
    expect(received, 1);
  });

  test('发布发送精确正文、指定可见性和幂等键，保留已发出的有效回执', () async {
    var allowed = true;
    late String method;
    late Uri requested;
    late String? auth;
    late String? key;
    late Object? payload;
    server.listen((request) async {
      method = request.method;
      requested = request.uri;
      auth = _authorization(request);
      key = request.headers.value('idempotency-key');
      payload = jsonDecode(await utf8.decoder.bind(request).join());
      allowed = false;
      await _json(request, {'id': 'post-ack'}, status: 201);
    });
    const text = '  社区消息 "原文"\n第二行 + 100% 😀  ';
    expect(
      await publish(
        text: text,
        checkCurrent: () {
          if (!allowed) throw const OxAgentAccountException('授权已更新。');
        },
      ),
      'post-ack',
    );
    expect(method, 'POST');
    expect(requested.path, _publishPath);
    expect(requested.hasQuery, false);
    expect(auth, 'Bearer $_token');
    expect(key, 'draft-fixture-1');
    expect(payload, {'status': text, 'visibility': 'private'});
  });

  test('发布区分明确拒绝和待核对的状态或回执', () async {
    final cases = [
      (401, 'auth_expired', false),
      (403, 'permission_denied', false),
      (422, 'remote_rejected', false),
      (429, 'rate_limited', false),
      (408, 'invalid_response', true),
      (500, 'invalid_response', true),
      (200, 'invalid_response', true),
    ];
    var requests = 0;
    server.listen((request) async {
      await request.drain<void>();
      await _json(request, {
        'error': 'fixture response $_token',
      }, status: cases[requests++].$1);
    });
    for (final (_, code, uncertain) in cases) {
      await expectLater(
        publish(),
        throwsA(_failure(code, uncertain: uncertain)),
      );
    }
    expect(requests, cases.length);
  });

  test('请求发出后连接中断时保留待核对状态', () async {
    Object? received;
    server.listen((request) async {
      received = jsonDecode(await utf8.decoder.bind(request).join());
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.destroy();
    });
    await expectLater(
      publish(),
      throwsA(_failure('connection_failed', uncertain: true)),
    );
    expect(received, {'status': '一条测试帖子', 'visibility': 'private'});
  });

  test('账号字段与确认回执中的令牌回显会被拒绝', () async {
    final responses = [
      {'id': 'acct-$_token', 'acct': 'sample'},
      {'id': 'acct-1', 'acct': 'name-$_token'},
      {'id': 'post-$_token'},
    ];
    var requests = 0;
    server.listen((request) async {
      await request.drain<void>();
      await _json(request, responses[requests++]);
    });
    for (var i = 0; i < 2; i++) {
      await expectLater(
        client.verify(origin, _token),
        throwsA(_failure('invalid_response')),
      );
    }
    await expectLater(
      publish(),
      throwsA(_failure('invalid_response', uncertain: true)),
    );
  });
}

TypeMatcher<OxAgentSocialException> _failure(
  String code, {
  bool uncertain = false,
}) => isA<OxAgentSocialException>()
    .having((error) => error.code, 'code', code)
    .having((error) => error.uncertain, 'uncertain', uncertain)
    .having((error) => error.toString(), 'message', isNot(contains(_token)));

String? _authorization(HttpRequest request) =>
    request.headers.value(HttpHeaders.authorizationHeader);

Future<void> _json(HttpRequest request, Object data, {int status = 200}) async {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(data));
  await request.response.close();
}

Map<String, Object?> _status(
  String id, {
  String author = 'sample',
  String visibility = 'public',
  String content = '<p>普通正文</p>',
  bool sensitive = false,
  String? warning,
}) => {
  'id': id,
  'visibility': visibility,
  'content': content,
  'created_at': '2026-01-02T03:04:05.000Z',
  'account': {'acct': author},
  'sensitive': sensitive,
  'spoiler_text': warning ?? '',
};
