import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_mcp_elicitation.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';

const _modern = OxMcpProcessService.modernVersion;
const _legacy = '2025-11-25';
const _formOnly = '2025-06-18';
const _wait = Duration(seconds: 5);
const _form = {
  'message': 'Choose a project label',
  'requestedSchema': {
    'type': 'object',
    'properties': {
      'label': {'type': 'string'},
    },
    'required': ['label'],
  },
};
const _url = {
  'mode': 'url',
  'message': 'Review the external connection',
  'url': 'https://mcp.example/connect?hint=fixture',
  'elicitationId': 'url-review',
};
const _answer = OxMcpElicitationResponse.accept({'label': 'Observatory'});
const _labelReply = {
  'action': 'accept',
  'content': {'label': 'Observatory'},
};
const _capabilities = {
  'elicitation': {'form': {}, 'url': {}},
};

Map<String, dynamic> _reply(Object? id, Map<String, dynamic> result) => {
  'jsonrpc': '2.0',
  'id': id,
  'result': result,
};

Map<String, dynamic> _failure(Object? id, int code, {Object? data}) => {
  'jsonrpc': '2.0',
  'id': id,
  'error': {'code': code, 'message': 'Fixture error', 'data': ?data},
};

Map<String, dynamic> _finished(Object? id, {bool modern = true}) => _reply(id, {
  if (modern) 'resultType': 'complete',
  'content': [
    {'type': 'text', 'text': 'Completed'},
  ],
});

Map<String, Object> _prompt(Map<String, Object> params) => {
  'method': 'elicitation/create',
  'params': params,
};

Map<String, Object> _serverRequest(String id, Map<String, Object> params) => {
  'jsonrpc': '2.0',
  'id': id,
  ..._prompt(params),
};

void _json(HttpRequest request, Map<String, dynamic> packet) {
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(packet));
}

void _startEvents(HttpRequest request) {
  request.response.headers.contentType = ContentType(
    'text',
    'event-stream',
    charset: 'utf-8',
  );
  request.response.bufferOutput = false;
}

void _event(HttpRequest request, Map<String, Object?> packet) {
  request.response.write('data: ${jsonEncode(packet)}\n\n');
}

Map _params(Map packet) => packet['params'] as Map;

Object? _clientCapabilities(Map packet) =>
    (_params(packet)['_meta']
        as Map)['io.modelcontextprotocol/clientCapabilities'];

Future<OxMcpProcessService> _http(
  FutureOr<void> Function(HttpRequest, Map<String, dynamic>) handle, {
  String version = _modern,
}) async {
  final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => host.close(force: true));
  host.listen((request) async {
    final text = await utf8.decoder.bind(request).join();
    final packet = text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>;
    switch (packet['method']) {
      case 'server/discover':
        _json(
          request,
          version == _modern
              ? _reply(packet['id'], {
                  'resultType': 'complete',
                  'supportedVersions': [_modern],
                  'capabilities': {'tools': {}, 'resources': {}},
                })
              : _failure(packet['id'], -32601),
        );
      case 'initialize':
        expect(_params(packet)['capabilities'], _capabilities);
        request.response.headers.set('mcp-session-id', 'fixture-session');
        _json(
          request,
          _reply(packet['id'], {
            'protocolVersion': version,
            'capabilities': {'tools': {}},
            'serverInfo': {'name': 'Fixture', 'version': '1'},
          }),
        );
      case 'notifications/initialized':
        expect(request.headers.value('mcp-protocol-version'), version);
        request.response.statusCode = HttpStatus.accepted;
      default:
        if (request.method == 'DELETE') {
          request.response.statusCode = HttpStatus.noContent;
        } else {
          expect(request.method, 'POST');
          expect(request.uri.path, '/mcp');
          if (version != _modern) {
            expect(request.headers.value('mcp-protocol-version'), version);
            expect(request.headers.value('mcp-session-id'), 'fixture-session');
          }
          await handle(request, packet);
        }
    }
    await request.response.close();
  });
  final service = OxMcpProcessService.remote(
    endpoint: Uri.parse('http://127.0.0.1:${host.port}/mcp'),
  );
  addTearDown(service.stop);
  expect(await service.start(), isTrue, reason: service.lastError);
  return service;
}

