import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_block.dart';

void main() {
  test('Markdown 链接标题展开变量，标题里嵌入的 JSON 示例保留字面值', () {
    const input =
        '[notes for {{char}}](notes.md) · '
        '[123 {{user}}](#section) · '
        '[null, {"name":"{{char}}"}, see {{char}}](#index) · '
        '[null, {"name":"{{char}}"}]';
    final block = OxPromptBlock.expand(
      title: '目录',
      source: input,
      values: {'{{char}}': '书童', '{{user}}': '读者'},
    );
    expect(
      block.text,
      '[notes for 书童](notes.md) · [123 读者](#section) · '
      '[null, {"name":"{{char}}"}, see 书童](#index) · [null, {"name":"{{char}}"}]',
    );
    expect(block.notes, isEmpty);
  });

  test('本机自定义模块保留明确标成原文的变量、JSON 和第三方表达式', () {
    const input =
        r'`{{unknown}}` | \{{unknown}} | \{\{char\}\} | {{getvar::{{char}}}} | {"a":["{{char}}"]} | {{missing}} | {{char}}';
    final result = OxPromptBlock.expand(
      title: '表达式',
      source: input,
      values: {'{{char}}': '编目员'},
    );
    expect(
      result.text,
      r'`{{unknown}}` | {{unknown}} | {{char}} | {{getvar::{{char}}}} | {"a":["{{char}}"]} |  | 编目员',
    );
    expect(result.notes, hasLength(1));
    expect(result.notes.single, contains('missing'));
    expect(result.notes.single, isNot(contains('unknown')));
  });

  test('模块预算按展开后正文估算且保留完整字符，空块只出现在预览说明', () async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final agent = app.currentAgent;
    final raw = '甲{{char}}乙{{absent-field}}丙';
    final module = OxPromptModule(
      id: 'limited',
      title: '短列',
      category: '自定义',
      content: raw,
      tokenBudget: 2,
    );
    await app.saveAgentPromptModule(agent.id, module);
    await app.saveAgentPromptModule(
      agent.id,
      const OxPromptModule(
        id: 'empty',
        title: '缺值段',
        category: '自定义',
        content: '{{MISSING}}',
      ),
    );
    final restored = app.resolveAgent(agent.id);
    final preview = app.previewSystemPrompt(restored);
    expect(preview.text, app.composeModularSystemPrompt(restored));
    expect(preview.text, contains('## 短列\n'));
    expect(preview.text, isNot(contains('## 缺值段')));
    expect(preview.text, isNot(contains('{{')));
    expect(preview.notes.join(), contains('absent-field'));
    expect(preview.notes.join(), contains('预算'));
    expect(restored.promptModules.first.content, raw);
    expect(OxPromptModule.fromJson(module.toJson()).tokenBudget, 2);
    expect(OxPromptModule.fromJson({'id': 'old'}).tokenBudget, 0);
    final family = OxPromptBlock.expand(
      title: '字形',
      source: 'a👩‍👩‍👧‍👦b',
      values: {},
      tokenBudget: 1,
    );
    expect(family.text, 'a');
  });
}
