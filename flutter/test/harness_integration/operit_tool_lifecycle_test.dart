import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_pipeline.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_lifecycle.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _Loopback extends HttpOverrides {}

class _LinuxChatApp extends OxAppProviders {
  _LinuxChatApp({required super.persistence, required this.worker});
  final String worker;

  late final _pipeline = OxOperitPromptPipeline(
    OxOperitPromptGrants(persistence!.filePath),
    OxOperitPromptRunner.forLinuxWorker(
      operitChatTools!.store,
      () => OxOperitLinuxTrial.forExecutable(worker),
    ),
  );

  @override
  OxOperitPromptPipeline get operitPromptPipeline => _pipeline;
}

class _Chat {
  _Chat(this.app, this.runtime, this.store);
  final _LinuxChatApp app;
  final OxChatRuntimeController runtime;
  final OxOperitPackageStore store;
  OxOperitPromptGrants get grants => app.operitPromptPipeline.grants;
  OxOperitPromptRunner get runner => app.operitPromptPipeline.runner;
  final requests = <Map<String, dynamic>>[];
  Map<String, dynamic>? nextTool;
  late OxOperitPackageDraft draft;
  late OxInstalledOperitPackage installed;

  static Future<_Chat> open(
    String worker, {
    String fixtureDirectory = 'lifecycle',
    List<String> fixtureFiles = const [
      'manifest.json',
      'main.js',
      'messages.json',
      'echo.js',
    ],
    String Function(String)? editSource,
  }) async {
    final dir = await Directory.systemTemp.createTemp('ox-tool-lifecycle-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final app = _LinuxChatApp(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      worker: worker,
    )..ensureBuiltinTools();
    final runtime = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    final fixture = _Chat(app, runtime, app.operitChatTools!.store);
    addTearDown(() async {
      runtime.dispose();
      app.dispose();
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    server.listen((request) async {
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      fixture.requests.add(body);
      final tool = fixture.nextTool;
      fixture.nextTool = null;
      final delta = tool == null
          ? {'content': '处理完成'}
          : {
              'tool_calls': [tool],
            };
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final frame = jsonEncode({
        'choices': [
          {
            'delta': delta,
            'finish_reason': tool == null ? 'stop' : 'tool_calls',
          },
        ],
      });
      request.response.write('data: $frame\n\ndata: [DONE]\n\n');
      await request.response.close();
    });
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本地服务',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['tools'],
        selectedModel: 'tools',
      ),
    );
    for (final id in ['a', 'b']) {
      app.upsertAgent(
        OxAgentSummary(
          id: id,
          name: 'Agent $id',
          providerId: 'local',
          model: 'tools',
        ),
      );
    }
    runtime.createSession('工具调用', agentId: 'a');
    app.toolRegistry.setPolicy('desk_note_add', OxToolPolicy.ask);
    final archive = Archive();
    for (final name in fixtureFiles) {
      final source = await File('test/fixtures/operit/$fixtureDirectory/$name')
          .readAsString();
      archive.addFile(
        ArchiveFile.string(
          name,
          name == 'main.js' ? editSource?.call(source) ?? source : source,
        ),
      );
    }
    final bytes = ZipEncoder().encode(archive);
    final file = File('${dir.path}/lifecycle.toolpkg')..writeAsBytesSync(bytes);
    fixture.draft = await fixture.store.prepare(
      OxPickedFile(
        path: file.path,
        name: 'lifecycle.toolpkg',
        sizeBytes: bytes.length,
      ),
    );
    await fixture.store.install(fixture.draft);
    fixture.installed = fixture.store.find(
      fixture.store.keyFor(fixture.draft),
    )!;
    return fixture;
  }

  void grant({bool enabled = true, String agent = 'a'}) => grants.setEnabled(
    agent,
    installed,
    'echo-review',
    enabled: enabled,
    family: OxOperitPromptFamily.toolLifecycle,
  );

  Future<bool> send(String content, {String name = 'desk_note_add'}) {
    nextTool = {
      'index': 0,
      'id': 'sample-call-${requests.length}',
      'type': 'function',
      'function': {
        'name': name,
        'arguments': jsonEncode({'title': '样本便签', 'content': content}),
      },
    };
    return runtime.sendMessageWithActiveConfig('执行样本工具');
  }