void main() {
  test('新版 HTTP 保留原参数、独立编号和每轮不透明状态，依序回答表单与链接', () async {
    const state = ' opaque:\n状态 / =?+ ';
    final received = <Map<String, dynamic>>[];
    final service = await _http((request, packet) {
      received.add(packet);
      expect(request.headers.value('mcp-method'), 'tools/call');
      expect(request.headers.value('mcp-name'), _params(packet)['name']);
      final id = packet['id'];
      if (_params(packet)['name'] == 'plain') {
        expect(_clientCapabilities(packet), isEmpty);
        _json(request, _finished(id));
      } else if (received.length == 2) {
        _startEvents(request);
        _event(
          request,
          _reply(id, {
            'resultType': 'input_required',
            'inputRequests': {'form': _prompt(_form), 'url': _prompt(_url)},
            'requestState': state,
          }),
        );
      } else if (received.length == 3) {
        _json(
          request,
          _reply(id, {
            'resultType': 'input_required',
            'inputRequests': {'later': _prompt(_form)},
          }),
        );
      } else {
        _json(request, _finished(id));
      }
    });
    expect((await service.callTool('plain', {})).content, 'Completed');
    final args = {
      'draft': {'number': 3},
    };
    final seen = <OxMcpElicitationMode>[];
    final result = await service.callTool(
      'review',
      args,
      onElicitation: (prompt, current) async {
        current();
        seen.add(prompt.mode);
        if (prompt.mode == OxMcpElicitationMode.url) {
          expect(prompt.url?.host, 'mcp.example');
          return const OxMcpElicitationResponse.decline();
        }
        args['draft']!['number'] = 99;
        return seen.length == 1
            ? _answer
            : const OxMcpElicitationResponse.cancel();
      },
    );
    expect(result, (isError: false, content: 'Completed'));
    expect(seen, [
      OxMcpElicitationMode.form,
      OxMcpElicitationMode.url,
      OxMcpElicitationMode.form,
    ]);
    expect(received.map((row) => row['id']).toSet(), hasLength(4));
    final reviewed = received.skip(1).toList();
    for (final packet in reviewed) {
      expect(_params(packet)['arguments'], {
        'draft': {'number': 3},
      });
      expect(_clientCapabilities(packet), _capabilities);
    }
    expect(_params(reviewed[0]).containsKey('requestState'), isFalse);
    expect(_params(reviewed[1])['requestState'], state);
    expect(_params(reviewed[1])['inputResponses'], {
      'form': _labelReply,
      'url': {'action': 'decline'},
    });
    expect(_params(reviewed[2]).containsKey('requestState'), isFalse);
    expect(_params(reviewed[2])['inputResponses'], {
      'later': {'action': 'cancel'},
    });
  });

  test('整批校验新版补问类型，错误和续轮上限不打开额外表单', () async {
    var unsupported = 0, looping = 0, prompts = 0;
    final service = await _http((request, packet) {
      final name = _params(packet)['name'];
      if (name == 'unsupported') {
        unsupported++;
        _json(
          request,
          _reply(packet['id'], {
            'resultType': 'input_required',
            'inputRequests': {
              'first': _prompt(_form),
              'roots': {'method': 'roots/list'},
            },
          }),
        );
      } else {
        looping++;
        _json(
          request,
          _reply(packet['id'], {
            'resultType': 'input_required',
            'requestState': 'fixture-state-$looping',
          }),
        );
      }
    });
    Future<OxMcpElicitationResponse> ask(
      OxMcpElicitation request,
      void Function() current,
    ) async {
      prompts++;
      return _answer;
    }

    await expectLater(
      service.callTool('unsupported', {}, onElicitation: ask),
      throwsA(isA<OxMcpProtocolException>()),
    );
    await expectLater(
      service.callTool('loop', {}, onElicitation: ask),
      throwsA(
        isA<OxMcpProtocolException>().having(
          (error) => error.message,
          'message',
          contains('限制'),
        ),
      ),
    );
    expect(unsupported, 1);
    expect(looping, 9);
    expect(prompts, 0);
  });

  test('目录刷新终止待补问的新版调用，保留普通调用已发出的结果', () async {
    final calls = <String>[];
    final service = await _http((request, packet) {
      final name = _params(packet)['name'] as String;
      calls.add(name);
      if (name == 'old') {
        _json(
          request,
          _reply(packet['id'], {
            'resultType': 'input_required',
            'inputRequests': {'label': _prompt(_form)},
            'requestState': 'old-state',
          }),
        );
      } else {
        _startEvents(request);
        _event(request, {
          'jsonrpc': '2.0',
          'method': 'notifications/tools/list_changed',
        });
        _event(request, _finished(packet['id']));
      }
    });
    final shown = Completer<void>();
    final release = Completer<OxMcpElicitationResponse>();
    addTearDown(() {
      if (!release.isCompleted) release.complete(_answer);
    });
    final old = service.callTool(
      'old',
      {},
      onElicitation: (_, _) {
        shown.complete();
        return release.future;
      },
    );
    final rejected = expectLater(old, throwsA(isA<OxMcpProtocolException>()));
    await shown.future.timeout(_wait);
    final revision = service.catalogRevision;
    expect(
      (await service.callTool(
        'refresh',
        {},
        onElicitation: (_, _) async {
          fail('The ordinary tool did not request input.');
        },
      )).content,
      'Completed',
    );
    expect(service.catalogRevision, greaterThan(revision));
    await rejected.timeout(_wait);
    release.complete(_answer);
    expect(calls, ['old', 'refresh']);
  });

  for (final interruption in ['cancel', 'restart', 'revoke']) {
    test('新版并发调用保持各自的补问，$interruption 后旧答复不会提交', () async {
      final calls = <Map<String, dynamic>>[];
      final service = await _http((request, packet) {
        calls.add(packet);
        final params = _params(packet);
        if (params['inputResponses'] == null) {
          _json(
            request,
            _reply(packet['id'], {
              'resultType': 'input_required',
              'inputRequests': {'label': _prompt(_form)},
              'requestState': 'state-${params['name']}',
            }),
          );
        } else {
          _json(request, _finished(packet['id']));
        }
      });
      final shown = Completer<void>(),
          release = Completer<OxMcpElicitationResponse>();
      final cancelled = Completer<void>();
      var allowed = true;
      addTearDown(() {
        if (!release.isCompleted) {
          release.complete(const OxMcpElicitationResponse.cancel());
        }
      });
      late void Function() oldCurrent;
      final old = service.callTool(
        'old',
        {},
        cancelled: cancelled.future,
        checkCurrent: () {
          if (!allowed) throw StateError('Tool permission removed');
        },
        onElicitation: (_, current) {
          oldCurrent = current;
          shown.complete();
          return release.future;
        },
      );
      final ended = expectLater(
        old,
        throwsA(anyOf(isA<OxMcpProtocolException>(), isStateError)),
      );
      await shown.future.timeout(_wait);
      expect(
        (await service.callTool(
          'parallel',
          {},
          onElicitation: (_, current) async {
            current();
            return const OxMcpElicitationResponse.accept({'label': 'Parallel'});
          },
        )).content,
        'Completed',
      );
      switch (interruption) {
        case 'cancel':
          cancelled.complete();
          await ended.timeout(_wait);
        case 'restart':
          expect(await service.restart(), isTrue);
          await ended.timeout(_wait);
        case 'revoke':
          allowed = false;
      }
      expect(
        oldCurrent,
        throwsA(anyOf(isA<OxMcpProtocolException>(), isStateError)),
      );
      release.complete(_answer);
      await ended.timeout(_wait);
      expect(calls.map((packet) => _params(packet)['name']), [
        'old',
        'parallel',
        'parallel',
      ]);
      expect(_params(calls.last)['requestState'], 'state-parallel');
      expect(_params(calls.last)['inputResponses'], {
        'label': {
          'action': 'accept',
          'content': {'label': 'Parallel'},
        },
      });
    });
  }

  test('旧版 HTTP 仅向原 POST 的补问回执，在用户等待时暂停网络计时', () async {
    final returnedForm = Completer<void>(), refusedOther = Completer<void>();
    final ping = Completer<void>();
    final service = await _http((request, packet) async {
      switch (packet['method']) {
        case 'tools/call':
          final name = _params(packet)['name'];
          _startEvents(request);
          if (name == 'form') {
            _event(request, {'jsonrpc': '2.0', 'id': 'ping', 'method': 'ping'});
            _event(request, _serverRequest('form', _form));
            await request.response.flush();
            await returnedForm.future;
          } else {
            _event(request, _serverRequest('unrelated', _form));
            await request.response.flush();
            await refusedOther.future;
          }
          _event(request, _finished(packet['id'], modern: false));
        default:
          request.response.statusCode = HttpStatus.accepted;
          switch (packet['id']) {
            case 'ping':
              expect(packet['result'], isEmpty);
              ping.complete();
            case 'form':
              expect(packet['result'], _labelReply);
              returnedForm.complete();
            case 'unrelated':
              expect(packet['error']['code'], -32601);
              refusedOther.complete();
          }
      }
    }, version: _formOnly);
    final shown = Completer<void>(), release = Completer<void>();
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    final original = service.callTool(
      'form',
      {},
      timeout: const Duration(milliseconds: 500),
      onElicitation: (prompt, current) async {
        expect(prompt.mode, OxMcpElicitationMode.form);
        shown.complete();
        await release.future;
        current();
        return _answer;
      },
    );
    await shown.future.timeout(_wait);
    await ping.future.timeout(_wait);
    expect((await service.callTool('parallel', {})).content, 'Completed');
    await Future<void>.delayed(const Duration(milliseconds: 550));
    release.complete();
    expect((await original.timeout(_wait)).content, 'Completed');
  });

  for (final version in [_formOnly, _legacy]) {
    test('$version 的旧版 SSE 链接补问按版本和 elicitationId 核对', () async {
      final answers = <String, Map<String, dynamic>>{};
      final received = Completer<void>();
      final service = await _http((request, packet) async {
        if (packet['method'] == 'tools/call') {
          _startEvents(request);
          _event(
            request,
            _serverRequest('missing-id', {..._url}..remove('elicitationId')),
          );
          _event(request, _serverRequest('link', _url));
          await request.response.flush();
          await received.future;
          _event(request, _finished(packet['id'], modern: false));
        } else {
          answers[packet['id'] as String] = packet;
          request.response.statusCode = HttpStatus.accepted;
          if (answers.length == 2) received.complete();
        }
      }, version: version);
      final prompts = <OxMcpElicitation>[];
      final result = await service.callTool(
        'connect',
        {},
        onElicitation: (prompt, current) async {
          current();
          prompts.add(prompt);
          return const OxMcpElicitationResponse.accept();
        },
      );
      expect(result.content, 'Completed');
      expect(answers['missing-id']?['error']['code'], -32602);
      if (version == _legacy) {
        expect(prompts.single.elicitationId, 'url-review');
        expect(answers['link']?['result'], {'action': 'accept'});
      } else {
        expect(prompts, isEmpty);
        expect(answers['link']?['error']['code'], -32602);
      }
    });
  }

  test('旧版 -32042 只在点击继续后重试原调用，拒绝时停止', () async {
    final requests = <Map<String, dynamic>>[];
    final service = await _http((request, packet) {
      requests.add(packet);
      if (requests.length == 2) {
        _startEvents(request);
        _event(request, {
          'jsonrpc': '2.0',
          'method': 'notifications/elicitation/complete',
          'params': {'elicitationId': 'not-ours'},
        });
        _event(request, _finished(packet['id'], modern: false));
      } else {
        request.response.statusCode = HttpStatus.badRequest;
        _json(
          request,
          _failure(
            packet['id'],
            -32042,
            data: {
              'elicitations': [_url],
            },
          ),
        );
      }
    }, version: _legacy);
    final result = await service.callTool(
      'connect',
      {'project': 'Observatory'},
      onElicitation: (prompt, current) async {
        current();
        expect(prompt.elicitationId, 'url-review');
        expect(prompt.url?.host, 'mcp.example');
        return const OxMcpElicitationResponse.accept();
      },
    );
    expect(result.content, 'Completed');
    expect(_params(requests[1]), _params(requests[0]));
    expect(requests[1]['id'], isNot(requests[0]['id']));
    await expectLater(
      service.callTool(
        'decline',
        {},
        onElicitation: (_, _) async => const OxMcpElicitationResponse.decline(),
      ),
      throwsA(
        isA<OxMcpProtocolException>().having(
          (error) => error.code,
          'code',
          -32042,
        ),
      ),
    );
    expect(requests, hasLength(3));
  });

  test('旧版 stdio 补问独占原 RPC，与已经进行的目录请求分开', () async {
    final (service, journal) = await _stdio(_legacy);
    final shown = Completer<void>(), release = Completer<void>();
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    final original = service.callTool(
      'ask',
      {},
      onElicitation: (prompt, current) async {
        expect(prompt.mode, OxMcpElicitationMode.form);
        shown.complete();
        await release.future;
        current();
        return _answer;
      },
    );
    await shown.future.timeout(_wait);
    final catalog = service.listTools();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(
      _packets(journal).where((packet) => packet['method'] == 'tools/list'),
      isEmpty,
    );
    release.complete();
    expect((await original.timeout(_wait)).content, 'Completed');
    expect(await catalog.timeout(_wait), isEmpty);
    final packets = _packets(journal);
    expect(
      packets.singleWhere((row) => row['id'] == 'form')['result'],
      _labelReply,
    );
    expect(
      packets.singleWhere(
        (row) => row['id'] == 'catalog-question',
      )['error']['code'],
      -32601,
    );
  });

  test('旧版 stdio 中止后不向旧进程写表单，重新连接可以发下一次调用', () async {
    final (service, journal) = await _stdio(_legacy);
    final shown = Completer<void>(), cancelled = Completer<void>();
    final release = Completer<OxMcpElicitationResponse>();
    addTearDown(() {
      if (!release.isCompleted) {
        release.complete(const OxMcpElicitationResponse.cancel());
      }
    });
    final call = service.callTool(
      'ask',
      {},
      cancelled: cancelled.future,
      onElicitation: (_, _) {
        shown.complete();
        return release.future;
      },
    );
    final rejected = expectLater(call, throwsA(isA<OxMcpProtocolException>()));
    await shown.future.timeout(_wait);
    cancelled.complete();
    await rejected.timeout(_wait);
    release.complete(_answer);
    expect(await service.start(), isTrue);
    expect((await service.callTool('plain', {})).content, 'Completed');
    expect(_packets(journal).where((row) => row['id'] == 'form'), isEmpty);
  });

  test('新版 stdio 用新编号回传表单，同时保持原始工具参数', () async {
    final (service, journal) = await _stdio(_modern);
    final args = {'workspace': 'Observatory'};
    final result = await service.callTool(
      'ask',
      args,
      onElicitation: (prompt, current) async {
        current();
        expect(prompt.mode, OxMcpElicitationMode.form);
        return _answer;
      },
    );
    expect(result.content, 'Completed');
    final calls = _packets(journal)
        .where((row) => row['method'] == 'tools/call')
        .toList();
    expect(calls, hasLength(2));
    expect(calls.map((packet) => packet['id']).toSet(), hasLength(2));
    expect(_params(calls.last)['arguments'], args);
    expect(_params(calls.last)['requestState'], 'opaque-state');
    expect(_params(calls.last)['inputResponses'], {'label': _labelReply});
  });
}

