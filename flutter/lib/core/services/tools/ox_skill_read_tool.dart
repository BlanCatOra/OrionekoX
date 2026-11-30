import 'dart:convert';

import 'ox_skill_store.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

abstract final class OxSkillReadTool {
  static const name = 'skill_read';
  static const _pageSize = 24;
  static const _bodyPageUnits = 8192;

  static const spec = OxToolSpec(
    name: name,
    description:
        '查看本机启用的技能。用 list 获取名称、摘要和版本，再用 read 和准确的 name 读取正文。'
        '如有 next_offset，将其作为相同操作的 offset 继续读取。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    permissions: ['读取启用的本机技能'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'read'],
        },
        'name': {'type': 'string', 'description': '读取时使用清单返回的完整名称'},
        'offset': {'type': 'integer', 'minimum': 0},
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static void bind(OxToolExecutor executor, OxSkillStore store) {
    executor.registerCancellableLocalHandler(name, (
      args,
      owner,
      _,
      checkCurrent,
      invocation,
    ) async {
      final recordRead = invocation?.onSkillRead;
      if (owner == null ||
          invocation?.workflow != false ||
          recordRead == null) {
        throw const OxToolExecutionError('请在所属 Agent 的 API 对话中读取技能。');
      }
      final action = args['action'];
      final allowed = switch (action) {
        'list' => const {'action', 'offset'},
        'read' => const {'action', 'name', 'offset'},
        _ => null,
      };
      if (allowed == null || !args.keys.every(allowed.contains)) {
        throw const OxToolExecutionError('请选择 list 或 read 并核对参数。');
      }
      final offset = args['offset'] ?? 0;
      if (offset is! int || offset < 0) {
        throw const OxToolExecutionError('请使用工具返回的翻页位置。');
      }
      checkCurrent();
      final output = action == 'list'
          ? _list(store, offset)
          : _read(store, args['name'], offset, recordRead);
      return (text: jsonEncode(output), memorySources: null, image: null);
    });
  }

  static String traceSummary(Object? action) =>
      action == 'list' ? '已列出启用的本机技能' : '已读取技能正文';

  static Map<String, Object> _list(OxSkillStore store, int offset) {
    final page = store.enabledDocuments
        .skip(offset)
        .take(_pageSize + 1)
        .toList();
    return {
      'skills': [
        for (final skill in page.take(_pageSize))
          {
            'name': skill.name,
            'description': skill.description,
            'version': skill.version,
          },
      ],
      if (page.length > _pageSize) 'next_offset': offset + _pageSize,
    };
  }

  static Map<String, Object> _read(
    OxSkillStore store,
    Object? name,
    int offset,
    void Function(OxSkillEntry) recordRead,
  ) {
    if (name is! String || name.isEmpty) {
      throw const OxToolExecutionError('请提供清单中的准确技能名称。');
    }
    final skill = store.byName(name);
    if (skill == null || !skill.enabled || !skill.hasBody) {
      throw const OxToolExecutionError('该技能不存在、未启用或没有正文。');
    }
    final body = skill.body;
    if (offset >= body.length || _splitsSurrogatePair(body, offset)) {
      throw const OxToolExecutionError('请使用工具返回的翻页位置。');
    }
    var end = offset + _bodyPageUnits;
    if (end > body.length) end = body.length;
    if (_splitsSurrogatePair(body, end)) end--;
    recordRead(skill);
    return {
      'name': skill.name,
      'version': skill.version,
      'body': body.substring(offset, end),
      if (end < body.length) 'next_offset': end,
    };
  }

  static bool _splitsSurrogatePair(String text, int offset) =>
      offset > 0 &&
      offset < text.length &&
      text.codeUnitAt(offset - 1) & 0xfc00 == 0xd800 &&
      text.codeUnitAt(offset) & 0xfc00 == 0xdc00;
}
