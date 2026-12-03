import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/tools/ox_skill_read_tool.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const allowed = OxAgentSummary(id: 'guide-reader', name: '资料助手');
  const denied = OxAgentSummary(
    id: 'without-guide',
    name: '手动操作助手',
    disabledTools: {OxSkillReadTool.name},
  );
  const guide = {'action': 'read', 'name': 'ox-app.md', 'source': 'module'};
  late OxAppProviders providers;
  const owner = (agentId: 'guide-reader', sessionId: 'session');

  setUp(() {
    providers = OxAppProviders()..ensureBuiltinTools();
    providers.upsertAgent(allowed);
    providers.upsertAgent(denied);
    providers.setAgent(denied.id);
  });
  tearDown(() => providers.dispose());

  Future<OxToolExecutionResult> execute(
    Map<String, dynamic> arguments, {
    OxToolContext? context = owner,
    bool workflow = false,
    bool confirmed = false,
  }) => providers.toolExecutor.execute(
    callId: 'read-guide',
    toolName: OxSkillReadTool.name,
    arguments: arguments,
    context: context,
    confirmed: confirmed,
    chatInvocation: OxChatToolInvocation(
      turnId: 'turn',
      messageId: 'message',
      callId: 'read-guide',
      sourceMessageDigest: '',
      replayId: null,
      previousWrites: const [],
      workflow: workflow,
      onSkillRead: (_) {},
    ),
  );

  Future<Map<String, dynamic>> output(Map<String, dynamic> args) async {
    final result = await execute(args);
    expect(result.ok, isTrue, reason: result.error);
    return jsonDecode(result.output) as Map<String, dynamic>;
  }

  test('操作说明接在原技能清单之后，名称与版本独立', () async {
    for (var i = 0; i < 23; i++) {
      providers.skillStore.upsert(
        OxSkillEntry(
          name: 'skill-$i',
          source: OxSkillSource.user,
          version: '2',
          body: '示例内容',
        ),
      );
    }
    // 旧版存储允许保留任意名称，操作说明有独立的读取来源。
    providers.skillStore.upsert(
      const OxSkillEntry(
        name: 'ox-app.md',
        source: OxSkillSource.user,
        version: '8',
        body: '用户已有技能',
      ),
    );
    final first = await output({'action': 'list'});
    expect((first['skills'] as List).map((s) => s['name']), [
      for (var i = 0; i < 23; i++) 'skill-$i',
      'ox-app.md',
    ]);
    expect(first['next_offset'], 24);
    final next = await output({
      'action': 'list',
      'offset': first['next_offset'],
    });
    final items = next['skills'] as List;
    expect(items.map((m) => m['name']), [
      'ox-tools.md',
      'ox-memory.md',
      'ox-app.md',
      'ox-container.md',
      'ox-devices.md',
      'netease-cloud-music.md',
    ]);
    expect(items.every((item) => item['source'] == 'module'), isTrue);
    expect(items.map((item) => item['version']), ['5', '2', '2', '1', '5', '2']);
    expect(next, isNot(contains('next_offset')));

    final existing = await output({'action': 'read', 'name': 'ox-app.md'});
    expect(existing['body'], '用户已有技能');
    expect(existing['version'], '8');
    final app = await output(guide);
    expect(app['body'], contains('workspace_publish'));
    expect(app['body'], contains('workspace_search'));
    expect(app['body'], contains('next_cursor'));
    expect(app['body'], isNot(contains('chat_effect')));
    expect(app['version'], '2');
    expect(
      (await output({...guide, 'name': 'ox-tools.md'}))['body'],
      allOf(contains('phone_system'), contains('next_minutes'), isNot(contains('early_contact'))),
    );
    expect(
      (await output({...guide, 'name': 'ox-container.md'}))['body'],
      contains('本机 Ubuntu'),
    );
    expect(
      (await output({...guide, 'name': 'ox-devices.md'}))['body'],
      contains('远端主机'),
    );
    expect(providers.skillStore.skills, hasLength(24));
  });

  test('读取与导航遵循调用所属的 Agent、工作流和审批限制', () async {
    expect((await execute(guide, context: null)).ok, isFalse);
    expect((await execute(guide, workflow: true)).ok, isFalse);
    expect(
      (await execute(
        guide,
        context: (agentId: denied.id, sessionId: 'other'),
      )).denied,
      isTrue,
    );
    expect(OxSkillReadTool.spec.availableToWorkflow, isFalse);
    expect(
      providers.buildAgentOxMdContext(denied),
      isNot(contains('ox-app.md')),
    );
    final workflow = providers.captureTurnPrompt(allowed, workflowTools: true)(
      allowed,
      'workflow',
      const [],
    );
    expect(workflow.hostText, isNot(contains('ox-app.md')));

    final text = providers.buildAgentOxMdContext(allowed);
    expect(text, contains('ox-app.md'));
    expect(text, isNot(contains('workspace_publish`：')));
    providers.toolRegistry.setPolicy(OxSkillReadTool.name, OxToolPolicy.ask);
    expect((await execute(guide)).needsConfirmation, isTrue);
    expect((await execute(guide, confirmed: true)).ok, isTrue);
  });
}
