import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';

const _code = '012345';
const _name = '我的手机 📱';
const _id = 'oxd_0123456789abcdef';
final _token = "oxdt_${'a' * 41}-_";

Map<String, Object> _receipt({
  String name = _name,
  String id = _id,
  String? token,
}) => {
  'ok': true,
  'device': {'id': id, 'name': name},
  'token': token ?? _token,
};

Future<void> _reply(HttpRequest request, int status, List<int> body) async {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..add(body);
  await request.response.close();
}

Future<void> _untilDisconnected(Socket socket) async {
  try {
    await socket.drain<void>();
  } on SocketException {
    // 客户端强制关闭有未读正文的连接时，对端收到 TCP reset。
  } finally {
    socket.destroy();
  }
}

class _ObservedCall extends OxHarnessCall {
  final readingBody = Completer<void>();
  int _phase = 0;

  @override
  Object attachCancelHook(void Function() hook) {
    final token = super.attachCancelHook(hook);
    if (++_phase == 2) readingBody.complete();
    return token;
  }
}

Matcher _message(String expected) => throwsA(
  isA<OxHarnessException>().having(
    (error) => error.message,
    'message',
    allOf(
      contains(expected),
      isNot(contains(_code)),
      isNot(contains(_name)),
      isNot(contains(_token)),
      isNot(contains('private-path')),
    ),
  ),
);

