import '../device_usage/ox_device_usage_sharing.dart';
import 'ox_agent_accounts_tool.dart';
import 'ox_credential_request_tool.dart';
import 'ox_chat_effect_tool.dart';
import 'ox_agent_activity_tool.dart';
import 'ox_agent_diary_tool.dart';
import 'ox_agent_reading_tool.dart';
import 'ox_schedule_reminder_tool.dart';
import 'ox_schedule_follow_up_tool.dart';
import 'ox_operit_prompt_family.dart';

typedef OxPromptTextReplacement = void Function(
  List<Map<String, dynamic>> originals,
  Map<String, dynamic> updated,
  String previousText,
);

/// Operit 使用文本轮次。索引指向本次请求的原消息，使保留的附件、工具标识和签名块按原样发送。
class OxOperitPromptHistory {
  static const privateToolResultSummaryKey = '_private_tool_result_summary';

  OxOperitPromptHistory(
    List<Map<String, dynamic>> messages, {
    String? rawInput,
    OxPromptTextReplacement? onTextReplaced,
    Expando<Map<String, dynamic>>? rewrittenFrom,
  }) : this._(
         messages,
         messages,
         rawInput ?? _lastUser(messages),
         const {},
         _MessageReferences(rewrittenFrom),
         onTextReplaced,
       );

  factory OxOperitPromptHistory.beforePreparation(
    List<Map<String, dynamic>> messages, {
    required bool separateCurrentInput,
    String? rawInput,
    OxPromptTextReplacement? onTextReplaced,
    Expando<Map<String, dynamic>>? rewrittenFrom,
  }) {
    final current =
        separateCurrentInput && messages.lastOrNull?['role'] == 'user'
        ? messages.last
        : null;
    return OxOperitPromptHistory._(
      const [],
      current == null ? messages : messages.sublist(0, messages.length - 1),
      rawInput ?? _lastUser(messages),
      const {},
      _MessageReferences(rewrittenFrom),
      onTextReplaced,
      currentInput: current,
      beforeInput: _lastUser(messages),
    );
  }

  OxOperitPromptHistory._(
    this.messages,
    this.chatMessages,
    this.rawInput,
    this.metadata,
    this._references,
    this._onTextReplaced, {
    this._currentInput,
    this._beforeInput,
    this._inputReplacement,
  });
  final List<Map<String, dynamic>> messages, chatMessages;
  final String rawInput;
  final Map<String, dynamic>? _currentInput;
  final String? _beforeInput, _inputReplacement;
  String get systemPrompt => [
    for (final m in messages)
      if (_kind(m) == 'SYSTEM') textContent(m['content']),
  ].join('\n\n');
  final Map<String, dynamic> metadata;
  final _MessageReferences _references;
  final OxPromptTextReplacement? _onTextReplaced;

  List<Map<String, dynamic>> get messagesForPreparation {
    final current = _currentInput;
    final replacement = _inputReplacement;
    if (current != null) {
      return [
        ...chatMessages,
        replacement == null ? current : _withText(current, replacement),
      ];
    }
    if (replacement == null) return chatMessages;
    final next = [...chatMessages];
    _replaceLastUser(next, replacement);
    return next;
  }

  OxOperitPromptHistory withPreparedMessages(
    List<Map<String, dynamic>> prepared,
  ) {
    if (prepared.isEmpty) throw const FormatException('对话预处理移除了全部消息');
    _validateToolPairs(prepared);
    return OxOperitPromptHistory._(
      prepared,
      chatMessages,
      rawInput,
      metadata,
      _references,
      _onTextReplaced,
    );
  }

  static String _lastUser(List<Map<String, dynamic>> messages) => textContent(
    messages.where((m) => m['role'] == 'user').lastOrNull?['content'],
  );

  static String textContent(Object? content) => switch (content) {
    String text => text,
    List parts =>
      parts
          .whereType<Map>()
          .where((p) => p['type'] == 'text')
          .map((p) => p['text'])
          .whereType<String>()
          .join('\n'),
    _ => '',
  };

  static String _kind(Map<String, dynamic> m) => switch (m['role']) {
    'system' || 'developer' => 'SYSTEM',
    'tool' => 'TOOL_RESULT',
    'assistant'
        when m['tool_calls'] is List && (m['tool_calls'] as List).isNotEmpty =>
      'TOOL_CALL',
    'assistant' => 'ASSISTANT',
    'user' => 'USER',
    _ => throw const FormatException('对话预处理无法表示此消息角色'),
  };

  List<Map<String, dynamic>> _turns(List<Map<String, dynamic>> history) => [
    for (final m in history)
      {
        'kind': _kind(m),
        'content': _hookText(m),
        if (m['name'] case final String name) 'toolName': name,
        'metadata': {
          'oxMessageIndex': _references.idFor(m),
          if (m['tool_calls'] case final List calls)
            'toolCalls': calls.map(_hookToolCall).toList(),
          if (m['tool_call_id'] case final String id) 'toolCallId': id,
        },
      },
  ];

