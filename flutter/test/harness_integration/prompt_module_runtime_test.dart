import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/tools/ox_agent_diary_tool.dart';
import 'package:orionekox/core/services/tools/ox_chat_effect_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _DatedProviders extends OxAppProviders {
  _DatedProviders({required super.harnessService});
  String testDate = '2026-11-27';
  @override
  Map<String, String> promptVariablesForAgent(OxAgentSummary agent) =>
      super.promptVariablesForAgent(agent)..['{{current_date}}'] = testDate;
}

class _PromptPersistence extends OxPersistenceService {
  _PromptPersistence({required super.filePath});

  Completer<bool>? pauseNextSave;

  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) async {
    final pause = pauseNextSave;
    pauseNextSave = null;
    if (pause != null && !await pause.future) {
      throw const FileSystemException('测试写盘失败');
    }
    await super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

void main() {
  late HttpServer server;
  late Directory directory;
  late OxHarnessService harness;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  late Map<String, List<Map<String, dynamic>>> requests;
  const module = OxPromptModule(
    id: 'sources',
    title: '资料规范',
    category: '自定义',
    content: '{{assistant_name}} 为 {{user_nickname}} 整理资料。',
  );
  const savedPrompt = '列出每项资料的来源。';
  const moduleText = '资料助手 为 读者 整理资料。';
  const agentModule = OxPromptModule(
    id: 'metadata',
    title: '资料字段',
    category: '自定义',
    content: '记录作者、标题和日期。',
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('prompt_runtime_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    harness = OxHarnessService.withRoot(directory);
    requests = <String, List<Map<String, dynamic>>>{};
    var sessionCount = 0;
    server.listen((request) async {
      final path = request.uri.path;
      final raw = await utf8.decoder.bind(request).join();
      final body = raw.isEmpty ? null : jsonDecode(raw);
      if (body is Map<String, dynamic>) {
        requests.putIfAbsent(path, () => <Map<String, dynamic>>[]).add(body);
      }
      final response = request.response;
      switch (path) {
        case '/v1/health':
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode({
            'ok': true,
            'host_platform': 'windows',
            'harnesses': {
              'codex': {'found': true, 'startup': {'state': 'ready'}},
            },
          }));
        case '/v1/chat/completions':
          response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          response.write('data: {"choices":[{"delta":{"content":"已整理"}}]}\n\n');
          response.write('data: [DONE]\n\n');
        case '/v1/sessions':
          sessionCount += 1;
          final ident = sessionCount.toString().padLeft(16, '0');
          response.statusCode = 201;
          response.headers.contentType = ContentType.json;
          response.write(
            '{"ok":true,"session":{"session_id":"oxs_$ident"}}',
          );
        case _ when RegExp(r'^/v1/sessions/oxs_\d{16}/turns$').hasMatch(path):
          response.headers.contentType = ContentType(
            'application',
            'x-ndjson',
            charset: 'utf-8',
          );
          response.writeln('{"type":"text","text":"已整理"}');
          response.writeln('{"type":"done","text":"已整理"}');
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
    providers = _DatedProviders(harnessService: harness)..ensureBuiltinTools();
    providers.updateUserNickname('读者');
    expect(await providers.savePromptModule(module), isTrue);
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  });

  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  Future<void> sendAndWait(String userText) async {
    final delivered = Completer<void>();
    void observeDelivery() {
      final message = runtime.messages.lastOrNull;
      if (message != null &&
          !message.isUser &&
          message.deliveryState == 'sent' &&
          !delivered.isCompleted) {
        delivered.complete();
      }
    }

    runtime.addListener(observeDelivery);
    try {
      expect(await runtime.sendMessageWithActiveConfig(userText), isTrue);
      await delivered.future.timeout(const Duration(seconds: 5));
    } finally {
      runtime.removeListener(observeDelivery);
    }
  }

  String expectApiSystemMatchesPreview(
    Map<String, dynamic> request,
    String preview,
  ) {
    // 按测试会话的日记分享范围和动效视口状态核对清单。
    const sessionOnly = [OxAgentDiaryTool.readName, OxChatEffectTool.name];
    final oxMdStart = preview.indexOf('# OX.md');
    expect(oxMdStart, greaterThanOrEqualTo(0));
    final messages = (request['messages'] as List).cast<Map<String, dynamic>>();
    final systemMessage = messages.singleWhere(
      (message) => message['role'] == 'system',
    );
    final system = systemMessage['content'] as String;
    final tools = (request['tools'] as List).cast<Map<String, dynamic>>();
    final toolNames = tools.map(
      (tool) => (tool['function'] as Map<String, dynamic>)['name'] as String,
    );

    for (final name in sessionOnly) {
      expect(system, isNot(contains('`$name`')));
      expect(toolNames, isNot(contains(name)));
    }
    expect(system, preview);
    return system;
  }

  test('运行环境模块按实际 Host 匹配并允许更改和停用', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final agent = providers.currentAgent;
    final local = agent.copyWith(harness: 'codex', harnessEndpoint: 'ox-desktop://local');
    final ubuntu = local.copyWith(harnessEndpoint: 'ox-container://local');
    final remote = local.copyWith(
      harnessEndpoint: 'http://127.0.0.1:${server.port}',
      harnessAuthType: 'none',
    );

    expect(providers.composeModularSystemPrompt(local), contains('PowerShell 7'));
    expect(providers.composeModularSystemPrompt(ubuntu), contains('Linux · Shell'));
    expect(providers.composeModularSystemPrompt(ubuntu), isNot(contains('PowerShell 7')));
    expect(providers.composeModularSystemPrompt(remote), isNot(contains('PowerShell 7')));
    expect((await harness.health(providers.resolveHarnessConfig(remote))).ok, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(providers.composeModularSystemPrompt(remote), contains('PowerShell 7'));
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final windows = providers.promptModules.singleWhere(
      (item) => item.environment == OxPromptEnvironment.windows,
    );
    final changed = windows.copyWith(content: '用 pwsh 读取资料。');
    final restored = OxPromptModule.fromJson(changed.toJson());
    expect(restored.environment, OxPromptEnvironment.windows);
    expect(await providers.savePromptModule(restored), isTrue);
    expect(providers.composeModularSystemPrompt(local), contains(restored.content));
    expect(await providers.setPromptModuleEnabled(restored.id, false), isTrue);
    expect(providers.composeModularSystemPrompt(local), isNot(contains(restored.content)));
  });

  test('API 常驻记忆按会话所属 Agent 发送，并在每一轮核对来源与授权', () async {
    providers.upsertProvider(OxProviderConfig(
      id: 'local', name: '本机模型', endpoint: 'http://127.0.0.1:${server.port}/v1',
      models: const ['local-model'], selectedModel: 'local-model',
    ));
    const agent = OxAgentSummary(id: 'archivist', name: '资料助手', providerId: 'local');
    providers.upsertAgent(agent);
    runtime.createSession('摘录', agentId: agent.id);
    await sendAndWait('归档一本书');
    final source = runtime.activeSessionId;
    final turn = runtime.messages.last.id;
    void add(String id, String content, {String owner = 'archivist',
      OxMemoryLayer layer = OxMemoryLayer.l3, String session = '', String message = ''}) {
      providers.memoryStore.upsert(OxMemoryRecord(
        id: id, layer: layer, content: content, agentId: owner,
        sourceSession: session, sourceTurnId: message,
      ));
    }
    add('manual', '纸张选象牙白');
    add('linked', '装订采用线装', session: source, message: turn);
    add('missing', '已移除书签', session: source, message: 'missing');
    add('lower', '稿纸背景图', layer: OxMemoryLayer.l2);
    add('foreign', '另一人的印章', owner: 'ox');
    runtime.createSession('下一本书', agentId: agent.id);
    final chat = runtime.activeSessionId;
    providers.setAgent('ox');
    String system() => (requests['/v1/chat/completions']!.last['messages'] as List)
        .firstWhere((message) => message['role'] == 'system')['content'] as String;
    await sendAndWait('早上好');
    expect(system(), contains('纸张选象牙白'));
    expect(system(), contains('装订采用线装'));
    final firstReply = runtime.messages.last;
    expect(firstReply.firstCoreMemory!.sources.map((s) => s.id), unorderedEquals(['manual', 'linked']));
    expect(runtime.inspectFirstCoreMemory(firstReply)!.map((r) => r.state), everyElement('发送时版本'));
    for (final excluded in ['已移除书签', '稿纸背景图', '另一人的印章']) {
      expect(system(), isNot(contains(excluded)));
    }
    runtime.switchSession(source);
    expect(runtime.inspectFirstCoreMemory(firstReply), isNull);
    runtime.deleteMessage(turn);
    runtime.switchSession(chat);
    await sendAndWait('今天的任务');
    expect(system(), contains('纸张选象牙白'));
    expect(system(), isNot(contains('装订采用线装')));
    expect(runtime.messages.last.firstCoreMemory!.sources.single.id, 'manual');
    expect(runtime.inspectFirstCoreMemory(firstReply)!.singleWhere((r) => r.source.id == 'linked').current, isNull);
    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.ask);
    expect(runtime.inspectFirstCoreMemory(firstReply), isNull);
    await sendAndWait('再来一本');
    expect(runtime.messages.last.firstCoreMemory!.sources, isEmpty);
    expect(system(), isNot(contains('纸张选象牙白')));
    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    expect(await providers.setPromptModuleEnabled('mod_memory', false), isTrue);
    await sendAndWait('收尾');
    expect(runtime.messages.last.firstCoreMemory!.sources, isEmpty);
    expect(system(), isNot(contains('纸张选象牙白')));
    expect(providers.memoryStore.recordsOf(agent.id), hasLength(4));
  });

  test('同一轮更换服务商地址或放宽权限后，新的常驻记忆从下一轮生效', () async {
    final provider = OxProviderConfig(
      id: 'reading', name: '图书馆', endpoint: 'http://127.0.0.1:${server.port}/v1',
      models: const ['catalog'], selectedModel: 'catalog',
    );
    providers.upsertProvider(provider);
    const agent = OxAgentSummary(id: 'library', name: '书库', providerId: 'reading');
    providers.upsertAgent(agent);
    providers.memoryStore.upsert(const OxMemoryRecord(
      id: 'catalog', agentId: 'library', layer: OxMemoryLayer.l3, content: '书签用紫罗兰色',
    ));
    final earlier = providers.captureSystemPrompt(agent);
    expect(earlier(agent), contains('书签用紫罗兰色'));
    providers.upsertProvider(provider.copyWith(endpoint: 'https://other.invalid/v1'));
    expect(earlier(agent), isNot(contains('书签用紫罗兰色')));
    expect(providers.composeModularSystemPrompt(agent), contains('书签用紫罗兰色'));
    providers.toolRegistry.setEnabled('memory_search', false);
    final restricted = providers.captureSystemPrompt(agent);
    providers.toolRegistry.setEnabled('memory_search', true);
    expect(restricted(agent), isNot(contains('书签用紫罗兰色')));
    expect(providers.composeModularSystemPrompt(agent), contains('书签用紫罗兰色'));
  });

  test('API 系统消息按会话权限调整 Agent 预览，下一轮反映模块开关', () async {
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本地测试端点',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const <String>['local-model'],
        selectedModel: 'local-model',
      ),
    );
    const agent = OxAgentSummary(
      id: 'role',
      name: '资料助手',
      providerId: 'local',
      systemPrompt: savedPrompt,
      promptModules: <OxPromptModule>[agentModule],
    );
    providers.upsertAgent(agent);
    runtime.createSession('资料会话', agentId: agent.id);
    providers.setAgent('ox');
    expect(providers.currentAgentId, 'ox');

    await sendAndWait('第一批资料');
    final first = requests['/v1/chat/completions']!.single;
    final firstSystem = expectApiSystemMatchesPreview(
      first,
      providers.composeModularSystemPrompt(agent),
    );
    expect(firstSystem, contains(moduleText));
    expect(firstSystem, contains(agentModule.content));
    expect(
      providers.composeModularSystemPrompt(providers.currentAgent),
      isNot(contains(agentModule.content)),
    );
    expect(firstSystem, contains(savedPrompt));
    expect(firstSystem, contains('# OX.md'));

    expect(await providers.setPromptModuleEnabled(module.id, false), isTrue);
    expect(
      await providers.saveAgentPromptModule(
        agent.id,
        agentModule.copyWith(enabled: false),
      ),
      isTrue,
    );
    await sendAndWait('第二批资料');
    final latest = requests['/v1/chat/completions']!.last;
    final updatedSystem = expectApiSystemMatchesPreview(
      latest,
      providers.composeModularSystemPrompt(providers.resolveAgent(agent.id)),
    );
    expect(updatedSystem, isNot(contains(moduleText)));
    expect(updatedSystem, isNot(contains(agentModule.content)));
  });

  test('资料顺序保存后与真实 API 系统消息一致，并在不同问题间保持稳定', () async {
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本地测试端点',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['local-model'],
        selectedModel: 'local-model',
      ),
    );
    const shared = OxPromptModule(
      id: 'catalog',
      title: '目录规则',
      category: '自定义',
      content: '按照目录依次读。',
    );
    const correction = OxPromptModule(
      id: 'correction',
      title: '复核规则',
      category: '人设',
      content: '最后复核页码。',
    );
    const agent = OxAgentSummary(
      id: 'role',
      name: '资料助手',
      providerId: 'local',
      promptModules: [agentModule, correction],
    );
    expect(await providers.addPromptModules([shared]), isTrue);
    providers.upsertAgent(agent);
    runtime.createSession('资料会话', agentId: agent.id);

    final previous = providers.captureTurnPrompt(agent);
    expect(
      await providers.reorderPromptModules(
        originalOrder: [module.id, shared.id],
        order: [shared.id, module.id],
      ),
      isTrue,
    );
    expect(
      await providers.reorderPromptModules(
        agentId: agent.id,
        originalOrder: [agentModule.id, correction.id],
        order: [correction.id, agentModule.id],
      ),
      isTrue,
    );
    final arranged = providers.resolveAgent(agent.id);
    final before = previous(arranged, 'chat', const []).hostText;
    expect(
      before.indexOf(moduleText),
      lessThan(before.indexOf(shared.content)),
    );
    final preview = providers.previewSystemPrompt(arranged).text;
    final sections = [
      '工具调用规范',
      shared.content,
      moduleText,
      correction.content,
      agentModule.content,
    ];
    expect(
      sections.map(preview.indexOf),
      everyElement(greaterThanOrEqualTo(0)),
    );
    final indexes = sections.map(preview.indexOf).toList();
    expect(indexes, [...indexes]..sort());

    await sendAndWait('读取目录');
    await sendAndWait('核对书目');
    for (final request in requests['/v1/chat/completions']!) {
      expectApiSystemMatchesPreview(request, preview);
    }
    expect(requests['/v1/chat/completions'], hasLength(2));

    expect(
      await providers.reorderPromptModules(
        agentId: agent.id,
        originalOrder: [agentModule.id, correction.id],
        order: [agentModule.id, correction.id],
      ),
      isFalse,
    );
    expect(
      providers.resolveAgent(agent.id).promptModules.map((entry) => entry.id),
      [correction.id, agentModule.id],
    );
  });

  test('基础提示词和导入的角色卡只展开识别的变量，保留第三方宏和 JSON 示例', () async {
    const raw =
        '卡片 {{char}} 与 {{user}}。\n'
        '缺少工作目录 {{workspace_root}}。第三方 {{vendor}} {{getvar::{{char}}}}。\n'
        r'保留 \{{char}} 和 \{\{user\}\}。'
        '\n'
        '原样 `{{char}}`。\n```txt\n{{user}}\n```\n'
        '示例 {"meta":{"name":"{{char}}"},"items":["{{user}}"]}。{{"key":"value"}}';
    const tag = '引用 {{char}}；外部 {{plugin_hint}}。';
    final plan = OxOperitRoleImporter.parseDocuments([
      jsonEncode({
        'spec': 'chara_card_v2',
        'data': {
          'extensions': {
            'operit': {
              'schema': 'operit_character_card_v1',
              'character_card': {
                'id': 'template-reader',
                'name': '卡片员',
                'characterSetting': raw,
                'attachedTags': [
                  {'id': 'reference', 'name': '引用资料', 'promptContent': tag},
                ],
              },
            },
          },
        },
      }),
    ]);
    expect((await providers.importOperitRoleCards(plan)).added, 1);
    expect((await providers.importOperitRoleCards(plan)).added, 0);
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['catalog'],
        selectedModel: 'catalog',
      ),
    );
    final imported = providers
        .resolveAgent(plan.cards.single.id)
        .copyWith(providerId: 'local');
    providers.upsertAgent(imported);
    const own = OxAgentSummary(
      id: 'editor',
      name: '作者',
      providerId: 'local',
      systemPrompt: raw,
    );
    providers.upsertAgent(own);
    for (final owner in [own, imported]) {
      runtime.createSession('编辑', agentId: owner.id);
      await sendAndWait('抄录。');
      final preview = providers.previewSystemPrompt(owner);
      final wire = expectApiSystemMatchesPreview(
        requests['/v1/chat/completions']!.last,
        preview.text,
      );
      expect(wire, contains('卡片 ${owner.name} 与 读者。'));
      expect(
        wire,
        contains(owner == imported ? '缺少工作目录 {{workspace_root}}。' : '缺少工作目录 。'),
      );
      expect(wire, contains('第三方 {{vendor}} {{getvar::{{char}}}}。'));
      expect(wire, contains('保留 {{char}} 和 {{user}}。'));
      expect(wire, contains('原样 `{{char}}`。\n```txt\n{{user}}\n```'));
      expect(
        wire,
        contains(
          '{"meta":{"name":"{{char}}"},"items":["{{user}}"]}。{{"key":"value"}}',
        ),
      );
      expect(
        preview.notes.join().contains('{{workspace_root}}'),
        owner != imported,
      );
      expect(owner.systemPrompt, raw);
      if (owner == imported) {
        expect(wire, contains('引用 卡片员；外部 {{plugin_hint}}。'));
        expect(owner.promptModules.single.content, tag);
      }
    }
    expect(requests['/v1/chat/completions'], hasLength(2));
  });

  test('基础人设日期跨日使用同一原生 Harness 会话，更新实际正文', () async {
    final owner = OxAgentSummary(
      id: 'dated',
      name: '编目员',
      harness: 'generic',
      harnessEndpoint: 'http://127.0.0.1:${server.port}',
      harnessAuthType: 'none',
      systemPrompt: '日期 {{date}}，工作日 {{current_date}}。',
    );
    providers.upsertAgent(owner);
    runtime.createSession('日期', agentId: owner.id);
    await sendAndWait('首日');
    (providers as _DatedProviders).testDate = '2026-11-28';
    await sendAndWait('次日');
    expect(requests['/v1/sessions'], hasLength(1));
    expect(
      requests['/v1/sessions']!.single['system'],
      contains('日期 2026-11-27，工作日 2026-11-27。'),
    );
    final turns = requests['/v1/sessions/oxs_0000000000000001/turns']!;
    expect(turns, hasLength(2));
    final text = turns.last['text'] as String;
    final envelope = jsonDecode(
      text.substring(text.indexOf('\n') + 1),
    ) as Map<String, dynamic>;
    expect(
      envelope['host_context_update'],
      contains('日期 2026-11-28，工作日 2026-11-28。'),
    );
  });

  test('Harness 关闭模块后改用新原生会话，保留聊天记录', () async {
    final agent = OxAgentSummary(
      id: 'role',
      name: '资料助手',
      systemPrompt: savedPrompt,
      harness: 'generic',
      harnessEndpoint: 'http://127.0.0.1:${server.port}',
      harnessAuthType: 'none',
      harnessCwd: '/work/library',
    );
    providers.upsertAgent(agent);
    providers.updateAppLanguage('zh_CN');
    await providers.savePromptModule(
      const OxPromptModule(
        id: 'variables',
        title: '环境',
        category: '自定义',
        content:
            '{{current_date}} {{user_locale}} {{workspace_root}} {{unknown}}',
      ),
    );
    runtime.createSession('资料会话', agentId: agent.id);

    await sendAndWait('第一批资料');
    final firstSystem = requests['/v1/sessions']!.single['system'];
    expect(firstSystem, providers.composeModularSystemPrompt(agent));
    expect(firstSystem, contains(moduleText));
    expect(firstSystem, contains(savedPrompt));
    expect(firstSystem, isNot(contains('OX.md')));
    expect(
      firstSystem,
      matches(RegExp(r'\d{4}-\d{2}-\d{2} zh-CN /work/library')),
    );

    expect(firstSystem, isNot(contains('{{unknown}}')));
    expect(providers.previewSystemPrompt(agent).notes.join(), contains('{{unknown}}'));
    expect(await providers.setPromptModuleEnabled(module.id, false), isTrue);
    await sendAndWait('第二批资料');
    final creation = requests['/v1/sessions']!;
    expect(creation, hasLength(2));
    expect(creation.last['system'], providers.composeModularSystemPrompt(agent));
    expect(creation.last['system'], isNot(contains(moduleText)));
    expect(requests['/v1/sessions/oxs_0000000000000001/turns'], hasLength(1));
    final text =
        requests['/v1/sessions/oxs_0000000000000002/turns']!.single['text']
            as String;
    final envelope = jsonDecode(
      text.substring(text.indexOf('\n') + 1),
    ) as Map<String, dynamic>;
    expect(envelope['host_context_update'], isNull);
    expect(envelope['history'], containsAll([
      {'role': 'user', 'content': '第一批资料'},
      {'role': 'assistant', 'content': '已整理'},
    ]));
    expect(runtime.messages.map((message) => message.text), contains('第一批资料'));

    await sendAndWait('第三批资料');
    expect(requests['/v1/sessions'], hasLength(2));
    expect(
      requests['/v1/sessions/oxs_0000000000000002/turns']!.last['text'],
      '第三批资料',
    );
  });

  test('发送后修改昵称或语言只影响下一轮的 Harness 提示词', () async {
    final agent = OxAgentSummary(
      id: 'role',
      name: '资料助手',
      harness: 'codex',
      harnessEndpoint: 'http://127.0.0.1:${server.port}',
      harnessAuthType: 'none',
      promptModules: const [
        OxPromptModule(
          id: 'environment',
          title: '环境',
          category: '自定义',
          content: '日期 {{current_date}}，语言 {{user_locale}}。',
        ),
      ],
    );
    providers.upsertAgent(agent);
    providers.updateAppLanguage('zh_CN');
    runtime.createSession('资料会话', agentId: agent.id);
    void changeNickname() {
      if (runtime.phase != OxStreamPhase.streaming) return;
      runtime.removeListener(changeNickname);
      providers.updateUserNickname('研究员');
    }

    runtime.addListener(changeNickname);
    await sendAndWait('第一轮');
    final creates = requests['/v1/sessions']!;
    expect(creates.single['system'], contains('资料助手 为 读者 整理资料。'));
    expect(creates.single['system'], contains('语言 zh-CN'));

    await sendAndWait('第二轮');
    expect(creates, hasLength(2));
    expect(creates.last['system'], contains('资料助手 为 研究员 整理资料。'));
    expect(creates.last['system'], isNot(contains('为 读者')));

    providers.updateAppLanguage('en_US');
    await sendAndWait('第三轮');
    expect(creates, hasLength(3));
    expect(creates.last['system'], contains('语言 en-US'));
    expect(creates.last['system'], isNot(contains('语言 zh-CN')));
    expect(
      providers.composeModularSystemPrompt(agent, keepDateVariable: true),
      contains('日期 {{current_date}}，语言 en-US'),
    );

    await sendAndWait('第四轮');
    expect(creates, hasLength(3));
  });

  for (final useHarness in [false, true]) {
    final backend = useHarness ? 'Harness' : 'API';
    test('$backend 请求反映资料编辑器保存的模块状态', () async {
      final endpoint = 'http://127.0.0.1:${server.port}';
      providers.upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '测试服务',
          endpoint: '$endpoint/v1',
          models: const ['test-model'],
          selectedModel: 'test-model',
        ),
      );
      final agent = OxAgentSummary(
        id: 'catalog',
        name: '目录助手',
        providerId: 'local',
        harness: useHarness ? 'generic' : 'api',
        harnessEndpoint: useHarness ? endpoint : '',
        harnessAuthType: 'none',
        systemPrompt: '索引。\n\n## 原目录\n保留顺序。',
        promptModules: const [agentModule],
      );
      providers.upsertAgent(agent);
      runtime.createSession('馆藏', agentId: agent.id);

      for (final enabled in [false, true]) {
        final before = providers.resolveAgent(agent.id);
        final edited = before.copyWith(
          promptModules: [agentModule.copyWith(enabled: enabled)],
        );
        expect(await providers.saveAgentProfile(before, edited), isTrue);
        await sendAndWait(enabled ? '补录藏品' : '整理目录');
        final saved = providers.resolveAgent(agent.id);
        final preview = providers.composeModularSystemPrompt(saved);
        final String system;
        if (useHarness) {
          system = requests['/v1/sessions']!.last['system'] as String;
          expect(system, preview);
        } else {
          system = expectApiSystemMatchesPreview(
            requests['/v1/chat/completions']!.last,
            preview,
          );
        }
        expect(system, contains(agent.systemPrompt));
        expect(system.split(agentModule.content), hasLength(enabled ? 2 : 1));
        expect(saved.promptModules.single.content, agentModule.content);
      }
      if (useHarness) expect(requests['/v1/sessions'], hasLength(2));
    });
  }

  test('全局模块落盘后才生效，排队的开关保留新正文', () async {
    final path = '${directory.path}/prompt-state.json';
    final storage = _PromptPersistence(filePath: path);
    final saved = OxAppProviders(persistence: storage);
    addTearDown(saved.dispose);
    expect(await saved.savePromptModule(module), isTrue);

    OxPromptModule current() =>
        saved.promptModules.firstWhere((item) => item.id == module.id);
    final failing = Completer<bool>();
    storage.pauseNextSave = failing;
    final removed = saved.savePromptModule(module, remove: true);
    expect(current().content, module.content);
    failing.complete(false);
    expect(await removed, isFalse);
    expect(current().content, module.content);

    final gated = Completer<bool>();
    storage.pauseNextSave = gated;
    final edited = saved.savePromptModule(module.copyWith(content: '新正文'));
    final disabled = saved.setPromptModuleEnabled(module.id, false);
    expect(current().content, module.content);
    expect(current().enabled, isTrue);
    gated.complete(true);
    expect(await edited, isTrue);
    expect(await disabled, isTrue);

    final fresh = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    )..restoreFromDisk();
    addTearDown(fresh.dispose);
    final restored = fresh.promptModules.firstWhere(
      (item) => item.id == module.id,
    );
    expect(restored.content, '新正文');
    expect(restored.enabled, isFalse);
    expect(
      fresh.composeModularSystemPrompt(fresh.currentAgent),
      isNot(contains('新正文')),
    );
  });
}
