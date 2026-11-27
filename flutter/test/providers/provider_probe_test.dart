import 'dart:convert';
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

  test('HTTP 成功仍需有效模型清单，登录页和错误对象不作连接成功', () async {
    final responses = <String>[
      '<html>请先登录</html>',
      '{"error":{"message":"private gateway detail"},"data":[]}',
      '{"data":[]}',
    ];
    server.listen((request) async {
      request.response.write(responses.removeAt(0));
      await request.response.close();
    });
    final html = await probe();
    expect(html.ok, isFalse);
    expect(html.detail, contains('模型清单 JSON'));
    final error = await probe();
    expect(error.ok, isFalse);
    expect(error.detail, isNot(contains('private gateway detail')));
    final empty = await probe();
    expect(empty.ok, isTrue);
    expect(empty.detail, contains('没有可选模型'));
  });

  for (final protocol in ['anthropic', 'gemini']) {
    test('$protocol 逐页读取同一主机，保留次页模型和按模型的输出上限', () async {
      final seen = <Uri>[];
      const cursor = 'opaque/+?=&';
      server.listen((request) async {
        seen.add(request.uri);
        final more = seen.length == 1;
        request.response.write(
          jsonEncode(
            protocol == 'anthropic'
                ? {
                    'data': [
                      {
                        'id': more ? 'first' : 'second',
                        'max_output_tokens': more ? 100 : 200,
                      },
                    ],
                    'has_more': more,
                    'last_id': more ? cursor : 'last',
                  }
                : {
                    'models': [
                      {
                        'name': 'models/${more ? 'first' : 'second'}',
                        'outputTokenLimit': more ? 100 : 200,
                      },
                    ],
                    if (more) 'nextPageToken': cursor,
                  },
          ),
        );
        await request.response.close();
      });
      final result = await probeOxProviderDetailed(
        protocolId: protocol,
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        authType: '',
        authHeaderName: '',
        customHeaders: const {},
        timeout: const Duration(seconds: 3),
      );
      expect(result.ok, isTrue, reason: result.detail);
      expect(result.models, ['first', 'second']);
      expect(result.outputTokenLimits, {'first': 100, 'second': 200});
      expect(seen, hasLength(2));
      expect(seen.last.path, seen.first.path);
      expect(
        seen.last.queryParameters[protocol == 'anthropic'
            ? 'after_id'
            : 'pageToken'],
        cursor,
      );
    });
  }

  test('重复游标结束请求，保留空结果以供重新拉取', () async {
    var requests = 0;
    server.listen((request) async {
      requests++;
      request.response.write(
        '{"data":["temporary"],"last_id":"again","has_more":true}',
      );
      await request.response.close();
    });
    final result = await probe();
    expect(result.ok, isFalse);
    expect(result.detail, contains('分页'));
    expect(requests, 2);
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
