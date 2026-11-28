import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/remote_watch_reader.dart';

class _LocalHttp extends HttpOverrides {}

const code = 'ABCDEFGH2345';
const turn = '0123456789abcdef0123456789abcdef';

Future<void> waitFor(bool Function() condition) async {
  final limit = DateTime.now().add(const Duration(seconds: 4));
  while (!condition() && DateTime.now().isBefore(limit)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer host;
  late OxHarnessConnectionConfig config;
  late OxHarnessService service;

  setUp(() async {
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: 'http://127.0.0.1:${host.port}',
      token: 'local-fixture',
    );
    service = OxHarnessService();
  });
  tearDown(() => host.close(force: true));

  test(
    '源端只分享当前重放轮；重复生成、撤回及修改 Agent 均按原归属核对',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final calls = <String>[];
      host.listen((request) async {
        expect(request.uri.path, '/v1/sessions/bridge-42/turns/$turn/watch');
        expect(request.headers.value('authorization'), 'Bearer local-fixture');
        calls.add(request.method);
        if (request.method == 'POST') {
          expect(jsonDecode(await utf8.decoder.bind(request).join()), isEmpty);
          request.response.write(jsonEncode({'code': code, 'expires_in': 64}));
        } else {
          request.response.write('{"ok":true}');
        }
        await request.response.close();
      });
      final dir = await Directory.systemTemp.createTemp('ox-watch-source-');
      addTearDown(() => dir.delete(recursive: true));
      final store = OxPersistenceService(filePath: '${dir.path}/data.json');
      final pv = OxAppProviders();
      addTearDown(pv.dispose);
      final agent = OxAgentSummary(
        id: 'owner',
        name: '作者',
        harness: 'claude',
        harnessEndpoint: config.endpoint,
        harnessToken: config.token,
      );
      pv.upsertAgent(agent);
      pv.upsertAgent(const OxAgentSummary(id: 'other', name: '另一位'));
      final replay = OxHarnessReplay(
        owner: 'source',
        agent: 'owner',
        user: 'user',
        reply: 'reply',
        bridge: 'bridge-42',
        turn: turn,
        attempt: 'attempt',
        connection: pv.resolveHarnessConfig(agent).memoryBinding,
      );
      store.saveSync({
        'activeChatSessionId': 'source',
        'chatSessions': [
          {'id': 'source', 'title': '公报', 'agentId': 'owner'},
          {'id': 'other-chat', 'title': '我的草稿', 'agentId': 'other'},
        ],
        'chatMessages': {
          'source': [
            {'id': 'user', 'isUser': true, 'text': '发起'},
            {
              'id': 'reply',
              'isUser': false,
              'text': '片段',
              'turnId': 'user',
              'remoteOrigin': config.endpoint,
              'backend': 'claude',
              'deliveryState': 'streaming',
            },
          ],
        },
        'chatDrafts': {'other-chat': '原草稿'},
        'chatHarnessReplay': replay.toJson(),
      });
      final chat = OxChatRuntimeController(
        appProviders: pv,
        persistence: store,
        seedInitialDemo: false,
        resumeHarness: false,
        harnessService: service,
      );
      addTearDown(chat.dispose);
      expect(chat.currentWatchReply, 'reply');
      expect(chat.canIssueWatch('other-chat', 'reply'), isFalse);
      final snap = store.loadSync();
      await chat.issueWatchCode('source', 'reply');
      expect(chat.issuedWatchCode('source', 'reply')?.code, code);
      await chat.issueWatchCode('source', 'reply');
      await chat.revokeWatchCode('source', 'reply');
      expect(chat.issuedWatchCode('source', 'reply'), isNull);
      expect(store.loadSync()['chatMessages'], snap['chatMessages']);
      expect(store.loadSync()['chatDrafts'], snap['chatDrafts']);
      expect(jsonEncode(store.loadSync()), isNot(contains(code)));
      pv.upsertAgent(agent.copyWith(harnessToken: 'changed'));
      expect(chat.currentWatchReply, isNull);
      await expectLater(
        chat.issueWatchCode('source', 'reply'),
        throwsA(isA<OxWatchException>()),
      );
      expect(calls, ['POST', 'POST', 'DELETE']);
    }, _LocalHttp()),
  );

  test(
    '另一端只 POST 临时码与连续游标，断流重接去重，结束正文替换，私有数据不进入观看视图',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final afters = <int>[];
      host.listen((req) async {
        expect(req.method, 'POST');
        expect(req.uri.path, '/v1/watch');
        expect(req.headers.value('authorization'), 'Bearer local-fixture');
        final body = jsonDecode(await utf8.decoder.bind(req).join());
        expect(body.keys.toSet(), {'code', 'after'});
        expect(body['code'], code);
        afters.add(body['after']);
        final res = req.response;
        res.headers.contentType = ContentType(
          'application',
          'x-ndjson',
          charset: 'utf-8',
        );
        final events = afters.length == 1
            ? [
                {'seq': 1, 'type': 'text', 'text': '旧分片🪶'},
                {'seq': 2, 'type': 'thinking', 'text': '公开思考'},
                {
                  'seq': 3,
                  'type': 'tool_call',
                  'name': 'lookup',
                  'arguments': 'secret-data',
                },
                {
                  'seq': 4,
                  'type': 'permission',
                  'name': 'secret-data',
                  'text': 'secret-data',
                  'approval_id': 'secret-data',
                },
                {'seq': 5, 'type': 'update', 'text': 'secret-data'},
              ]
            : [
                {'seq': 5, 'type': 'text', 'text': '重复的内容'},
                {
                  'seq': 6,
                  'type': 'permission_resolved',
                  'name': 'secret-data',
                  'text': 'secret-data',
                },
                {
                  'seq': 7,
                  'type': 'tool_result',
                  'name': 'lookup',
                  'failed': true,
                  'text': 'secret-data',
                },
                {
                  'seq': 8,
                  'type': 'done',
                  'text': '准确的最终正文',
                  'native_session': 'secret-data',
                },
              ];
        for (final row in events) {
          final bytes = utf8.encode('${jsonEncode(row)}\n');
          res.add(bytes.sublist(0, bytes.length - 2));
          await res.flush();
          res.add(bytes.sublist(bytes.length - 2));
        }
        if (afters.length == 1) res.write('{"seq":6,"type":"te');
        await res.close();
      });
      final read = OxRemoteWatchReader(
        service,
        config,
        code,
        retryDelay: const Duration(milliseconds: 5),
      );
      addTearDown(read.dispose);
      read.start();
      await waitFor(() => read.finished);
      expect(afters, [0, 5]);
      expect(read.lastSeen, 8);
      expect(read.answer, '准确的最终正文');
      expect(read.thinking, '公开思考');
      expect(read.activities, [
        '调用 · lookup',
        '已向源设备请求审批',
        '审批已结束',
        '失败 · lookup',
      ]);
      expect(read.status, '回复已结束');
    }, _LocalHttp()),
  );

  test(
    '完整性、失效、鉴权和旧 Host 各自提示，error 不展示诊断；取消不会请求源轮停止',
    () => HttpOverrides.runWithHttpOverrides(() async {
      var status = 200;
      Object body = {'seq': 1, 'type': 'error', 'text': 'private diagnostic'};
      final paths = <String>[];
      host.listen((req) async {
        paths.add('${req.method} ${req.uri.path}');
        await req.drain<void>();
        final res = req.response;
        res.statusCode = status;
        res.headers.contentType = status == 200
            ? ContentType('application', 'x-ndjson')
            : ContentType.json;
        if (body == 'hold') {
          res.write('\n');
          await res.flush();
          for (var i = 0; i < 24; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 12));
            try {
              res.write('\n');
              await res.flush();
            } on Object {
              break;
            }
          }
        } else {
          res.add(utf8.encode('${jsonEncode(body)}\n'));
        }
        try {
          await res.close();
        } on IOException {
          // 观察者可在服务端写入下一次心跳前关闭连接。
        }
      });
      Future<String> terminal(int next, Object object) async {
        status = next;
        body = object;
        final read = OxRemoteWatchReader(service, config, code);
        try {
          read.start();
          await waitFor(() => read.finished);
          expect(read.answer, isEmpty);
          return read.status;
        } finally {
          read.dispose();
        }
      }

      expect(await terminal(200, body), '源端回复失败');
      expect(
        await terminal(200, {'seq': 2, 'type': 'done', 'text': '不完整'}),
        contains('连续序号'),
      );
      expect(await terminal(401, {}), contains('凭据'));
      expect(
        await terminal(404, {'code': 'watch_unavailable'}),
        contains('观看码不存在或已失效'),
      );
      expect(await terminal(404, {'error': 'not found'}), contains('更新主机'));
      expect(await terminal(410, {}), contains('已失效'));
      expect(await terminal(409, {}), contains('早期记录'));
      expect(await terminal(501, {}), contains('不支持'));
      status = 200;
      body = 'hold';
      final read = OxRemoteWatchReader(
        service,
        config,
        code,
        retryDelay: const Duration(milliseconds: 5),
      );
      read.start();
      await waitFor(() => read.status == '正在观看');
      final count = paths.length;
      read.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(paths, hasLength(count));
      expect(paths.toSet(), {'POST /v1/watch'});
    }, _LocalHttp()),
  );
}
