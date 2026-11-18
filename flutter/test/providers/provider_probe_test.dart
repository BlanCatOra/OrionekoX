import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';

void main() {
  late HttpServer server;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() => server.close(force: true));

  Future<({bool ok, String detail})> probe({
    Duration timeout = const Duration(seconds: 3),
  }) => probeOxProvider(
    protocolId: 'anthropic',
    endpoint: 'http://127.0.0.1:${server.port}/v1',
    apiKey: 'test-credential',
    authType: '',
    authHeaderName: '',
    customHeaders: const {'x-test-header': 'value'},
    timeout: timeout,
  );

  test('连接测试按所选协议发送模型探测请求', () async {
    final request = server.first;
    final result = probe();
    final received = await request;
    expect(received.method, 'GET');
    expect(received.uri.path, '/v1/models');
    expect(received.headers.value('x-api-key'), 'test-credential');
    expect(received.headers.value('x-test-header'), 'value');
    received.response.statusCode = HttpStatus.unauthorized;
    await received.response.close();
    expect(await result, (ok: false, detail: '端点返回异常状态码 HTTP 401'));
  });

  test('连接测试超时覆盖响应正文', () async {
    final request = server.first;
    final result = probe(timeout: const Duration(seconds: 1));
    final received = await request;
    received.response.bufferOutput = false;
    received.response.write('partial');
    await received.response.flush();
    expect(await result, (ok: false, detail: '连接超时'));
  });
}
