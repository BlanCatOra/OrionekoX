import 'dart:convert';

import 'ox_provider_protocol.dart';

typedef OxAnthropicToolSearchPlan = ({Set<String> names, Set<String> deferred});

abstract final class OxAnthropicToolSearch {
  static const name = 'tool_search_tool_bm25';
  static const declaration = <String, dynamic>{
    'type': 'tool_search_tool_bm25_20251119',
    'name': name,
  };

  // https://platform.claude.com/docs/en/agents-and-tools/tool-use/tool-search-tool#model-compatibility
  static const _supportedModels = {
    'claude-fable-5-2',
    'claude-mythos-5-2',
    'claude-fable-5-1',
    'claude-mythos-5-1',
    'claude-fable-5',
    'claude-mythos-5',
    'claude-opus-5-5',
    'claude-opus-5',
    'claude-sonnet-5-5',
    'claude-sonnet-5',
    'claude-haiku-5-5',
    'claude-opus-4-8',
    'claude-opus-4-7',
    'claude-opus-4-6',
    'claude-sonnet-4-6',
    'claude-opus-4-5-20251101',
    'claude-sonnet-4-5-20250929',
    'claude-haiku-4-5-20251001',
    'claude-opus-4-5',
    'claude-sonnet-4-5',
    'claude-haiku-4-5',
  };

  static const _directTools = {
    'ask_user_question',
    'memory_search',
    'skill_read',
    'workspace_list',
    'workspace_read',
  };

  static OxAnthropicToolSearchPlan? plan(
    String model,
    List<Map<String, dynamic>> tools,
    OxProviderRequestOptions? options,
  ) {
    if (options == null ||
        !options.nativeToolSearch ||
        !_supportedModels.contains(
          model.trim().toLowerCase().split('/').last,
        )) {
      return null;
    }
    final choice = options.toolChoice.trim().toLowerCase();
    if (choice == 'none' || choice == 'any' || choice == 'required') {
      return null;
    }
    final extra = options.decodeExtraBody();
    if (extra.containsKey('tools') ||
        extra.containsKey('tool_choice') ||
        (extra.containsKey('model') && extra['model'] != model)) {
      return null;
    }
    final names = <String>{};
    final deferred = <String>{};
    for (final tool in tools) {
      final function = tool['function'];
      final toolName = function is Map ? function['name'] : null;
      if (toolName is! String ||
          toolName.isEmpty ||
          toolName == name ||
          !names.add(toolName)) {
        return null;
      }
      if (!_directTools.contains(toolName)) deferred.add(toolName);
    }
    return deferred.isEmpty ? null : (names: names, deferred: deferred);
  }

  static bool isSearchBlock(Map block) =>
      block['type'] == 'tool_search_tool_result' ||
      (block['type'] == 'server_tool_use' && block['name'] == name);

  static Map<String, dynamic> completeBlock(
    Map<String, dynamic> block,
    String arguments,
  ) {
    if (block['type'] != 'server_tool_use') return block;
    Object? input = block['input'] ?? const <String, dynamic>{};
    if (arguments.isNotEmpty) {
      try {
        input = jsonDecode(arguments);
      } on FormatException {
        throw const FormatException('无法解析服务商的工具搜索参数。');
      }
    }
    if (input is! Map) {
      throw const FormatException('无法解析服务商的工具搜索参数。');
    }
    return {...block, 'input': input};
  }

  static Set<String> discoveredNames(
    Iterable<Map> blocks,
    Set<String> allowedNames,
  ) {
    const invalid = FormatException('服务商返回的工具搜索结果不完整或无效。');
    final pending = <String>{};
    final searches = <String>{};
    final discovered = <String>{};
    for (final block in blocks.where(isSearchBlock)) {
      if (block['type'] == 'server_tool_use') {
        final id = block['id'];
        if (id is! String ||
            id.isEmpty ||
            block['input'] is! Map ||
            !searches.add(id)) {
          throw invalid;
        }
        pending.add(id);
        continue;
      }
      final id = block['tool_use_id'];
      final content = block['content'];
      if (id is! String || !pending.remove(id) || content is! Map) {
        throw invalid;
      }
      if (content['type'] == 'tool_search_tool_result_error') continue;
      final references = content['tool_references'];
      if (content['type'] != 'tool_search_tool_search_result' ||
          references is! List) {
        throw invalid;
      }
      for (final reference in references) {
        final tool = reference is Map && reference['type'] == 'tool_reference'
            ? reference['tool_name']
            : null;
        if (tool is! String || !allowedNames.contains(tool)) {
          throw const FormatException('服务商引用了未获准的工具。');
        }
        discovered.add(tool);
      }
    }
    if (pending.isNotEmpty) throw invalid;
    return discovered;
  }
}
