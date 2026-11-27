import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _LocalHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late SyntheticKeyedVault vault;
  final fixture = File('test/fixtures/mcp/calendar_server.py').absolute.path;
  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-mcp-client-');
    vault = SyntheticKeyedVault();
  });
  tearDown(() => root.deleteSync(recursive: true));
  Future<OxAppProviders> open() async {
    final persistence = await OxPersistenceService.create(
      overrideFilePath: '${root.path}/state.json',
      vaultClient: vault,
    );
    final p = OxAppProviders(persistence: persistence);
    await p.restoreFromDiskAsync();
    return p;
  }

  OxMcpServerConfig server(String owner, String id) => OxMcpServerConfig(
    id: id,
    name: '$id 日历',
    command: 'python3',
    arguments: [
      fixture,
      'modern',
      '${root.path}/$id.jsonl',
      '${root.path}/$id.catalog',
    ],
    env: {'CALENDAR_NAME': id},
    agentIds: {owner},
  );
  List<Map> events(String id) {
    final log = File('${root.path}/$id.jsonl');
    return log.existsSync()
        ? log.readAsLinesSync().map((s) => jsonDecode(s) as Map).toList()
        : [];
  }

  void agent(OxAppProviders p, String id) => p.upsertAgent(
    OxAgentSummary(id: id, name: id, providerId: 'local', model: 'calendar'),
  );

  test(
    '冷启动首轮经本机 stdio 取得 Schema，确认一次后把真实结果交回 Provider；两位 Agent 各用自己的同名工具',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => http.close(force: true));
      final captured = <Map>[];
      String? nextTool;
      final replies = StreamController<void>.broadcast();
      addTearDown(replies.close);
      http.listen((req) async {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        captured.add(body);
        final history = body['messages'] as List;
        final last = history.last;
        final functions = ((body['tools'] ?? []) as List)
            .map((r) => r['function'] as Map)
            .where((f) => f['name'].toString().startsWith('mcp_weekday'))
            .toList();
        final Map delta = last['role'] != 'tool' && functions.isNotEmpty
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'date-${captured.length}',
                    'type': 'function',
                    'function': {
                      'name': nextTool ?? functions.single['name'],
                      'arguments': '{"date":"2024-01-05"}',
                    },
                  },
                ],
              }
            : {'content': '星期五'};
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        req.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await req.response.close();
        if (last['role'] == 'tool') replies.add(null);
      });
      final setup = await open();
      setup.upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '日历',
          endpoint: 'http://127.0.0.1:${http.port}/v1',
          models: const ['calendar'],
          selectedModel: 'calendar',
        ),
      );
      for (final id in ['A', 'B', 'C']) {
        agent(setup, id);
      }
      for (final id in ['A', 'B']) {
        expect(
          await setup.saveMcpServer(server(id, id), approveLaunch: true),
          isTrue,
        );
      }
      expect(await setup.saveMcpServer(server('C', 'legacy')), isTrue);
      await setup.flushPersistence(throwOnError: true);
      setup.dispose();
      expect(events('A'), isEmpty);
      final app = await open();
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: 'A');
      addTearDown(() {
        chat.dispose();
        app.dispose();
      });
      expect(await chat.sendMessageWithActiveConfig('请查星期'), isTrue);
      final reply = chat.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      final restored = OxChatMessage.fromJson(jsonDecode(jsonEncode(reply.toJson())));
      expect(restored.approvalStatus, OxApprovalStatus.timeout);
      expect(restored.toolChain.single.resolvedOutcome, OxToolCallOutcome.timeout);
      expect(restored.toolChain.single.mcpLabel, reply.toolChain.single.mcpLabel);
      expect(reply.toolChain.single.mcpLabel, 'A 日历 · weekday');
      final initial = ((captured.single['tools'] as List).map(
        (v) => v['function'] as Map,
      )).singleWhere((v) => v['name'].toString().startsWith('mcp_weekday'));
      expect(
        initial['parameters']['properties']['date']['description'],
        'ISO calendar date',
      );
      expect(events('A').where((e) => e['method'] == 'tools/call'), isEmpty);
      expect(events('B'), isEmpty);
      expect(events('legacy'), isEmpty);
      File('${root.path}/A.catalog').writeAsStringSync(
        '{"schema":"reverse_keys"}',
      );
      expect(await app.mcpChatTools.connect('A', retry: true), isTrue);
      final refreshed = app
          .toolsForAgent(app.activeAgentById('A')!)
          .singleWhere((tool) => tool.remoteName == 'weekday');
      expect(
        jsonEncode(refreshed.inputSchema),
        isNot(jsonEncode(initial['parameters'])),
      );
      final resultArrived = replies.stream.first;
      chat.resolveApproval(reply.id, OxApprovalStatus.approved);
      chat.resolveApproval(reply.id, OxApprovalStatus.approved);
      await resultArrived.timeout(const Duration(seconds: 5));
      expect(refreshed.name, initial['name']);
      final finished = Completer<void>();
      void check() {
        if (chat.messages.last.text == '星期五' && !finished.isCompleted) {
          finished.complete();
        }
      }

      chat.addListener(check);
      check();
      await finished.future.timeout(const Duration(seconds: 5));
      chat.removeListener(check);
      expect(captured, hasLength(2));
      final result = (captured.last['messages'] as List).singleWhere(
        (v) => v['role'] == 'tool',
      );
      expect(result['tool_call_id'], 'date-1');
      final payload = jsonDecode(result['content']);
      expect(payload['structuredContent']['weekday'], 5);
      expect(payload['content'][0]['text'], 'A 星期5');
      final calls = events('A').where((e) => e['method'] == 'tools/call');
      expect(calls.single['params']['arguments'], {'date': '2024-01-05'});
      expect(chat.messages.last.text, '星期五');
      expect(OxToolCallTrace.fromJson(reply.toolChain.single.toJson()).mcpLabel, 'A 日历 · weekday');
      await app.prepareMcpTools('B');
      final b = app
          .toolsForAgent(app.activeAgentById('B')!)
          .where((t) => t.remoteName == 'weekday')
          .single;
      expect(b.name, isNot(initial['name']));
      nextTool = b.name;
      expect(await chat.sendMessageWithActiveConfig('再查一次'), isTrue);
      final otherTool = chat.messages.last.toolChain.single;
      expect(otherTool.toolName, b.name);
      expect(otherTool.mcpLabel, isEmpty);
      expect(otherTool.resolvedOutcome, OxToolCallOutcome.rejected);
      final denied = await app.toolExecutor.execute(
        callId: 'other',
        toolName: b.name,
        confirmed: true,
        context: (agentId: 'A', sessionId: 'chat'),
      );
      expect(denied.denied, isTrue);
      final old = app.mcpServers.singleWhere((v) => v.id == 'B');
      expect(
        await app.saveMcpServer(old.copyWith(enabled: false), expected: old),
        isTrue,
      );
      expect(app.mcpChatTools.catalog('B'), isNull);
      expect(
        (await app.toolExecutor.execute(
          callId: 'old',
          toolName: b.name,
          confirmed: true,
          context: (agentId: 'B', sessionId: 'chat'),
        )).ok,
        isFalse,
      );
      expect(events('B').where((e) => e['method'] == 'tools/call'), isEmpty);
    }, _LocalHttp()),
  );

  test('导入命令没有运行授权，更换程序会清空该服务器旧环境，其他服务器原有凭据和批准保留', () async {
    final p = await open();
    addTearDown(p.dispose);
    agent(p, 'A');
    final a = server('A', 'A'), b = server('A', 'B');
    for (final c in [a, b]) {
      expect(await p.saveMcpServer(c, approveLaunch: true), isTrue);
    }
    final export = p.backupService.exportSnapshot(OxBackupScope.all);
    expect(jsonEncode(export), isNot(contains('launchGrant')));
    final other = p.mcpServers.singleWhere((v) => v.id == 'B');
    final raw = {
      'format': 'orionekox.backup',
      'version': 1,
      'data': {
        'mcpServers': [
          a
              .copyWith(command: 'different-program', launchGrant: 'foreign')
              .toJson(),
        ],
      },
    };
    await p.importBackupJson(jsonEncode(raw));
    final changed = p.mcpServers.singleWhere((v) => v.id == 'A');
    expect(changed.approved, isFalse);
    expect(changed.env, isEmpty);
    expect(
      p.mcpServers.singleWhere((v) => v.id == 'B').launchGrant,
      other.launchGrant,
    );
    expect(p.mcpServers.singleWhere((v) => v.id == 'B').env, {
      'CALENDAR_NAME': 'B',
    });
    expect(await p.mcpChatTools.connect('A'), isFalse);
    expect(events('A'), isEmpty);
    expect(
      await p.saveMcpServer(a, expected: other, approveLaunch: true),
      isFalse,
    );
    vault.failWrap = true;
    final edited = changed.copyWith(env: {'CALENDAR_NAME': 'fresh'});
    expect(
      await p.saveMcpServer(edited, expected: changed, approveLaunch: true),
      isFalse,
    );
    expect(p.mcpServers.singleWhere((v) => v.id == 'A').approved, isFalse);
    vault.failWrap = false;
    expect(
      await p.saveMcpServer(edited, expected: changed, approveLaunch: true),
      isTrue,
    );
    final cfg = p.mcpServers.singleWhere((v) => v.id == 'A');
    expect(
      await p.saveMcpServer(cfg.copyWith(command: 'revised'), expected: cfg),
      isTrue,
    );
    expect(p.mcpServers.singleWhere((v) => v.id == 'A').approved, isFalse);
  });

  test('服务器重启不接旧批准，停用工具和 Agent 选择按稳定来源保留', () async {
    final p = await open();
    addTearDown(p.dispose);
    agent(p, 'A');
    expect(
      await p.saveMcpServer(server('A', 'A'), approveLaunch: true),
      isTrue,
    );
    await p.prepareMcpTools('A');
    final active = p.activeAgentById('A')!;
    final old = p
        .toolsForAgent(active)
        .singleWhere((v) => v.remoteName == 'weekday');
    p.toolRegistry.setPolicy(old.name, OxToolPolicy.deny);
    await p.mcpChatTools.catalog('A')!.process.stop();
    expect(await p.mcpChatTools.connect('A', retry: true), isTrue);
    final next = p
        .registeredForAgent('A')
        .singleWhere((v) => v.remoteName == 'weekday');
    expect(next.name, isNot(old.name));
    expect(next.agentPreferenceKey, old.agentPreferenceKey);
    expect(next.policy, OxToolPolicy.deny);
    expect(
      p.toolsForAgent(active).any((v) => v.remoteName == 'weekday'),
      isFalse,
    );
    expect(
      (await p.toolExecutor.execute(
        callId: 'old',
        toolName: old.name,
        confirmed: true,
        context: (agentId: 'A', sessionId: 'chat'),
      )).ok,
      isFalse,
    );
    expect(events('A').where((e) => e['method'] == 'tools/call'), isEmpty);
  });
}
