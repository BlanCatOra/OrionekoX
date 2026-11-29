import 'dart:convert';

import '../harness/harness_digest.dart';
import 'ox_tool_registry.dart';

abstract final class OxAgentDiaryTool {
  static const name = 'agent_diary_append';

  static const spec = OxToolSpec(
    name: name,
    description: '把一篇完整的日记写入当前 Agent 的本机日记本。'
        '使用工具参数提交标题和 Markdown 正文，在聊天中只报告保存结果。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    inputSchema: {
      'type': 'object',
      'properties': {
        'title': {'type': 'string', 'maxLength': 160},
        'markdown': {'type': 'string', 'maxLength': 131072},
      },
      'required': ['title', 'markdown'],
      'additionalProperties': false,
    },
  );

  static ({String title, String markdown}) parse(Map<String, dynamic> args) {
    final title = args['title'];
    final markdown = args['markdown'];
    if (args.length != 2 ||
        title is! String || title.trim().isEmpty || title.length > 160 ||
        title.contains(RegExp(r'[\r\n]')) ||
        markdown is! String || markdown.trim().isEmpty ||
        markdown.length > 131072) {
      throw const FormatException('请提供单行标题和完整的 Markdown 日记正文。');
    }
    return (title: title.trim(), markdown: markdown);
  }

  static String entryId({
    required String agent,
    required String session,
    required String turn,
    required String call,
    required String sourceDigest,
  }) => OxHarnessDigest.sha256Hex(
    jsonEncode([name, agent, session, turn, call, sourceDigest]),
  );
}
