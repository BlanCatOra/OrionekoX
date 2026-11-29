import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';

const _protocol = 'mcp-protocol-version';
const _session = 'mcp-session-id';
const _modern = OxMcpProcessService.modernVersion;

Future<Uri> _serve(
  FutureOr<void> Function(HttpRequest, Map<String, dynamic>) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((request) async {
    final body = await utf8.decoder.bind(request).join();
    final packet = body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>;
    await handle(request, packet);
    await request.response.close();
  });
  return Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: server.port,
    path: '/mcp',
  );
}

OxMcpProcessService _service(
  Uri endpoint, {
  Map<String, String> headers = const {},
}) {
  final service = OxMcpProcessService.remote(
    endpoint: endpoint,
    headers: headers,
  );
  addTearDown(service.stop);
  return service;
}

Map<String, dynamic> _result(Object? id, Map<String, dynamic> result) => {
  'jsonrpc': '2.0',
  'id': id,
  'result': result,
};

void _json(HttpRequest request, Map<String, dynamic> data) {
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(data));
}

void _discover(
  HttpRequest request,
  Object? id, {
  Map<String, dynamic> extra = const {},
}) {
  _json(
    request,
    _result(id, {
      'resultType': 'complete',
      'supportedVersions': [_modern],
      'capabilities': {'tools': {}, ...extra},
    }),
  );
}