  List<String> get notes =>
      app.homeAppsStore.apps.map((app) => app.content).toList();
  OxChatMessage get reply => runtime.messages.last;
  Map<String, dynamic> get modelResult => (requests.last['messages'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((row) => row['role'] == 'tool');
}

Future<void> _until(bool Function() ready) async {
  final timer = Stopwatch()..start();
  while (!ready() && timer.elapsed < const Duration(seconds: 5)) {
    await Future<void>.delayed(const Duration(milliseconds: 8));
  }
  expect(ready(), isTrue);
}

List<OxOperitToolStage> _stages(OxToolCallTrace trace) =>
    trace.operitHooks.map((row) => row.stage).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final arch = Abi.current() == Abi.linuxArm64 ? 'arm64' : 'x64';
  final worker = File(
    Platform.environment['OX_TEST_OPERIT_WORKER'] ??
        'build/linux/$arch/release/bundle/libexec/ox-operit-worker',
  ).absolute;
  final hasWorker = Platform.isLinux && worker.existsSync();
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test(
    '原生工具组合进入真实 API 请求，筛除项不能执行，保留项沿用审批',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(
        worker.path,
        fixtureDirectory: 'tool_prompt',
        fixtureFiles: const ['manifest.json', 'main.js', 'labels.json'],
        editSource: (source) =>
            '''
          $source
          const register = exports.registerToolPkg;
          exports.registerToolPkg = () => {
            register();
            ToolPkg.registerToolPromptComposeHook({id: 'a-error', function() {
              throw new Error('example failure');
            }});
            ToolPkg.registerToolPromptComposeHook({id: 'z-schema', function(e) {
              const tools = e.eventPayload.availableTools;
              return {availableTools: [
                ...tools.map(tool => tool.name !== 'memory_search' ? tool : {
                  ...tool, parametersStructured: tool.parametersStructured.map(
                    param => ({...param, required: true, type: 'integer'}),
                  ),
                }),
                {...tools[0]},
                {name: 'unregistered_fixture', description: '不可用的工具'},
              ]};
            }});
          };
        ''',
      );
      const family = OxOperitPromptFamily.toolCompose;
      final hooks = await f.runner.discover(f.installed);
      expect(hooks, [
        for (final id in ['a-error', 'catalog-display', 'z-schema'])
          (family: family, id: id),
      ]);
      List<Map<String, dynamic>> tools(Map<String, dynamic> request) => [
        for (final declaration in request['tools'] as List)
          declaration['function'] as Map<String, dynamic>,
      ];
      Map<String, dynamic> byName(
        List<Map<String, dynamic>> tools,
        String name,
      ) => tools.singleWhere((tool) => tool['name'] == name);

      await f.runtime.sendMessageWithActiveConfig('读取目录');
      final baseline = tools(f.requests.single);
      expect(baseline.map((tool) => tool['name']), contains('desk_note_add'));
      expect(f.reply.firstOperitPrompt, isNull);
      for (final hook in hooks) {
        f.grants.setEnabled(
          'a',
          f.installed,
          hook.id,
          enabled: true,
          family: family,
        );
      }
      f.app.toolRegistry.setPolicy('desk_list', OxToolPolicy.ask);
      await f.send('未声明的便签');
      expect(f.reply.text, '处理完成');
      expect(
        f.reply.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.denied,
      );
      expect(f.modelResult['tool_call_id'], 'sample-call-1');
      expect(f.modelResult['content'], contains('未列入本轮请求'));
      expect(f.notes, isEmpty);
      final selected = tools(f.requests[1]);
      expect(tools(f.requests[2]), selected);
      expect(selected.first['name'], 'memory_search');
      expect(byName(selected, 'desk_list')['description'], '查看桌面卡片目录。');
      expect(selected.map((tool) => tool['name']), [
        'memory_search',
        for (final tool in baseline)
          if (!const {'memory_search', 'desk_note_add'}.contains(tool['name']))
            tool['name'],
      ]);
      final originalSearch =
          byName(baseline, 'memory_search')['parameters'] as Map;
      final search = byName(selected, 'memory_search')['parameters'] as Map;
      expect(search, {
        ...originalSearch,
        'properties': {
          ...originalSearch['properties'] as Map,
          'query': {
            ...originalSearch['properties']['query'] as Map,
            'description': '用关键词查找当前 Agent 的记录。',
          },
        },
      });
      final receipt = f.reply.firstOperitPrompt!;
      expect(receipt.tools, (
        kept: selected.length - 2,
        rewritten: 2,
        removed: 1,
        reordered: true,
        failed: 1,
      ));
      expect(
        OxOperitPromptReceipt.read(receipt.toJson())?.tools,
        receipt.tools,
      );
      expect(jsonEncode(receipt.toJson()), isNot(contains('查看桌面卡片目录')));
      expect(
        f.runtime.messages.where((message) => message.isUser).last.text,
        '执行样本工具',
      );

      await f.send('核对审批', name: 'desk_list');
      final approval = f.reply;
      expect(approval.approvalStatus, OxApprovalStatus.pending);
      f.runtime.resolveApproval(approval.id, OxApprovalStatus.approved);
      await _until(() => approval.text == '处理完成');
      expect(
        approval.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.success,
      );
      expect(f.modelResult['tool_call_id'], 'sample-call-3');

      f.runtime.createSession('独立会话', agentId: 'b');
      await f.runtime.sendMessageWithActiveConfig('读取相同目录');
      expect(tools(f.requests.last), baseline);
      expect(f.reply.firstOperitPrompt, isNull);

      await f.store.remove(f.installed);
      await f.store.install(f.draft);
      f.runtime.createSession('新安装', agentId: 'a');
      await f.runtime.sendMessageWithActiveConfig('读取相同目录');
      expect(tools(f.requests.last), baseline);
      expect(f.reply.firstOperitPrompt, isNull);
    }, _Loopback()),
    skip: !hasWorker,
  );

  test(
    '真实 QuickJS 拦截只执行一次，审批保留原参数和模型调用 ID',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(
        worker.path,
        editSource: (source) => source.replaceFirst(
          "return {action: 'allow'};",
          "return {action: 'allow', parameters: {content: 'rewrite'}};",
        ),
      );
      expect(await f.runner.discover(f.installed), isEmpty);
      expect(await f.runner.discover(f.installed, prompt: false), [
        (family: OxOperitPromptFamily.toolLifecycle, id: 'echo-review'),
      ]);
      f.grant();
      expect(await f.send('原样保留'), isTrue);
      final reply = f.reply;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(f.notes, isNot(contains('原样保留')));
      expect(f.requests, hasLength(1));
      expect(
        reply.toolChain.single.operitHooks
            .singleWhere((row) => row.stage == OxOperitToolStage.intercept)
            .state,
        OxOperitToolHookState.allowed,
      );
      f.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      await _until(
        () =>
            reply.text == '处理完成' &&
            _stages(reply.toolChain.single)
                .contains(OxOperitToolStage.finished),
      );
      expect(f.notes, contains('原样保留'));
      expect(f.notes, isNot(contains('rewrite')));
      expect(f.modelResult['tool_call_id'], 'sample-call-0');
      expect(f.modelResult['content'], contains('样本便签'));
      final current = reply.toolChain.single;
      final stages = [
        OxOperitToolStage.requested,
        OxOperitToolStage.intercept,
        OxOperitToolStage.permission,
        OxOperitToolStage.started,
        OxOperitToolStage.result,
        OxOperitToolStage.finished,
      ];
      expect(_stages(current), stages);
      expect(
        current.operitHooks.where(
          (row) => row.state == OxOperitToolHookState.failed,
        ),
        isEmpty,
      );
      expect(_stages(OxToolCallTrace.fromJson(current.toJson())), stages);
      expect(
        OxToolCallTrace.fromJson(
          current.toJson(),
          allowLocalSources: false,
        ).operitHooks,
        isEmpty,
      );
    }, _Loopback()),
    skip: !hasWorker,
  );

  test(
    '拦截阻止时返回原调用 ID；其余 Agent 仍由原有审批判定',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker.path);
      f.grant();
      await f.send('block-demo');
      final blocked = f.reply;
      await _until(
        () =>
            _stages(blocked.toolChain.single)
                .contains(OxOperitToolStage.finished),
      );
      expect(blocked.approvalStatus, isNull);
      expect(
        blocked.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.denied,
      );
      expect(_stages(blocked.toolChain.single), [
        OxOperitToolStage.requested,
        OxOperitToolStage.intercept,
        OxOperitToolStage.result,
        OxOperitToolStage.finished,
      ]);
      expect(f.modelResult['tool_call_id'], 'sample-call-0');
      expect(f.modelResult['content'], '示例回调阻止了 block-demo。');
      expect(f.notes, isNot(contains('block-demo')));
      f.runtime.createSession('独立会话', agentId: 'b');
      await f.send('block-demo');
      final other = f.reply;
      expect(other.approvalStatus, OxApprovalStatus.pending);
      f.runtime.resolveApproval(other.id, OxApprovalStatus.approved);
      await _until(() => other.text == '处理完成');
      expect(f.notes, contains('block-demo'));
      expect(other.toolChain.single.operitHooks, isEmpty);
    }, _Loopback()),
    skip: !hasWorker,
  );

  test(
    '人工拒绝发出权限和终态；等待审批时撤销授权会阻止续跑',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker.path);
      f.grant();
      await f.send('人工拒绝');
      final rejected = f.reply;
      f.runtime.resolveApproval(rejected.id, OxApprovalStatus.rejected);
      await _until(
        () =>
            rejected.text == '处理完成' &&
            _stages(rejected.toolChain.single)
                .contains(OxOperitToolStage.finished),
      );
      expect(_stages(rejected.toolChain.single), [
        OxOperitToolStage.requested,
        OxOperitToolStage.intercept,
        OxOperitToolStage.permission,
        OxOperitToolStage.result,
        OxOperitToolStage.finished,
      ]);
      expect(f.notes, isNot(contains('人工拒绝')));
      await f.send('授权撤销');
      final revoked = f.reply;
      expect(revoked.approvalStatus, OxApprovalStatus.pending);
      f.grant(enabled: false);
      f.grant();
      f.runtime.resolveApproval(revoked.id, OxApprovalStatus.approved);
      await _until(() => revoked.text == '处理完成');
      expect(
        revoked.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.denied,
      );
      expect(revoked.toolChain.single.outputSummary, contains('授权已更改'));
      expect(f.notes, isNot(contains('授权撤销')));
      expect(
        _stages(revoked.toolChain.single),
        isNot(contains(OxOperitToolStage.started)),
      );
    }, _Loopback()),
    skip: !hasWorker,
  );

  test(
    '重装相同归档后，旧授权和等待审批的调用均已失效',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker.path);
      f.grant();
      await f.send('重装期间');
      final reply = f.reply;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      await f.store.remove(f.installed);
      await f.store.install(f.draft);
      final next = f.store.find(f.installed.key)!;
      expect(next.sourceDigest, f.installed.sourceDigest);
      expect(next.installation, isNot(f.installed.installation));
      expect(f.grants.forAgent('a', prompt: false), isEmpty);
      f.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      await _until(() => reply.text == '处理完成');
      expect(reply.toolChain.single.resolvedOutcome, OxToolCallOutcome.denied);
      expect(f.notes, isNot(contains('重装期间')));
    }, _Loopback()),
    skip: !hasWorker,
  );

  test(
    '停止进行中的拦截后，工具未审批、未执行且原回复保留取消状态',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(
        worker.path,
        editSource: (source) => source.replaceFirst(
          "return {action: 'allow'};",
          "if (text === '中途停止') { while (true) {} } return {action: 'allow'};",
        ),
      );
      f.grant();
      final sending = f.send('中途停止');
      await _until(() {
        final trace = f.runtime.messages.lastOrNull?.toolChain.firstOrNull;
        return trace != null &&
            _stages(trace).contains(OxOperitToolStage.requested);
      });
      final reply = f.reply;
      expect(reply.approvalStatus, isNull);
      f.runtime.stopStream();
      await sending;
      await _until(
        () =>
            _stages(reply.toolChain.single)
                .contains(OxOperitToolStage.finished),
      );
      expect(reply.deliveryState, 'interrupted');
      expect(
        reply.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.cancelled,
      );
      expect(_stages(reply.toolChain.single), [
        OxOperitToolStage.requested,
        OxOperitToolStage.result,
        OxOperitToolStage.finished,
      ]);
      expect(f.requests, hasLength(1));
      expect(f.notes, isNot(contains('中途停止')));
    }, _Loopback()),
    skip: !hasWorker,
  );

  test(
    '执行器异常和失败拦截按实际阶段收尾',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(
        worker.path,
        editSource: (source) => source.replaceFirst(
          "return {action: 'allow'};",
          "if (text === '失效回调') throw new Error('sample hook error'); return {action: 'allow'};",
        ),
      );
      f.app.toolRegistry.upsert(
        const OxToolSpec(
          name: 'sample_error',
          source: OxToolSource.builtin,
          description: '示例错误',
          policy: OxToolPolicy.auto,
        ),
      );
      f.app.toolExecutor.registerHandler(
        'sample_error',
        (_) async => throw const OxToolExecutionError('操作退出'),
      );
      f.grant();
      await f.send('执行器错误', name: 'sample_error');
      final error = f.reply;
      await _until(
        () =>
            _stages(error.toolChain.single)
                .contains(OxOperitToolStage.finished),
      );
      expect(_stages(error.toolChain.single), [
        OxOperitToolStage.requested,
        OxOperitToolStage.intercept,
        OxOperitToolStage.permission,
        OxOperitToolStage.started,
        OxOperitToolStage.error,
        OxOperitToolStage.finished,
      ]);
      expect(f.modelResult['content'], '操作退出');
      await f.send('失效回调');
      final failed = f.reply;
      await _until(
        () =>
            _stages(failed.toolChain.single)
                .contains(OxOperitToolStage.finished),
      );
      expect(failed.toolChain.single.resolvedOutcome, OxToolCallOutcome.denied);
      expect(
        failed.toolChain.single.operitHooks
            .singleWhere((row) => row.stage == OxOperitToolStage.intercept)
            .state,
        OxOperitToolHookState.failed,
      );
      expect(
        _stages(failed.toolChain.single),
        isNot(contains(OxOperitToolStage.permission)),
      );
      expect(f.notes, isNot(contains('失效回调')));
    }, _Loopback()),
    skip: !hasWorker,
  );
}
