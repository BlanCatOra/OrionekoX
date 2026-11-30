import 'dart:convert';

import '../tools/ox_tool_registry.dart';
import 'ox_provider_protocol.dart';

const _searchCall = 'tool_search_call';
const _functionCall = 'function_call';
const _goalLimit = 512;
const _invalidRound = FormatException('无法核对 Responses 工具续轮，请重新发送。');
final _functionName = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final _responseId = RegExp(r'^resp_[A-Za-z0-9_-]{1,123}$');
final _callId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

typedef _Tool = ({
  Map<String, dynamic> definition,
  OxToolRegistration registration,
  String wire,
});

/// 本轮可对服务商披露的定义，使用现有 Responses 函数声明。
final class OxResponsesToolSearchPlan {
  OxResponsesToolSearchPlan._(this._tools);

  static const _declaration = {
    'type': 'tool_search',
    'execution': 'client',
    'description':
        'Find authorized app tools for a task. Include an exact '
        'tool name from OX.md when available.',
    'parameters': {
      'type': 'object',
      'properties': {
        'goal': {'type': 'string', 'minLength': 1, 'maxLength': _goalLimit},
      },
      'required': ['goal'],
      'additionalProperties': false,
    },
  };

  static final _model = RegExp(r'^gpt-(\d+)(?:\.(\d+))?(?:-[a-z0-9.-]+)?$');
  static final _word = RegExp(
    r'[\p{Script=Han}]+|[\p{L}\p{N}]+',
    unicode: true,
  );
  static final _han = RegExp(r'^\p{Script=Han}', unicode: true);
  static const _commonWords = {
    'an',
    'and',
    'app',
    'available',
    'find',
    'for',
    'get',
    'in',
    'of',
    'the',
    'to',
    'tool',
    'tools',
    'use',
    'with',
    '工具',
    '可用',
    '查找',
  };
  static const _ownedFields = {
    'tools',
    'tool_choice',
    'previous_response_id',
    'conversation',
  };

  final Map<String, _Tool> _tools;

  static bool enabledFor(String model, OxProviderRequestOptions? options) {
    if (options == null || !options.responsesToolSearch) return false;
    final name = model.trim().toLowerCase().split('/').last;
    if (name == 'gpt-5.4-nano' || name.startsWith('gpt-5.4-nano-')) {
      return false;
    }
    final match = _model.firstMatch(name);
    final major = int.tryParse(match?.group(1) ?? '') ?? 0;
    final minor = int.tryParse(match?.group(2) ?? '') ?? 0;
    if (major < 5 || (major == 5 && minor < 4)) return false;
    if (!const {'', 'auto'}.contains(options.toolChoice.trim())) return false;
    final extra = options.decodeExtraBody();
    // HTTP 的 previous_response_id 需要上游保留响应。显式关闭存储时沿用常规请求。
    return !extra.keys.any(_ownedFields.contains) &&
        (!extra.containsKey('store') || extra['store'] == true) &&
        (!extra.containsKey('model') || extra['model'] == model) &&
        extra['background'] != true &&
        (!extra.containsKey('parallel_tool_calls') ||
            extra['parallel_tool_calls'] == false);
  }

  static OxResponsesToolSearchPlan? fromRequest(
    Map<String, dynamic> request,
    Map<String, OxToolSpec> offered,
  ) {
    final declarations = request['tools'];
    if (declarations is! List || declarations.length != offered.length) {
      return null;
    }
    final tools = <String, _Tool>{};
    for (final definition in declarations) {
      if (definition is! Map<String, dynamic> ||
          definition['type'] != 'function' ||
          definition['name'] is! String) {
        return null;
      }
      final name = definition['name'] as String;
      final spec = offered[name];
      if (!_functionName.hasMatch(name) ||
          spec == null ||
          !spec.enabled ||
          spec.policy == OxToolPolicy.deny ||
          tools.containsKey(name)) {
        return null;
      }
      tools[name] = (
        definition: definition,
        registration: spec.registration,
        wire: jsonEncode(definition),
      );
    }
    if (tools.keys.every(oxEagerToolsForSearch.contains)) return null;
    return OxResponsesToolSearchPlan._(tools);
  }