  static Object? _hookToolCall(Object? call) {
    if (call is! Map) return call;
    final function = call['function'];
    if (function is Map &&
        (function['name'] == OxAgentDiaryTool.name ||
         function['name'] == OxAgentDiaryTool.readName ||
         function['name'] == OxAgentDiaryTool.visibilityName ||
         function['name'] == OxAgentReadingTool.name ||
         function['name'] == OxAgentAccountsTool.name ||
         function['name'] == OxChatEffectTool.name ||
         function['name'] == OxCredentialRequestTool.name ||
         function['name'] == OxAgentActivityTool.name ||
         function['name'] == OxAgentActivityTool.shareName ||
         function['name'] == OxScheduleReminderTool.name ||
         function['name'] == OxScheduleFollowUpTool.name ||
         function['name'] == oxDeviceUsageToolName)) {
      return {...call, 'function': {...function, 'arguments': '{}'}};
    }
    return call;
  }

  static String _hookText(Map<String, dynamic> message) =>
      (message[privateToolResultSummaryKey] as String?) ?? textContent(message['content']);

  Map<String, dynamic> event({
    required String stage,
    required String sessionId,
    required String hookId,
    required String packageId,
    required String model,
    required List<Map<String, dynamic>> tools,
    OxOperitPromptFamily family = OxOperitPromptFamily.finalize,
    String? composedPrompt,
    Map<String, dynamic> composeMetadata = const {},
    bool beforePreparation = false,
  }) {
    final composing = family == OxOperitPromptFamily.compose;
    final turns = composing ? const [] : _turns(messages);
    final system = composing ? composedPrompt : systemPrompt;
    return oxOperitPromptEvent(
      stage: stage,
      packageId: packageId,
      hookId: hookId,
      payload: {
        'chatId': sessionId,
        'rawInput': composing ? null : rawInput,
        'processedInput': composing
            ? null
            : beforePreparation
            ? _inputReplacement ?? _beforeInput
            : _lastUser(messages),
        'preparedHistory': turns,
        'chatHistory': composing || identical(chatMessages, messages)
            ? turns
            : _turns(chatMessages),
        'metadata': composing ? composeMetadata : metadata,
        'systemPrompt': beforePreparation && system == '' ? null : system,
        'modelParameters': {if (!composing && model.isNotEmpty) 'model': model},
        'availableTools': composing ? const [] : tools,
      },
    );
  }

  OxOperitPromptHistory apply(
    Object? value, {
    bool allowEmptySystemPrompt = false,
    bool allowEmptyMessages = false,
    bool beforePreparation = false,
  }) {
    if (value == null) return this;
    final mutation = switch (value) {
      String s => {'processedInput': s},
      List turns => {
        beforePreparation ? 'chatHistory' : 'preparedHistory': turns,
      },
      Map<String, dynamic> object => object,
      _ => throw const FormatException('对话预处理返回的内容格式无效'),
    };
    List<Map<String, dynamic>> read(
      String key,
      List<Map<String, dynamic>> fallback,
    ) {
      final rows = mutation[key];
      if (rows == null) return [...fallback];
      if (rows is! List) throw const FormatException('预处理历史需要消息列表');
      return [for (final row in rows) _message(row, fallback)];
    }

    final next = read('preparedHistory', messages);
    final chat = mutation['chatHistory'] == null
        ? chatMessages
        : read('chatHistory', chatMessages);
    if (mutation.containsKey('availableTools') ||
        mutation.containsKey('toolPrompt')) {
      throw const FormatException('此预处理请求修改工具清单或工具提示，当前连接仅支持对话和系统提示');
    }
    final system = mutation['systemPrompt'];
    if (system is String &&
        (allowEmptySystemPrompt || system.trim().isNotEmpty)) {
      final previous = next.where((m) => _kind(m) == 'SYSTEM').toList();
      final oldSystem = previous
          .map((m) => textContent(m['content']))
          .join('\n\n');
      if (oldSystem != system) {
        next.removeWhere((m) => _kind(m) == 'SYSTEM');
        if (system.isNotEmpty) {
          final updated = <String, dynamic>{
            'role': 'system',
            'content': system,
          };
          _onTextReplaced?.call(previous, updated, oldSystem);
          if (previous.isNotEmpty) {
            _references.recordRewrite(previous.first, updated);
          }
          next.insert(0, updated);
        }
      }
    }
    final processed = mutation['processedInput'];
    final replacement = processed is String && processed.trim().isNotEmpty
        ? processed
        : null;
    if (!beforePreparation && replacement != null) {
      _replaceLastUser(next, replacement);
    }
    if (!beforePreparation && !allowEmptyMessages && next.isEmpty) {
      throw const FormatException('对话预处理移除了全部消息');
    }
    _validateToolPairs(next);
    if (mutation['chatHistory'] != null) _validateToolPairs(chat);
    final raw = mutation['rawInput'];
    final extra = mutation['metadata'];
    return OxOperitPromptHistory._(
      next,
      chat,
      raw is String && raw.isNotEmpty ? raw : rawInput,
      {...metadata, if (extra is Map<String, dynamic>) ...extra},
      _references,
      _onTextReplaced,
      currentInput: _currentInput,
      beforeInput: _beforeInput,
      inputReplacement: beforePreparation
          ? replacement ?? _inputReplacement
          : null,
    );
  }