void main() {
  test('新版在选定端点完成 JSON 目录、SSE 工具及资源与模板读取', () async {
    const tool = '整理';
    const resource = 'test://catalog/notes';
    const prompt = 'outline';
    final calls = <String>[];
    final endpoint = await _serve((request, message) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/mcp');
      expect(request.uri.queryParameters, {'catalog': 'desk'});
      expect(request.headers.value('authorization'), 'Bearer fixture-token');
      expect(
        request.headers.value(HttpHeaders.acceptHeader),
        'application/json, text/event-stream',
      );
      expect(request.headers.value(_protocol), _modern);
      expect(request.headers.value(_session), isNull);
      final method = message['method'] as String;
      final id = message['id'];
      final params = message['params'] as Map;
      calls.add(method);
      expect(request.headers.value('mcp-method'), method);
      expect(
        params['_meta']['io.modelcontextprotocol/protocolVersion'],
        _modern,
      );
      switch (method) {
        case 'server/discover':
          _discover(request, id, extra: {'prompts': {}, 'resources': {}});
        case 'tools/list':
          _json(
            request,
            _result(id, {
              'resultType': 'complete',
              'tools': [
                {
                  'name': tool,
                  'inputSchema': {
                    'type': 'object',
                    'properties': {
                      'options': {
                        'type': 'object',
                        'properties': {
                          'name': {'type': 'string', 'x-mcp-header': 'Label'},
                        },
                      },
                      'limit': {'type': 'integer', 'x-mcp-header': 'Limit'},
                    },
                  },
                },
                {
                  'name': 'invalid',
                  'inputSchema': {
                    'type': 'object',
                    'properties': {
                      'number': {'type': 'number', 'x-mcp-header': 'Number'},
                    },
                  },
                },
              ],
            }),
          );
        case 'tools/call':
          expect(
            request.headers.value('mcp-name'),
            '=?base64?${base64.encode(utf8.encode(tool))}?=',
          );
          expect(
            request.headers.value('mcp-param-label'),
            '=?base64?${base64.encode(utf8.encode('记录'))}?=',
          );
          expect(request.headers.value('mcp-param-limit'), '2');
          expect(params['arguments'], {
            'options': {'name': '记录'},
            'limit': 2,
          });
          final response = request.response;
          response.bufferOutput = false;
          response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          response.write(': heartbeat\r\n\r\nid: initial\r\ndata:\r\n\r\n');
          response.write(
            'data: {"jsonrpc":"2.0","method":"notifications/progress"}\r\n\r\n',
          );
          response.write('event: message\r\ndata: {"jsonrpc":"2.0",\r\n');
          await response.flush();
          response.write(
            'data: "id":$id,"result":{"resultType":"complete","content":[{"type":"text","text":"已整理"}]}}\r\n\r\n',
          );
        case 'resources/list':
          _json(
            request,
            _result(id, {
              'resultType': 'complete',
              'resources': [
                {'name': '记录', 'uri': resource},
              ],
            }),
          );
        case 'resources/read':
          expect(request.headers.value('mcp-name'), resource);
          _json(
            request,
            _result(id, {
              'resultType': 'complete',
              'contents': [
                {'uri': resource, 'text': '原文'},
              ],
            }),
          );
        case 'prompts/list':
          _json(
            request,
            _result(id, {
              'resultType': 'complete',
              'prompts': [
                {'name': prompt},
              ],
            }),
          );
        case 'prompts/get':
          expect(request.headers.value('mcp-name'), prompt);
          _json(
            request,
            _result(id, {
              'resultType': 'complete',
              'messages': [
                {
                  'role': 'user',
                  'content': {'type': 'text', 'text': '写提纲'},
                },
              ],
            }),
          );
        default:
          fail('Unexpected RPC $method');
      }
    });
    final headers = {'Authorization': 'Bearer fixture-token'};
    final service = _service(
      endpoint.replace(queryParameters: {'catalog': 'desk'}),
      headers: headers,
    );
    headers['Authorization'] = 'Bearer changed-after-configuration';

    expect(await service.start(), isTrue, reason: service.lastError);
    expect(service.protocolVersion, _modern);
    expect((await service.listTools()).single['name'], tool);
    expect(
      await service.callTool(tool, {
        'options': {'name': '记录'},
        'limit': 2,
      }),
      (isError: false, content: '已整理'),
    );
    expect(
      (await service.readResource((await service.listResources()).single))
          .single
          .text,
      '原文',
    );
    expect(
      (await service.getPrompt(
        (await service.listPrompts()).single,
        {},
      )).draftText,
      '写提纲',
    );
    expect(calls, [
      'server/discover',
      'tools/list',
      'tools/call',
      'resources/list',
      'resources/read',
      'prompts/list',
      'prompts/get',
    ]);
  });

  test('旧版会话过期立即撤下目录，重新连接后才可使用新会话', () async {
    final methods = <String>[];
    final sessions = <String?>[];
    var initialization = 0;
    final endpoint = await _serve((request, message) {
      final method = message['method'] as String? ?? request.method;
      final id = message['id'];
      methods.add(method);
      sessions.add(request.headers.value(_session));
      switch (method) {
        case 'server/discover':
          request.response.statusCode = HttpStatus.badRequest;
          _json(request, {
            'jsonrpc': '2.0',
            'id': 'server-error',
            'error': {'code': -32600, 'message': 'Initialize first'},
          });
        case 'initialize':
          expect(request.headers.value(_session), isNull);
          initialization++;
          request.response.headers.set(
            _session,
            'legacy-session-$initialization',
          );
          _json(
            request,
            _result(id, {
              'protocolVersion': '2025-06-18',
              'capabilities': {'tools': {}},
              'serverInfo': {'name': 'fixture', 'version': '1'},
            }),
          );
        case 'notifications/initialized':
          expect(message.containsKey('id'), isFalse);
          expect(request.headers.value(_protocol), '2025-06-18');
          request.response.statusCode = HttpStatus.accepted;
        case 'tools/list':
          expect(request.headers.value('mcp-method'), isNull);
          expect(request.headers.value(_protocol), '2025-06-18');
          _json(
            request,
            _result(id, {
              'tools': [
                {
                  'name': 'read',
                  'inputSchema': {'type': 'object'},
                },
              ],
            }),
          );
        case 'tools/call':
          request.response.statusCode = HttpStatus.notFound;
          request.response.write('legacy-session-1');
        case 'DELETE':
          request.response.statusCode = HttpStatus.noContent;
        default:
          fail('Unexpected RPC $method');
      }
    });
    final service = _service(endpoint);

    expect(await service.start(), isTrue, reason: service.lastError);
    expect(service.protocolVersion, '2025-06-18');
    expect((await service.listTools()).single['name'], 'read');
    final revision = service.catalogRevision;
    await expectLater(
      service.callTool('read', {}),
      throwsA(
        isA<OxMcpProtocolException>().having(
          (error) => error.message,
          'message',
          contains('会话已过期'),
        ),
      ),
    );
    expect(service.status, OxMcpProcessStatus.crashed);
    expect(service.authorizationRequired, isFalse);
    expect(service.supportsTools, isFalse);
    expect(service.catalogRevision, greaterThan(revision));
    expect(service.lastError, isNot(contains('legacy-session-1')));
    expect(methods, [
      'server/discover',
      'initialize',
      'notifications/initialized',
      'tools/list',
      'tools/call',
    ]);
    expect(sessions, [
      null,
      null,
      'legacy-session-1',
      'legacy-session-1',
      'legacy-session-1',
    ]);
    expect(await service.start(), isTrue, reason: service.lastError);
    expect(initialization, 2);
    expect(methods.where((method) => method == 'tools/call'), hasLength(1));
    await service.stop();
    expect(methods.last, 'DELETE');
    expect(sessions.last, 'legacy-session-2');
  });

  test('探测收到 401 时撤销连接并忽略响应正文', () async {
    final calls = <String>[];
    final endpoint = await _serve((request, message) {
      calls.add(message['method'] as String);
      request.response.statusCode = HttpStatus.unauthorized;
      request.response.write('sensitive-fixture-payload');
    });
    final service = _service(endpoint);
    expect(await service.start(), isFalse);
    expect(calls, ['server/discover']);
    expect(service.status, OxMcpProcessStatus.crashed);
    expect(service.authorizationRequired, isTrue);
    expect(service.lastError, contains('HTTP 401'));
    expect(service.lastError, isNot(contains('sensitive-fixture-payload')));
  });

  test('现代协议的版本错误结束探测并隐藏远端错误详情', () async {
    final methods = <String>[];
    final endpoint = await _serve((request, message) {
      methods.add(message['method'] as String);
      request.response.statusCode = HttpStatus.badRequest;
      _json(request, {
        'jsonrpc': '2.0',
        'id': message['id'],
        'error': {
          'code': -32022,
          'message': 'sensitive-fixture-message',
          'data': {
            'supported': ['2099-01-01'],
            'key': 'fixture-value',
          },
        },
      });
    });
    final service = _service(endpoint);
    expect(await service.start(), isFalse);
    expect(methods, ['server/discover']);
    expect(service.status, OxMcpProcessStatus.crashed);
    expect(service.lastError, contains('-32022'));
    expect(service.lastError, isNot(contains('sensitive-fixture-message')));
    expect(service.lastError, isNot(contains('fixture-value')));
  });

  for (final challenge in [false, true]) {
    test('工具调用收到${challenge ? '带鉴权挑战的' : '普通'} 403 时撤下目录', () async {
      final endpoint = await _serve((request, message) {
        if (message['method'] == 'server/discover') {
          _discover(request, message['id']);
        } else {
          request.response.statusCode = HttpStatus.forbidden;
          if (challenge) {
            request.response.headers.set(
              HttpHeaders.wwwAuthenticateHeader,
              'Bearer error="insufficient_scope"',
            );
          }
        }
      });
      final service = _service(endpoint);
      expect(await service.start(), isTrue);
      await expectLater(
        service.callTool('read', {}),
        throwsA(isA<OxMcpProtocolException>()),
      );
      expect(service.status, OxMcpProcessStatus.crashed);
      expect(service.authorizationRequired, challenge);
      expect(service.supportsTools, isFalse);
      expect(service.lastError, contains('HTTP 403'));
    });
  }

  test('重定向和非法传输头无法转移原端点凭据', () async {
    var transferred = 0;
    final alternate = await _serve((_, _) => transferred++);
    var requests = 0;
    final endpoint = await _serve((request, message) {
      requests++;
      expect(request.headers.value('authorization'), 'Bearer fixture-token');
      request.response.statusCode = HttpStatus.temporaryRedirect;
      request.response.headers.set(
        HttpHeaders.locationHeader,
        alternate.toString(),
      );
    });
    final invalid = _service(endpoint, headers: {'Host': alternate.authority});
    expect(await invalid.start(), isFalse);
    expect(requests, 0);
    final service = _service(
      endpoint,
      headers: {'Authorization': 'Bearer fixture-token'},
    );
    expect(await service.start(), isFalse);
    expect(requests, 1);
    expect(transferred, 0);
    expect(service.lastError, contains('重定向'));
    expect(service.lastError, isNot(contains(alternate.toString())));
  });

  for (final sse in [false, true]) {
    test('${sse ? 'SSE' : 'JSON'} 拒绝其他请求编号的响应', () async {
      final endpoint = await _serve((request, message) {
        final id = message['id'] as int;
        if (message['method'] == 'server/discover') {
          _discover(request, id);
        } else {
          final wrong = _result(id + 100, {
            'resultType': 'complete',
            'content': [],
          });
          if (sse) {
            request.response.headers.contentType = ContentType(
              'text',
              'event-stream',
            );
            request.response.write('data: ${jsonEncode(wrong)}\n\n');
          } else {
            _json(request, wrong);
          }
        }
      });
      final service = _service(endpoint);
      expect(await service.start(), isTrue);
      await expectLater(
        service.callTool('read', {}),
        throwsA(
          isA<OxMcpProtocolException>().having(
            (error) => error.message,
            'message',
            contains('编号不匹配'),
          ),
        ),
      );
    });
  }

  test('超限的分块资源响应不会进入 JSON 解析', () async {
    final endpoint = await _serve((request, message) {
      const uri = 'test://notes';
      final id = message['id'];
      if (message['method'] == 'server/discover') {
        _discover(request, id, extra: {'resources': {}});
      } else if (message['method'] == 'resources/list') {
        _json(
          request,
          _result(id, {
            'resultType': 'complete',
            'resources': [
              {'name': '记录', 'uri': uri},
            ],
          }),
        );
      } else {
        final response = request.response;
        response.bufferOutput = false;
        response.headers.contentType = ContentType.json;
        final chunk = Uint8List(64 * 1024);
        for (var index = 0; index < 17; index++) {
          response.add(chunk);
        }
      }
    });
    final service = _service(endpoint);
    expect(await service.start(), isTrue);
    final resource = (await service.listResources()).single;
    await expectLater(
      service.readResource(resource),
      throwsA(
        isA<OxMcpProtocolException>().having(
          (error) => error.message,
          'message',
          contains('超过大小限制'),
        ),
      ),
    );
  });

  test('停用结束在途工具，重新启用后只发送新调用', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final calls = <String>[];
    const original = ['streaming', 'waiting'];
    var enteredCount = 0;
    final endpoint = await _serve((request, message) async {
      final id = message['id'];
      if (message['method'] == 'server/discover') {
        _discover(request, id);
        return;
      }
      final label = message['params']['arguments']['label'] as String;
      calls.add(label);
      if (original.contains(label)) {
        if (label == 'streaming') {
          request.response.bufferOutput = false;
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          request.response.write(': waiting\n\n');
          await request.response.flush();
        }
        if (++enteredCount == original.length) entered.complete();
        await release.future;
        return;
      }
      _json(
        request,
        _result(id, {
          'resultType': 'complete',
          'content': [
            {'type': 'text', 'text': label},
          ],
        }),
      );
    });
    final service = _service(endpoint);
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    expect(await service.start(), isTrue);
    final rejected = Future.wait([
      for (final label in original)
        expectLater(
          service.callTool('read', {'label': label}),
          throwsA(isA<OxMcpProtocolException>()),
        ),
    ]);
    await entered.future.timeout(const Duration(seconds: 2));
    await service.stop();
    await rejected.timeout(const Duration(seconds: 2));
    expect(service.status, OxMcpProcessStatus.stopped);
    expect(await service.start(), isTrue);
    expect((await service.callTool('read', {'label': 'new'})).content, 'new');
    expect(calls.take(original.length), unorderedEquals(original));
    expect(calls.skip(original.length).single, 'new');
  });
}