  static Set<String> _terms(String value) => {
    for (final word
        in _word
            .allMatches(value.toLowerCase())
            .map((match) => match.group(0)!))
      ..._wordTerms(word),
  }..removeAll(_commonWords);

  static Iterable<String> _wordTerms(String word) sync* {
    if (word.length < 2) return;
    yield word;
    if (!_han.hasMatch(word)) return;
    final chars = word.runes.toList();
    for (var i = 1; i < chars.length; i++) {
      yield String.fromCharCodes([chars[i - 1], chars[i]]);
    }
  }

  List<String> _search(String goal, Set<String> knownNames) {
    final text = goal.toLowerCase();
    final exact = text.split(RegExp(r'[^a-z0-9_-]+')).toSet();
    final named =
        _tools.keys
            .where(
              (name) =>
                  exact.contains(name.toLowerCase()) &&
                  !knownNames.contains(name),
            )
            .toList()
          ..sort();
    if (named.isNotEmpty) return named.take(5).toList();
    final terms = _terms(text);
    final matches = <({String name, int score})>[];
    for (final entry in _tools.entries) {
      final name = entry.key;
      if (knownNames.contains(name)) continue;
      final description = entry.value.definition['description'];
      final nameScore = _terms(name).intersection(terms).length;
      final descriptionScore = description is String
          ? _terms(description).intersection(terms).length
          : 0;
      final score = nameScore * 8 + descriptionScore;
      if (score > 0) matches.add((name: name, score: score));
    }
    matches.sort((a, b) {
      final score = b.score.compareTo(a.score);
      return score == 0 ? a.name.compareTo(b.name) : score;
    });
    return [for (final match in matches.take(5)) match.name];
  }
}

final class OxResponsesToolSearchRound {
  OxProviderResponseBoundary? _start, _end;
  bool _duplicate = false;

  void observe(OxProviderResponseBoundary boundary) {
    if (_end != null || (!boundary.completed && _start != null)) {
      _duplicate = true;
    } else if (boundary.completed) {
      _end = boundary;
    } else {
      _start = boundary;
    }
  }
}

typedef _PendingResult = ({String callId, Map<String, _Tool>? found});

/// 一个聊天轮次内的 Responses 链，续接只发送本次等待的结果。
final class OxResponsesToolSearchTurn {
  OxResponsesToolSearchTurn(OxResponsesToolSearchPlan first)
    : _exposed = {
        for (final entry in first._tools.entries)
          if (oxEagerToolsForSearch.contains(entry.key)) entry.key: entry.value,
      },
      _initialTools = [
        for (final entry in first._tools.entries)
          if (oxEagerToolsForSearch.contains(entry.key)) entry.value.definition,
        OxResponsesToolSearchPlan._declaration,
      ];

  static const authorizationChanged = FormatException('工具搜索授权已更改，请重新发送。');

  final Map<String, _Tool> _exposed;
  final List<Map<String, dynamic>> _initialTools;
  final _responseIds = <String>{};
  final _callIds = <String>{};
  String? _previousId;
  List<_PendingResult> _pending = const [];

  bool get hasPendingResults => _pending.isNotEmpty;

