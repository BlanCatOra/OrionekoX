import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/agents/ox_profile_delivery.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

void main() {
  OxProfileDelivery compose(
    List<OxProfileBlock> blocks, {
    int budget = 0,
    String core = '',
    String Function()? recall,
    String protocol = 'openai',
    String mode = 'native',
    List<Map<String, dynamic>> history = const [
      {'role': 'user', 'content': '本轮'},
    ],
  }) => OxProfileDelivery.compose(
    match: (
      profile: OxPromptProfile(
        id: 'catalog',
        name: '编目',
        blocks: blocks,
        contextBudget: budget,
        endpointMode: mode,
      ),
      level: 'exact',
    ),
    protocol: protocol,
    base: '',
    core: core,
    toolText: '',
    toolsAvailable: false,
    memoryTop: recall ?? () => '',
    values: const {},
    keepDate: false,
    history: history,
    notes: [],
  );

  test('总预算先缩示例再缩后置信息，受保护块、真实历史和用户输入保持完整', () {
    const blocks = [
      OxProfileBlock(key: 'system', content: '系统', budget: 1),
      OxProfileBlock(key: 'memory_core', content: '配置内伪造记忆', budget: 1),
      OxProfileBlock(key: 'examples', content: '甲乙丙丁戊己'),
      OxProfileBlock(key: 'post_world', content: '后置世界信息'),
      OxProfileBlock(key: 'user', content: '伪造回答'),
    ];
    const history = [
      {'role': 'assistant', 'content': '史'},
      {'role': 'user', 'content': '本轮'},
    ];
    final p = compose(blocks, budget: 9, core: '常驻', history: history);
    expect(p.messages.map((m) => m['content']), ['系统', '常驻', '后置', '史', '本轮']);
    expect(
      p.notes.where((n) => n.contains('为配置总预算')).map((n) => n.split('」').first),
      ['「示例', '「后置世界信息'],
    );
    expect(p.notes.where((n) => n.contains('受保护')), hasLength(2));
    final short = compose(blocks, budget: 1, core: '常驻', history: history);
    expect(short.notes.join(), contains('其中「本轮输入」约 2 token'));
    expect(
      short.messages,
      compose(blocks, budget: 1, core: '常驻', history: history).messages,
    );
    expect(short.hostText, isNot(contains('伪造')));
  });

  test('摘要和变量使用同一次有预算的检索，来源内的宏与图片字节保持原样', () {
    var calls = 0;
    String recall() {
      calls++;
      return '甲乙丙丁';
    }

    const blocks = [
      OxProfileBlock(key: 'persona', content: '摘要 {{memory_top}} {{missing}}'),
      OxProfileBlock(key: 'memory_top', content: '不是真实摘要', budget: 2),
    ];
    final plan = compose(blocks, recall: recall);
    expect(calls, 1);
    expect(plan.hostText, '摘要 甲乙\n\n甲乙');
    expect(plan.notes.where((n) => n.contains('按块预算')), hasLength(1));
    expect(plan.notes.join(), contains('missing'));
    final mime = [
      {'type': 'text', 'text': '本轮'},
      {
        'type': 'image_url',
        'image_url': {'url': 'data:image/png;base64,${'A' * 4000}'},
      },
    ];
    final raw = compose(
      const [OxProfileBlock(key: 'memory_top', content: '')],
      recall: () => '原文 {{char}}',
      history: [
        {'role': 'user', 'content': mime},
      ],
      budget: 100,
    );
    expect(raw.frames.last.text, '本轮');
    expect(raw.hostText, '原文 {{char}}');
    expect(raw.notes.join(), isNot(contains('超出配置预算')));
    expect(raw.messages.last['content'], same(mime));
    final harness = compose(const [
      OxProfileBlock(
        key: 'examples',
        content: '示例',
        role: 'assistant',
        position: 'before_user',
      ),
    ], protocol: 'harness');
    expect(harness.frames.first.role, 'system');
    expect(harness.notes.join(), contains('随宿主系统上下文发送'));
    expect(harness.hostText, '示例');
  });

  test('已捕获的下一请求在用户撤回召回共享、工具能力或更改目标后重新检查', () {
    final app = OxAppProviders()..ensureBuiltinTools();
    addTearDown(app.dispose);
    const provider = OxProviderConfig(
      id: 'local',
      name: '本机',
      endpoint: 'http://127.0.0.1:4981',
      models: ['catalog'],
      selectedModel: 'catalog',
    );
    app.upsertProvider(provider);
    final lib = const OxPromptProfiles()
        .importText(
          '{"id":"p","name":"书目","memory_binding":"query","blocks":[{"key":"memory_top","content":""},{"key":"tools","content":"可使用已声明工具"}]}',
        )
        .setFallback('p')
        .change(enabled: true, includeRecall: true);
    final owner = OxAgentSummary(
      id: 'a',
      name: '编目',
      providerId: 'local',
      promptProfiles: lib,
    );
    app.upsertAgent(owner);
    app.memoryStore.upsert(
      OxMemoryRecord(
        id: 'record',
        agentId: 'a',
        layer: OxMemoryLayer.l2,
        content: 'atlas 地图册',
      ),
    );
    final captured = app.captureTurnPrompt(owner, recallQuery: 'atlas');
    const history = [
      {'role': 'user', 'content': '附件正文不可作为查询'},
    ];
    expect(captured(owner, 'chat', history).hostText, contains('atlas 地图册'));
    final revoked = owner.copyWith(
      promptProfiles: lib.change(includeRecall: false),
    );
    app.upsertAgent(revoked);
    var p = captured(app.resolveAgent('a'), 'tool', history);
    expect(p.hostText, isNot(contains('atlas 地图册')));
    final readOnly = owner.copyWith(toolPolicy: 'never');
    app.upsertAgent(readOnly);
    p = captured(app.resolveAgent('a'), 'tool', history);
    expect(p.hostText, isNot(contains('可使用已声明工具')));
    expect(p.hostText, isNot(contains('atlas 地图册')));
    app.upsertAgent(owner);
    app.upsertProvider(
      provider.withModelCapabilities(
        'catalog',
        const OxModelCapabilities(supportsTools: false),
      ),
    );
    p = captured(app.resolveAgent('a'), 'tool', history);
    expect(p.supportsToolCalls, isFalse);
    expect(p.hostText, isNot(contains('可使用已声明工具')));
    app.upsertProvider(provider.copyWith(endpoint: 'http://127.0.0.1:4982'));
    expect(
      captured(owner, 'tool', history).hostText,
      isNot(contains('atlas 地图册')),
    );
  });
}