Future<(OxMcpProcessService, File)> _stdio(String version) async {
  final directory = await Directory.systemTemp.createTemp('ox-mcp-input-');
  addTearDown(() => directory.delete(recursive: true));
  final journal = File('${directory.path}/packets.ndjson');
  final service = OxMcpProcessService(
    command: 'python3',
    arguments: [
      '-u',
      '-c',
      _stdioFixture,
      version,
      journal.path,
      jsonEncode(_form),
    ],
  );
  addTearDown(service.stop);
  expect(await service.start(), isTrue, reason: service.lastError);
  return (service, journal);
}

List<Map<String, dynamic>> _packets(File file) => file
    .readAsLinesSync()
    .map((line) => jsonDecode(line) as Map<String, dynamic>)
    .toList();

const _stdioFixture = r'''
import json, sys

version, journal, raw = sys.argv[1:]
modern = version == "2026-07-28"
form = json.loads(raw)
active = None
catalog = None

def send(**packet):
    print(json.dumps({"jsonrpc": "2.0", **packet}), flush=True)

def done(ident):
    result = {"content": [{"type": "text", "text": "Completed"}]}
    if modern:
        result["resultType"] = "complete"
    send(id=ident, result=result)

for line in sys.stdin:
    packet = json.loads(line)
    with open(journal, "a") as saved:
        saved.write(json.dumps(packet) + "\n")
    ident, method = packet.get("id"), packet.get("method")
    if method == "server/discover":
        if modern:
            send(id=ident, result={"resultType": "complete", "supportedVersions": [version],
                                   "capabilities": {"tools": {}}})
        else:
            send(id=ident, error={"code": -32601, "message": "Method not supported"})
    elif method == "initialize":
        send(id=ident, result={"protocolVersion": version, "capabilities": {"tools": {}},
                              "serverInfo": {"name": "Fixture", "version": "1"}})
    elif method == "tools/call":
        params = packet["params"]
        if params["name"] != "ask" or params.get("inputResponses"):
            done(ident)
        elif modern:
            send(id=ident, result={"resultType": "input_required", "requestState": "opaque-state",
                                   "inputRequests": {"label": {"method": "elicitation/create", "params": form}}})
        else:
            active = ident
            send(id="form", method="elicitation/create", params=form)
    elif method == "tools/list":
        catalog = ident
        send(id="catalog-question", method="elicitation/create", params=form)
    elif ident == "form":
        done(active)
    elif ident == "catalog-question":
        send(id=catalog, result={"tools": []})
''';
