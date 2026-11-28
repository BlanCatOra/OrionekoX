import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/agents/ox_profile_delivery.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';

void main() {
  OxProfileDelivery compose(
    List<OxProfileBlock> blocks, {
    int budget = 0,
    String core = '',
    String Function()? recall,
    List<OxMemoryRecord> Function()? recallRecords,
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
    recallRecords: recallRecords,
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
    expect(plan.recallPlacement, isNull);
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

  test('独立召回块按层级记录完整正文和预算节选', () {
    const first = OxMemoryRecord(
      id: 'same',
      layer: OxMemoryLayer.l1,
      content: ' 青岛\n周五 ',
    );
    const second = OxMemoryRecord(
      id: 'same',
      layer: OxMemoryLayer.l2,
      content: '清单较长',
    );
    const omitted = OxMemoryRecord(
      id: 'omitted',
      layer: OxMemoryLayer.l2,
      content: '未排入',
    );
    final plan = compose(
      const [OxProfileBlock(key: 'memory_top', budget: 7, content: '')],
      recallRecords: () => [first, second, omitted],
      mode: 'user_only',
    );
    expect(plan.messages.first, {'role': 'user', 'content': '- 青岛\n周五\n- 清'});
    final placement = plan.recallPlacement!;
    expect(placement.records, [first, second]);
    final receipt = placement.receipt('owner', plan.messages, plan.messages);
    expect(receipt.uncertain, isFalse);
    expect(receipt.sources.map((row) => row.layer), [
      OxMemoryLayer.l1,
      OxMemoryLayer.l2,
    ]);
    expect(receipt.sources.map((row) => row.excerpt), [false, true]);
    expect(receipt.sources.first.matches(first), isTrue);
    expect(receipt.sources.last.matches(second), isTrue);
    expect(receipt.toJson().toString(), isNot(contains('清单')));
    final decoded = OxCoreMemoryReceipt.read(receipt.toJson(), recall: true)!;
    expect(decoded.toJson(), receipt.toJson());
    expect(decoded.sources.first.sentText(first.currentVersion), '青岛\n周五');
    expect(decoded.sources.last.sentText(second.currentVersion), '清');
    final range = decoded.sources.last.range!;
    expect(
      OxMemoryExcerptRange.read({...range.toJson(), 'end': range.end + 1})
          ?.restore(second.content),
      isNull,
    );
    expect(OxCoreMemoryReceipt.read(receipt.toJson()), isNull);
  });

  test('内联变量只追踪真正展开的文本，并随块预算和总预算节选', () {
    const record = OxMemoryRecord(
      id: 'fact',
      layer: OxMemoryLayer.l1,
      content: '青岛周五',
    );
    for (final (blockBudget, totalBudget) in [(3, 0), (0, 10)]) {
      final plan = compose(
        [
          OxProfileBlock(
            key: 'examples',
            content: '前 {{memory_top}}',
            budget: blockBudget,
          ),
          const OxProfileBlock(key: 'memory_top', content: ''),
        ],
        recallRecords: () => [record],
        budget: totalBudget,
      );
      final placement = plan.recallPlacement!;
      expect(plan.messages.first['content'], '前 - 青');
      final inlineOnly = [plan.messages.first, plan.messages.last];
      final clipped = placement.receipt('owner', plan.messages, inlineOnly);
      expect(clipped.sources.single.excerpt, isTrue);
      expect(clipped.sources.single.sentText(record.currentVersion), '青');
      expect(clipped.uncertain, isFalse);
      final complete = placement.receipt('owner', plan.messages, plan.messages);
      expect(complete.sources.single.excerpt, isFalse);
      expect(complete.sources.single.sentText(record.currentVersion), record.content);
    }

    final literal = compose(const [
      OxProfileBlock(
        key: 'system',
        content:
            '- 青岛周五\n'
            '示例：'
            r'\{{memory_top}}'
            '\n'
            '{"example":"{{memory_top}}"}',
      ),
      OxProfileBlock(key: 'memory_top', content: ''),
    ], recallRecords: () => [record]);
    expect(literal.messages.first['content'], contains('{{memory_top}}'));
    final noRecall = literal.recallPlacement!.receipt(
      'owner',
      literal.messages,
      [literal.messages.first, literal.messages.last],
    );
    expect(noRecall.sources, isEmpty);
    expect(noRecall.uncertain, isFalse);
  });

  test('Operit 合并保留、移除和改写分别确认实际召回正文', () {
    const first = OxMemoryRecord(
      id: 'first',
      layer: OxMemoryLayer.l1,
      content: '蓝色花盆',
    );
    const second = OxMemoryRecord(
      id: 'second',
      layer: OxMemoryLayer.l2,
      content: '周三浇水',
    );
    final plan = compose(const [
      OxProfileBlock(key: 'persona', content: '备注'),
      OxProfileBlock(key: 'memory_top', content: ''),
    ], recallRecords: () => [first, second]);
    final placement = plan.recallPlacement!;
    final operit = OxOperitPromptHistory(
      plan.messages,
      onTextReplaced: placement.textReplaced,
    );
    final before = plan.hostText;
    final wrapped = operit.apply({'systemPrompt': '开头\n\n$before\n\n末尾'});
    final kept = placement.receipt('owner', plan.messages, wrapped.messages);
    expect(kept.sources.map((row) => row.id), ['first', 'second']);
    expect(kept.uncertain, isFalse);
    final removed = wrapped.apply({
      'systemPrompt': '开头\n\n${before.replaceFirst('\n- 周三浇水', '')}\n\n末尾',
    });
    final deleted = placement.receipt('owner', plan.messages, removed.messages);
    expect(deleted.sources.map((row) => row.id), ['first']);
    expect(deleted.uncertain, isFalse);
    final edited = wrapped.apply({
      'systemPrompt': '开头\n\n${before.replaceFirst('周三浇水', '明天浇水')}\n\n末尾',
    });
    final changed = placement.receipt('owner', plan.messages, edited.messages);
    expect(changed.sources.map((row) => row.id), ['first']);
    expect(changed.uncertain, isTrue);
  });

  test('Operit 保留同源的两次插入，含同名样例的模糊替换不确认来源', () {
    const record = OxMemoryRecord(
      id: 'fact',
      layer: OxMemoryLayer.l1,
      content: 'atlas',
    );
    final repeated = compose(const [
      OxProfileBlock(key: 'system', content: '原注释\n{{memory_top}}'),
      OxProfileBlock(key: 'memory_top', content: ''),
    ], recallRecords: () => [record]);
    final observed = repeated.recallPlacement!;
    final moved = OxOperitPromptHistory(
      repeated.messages,
      onTextReplaced: observed.textReplaced,
    ).apply({'systemPrompt': repeated.hostText.replaceFirst('原注释', '新说明')});
    final kept = observed.receipt('owner', repeated.messages, moved.messages);
    expect(kept.sources.single.id, record.id);
    expect(kept.uncertain, isFalse);

    final duplicate = compose(const [
      OxProfileBlock(key: 'system', content: '- atlas'),
      OxProfileBlock(key: 'memory_top', content: ''),
    ], recallRecords: () => [record]);
    final placement = duplicate.recallPlacement!;
    final ambiguous = OxOperitPromptHistory(
      duplicate.messages,
      onTextReplaced: placement.textReplaced,
    ).apply({'systemPrompt': '- atlas'});
    final receipt = placement.receipt(
      'owner',
      duplicate.messages,
      ambiguous.messages,
    );
    expect(receipt.sources, isEmpty);
    expect(receipt.uncertain, isTrue);

    final untracked = placement.receipt('owner', duplicate.messages, [
      {'role': 'system', 'content': '- atlas'},
      duplicate.messages.last,
    ]);
    expect(untracked.sources, isEmpty);
    expect(untracked.uncertain, isTrue);
  });

  test('召回回执只解码三条 L1/L2，同层重复和非法节选标记无效', () {
    final digest = OxCoreMemorySource.fingerprint('记录');
    final core = OxCoreMemoryReceipt('owner', [
      OxCoreMemorySource('core', 1, digest),
    ]).toJson();
    expect(OxCoreMemoryReceipt.read(core)?.toJson(), core);
    expect(OxCoreMemoryReceipt.read(core, recall: true), isNull);
    final row = OxCoreMemorySource(
      'one',
      1,
      digest,
      layer: OxMemoryLayer.l1,
    ).toJson();
    Object data(List<Map<String, Object>> records) => {
      'owner': 'owner',
      'records': records,
      'uncertain': true,
    };
    expect(
      OxCoreMemoryReceipt.read(data([row]), recall: true)?.uncertain,
      true,
    );
    expect(OxCoreMemoryReceipt.read(data([row, row]), recall: true), isNull);
    expect(
      OxCoreMemoryReceipt.read(
        data([
          for (var i = 0; i < 4; i++) {...row, 'id': '$i'},
        ]),
        recall: true,
      ),
      isNull,
    );
    expect(
      OxCoreMemoryReceipt.read(
        data([
          {...row, 'excerpt': 'true'},
        ]),
        recall: true,
      ),
      isNull,
    );
  });

  test('目标比较覆盖请求地址、协议与鉴权，沿用普通模型配置变更', () {
    const provider = OxProviderConfig(
      id: 'request',
      name: '本机',
      endpoint: 'http://127.0.0.1:4981',
      models: ['one', 'two'],
      selectedModel: 'one',
      apiKey: 'fixture',
      authType: 'custom',
      authHeaderName: 'x-fixture-auth',
      customHeaders: {'x-one': '1', 'x-two': '2'},
    );
    expect(provider.hasSameChatDestination(null), isFalse);
    expect(provider.hasSameChatDestination(provider), isTrue);
    expect(
      provider.hasSameChatDestination(
        provider.copyWith(
          selectedModel: 'two',
          temperature: 0.7,
          customHeaders: {'x-two': '2', 'x-one': '1'},
        ),
      ),
      isTrue,
    );
    for (final changed in [
      provider.copyWith(endpoint: 'http://127.0.0.1:4982'),
      provider.copyWith(protocol: 'anthropic'),
      provider.copyWith(apiKey: 'changed'),
      provider.copyWith(authType: 'none'),
      provider.copyWith(authHeaderName: 'x-other-auth'),
      provider.copyWith(customHeaders: {'x-one': '1'}),
      OxProviderConfig.fromJson({...provider.toJson(), 'id': 'another'}),
    ]) {
      expect(provider.hasSameChatDestination(changed), isFalse);
    }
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
    final before = captured(owner, 'chat', history);
    expect(before.hostText, contains('atlas 地图册'));
    expect(before.recallPlacement?.records.single.id, 'record');
    expect(before.recallPlacement?.records.single.layer, OxMemoryLayer.l2);
    final revoked = owner.copyWith(
      promptProfiles: lib.change(includeRecall: false),
    );
    app.upsertAgent(revoked);
    var p = captured(app.resolveAgent('a'), 'tool', history);
    expect(p.hostText, isNot(contains('atlas 地图册')));
    expect(p.recallPlacement, isNull);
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
