import 'package:flutter/foundation.dart' show listEquals, mapEquals;

import 'ox_operit_prompt_family.dart';

typedef OxOperitToolPromptChanges = ({
  int kept,
  int rewritten,
  int removed,
  bool reordered,
  int failed,
});

typedef OxOperitToolPromptResult = ({
  List<Map<String, dynamic>> declarations,
  List<String> removedNames,
  OxOperitToolPromptChanges changes,
});

/// 在宿主已授权的原生工具范围内转换 Operit ToolPromptItem。
class OxOperitToolPrompt {
  OxOperitToolPrompt(List<Map<String, dynamic>> tools)
    : _original = _namedTools(tools),
      _declarations = tools;

  final Map<String, Map<String, dynamic>> _original;
  List<Map<String, dynamic>> _declarations;
  List<Map<String, dynamic>> get declarations => _declarations;
  String? _toolPrompt;
  final _metadata = <String, dynamic>{};
  int failed = 0;

  static Map<String, dynamic>? function(Map<String, dynamic> declaration) {
    if (declaration case {
      'type': 'function',
      'function': Map<String, dynamic> function,
    }) {
      return function;
    }
    // 试跑也接受采用扁平函数声明的请求。
    if (declaration['type'] == 'function' || declaration['type'] == null) {
      if (declaration['name'] is String) return declaration;
    }
    return null;
  }

  static String? nameOf(Map<String, dynamic> declaration) =>
      switch (function(declaration)?['name']) {
        final String name when name.isNotEmpty => name,
        _ => null,
      };

  static Map<String, Map<String, dynamic>> _namedTools(
    List<Map<String, dynamic>> tools,
  ) => {for (final tool in tools) ?nameOf(tool): tool};

  static Map<String, dynamic>? _schema(Map<String, dynamic> function) {
    final schema = function['parameters'] ?? function['input_schema'];
    return schema is Map<String, dynamic> ? schema : null;
  }

  static List<Map<String, dynamic>> parameterItems(
    Map<String, dynamic> function,
  ) {
    final schema = _schema(function);
    final properties = schema?['properties'];
    final required = schema?['required'];
    if (properties is! Map<String, dynamic>) return const [];
    return [
      for (final entry in properties.entries)
        if (entry.value case final Map<String, dynamic> field)
          {
            'name': entry.key,
            'description': field['description'] is String
                ? field['description']
                : '',
            if (field['type'] is String) 'type': field['type'],
            'required': required is List && required.contains(entry.key),
            if (field['default'] != null)
              'default': field['default'].toString(),
          },
    ];
  }

  Map<String, dynamic> event({
    required String sessionId,
    required String packageId,
    required String hookId,
  }) {
    const stage = 'filter_tool_call_tools';
    return {
      ...oxOperitPromptEvent(
        stage: stage,
        packageId: packageId,
        hookId: hookId,
        payload: {
          'chatId': sessionId,
          'functionType': 'CHAT',
          'promptFunctionType': 'CHAT',
          'useEnglish': false,
          'chatHistory': const [],
          'preparedHistory': const [],
          'toolPrompt': _toolPrompt,
          'modelParameters': const [],
          'availableTools': [
            for (final entry in _namedTools(declarations).entries)
              _item(entry.key, function(entry.value)!),
          ],
          'metadata': _metadata,
        },
      ),
      'containerPackageName': packageId,
      'pluginId': hookId,
    };
  }

  static Map<String, dynamic> _item(
    String name,
    Map<String, dynamic> function,
  ) => {
    'categoryName': '',
    'name': name,
    'description': function['description'] is String
        ? function['description']
        : '',
    'parameters': '',
    'details': '',
    'notes': '',
    'parametersStructured': parameterItems(function),
  };

  void exclude(Set<String> names) {
    _declarations = [
      for (final tool in declarations)
        if (!names.contains(nameOf(tool))) tool,
    ];
  }

  void apply(Object? result) {
    if (result is String) {
      _toolPrompt = result;
      return;
    }
    if (result is! Map<String, dynamic>) return;
    if (result['toolPrompt'] case final String value
        when value.trim().isNotEmpty) {
      _toolPrompt = value;
    }
    if (result['metadata'] case final Map<String, dynamic> metadata) {
      _metadata.addAll(metadata);
    }
    if (result['availableTools'] case final List items) {
      final current = _namedTools(declarations);
      final selected = <String, Map<String, dynamic>>{};
      var hasToolItem = false;
      for (final item in items) {
        if (item
            case final Map<String, dynamic> tool && {'name': final String name}
            when name.isNotEmpty) {
          hasToolItem = true;
          final base = current[name] ?? _original[name];
          if (base != null) {
            selected.putIfAbsent(name, () => _withDescriptions(base, tool));
          }
        }
      }
      if (items.isEmpty || hasToolItem) {
        _declarations = [
          ...selected.values,
          ...declarations.where((tool) => nameOf(tool) == null),
        ];
      }
    }
  }

  static Map<String, dynamic> _withDescriptions(
    Map<String, dynamic> declaration,
    Map<String, dynamic> item,
  ) {
    final original = function(declaration)!;
    final updated = {...original};
    if (item['description'] case final String description
        when description != (original['description'] ?? '')) {
      updated['description'] = description;
    }

    final schema = _schema(original);
    if (schema?['properties'] case final Map<String, dynamic> properties
        when item['parametersStructured'] is List) {
      final descriptions = <String, String>{
        for (final entry in item['parametersStructured'] as List)
          if (entry case {
            'name': final String name,
            'description': final String text,
          })
            name: text,
      };
      final fields = {...properties};
      for (final entry in descriptions.entries) {
        if (fields[entry.key] case final Map<String, dynamic> field
            when entry.value != (field['description'] ?? '')) {
          fields[entry.key] = {...field, 'description': entry.value};
        }
      }
      if (!mapEquals(fields, properties)) {
        updated[original.containsKey('parameters')
            ? 'parameters'
            : 'input_schema'] = {
          ...schema!,
          'properties': fields,
        };
      }
    }
    if (mapEquals(original, updated)) return declaration;
    return identical(original, declaration)
        ? updated
        : {...declaration, 'function': updated};
  }

  OxOperitToolPromptResult get result {
    final current = _namedTools(declarations);
    final removed = _original.keys.where((name) => !current.containsKey(name));
    final rewritten = current.keys.where((name) {
      final before = function(_original[name]!)!;
      final after = function(current[name]!)!;
      if (identical(before, after)) return false;
      return before['description'] != after['description'] ||
          !listEquals(
            parameterItems(before)
                .map((field) => field['description'])
                .toList(),
            parameterItems(after).map((field) => field['description']).toList(),
          );
    }).length;
    return (
      declarations: List.unmodifiable(declarations),
      removedNames: List.unmodifiable(removed),
      changes: (
        kept: current.length - rewritten,
        rewritten: rewritten,
        removed: _original.length - current.length,
        reordered: !listEquals(
          _original.keys.where(current.containsKey).toList(),
          current.keys.toList(),
        ),
        failed: failed,
      ),
    );
  }
}
