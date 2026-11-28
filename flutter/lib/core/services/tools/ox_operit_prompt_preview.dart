import 'dart:convert';

import 'ox_operit_tool_prompt.dart';

class OxOperitPromptSample {
  const OxOperitPromptSample._(this.messages, this.model, this.tools);

  final List<Map<String, dynamic>> messages;
  final String? model;
  final List<Map<String, dynamic>> tools;

  static OxOperitPromptSample parse(String input, {required bool json}) {
    const maxBytes = 4 * 1024 * 1024;
    if (input.length > maxBytes || utf8.encode(input).length > maxBytes) {
      throw const FormatException('样本超过 4 MiB。');
    }
    if (input.trim().isEmpty) {
      throw const FormatException('请填写样本消息。');
    }
    if (!json) {
      final lines = const LineSplitter()
          .convert(input)
          .where((line) => line.trim().isNotEmpty)
          .toList();
      if (lines.length.isEven) {
        throw const FormatException('请按用户、助手交替填写，最后一行是用户消息。');
      }
      return OxOperitPromptSample._(
        [
          for (var i = 0; i < lines.length; i++)
            {'role': i.isEven ? 'user' : 'assistant', 'content': lines[i]},
        ],
        null,
        const [],
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(input);
    } on FormatException {
      throw const FormatException('JSON 格式无效，请检查样本。');
    }
    final request = decoded is Map<String, dynamic> ? decoded : null;
    final messages = request == null ? decoded : request['messages'];
    if (messages is! List ||
        messages.isEmpty ||
        messages.any((row) {
          if (row is! Map<String, dynamic> || row['role'] is! String) {
            return true;
          }
          final content = row['content'];
          return content != null && content is! String && content is! List;
        })) {
      throw const FormatException('请粘贴带 role 的消息数组或包含 messages 的请求 JSON。');
    }
    final model = request?['model'];
    final tools = request?['tools'] ?? const [];
    if ((model != null && model is! String) ||
        tools is! List ||
        tools.any((tool) => tool is! Map<String, dynamic>)) {
      throw const FormatException('model 需要文本，tools 需要对象数组。');
    }
    return OxOperitPromptSample._(
      messages.cast<Map<String, dynamic>>(),
      model as String?,
      tools.cast<Map<String, dynamic>>(),
    );
  }
}

enum OxOperitPromptChange { kept, rewritten, added }

typedef OxOperitPromptPreviewMessage = ({
  Map<String, dynamic> message,
  OxOperitPromptChange change,
});

typedef OxOperitPromptChanges = ({
  int kept,
  int rewritten,
  int removed,
  int added,
  bool reordered,
});

class OxOperitPromptPreview {
  OxOperitPromptPreview(
    List<Map<String, dynamic>> input,
    List<Map<String, dynamic>> output,
    Expando<Map<String, dynamic>> rewrittenFrom, {
    this.tools,
  }) {
    final remaining = Map<Map<String, dynamic>, int>.identity();
    for (final (index, row) in input.indexed) {
      remaining[row] = index;
    }
    final results = <OxOperitPromptPreviewMessage>[];
    var kept = 0, rewritten = 0, added = 0, previousIndex = -1;
    var reordered = false;
    for (final message in output) {
      final original = rewrittenFrom[message] ?? message;
      final index = remaining.remove(original);
      final OxOperitPromptChange change;
      if (index == null) {
        added++;
        change = OxOperitPromptChange.added;
      } else {
        reordered = reordered || index < previousIndex;
        previousIndex = index;
        if (identical(message, original) ||
            jsonEncode(message) == jsonEncode(original)) {
          kept++;
          change = OxOperitPromptChange.kept;
        } else {
          rewritten++;
          change = OxOperitPromptChange.rewritten;
        }
      }
      results.add((message: message, change: change));
    }
    messages = List.unmodifiable(results);
    removed = List.unmodifiable(input.where(remaining.containsKey));
    changes = (
      kept: kept,
      rewritten: rewritten,
      removed: removed.length,
      added: added,
      reordered: reordered,
    );
  }

  late final List<OxOperitPromptPreviewMessage> messages;
  late final List<Map<String, dynamic>> removed;
  late final OxOperitPromptChanges changes;
  final OxOperitToolPromptResult? tools;
}