  OxResponsesToolSearchRound prepare(
    Map<String, dynamic> body,
    OxResponsesToolSearchPlan plan,
  ) {
    if (_exposed.entries.any(
      (entry) => !_sameTool(plan._tools[entry.key], entry.value),
    )) {
      throw authorizationChanged;
    }
    final input = (body['input'] as List).cast<Map<String, dynamic>>();
    if (_previousId case final parent?) {
      final waiting = {
        for (final result in _pending)
          if (result.found == null) result.callId,
      };
      final outputs = <String, Map<String, dynamic>>{};
      for (final item in input) {
        if (item['type'] != 'function_call_output') continue;
        final id = item['call_id'];
        if (id is! String || !waiting.contains(id)) continue;
        if (outputs.containsKey(id)) throw _invalidRound;
        outputs[id] = item;
      }
      if (outputs.length != waiting.length || _pending.isEmpty) {
        throw _invalidRound;
      }
      body['previous_response_id'] = parent;
      body['input'] = [
        for (final result in _pending)
          if (result.found case final found?)
            {
              'type': 'tool_search_output',
              'execution': 'client',
              'call_id': result.callId,
              'status': 'completed',
              'tools': [
                for (final entry in found.entries)
                  {..._expose(entry, plan).definition, 'defer_loading': true},
              ],
            }
          else
            outputs[result.callId]!,
      ];
    } else {
      // 识别服务端重放的历史调用标识。
      for (final item in input) {
        if (item['type'] == _functionCall && item['call_id'] is String) {
          _callIds.add(item['call_id'] as String);
        }
      }
    }
    body['tools'] = _initialTools;
    body['store'] = true;
    body['parallel_tool_calls'] = false;
    return OxResponsesToolSearchRound();
  }

  static bool _sameTool(_Tool? current, _Tool expected) =>
      current?.registration == expected.registration &&
      current?.wire == expected.wire;

  _Tool _expose(
    MapEntry<String, _Tool> expected,
    OxResponsesToolSearchPlan plan,
  ) {
    final tool = plan._tools[expected.key];
    if (!_sameTool(tool, expected.value)) throw authorizationChanged;
    return _exposed[expected.key] = expected.value;
  }

  List<OxProviderToolCallDelta> complete(
    OxResponsesToolSearchRound round,
    OxResponsesToolSearchPlan plan,
  ) {
    final end = round._end;
    final response = end?.response;
    final id = response?['id'];
    final start = round._start?.response;
    final output = response?['output'];
    if (round._duplicate ||
        id is! String ||
        !_responseId.hasMatch(id) ||
        !_responseIds.add(id) ||
        response?['status'] != 'completed' ||
        response?['previous_response_id'] != _previousId ||
        output is! List ||
        (end!.streamed &&
            (start?['id'] != id ||
                start?['previous_response_id'] != _previousId))) {
      throw _invalidRound;
    }
    final calls = <OxProviderToolCallDelta>[];
    final pending = <_PendingResult>[];
    final knownNames = _exposed.keys.toSet();
    for (var index = 0; index < output.length; index++) {
      final item = output[index];
      if (item is! Map) throw _invalidRound;
      final type = item['type'];
      if (type != _searchCall && type != _functionCall) continue;
      final callId = item['call_id'];
      if (callId is! String ||
          !_callId.hasMatch(callId) ||
          !_callIds.add(callId)) {
        throw _invalidRound;
      }
      if (type == _searchCall) {
        final arguments = item['arguments'];
        final goal = arguments is Map ? arguments['goal'] : null;
        if (item['execution'] != 'client' ||
            item['status'] != 'completed' ||
            arguments is! Map ||
            arguments.length != 1 ||
            goal is! String ||
            goal.trim().isEmpty ||
            goal.runes.length > _goalLimit ||
            callId.length > 64) {
          throw _invalidRound;
        }
        final found = plan._search(goal, knownNames);
        knownNames.addAll(found);
        pending.add((
          callId: callId,
          found: {for (final name in found) name: plan._tools[name]!},
        ));
      } else {
        final status = item['status'];
        final name = item['name'];
        final namespace = item['namespace'];
        final arguments = item['arguments'];
        if (name is! String ||
            !_exposed.containsKey(name) ||
            (namespace != null && namespace != name) ||
            (status != null && status != 'completed') ||
            arguments is! String ||
            arguments.isEmpty) {
          throw _invalidRound;
        }
        calls.add(
          OxProviderToolCallDelta(
            index: index,
            id: callId,
            name: name,
            arguments: arguments,
            replaceArguments: true,
          ),
        );
        pending.add((callId: callId, found: null));
      }
    }
    if (pending.isNotEmpty && response?['store'] == false) {
      throw const FormatException('此接口未保留 Responses 响应，无法续接工具搜索。');
    }
    _previousId = id;
    _pending = pending;
    return calls;
  }
}
