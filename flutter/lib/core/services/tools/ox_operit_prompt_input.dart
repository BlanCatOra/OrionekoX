import 'ox_operit_prompt_family.dart';

/// 输入阶段共用上下文。后续历史准备只接收最终的输入正文。
class OxOperitPromptInput {
  OxOperitPromptInput(String chatId, String text)
    : _payload = {
        'chatId': chatId,
        'functionType': null,
        'promptFunctionType': null,
        'useEnglish': null,
        'rawInput': text,
        'processedInput': text,
        'chatHistory': const [],
        'preparedHistory': const [],
        'systemPrompt': null,
        'toolPrompt': null,
        'modelParameters': const [],
        'availableTools': const [],
        'metadata': const <String, dynamic>{},
      };

  final Map<String, dynamic> _payload;

  String get processedInput => _payload['processedInput'] as String;

  Map<String, dynamic> event({
    required String stage,
    required String packageId,
    required String hookId,
  }) => oxOperitPromptEvent(
    stage: stage,
    packageId: packageId,
    hookId: hookId,
    payload: _payload,
  );

  void apply(Object? value) {
    if (value is String) {
      _payload['processedInput'] = value;
      return;
    }
    if (value is! Map<String, dynamic>) return;
    for (final key in [
      'rawInput',
      'processedInput',
      'systemPrompt',
      'toolPrompt',
    ]) {
      if (value[key] case final String text when text.trim().isNotEmpty) {
        _payload[key] = text;
      }
    }
    for (final key in ['chatHistory', 'preparedHistory']) {
      if (value[key] case final List turns) {
        _payload[key] = [
          for (final turn in turns.whereType<Map<String, dynamic>>())
            ?_readTurn(turn),
        ];
      }
    }
    if (value['availableTools'] case final List tools) {
      _payload['availableTools'] = tools
          .whereType<Map<String, dynamic>>()
          .toList();
    }
    if (value['metadata'] case final Map<String, dynamic> metadata) {
      _payload['metadata'] = {...(_payload['metadata'] as Map), ...metadata};
    }
  }

  static Map<String, dynamic>? _readTurn(Map<String, dynamic> turn) {
    final kind = turn['kind'];
    if (kind is! String) return null;
    final name = kind.trim().toUpperCase();
    if (!const {
      'SYSTEM',
      'USER',
      'ASSISTANT',
      'TOOL_CALL',
      'TOOL_RESULT',
      'SUMMARY',
    }.contains(name)) {
      return null;
    }
    final tool = turn['toolName'], metadata = turn['metadata'];
    return {
      'kind': name,
      'content': turn['content'] is String ? turn['content'] : '',
      'toolName': tool is String && tool.trim().isNotEmpty ? tool : null,
      'metadata': metadata is Map<String, dynamic> ? metadata : const {},
    };
  }
}
