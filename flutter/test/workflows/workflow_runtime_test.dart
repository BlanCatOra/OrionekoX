import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

Future<void> waitFor(bool Function() condition) async {
  final clock = Stopwatch()..start();
  while (!condition()) {
    if (clock.elapsed > const Duration(seconds: 8)) fail('等待实际运行状态超时');
    await Future<void>.delayed(const Duration(milliseconds: 8));
  }
}

Future<void> response(
  HttpRequest request,
  Map<String, Object?> delta, {
  String finish = 'stop',
}) async {
  request.response.headers.contentType = ContentType(
    'text',
    'event-stream',
    charset: 'utf-8',
  );
  request.response.write(
    'data: ${jsonEncode({
      'choices': [
        {'delta': delta, 'finish_reason': finish},
      ],
    })}\n\ndata: [DONE]\n\n',
  );
  await request.response.close();
}

void main() {
  late Directory dir;
  late HttpServer server;
  late OxAppProviders app;
  late OxChatRuntimeController chat;
  late OxWorkflowStore store;
  late OxWorkflowRuntime runtime;
  late String owner;
  final requests = <Map<String, dynamic>>[];
  late Future<void> Function(HttpRequest, int) answer;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wf_local_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests.clear();
    server.listen((r) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(r).join()) as Map<String, dynamic>,
      );
      await answer(r, requests.length);
    });
    final persistence = OxPersistenceService(
      filePath: '${dir.path}/state.json',
    );
    app = OxAppProviders(persistence: persistence)..ensureBuiltinTools();
    app.upsertProvider(
      OxProviderConfig(
        id: 'catalog',
        name: '书目',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['local'],
        selectedModel: 'local',
      ),
    );
    final lib = OxPromptProfiles.fromJson({
      'enabled': true,
      'profiles': [
        for (final source in ['chat', 'workflow', 'tool'])
          {
            'id': source,
            'name': source,
            'blocks': [
              {'key': 'persona', 'content': '书目来源-$source'},
            ],
          },
      ],
      'rules': [
        for (final s in ['chat', 'workflow', 'tool'])
          {'profile_id': s, 'source': s},
      ],
    });
    app.upsertAgent(
      OxAgentSummary(
        id: 'desk',
        name: '编目员',
        providerId: 'catalog',
        model: 'local',
        promptProfiles: lib,
      ),
    );
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false)
      ..createSession('编目', agentId: 'desk');
    owner = chat.activeSessionId;
    store = OxWorkflowStore.open(persistence.filePath);
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
  });
  tearDown(() async {
    runtime.dispose();
    chat.dispose();
    app.dispose();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });
  OxWorkflowRule rule([String name = '索引']) => runtime.save(
    name: name,
    agent: 'desk',
    session: owner,
    prompt: '核对本地样书。',
    trigger: OxWorkflowTrigger.manual,
  );
  String instructions(int index) => (requests[index]['messages'] as List)
      .where((m) => m['role'] == 'system')
      .map((m) => m['content'])
      .join();

  test('运行归入原会话，保留两边草稿、历史来源和长结果', () async {
    final body = List.filled(350, '索引条目。\n').join();
    answer = (r, _) => response(r, {'content': body});
    final r = rule();
    chat.saveDraft('原会话草稿');
    chat.createSession('另一本', agentId: 'ox');
    final viewer = chat.activeSessionId;
    chat.saveDraft('正在输入');
    final job = runtime.start(r.id);
    expect(runtime.start(r.id).id, job.id);
    await waitFor(
      () => store.run(job.id)?.status == OxWorkflowStatus.succeeded,
    );
    expect(requests, hasLength(1));
    expect(instructions(0), contains('书目来源-workflow'));
    expect(instructions(0), isNot(contains('书目来源-chat')));
    expect(chat.activeSessionId, viewer);
    expect(chat.currentDraft, '正在输入');
    expect(chat.messages, isEmpty);
    expect(store.run(job.id)!.result, body);
    chat.switchSession(owner);
    expect(chat.currentDraft, '原会话草稿');
    final q = chat.messages.first;
    expect(q.inputSource, OxChatInputSource.workflow);
    expect(OxChatMessage.fromJson(q.toJson()).inputSource, q.inputSource);
    expect(chat.messages.last.turnId, job.questionId);
    expect(chat.messages.last.id, job.replyId);
    expect(await chat.regenerateMessage(job.replyId), isTrue);
    expect(instructions(1), contains('书目来源-workflow'));
    expect(store.history(r.id), hasLength(1));
  });

  test('等待中的普通聊天保留所有权，取消一轮隔离迟到数据', () async {
    final gates = [Completer<void>(), Completer<void>()];
    answer = (r, i) async {
      if (i <= 2) await gates[i - 1].future;
      await response(r, {'content': '回执 $i'});
    };
    final user = chat.sendMessageWithActiveConfig('手工编辑');
    await waitFor(() => requests.length == 1);
    final a = runtime.start(rule('第一份').id);
    final b = runtime.start(rule('第二份').id);
    final c = runtime.start(rule('第三份').id);
    runtime.cancel(c.id);
    expect(store.run(c.id)!.status, OxWorkflowStatus.cancelled);
    expect(chat.activeOperationToken, isNotNull);
    gates.first.complete();
    await user;
    await waitFor(() => requests.length == 2);
    runtime.cancel(a.id);
    await waitFor(() => store.run(b.id)!.status == OxWorkflowStatus.succeeded);
    gates.last.complete();
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(requests, hasLength(3));
    expect(store.run(a.id)!.status, OxWorkflowStatus.cancelled);
    expect(store.run(b.id)!.result, '回执 3');
    expect(
      chat.messages.where((r) => r.id == a.replyId).single.deliveryState,
      'interrupted',
    );
    expect(chat.messages.where((r) => r.id == c.questionId), isEmpty);
  });

  test('传输中导入其他资料，新会话草稿和附件可用，原请求按原归属结束', () async {
    final gate = Completer<void>();
    answer = (r, _) async {
      await gate.future;
      await response(r, {'content': '目的端回执'});
    };
    final sourceDisk = OxPersistenceService(filePath: '${dir.path}/source/state.json');
    sourceDisk.saveSync({
      'agents': [{'id': 'book', 'name': '读书'}],
      'chatSessions': [{'id': 'notes', 'agentId': 'book', 'title': '阅读笔记'}],
      'chatDrafts': {'notes': '迁移过来的段落'},
      'chatPendingAttachments': {
        'notes': [{'id': 'p1', 'name': '书目.txt', 'kind': 'file', 'sizeLabel': '28 B'}],
      },
    });
    final source = OxAppProviders(persistence: sourceDisk)..restoreFromDisk();
    final db = OxWorkflowStore.open(sourceDisk.filePath);
    addTearDown(() { db.close(); source.dispose(); });
    db.save(name: '整理书目', agent: 'book', session: 'notes',
      prompt: '整理书目', trigger: OxWorkflowTrigger.manual);
    final archive = await source.backupService.exportDocument(OxBackupScope.all);
    final active = chat.sendMessageWithActiveConfig('等待中的问题');
    await waitFor(() => requests.length == 1);
    final token = chat.activeOperationToken;
    await app.importBackupJson(archive.json);
    expect(chat.activeOperationToken, token);
    expect(chat.activeSessionId, owner);
    gate.complete();
    expect(await active, isTrue);
    expect(requests, hasLength(1));
    expect(chat.messages.last.text, '目的端回执');
    chat.switchSession('notes');
    expect(chat.currentDraft, '迁移过来的段落');
    expect(chat.pendingAttachments.single.name, '书目.txt');
    expect(chat.messages, isEmpty);
    chat.flushDraftNow();
    expect(app.persistence!.loadSync()['chatPendingAttachments']['notes'], hasLength(1));
  });

  test('要求审批的工具只在所属会话获准执行，并按 tool 来源续轮', () async {
    var calls = 0;
    app.toolRegistry.upsert(
      const OxToolSpec(
        name: 'memory_search',
        description: '查阅索引',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    app.toolExecutor.registerHandler('memory_search', (args) async {
      calls++;
      return '核准的书目';
    });
    answer = (r, i) => i == 1
        ? response(r, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'read',
                'type': 'function',
                'function': {'name': 'memory_search', 'arguments': '{}'},
              },
            ],
          }, finish: 'tool_calls')
        : response(r, {'content': '已编目'});
    final run = runtime.start(rule().id);
    await waitFor(() => store.run(run.id)!.status == OxWorkflowStatus.approval);
    expect(calls, 0);
    chat.createSession('其他会话', agentId: 'desk');
    chat.resolveApproval(run.replyId, OxApprovalStatus.approved);
    expect(calls, 0);
    chat.switchSession(owner);
    chat.resolveApproval(run.replyId, OxApprovalStatus.approved);
    await waitFor(
      () => store.run(run.id)!.status == OxWorkflowStatus.succeeded,
    );
    expect(calls, 1);
    expect(instructions(0), contains('书目来源-workflow'));
    expect(instructions(1), contains('书目来源-tool'));
    expect(store.run(run.id)!.result, '已编目');
  });

  test('进程恢复只核对原会话终态，已有请求不再发送', () async {
    answer = (r, _) => response(r, {'content': '完整的校对结果'});
    final sent = store.enqueue(rule('已发出').id);
    store.claim(sent.id);
    await chat.sendWorkflowMessage(sent.prompt!, (
      agent: sent.agent,
      session: owner,
      turn: sent.questionId,
      message: sent.replyId,
    ));
    final lost = store.enqueue(rule('缺回执').id);
    store.claim(lost.id);
    runtime.dispose();
    chat.dispose();
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    store = OxWorkflowStore.open(app.persistence!.filePath);
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(requests, hasLength(1));
    expect(store.run(sent.id)!.status, OxWorkflowStatus.succeeded);
    expect(store.run(sent.id)!.result, '完整的校对结果');
    expect(store.run(lost.id)!.status, OxWorkflowStatus.interrupted);
    expect(store.run(lost.id)!.result, isNull);
  });
  test('另一个运行器打开相同数据库，不会把仍在进行的请求认定为进程中断', () async {
    final gate = Completer<void>();
    answer = (request, i) async {
      await gate.future;
      await response(request, {'content': '正常收尾'});
    };
    final a = runtime.start(rule().id);
    await waitFor(() => requests.length == 1);
    final monitor = OxWorkflowRuntime(
      OxWorkflowStore.open(app.persistence!.filePath),
      chat,
    );
    try {
      await monitor.initialize();
      expect(monitor.store.run(a.id)!.status, OxWorkflowStatus.running);
      expect(monitor.start(a.rule).id, a.id);
      gate.complete();
      await waitFor(
        () => monitor.store.run(a.id)!.status == OxWorkflowStatus.succeeded,
      );
      expect(requests, hasLength(1));
    } finally {
      monitor.dispose();
    }
  });

  test('用户取消审批后，旧消息上的按钮无法执行该工具', () async {
    var calls = 0;
    app.toolRegistry.upsert(
      const OxToolSpec(
        name: 'memory_search',
        description: '确认目录',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    app.toolExecutor.registerHandler('memory_search', (args) async {
      calls++;
      return '目录';
    });
    answer = (r, i) => response(r, {
      'tool_calls': [
        {
          'index': 0,
          'id': 'c1',
          'type': 'function',
          'function': {'name': 'memory_search', 'arguments': '{}'},
        },
      ],
    }, finish: 'tool_calls');
    final a = runtime.start(rule().id);
    await waitFor(() => store.run(a.id)!.status == OxWorkflowStatus.approval);
    runtime.cancel(a.id);
    chat.resolveApproval(a.replyId, OxApprovalStatus.approved);
    expect(chat.messages.last.approvalStatus, OxApprovalStatus.timeout);
    expect(store.run(a.id)!.status, OxWorkflowStatus.cancelled);
    expect(calls, 0);
    expect(requests, hasLength(1));
  });
  test('已授权的 stdio 在普通聊天按需启动，手动工作流只使用本地工具', () async {
    final marker = File('${dir.path}/calendar-events.jsonl');
    final file = File('test/fixtures/mcp/calendar_server.py').absolute;
    expect(await app.saveMcpServer(OxMcpServerConfig(
      id: 'calendar',
      name: '日历',
      command: 'python3',
      arguments: [file.path, 'modern', marker.path],
      agentIds: {'desk'},
    ), approveLaunch: true), isTrue);
    answer = (r, i) => response(r, {'content': '整理完成'});
    final task = runtime.start(rule().id);
    await waitFor(() => store.run(task.id)!.status == OxWorkflowStatus.succeeded);
    expect(marker.existsSync(), isFalse);
    expect((requests.single['tools'] as List).every(
      (t) => !(t['function']['name'] as String).startsWith('mcp_'),
    ), isTrue);
    expect(await chat.sendMessageWithActiveConfig('明天是星期几'), isTrue);
    expect(marker.readAsStringSync(), contains('tools/list'));
    expect((requests.last['tools'] as List).any(
      (t) => (t['function']['name'] as String).startsWith('mcp_weekday_'),
    ), isTrue);
  });

  test('工作流执行层拒绝模型返回的未声明工具，允许的正常聊天配置仍保留', () async {
    var executions = 0;
    app.toolExecutor.registerHandler('shell_exec', (args) async {
      executions++;
      return '越权';
    });
    answer = (r, i) => i == 1
        ? response(r, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'blocked',
                'type': 'function',
                'function': {'name': 'shell_exec', 'arguments': '{}'},
              },
            ],
          }, finish: 'tool_calls')
        : response(r, {'content': '已跳过这项操作。'});
    final run = runtime.start(rule().id);
    await waitFor(
      () => store.run(run.id)!.status == OxWorkflowStatus.succeeded,
    );
    expect(executions, 0);
    final tools = (requests.first['tools'] as List)
        .map((m) => m['function']['name'])
        .toSet();
    expect(tools, {'memory_search', 'memory_add'});
    expect(
      (requests.last['messages'] as List)
          .where((m) => m['role'] == 'tool')
          .single['content'],
      contains('不在工作流允许'),
    );
    expect(app.toolRegistry.byName('shell_exec')!.enabled, isTrue);
  });

  test('无法限定本轮工具权限的 Harness 在发送前返回原因，不自动切换 Agent 或 Provider', () async {
    app.upsertAgent(
      app
          .activeAgentById('desk')!
          .copyWith(
            harness: 'codex',
            harnessEndpoint: 'http://127.0.0.1:${server.port}',
          ),
    );
    final run = runtime.start(rule().id);
    await waitFor(() => store.run(run.id)!.status == OxWorkflowStatus.failed);
    expect(store.run(run.id)!.detail, contains('Harness'));
    expect(requests, isEmpty);
    expect(chat.messages, isEmpty);
    expect(app.activeAgentById('desk')!.harness, 'codex');
  });
}
