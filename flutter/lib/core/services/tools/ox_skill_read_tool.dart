import 'dart:convert';

import 'package:orionekox/core/services/agents/ox_network_resources.dart';

import 'ox_skill_store.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_guides.dart';
import 'ox_tool_registry.dart';

abstract final class OxSkillReadTool {
  static const name = 'skill_read';
  static const _pageSize = 24;
  static const _bodyPageUnits = 8192;

  static const spec = OxToolSpec(
    name: name,
    description:
        '查看本机启用的技能和 OrionekoX 操作说明。用 list 获取名称、摘要和版本，再用 read 和准确的 name 读取正文。'
        '如清单项带 source，读取时沿用。'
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
        'source': {
          'type': 'string',
          'enum': ['skill', 'module'],
          'description': '读取操作说明时使用 module，读取启用的技能时省略',
        },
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
        'read' => const {'action', 'name', 'source', 'offset'},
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
          : await _read(
              store,
              args,
              offset,
              recordRead,
              checkCurrent,
              invocation?.canDescribeChatEffect,
            );
      return (text: jsonEncode(output), memorySources: null, image: null);
    });
  }

  static String traceSummary(Object? action) =>
      action == 'list' ? '已列出可用技能和操作说明' : '已读取技能或操作说明';

  static bool isCurrent(
    OxSkillStore store,
    OxSkillEntry document, {
    required bool includeChatEffect,
  }) =>
      identical(store.byName(document.name), document) ||
      document.name.startsWith('net:') &&
          OxNetworkResources.byId(document.name.substring(4)) != null ||
      OxToolGuides.isCurrent(document, includeChatEffect: includeChatEffect);

  static Map<String, Object> _list(OxSkillStore store, int offset) {
    final entries = [
      for (final skill in store.enabledDocuments)
        {
          'name': skill.name,
          'description': skill.description,
          'version': skill.version,
        },
      for (final module in OxToolGuides.catalog.entries)
        {
          'name': module.key,
          'description': module.value.description,
          'version': module.value.version,
          'source': 'module',
        },
    ];
    final page = entries.skip(offset).take(_pageSize + 1).toList();
    return {
      'skills': page.take(_pageSize).toList(),
      if (page.length > _pageSize) 'next_offset': offset + _pageSize,
    };
  }

  static Future<Map<String, Object>> _read(
    OxSkillStore store,
    Map<String, dynamic> arguments,
    int offset,
    void Function(OxSkillEntry) recordRead,
    void Function() checkCurrent,
    bool Function()? canDescribeChatEffect,
  ) async {
    final name = arguments['name'];
    if (name is! String || name.isEmpty) {
      throw const OxToolExecutionError('请提供清单中的准确技能名称。');
    }
    final source = arguments.containsKey('source')
        ? arguments['source']
        : 'skill';
    if (source != 'skill' && source != 'module') {
      throw const OxToolExecutionError('请使用清单返回的 source。');
    }
    final module = source == 'module';
    final isNetworkModule = module && name.startsWith('net:');
    final skill = module
        ? (isNetworkModule
              ? OxNetworkResources.readModuleEntry(name)
              : await OxToolGuides.read(
                  name,
                  includeChatEffect: canDescribeChatEffect?.call() == true,
                ))
        : store.byName(name);
    checkCurrent();
    if (skill == null || !skill.enabled || !skill.hasBody) {
      throw OxToolExecutionError(module ? '该操作说明不存在。' : '该技能不存在、未启用或没有正文。');
    }
    if (module &&
        !isNetworkModule &&
        !OxToolGuides.isCurrent(
          skill,
          includeChatEffect: canDescribeChatEffect?.call() == true,
        )) {
      throw const OxToolExecutionError('操作说明的适用工具已变更，请重新读取。');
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
      if (module) 'source': 'module',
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