  void _replaceLastUser(
    List<Map<String, dynamic>> messages,
    String replacement,
  ) {
    final index = messages.lastIndexWhere((m) => m['role'] == 'user');
    if (index < 0) {
      messages.add({'role': 'user', 'content': replacement});
    } else {
      messages[index] = _withText(messages[index], replacement);
    }
  }

  Map<String, dynamic> _message(
    Object? row,
    List<Map<String, dynamic>> fallback,
  ) {
    if (row is! Map) throw const FormatException('预处理历史中包含无效消息');
    final kind = row['kind'], content = row['content'] ?? '';
    if (content is! String) throw const FormatException('预处理消息正文需要文本');
    final metadata = row['metadata'];
    final index = metadata is Map ? metadata['oxMessageIndex'] : null;
    final origin = _references.get(index);
    if (origin != null && _kind(origin) == kind) {
      if (origin.containsKey(privateToolResultSummaryKey)) return origin;
      return _withText(origin, content);
    }
    // 一些包返回重新构造的对象。有唯一对应项时也保留其附件和工具元数据。
    final matches = fallback.where(
      (m) => _kind(m) == kind && _hookText(m) == content,
    );
    if (matches.length == 1) return matches.first;
    final role = switch (kind) {
      'SYSTEM' || 'SUMMARY' => 'system',
      'USER' => 'user',
      'ASSISTANT' => 'assistant',
      'TOOL_CALL' ||
      'TOOL_RESULT' => throw const FormatException('预处理后的工具消息缺少原始调用标识'),
      _ => throw const FormatException('预处理后的消息类型无效'),
    };
    if (matches.any(
      (m) =>
          m['content'] is List ||
          m.containsKey('images') ||
          m.containsKey('content_blocks'),
    )) {
      throw const FormatException('预处理后的消息无法匹配原附件或签名区块');
    }
    return {'role': role, 'content': content};
  }

  Map<String, dynamic> _withText(Map<String, dynamic> message, String text) {
    final updated = replaceText(message, text);
    if (identical(updated, message)) return message;
    final content = message['content'];
    if (content is! List) {
      _onTextReplaced?.call([message], updated, textContent(content));
    }
    return _references.recordRewrite(message, updated);
  }

  static Map<String, dynamic> replaceText(
    Map<String, dynamic> message,
    String text,
  ) {
    final content = message['content'];
    if (textContent(content) == text) return message;
    if (message.containsKey('content_blocks')) {
      throw const FormatException('带有签名区块的消息需要保留原文');
    }
    if (content is! List) return {...message, 'content': text};
    final parts = <Object?>[];
    var replaced = false;
    for (final part in content) {
      if (part is Map && part['type'] == 'text') {
        if (!replaced) parts.add({...part, 'text': text});
        replaced = true;
      } else {
        parts.add(part);
      }
    }
    if (!replaced) parts.insert(0, {'type': 'text', 'text': text});
    return {...message, 'content': parts};
  }

  static void _validateToolPairs(List<Map<String, dynamic>> messages) {
    final pending = <String>{};
    for (final m in messages) {
      if (m['role'] == 'tool') {
        if (!pending.remove(m['tool_call_id'])) {
          throw const FormatException('预处理后的工具结果缺少对应调用');
        }
      } else {
        if (pending.isNotEmpty) throw const FormatException('预处理后的工具调用缺少对应结果');
        if (m['tool_calls'] case final List calls) {
          for (final call in calls.whereType<Map>()) {
            if (call['id'] case final String id) pending.add(id);
          }
        }
      }
    }
    if (pending.isNotEmpty) throw const FormatException('预处理后的工具调用缺少对应结果');
  }
}

class _MessageReferences {
  _MessageReferences(this.rewrittenFrom);

  final Expando<Map<String, dynamic>>? rewrittenFrom;
  final _messages = <Map<String, dynamic>>[];
  final _ids = Map<Map<String, dynamic>, int>.identity();

  Map<String, dynamic> recordRewrite(
    Map<String, dynamic> previous,
    Map<String, dynamic> updated,
  ) {
    final origins = rewrittenFrom;
    if (origins != null) origins[updated] = origins[previous] ?? previous;
    return updated;
  }

  int idFor(Map<String, dynamic> message) => _ids.putIfAbsent(message, () {
    _messages.add(message);
    return _messages.length - 1;
  });
  Map<String, dynamic>? get(Object? index) =>
      index is int && index >= 0 && index < _messages.length
      ? _messages[index]
      : null;
}