void main() {
  group('配对邀请', () {
    const invite = (endpoint: 'https://desk.example/project/ox', code: _code);

    test('完整传递基路径和带前导零的配对码', () {
      final encoded = encodeOxHarnessPairingInvite(invite);
      expect(parseOxHarnessPairingInvite('  $encoded\n'), invite);
    });

    test('拒绝带用户信息的 Host、额外凭据和格式错误的配对码', () {
      String encoded(Map<String, Object> fields) =>
          '$oxHarnessPairingInvitePrefix${base64Url.encode(utf8.encode(jsonEncode(fields)))}';
      for (final fields in [
        {'endpoint': 'https://user@desk.example', 'code': _code},
        {
          'endpoint': invite.endpoint,
          'code': _code,
          'token': 'test-credential',
        },
        {'endpoint': invite.endpoint, 'code': '012345\n'},
      ]) {
        expect(
          () => parseOxHarnessPairingInvite(encoded(fields)),
          throwsFormatException,
        );
      }
    });
  });

  late HttpServer host;
  late String address;
  late OxHarnessService service;
  setUp(() async {
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    address = '127.0.0.1:${host.port}';
    service = OxHarnessService();
  });
  tearDown(() => host.close(force: true));

  Future<({String id, String name, String token})> redeem({
    String? endpoint,
    String code = _code,
    String name = _name,
    OxHarnessCall? call,
  }) => service.redeemPairing(
    endpoint ?? address,
    code: code,
    name: name,
    call: call ?? OxHarnessCall(),
  );

  test('同一 Host 上已有 Agent 凭据，兑换仍只向基路径匿名 POST 两个字段', () async {
    final paths = <String>[];
    host.listen((request) async {
      paths.add(request.uri.toString());
      if (request.uri.path.endsWith('/backends')) {
        expect(request.headers.value('authorization'), 'Bearer prior-agent');
        await _reply(
          request,
          200,
          utf8.encode('{"ok":true,"backends":["claude"]}'),
        );
        return;
      }
      expect(request.method, 'POST');
      expect(request.headers.value('authorization'), isNull);
      expect(request.headers.value('cookie'), isNull);
      expect(request.headers.contentType?.mimeType, 'application/json');
      expect(jsonDecode(await utf8.decoder.bind(request).join()), {
        'code': _code,
        'name': _name,
      });
      await _reply(request, 201, utf8.encode(jsonEncode(_receipt())));
    });
    final endpoint = 'http://$address/bridge/a/';
    await service.installedBackends(
      OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: endpoint,
        token: 'prior-agent',
      ),
    );
    expect(await redeem(endpoint: endpoint, name: '\u0085 $_name\u3000'), (
      id: _id,
      name: _name,
      token: _token,
    ));
    expect(paths, ['/bridge/a/v1/backends', '/bridge/a/v1/pairing/redeem']);
  });

  test('允许省略地址协议与 64 个非 BMP 可显示字符', () async {
    final longName = '📱' * 64;
    host.listen((request) async {
      expect(request.uri.path, '/v1/pairing/redeem');
      expect(
        jsonDecode(await utf8.decoder.bind(request).join())['name'],
        longName,
      );
      await _reply(
        request,
        201,
        utf8.encode(jsonEncode(_receipt(name: longName))),
      );
    });
    expect((await redeem(name: longName)).name, longName);
  });

  test('无效地址、数字或名称，以及发起前取消，都不会抵达主机', () async {
    var requests = 0;
    host.listen((request) async {
      requests++;
      await _reply(request, 400, []);
    });
    for (final code in [
      '12345',
      '1234567',
      '００１１２２',
      ' 12345',
      '12345\n',
      '12a345',
    ]) {
      await expectLater(redeem(code: code), _message('6 位'));
    }
    for (final name in [
      ' ',
      '📱' * 65,
      'a\u0000b',
      'a\u00a0b',
      'a\u200db',
      '\ufeff手机',
      '\ud800',
    ]) {
      await expectLater(redeem(name: name), _message('可显示字符'));
    }
    for (final endpoint in [
      '',
      'http://user:password@$address',
      'http://$address/?query=$_code',
      'http://$address/#fragment',
      'ftp://$address',
      'http://127.0.0.1:65536/',
      oxContainerHarnessEndpoint,
    ]) {
      await expectLater(redeem(endpoint: endpoint), _message('Host 地址'));
    }
    await expectLater(
      redeem(call: OxHarnessCall()..cancel()),
      throwsA(isA<OxHarnessCancelledException>()),
    );
    expect(requests, 0);
  });

  test('协议状态有独立提示，放弃返回的请求信息和凭据', () async {
    final statuses = <int>[];
    host.listen((request) async {
      final status = int.parse(request.uri.pathSegments[1]);
      statuses.add(status);
      await _reply(
        request,
        status,
        utf8.encode(
          jsonEncode({
            'error': switch (status) {
              400 => 'invalid_pairing_request',
              403 => 'pairing_unavailable',
              503 => 'pairing_storage_unavailable',
              _ => 'not found',
            },
            'detail': '$_code $_name $_token private-path',
          }),
        ),
      );
    });
    final messages = {
      400: '未接受配对信息',
      403: '配对码不可用',
      404: '更新主机',
      405: '更新主机',
      503: '无法保存设备配对',
      200: 'HTTP 200',
      500: 'HTTP 500',
    };
    for (final MapEntry(:key, :value) in messages.entries) {
      await expectLater(
        redeem(endpoint: 'http://$address/private-path/$key'),
        _message(value),
      );
    }
    expect(statuses, messages.keys.toList());
  });

  test('区分 Tailscale 账号访问条件和配对码失效', () async {
    final errors = [
      utf8.encode(
        jsonEncode({
          'code': 'tailscale_identity_required',
          'detail': '$_code $_name $_token private-path',
        }),
      ),
      utf8.encode('{"code":"pairing_unavailable"}'),
      [0xff],
      List<int>.filled(4097, 0x31),
    ];
    var attempt = 0;
    host.listen((request) => _reply(request, 403, errors[attempt++]));
    await expectLater(redeem(), _message('请用 Tailscale 账号连接'));
    for (var i = 1; i < errors.length; i++) {
      await expectLater(redeem(), _message('配对码不可用'));
    }
  });

  test('重定向既不向另一个地址传递配对码也不重发请求', () async {
    final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => target.close(force: true));
    var received = 0;
    target.listen((request) async {
      received++;
      await _reply(request, 201, utf8.encode(jsonEncode(_receipt())));
    });
    final redirects = <int>[];
    host.listen((request) async {
      final status = int.parse(request.uri.pathSegments.first);
      redirects.add(status);
      request.response.headers.set(
        HttpHeaders.locationHeader,
        'http://127.0.0.1:${target.port}/private-path',
      );
      await _reply(request, status, []);
    });
    for (final status in [303, 307, 308]) {
      await expectLater(redeem(endpoint: '$address/$status'), _message('重定向'));
    }
    expect(redirects, [303, 307, 308]);
    expect(received, 0);
  });

  test('只接收契约内的 201 回执，按字节限制与严格 UTF-8 读取', () async {
    final cases = <List<int>>[
      for (final bad in [
        {'ok': false},
        _receipt(name: '其他名称'),
        _receipt(id: 'oxd_short'),
        _receipt(token: '$_token\n'),
        _receipt(token: 'oxdt_wrong'),
        _receipt(token: _token.replaceFirst('_', '\r')),
      ])
        utf8.encode(jsonEncode(bad)),
      [0xff],
      utf8.encode('$_code $_name $_token private-path'),
      utf8.encode('墨' * 1400),
    ];
    var attempts = 0;
    host.listen((request) => _reply(request, 201, cases[attempts++]));
    for (var index = 0; index < cases.length; index++) {
      await expectLater(
        redeem(),
        _message(index == cases.length - 1 ? '过大' : '信息无效'),
      );
    }
    expect(attempts, cases.length);
  });

  for (final inBody in [false, true]) {
    test('取消等待${inBody ? '响应正文' : '响应头'}时会关闭该连接', () async {
      final waiting = Completer<void>();
      final disconnected = Completer<void>();
      var attempts = 0;
      host.listen((request) async {
        await request.drain<void>();
        attempts++;
        final socket = await request.response.detachSocket(writeHeaders: false);
        if (inBody) {
          socket.write('HTTP/1.1 201 Created\r\nContent-Length: 1000\r\n\r\n{');
          await socket.flush();
        }
        waiting.complete();
        await _untilDisconnected(socket);
        disconnected.complete();
      });
      final call = _ObservedCall();
      final result = expectLater(
        redeem(call: call),
        throwsA(isA<OxHarnessCancelledException>()),
      );
      await waiting.future.timeout(const Duration(seconds: 3));
      if (inBody) {
        await call.readingBody.future.timeout(const Duration(seconds: 3));
      }
      call.cancel();
      await result.timeout(const Duration(seconds: 2));
      await disconnected.future.timeout(const Duration(seconds: 2));
      expect(attempts, 1);
    });
  }

  test('持续分片也受总时限约束，断开后不自动重试一次性兑换', () async {
    service = OxHarnessService(
      transport: OxHarnessTransport(
        requestReadTimeout: const Duration(milliseconds: 400),
      ),
    );
    final disconnected = Completer<void>();
    var attempts = 0;
    var chunks = 0;
    host.listen((request) async {
      await request.drain<void>();
      final socket = await request.response.detachSocket(writeHeaders: false);
      attempts++;
      socket.write('HTTP/1.1 201 Created\r\nContent-Length: 4000\r\n\r\n');
      final timer = Timer.periodic(const Duration(milliseconds: 25), (_) {
        chunks++;
        socket.write(' ');
      });
      try {
        await _untilDisconnected(socket);
      } finally {
        timer.cancel();
        disconnected.complete();
      }
    });
    await expectLater(
      redeem(),
      _message('超时'),
    ).timeout(const Duration(seconds: 2));
    await disconnected.future.timeout(const Duration(seconds: 2));
    expect(chunks, greaterThan(1));
    expect(attempts, 1);
  });
}
