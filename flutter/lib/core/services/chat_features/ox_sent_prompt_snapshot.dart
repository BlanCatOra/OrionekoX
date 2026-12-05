import 'dart:convert';

/// 单条已发送给模型的消息摘要（已脱敏，不含二进制 base64 载荷）。
class OxSentPromptMessage {
  const OxSentPromptMessage({
    required this.role,
    required this.text,
    this.name = '',
    this.toolCallId = '',
    this.toolCallsSummary = const <String>[],
    this.mediaPlaceholders = const <String>[],
  });

  final String role;
  final String text;
  final String name;
  final String toolCallId;
  final List<String> toolCallsSummary;
  final List<String> mediaPlaceholders;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'role': role,
        'text': text,
        if (name.isNotEmpty) 'name': name,
        if (toolCallId.isNotEmpty) 'toolCallId': toolCallId,
        if (toolCallsSummary.isNotEmpty) 'toolCallsSummary': toolCallsSummary,
        if (mediaPlaceholders.isNotEmpty)
          'mediaPlaceholders': mediaPlaceholders,
      };

  static OxSentPromptMessage? read(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final role = map['role'];
    final text = map['text'];
    if (role is! String || text is! String) return null;
    return OxSentPromptMessage(
      role: role,
      text: text,
      name: map['name'] is String ? map['name'] as String : '',
      toolCallId:
          map['toolCallId'] is String ? map['toolCallId'] as String : '',
      toolCallsSummary: map['toolCallsSummary'] is List
          ? List<String>.unmodifiable(
              (map['toolCallsSummary'] as List).whereType<String>(),
            )
          : const <String>[],
      mediaPlaceholders: map['mediaPlaceholders'] is List
          ? List<String>.unmodifiable(
              (map['mediaPlaceholders'] as List).whereType<String>(),
            )
          : const <String>[],
    );
  }
}

/// 每次首轮请求实际发送给上游模型的完整提示词快照（已脱敏与限长）。
class OxSentPromptSnapshot {
  const OxSentPromptSnapshot({
    required this.protocol,
    required this.model,
    required this.capturedAtIso,
    required this.systemPrompts,
    required this.messages,
    required this.toolNames,
    required this.toolSchemaCount,
    required this.truncated,
    required this.totalChars,
    required this.sanitizedRequestJson,
  });

  static const int maxJsonChars = 120000;
  static const int maxSectionChars = 48000;

  final String protocol;
  final String model;
  final String capturedAtIso;
  final List<String> systemPrompts;
  final List<OxSentPromptMessage> messages;
  final List<String> toolNames;
  final int toolSchemaCount;
  final bool truncated;
  final int totalChars;
  final String sanitizedRequestJson;

  factory OxSentPromptSnapshot.fromRequestBody({
    required String protocol,
    required String model,
    required Map<String, dynamic> requestBody,
    DateTime? capturedAt,
  }) {
    final sanitized = _sanitizeValue(requestBody) as Map<String, dynamic>;
    final systems = <String>[];
    final parsedMessages = <OxSentPromptMessage>[];
    final toolNames = <String>[];
    var toolSchemaCount = 0;
    var truncated = false;

    String capText(String value) {
      if (value.length <= maxSectionChars) return value;
      truncated = true;
      return '${value.substring(0, maxSectionChars)}\n... [已截断，原长 ${value.length} 字符]';
    }

    // 1. 提取工具列表
    final rawTools = sanitized['tools'];
    if (rawTools is List) {
      for (final item in rawTools) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final fnDecls =
            map['functionDeclarations'] ?? map['function_declarations'];
        if (fnDecls is List) {
          for (final decl in fnDecls) {
            if (decl is Map && decl['name'] is String) {
              toolNames.add(decl['name'] as String);
              toolSchemaCount++;
            }
          }
          continue;
        }
        toolSchemaCount++;
        final fn = map['function'];
        if (fn is Map && fn['name'] is String) {
          toolNames.add(fn['name'] as String);
        } else if (map['name'] is String) {
          toolNames.add(map['name'] as String);
        } else if (map['type'] is String) {
          toolNames.add(map['type'] as String);
        }
      }
    }

    // 2. 提取系统提示词与消息列表（兼容 openai / openai-responses / anthropic / gemini）
    if (protocol == 'gemini' ||
        sanitized.containsKey('contents') ||
        sanitized.containsKey('systemInstruction') ||
        sanitized.containsKey('system_instruction')) {
      final sys =
          sanitized['systemInstruction'] ?? sanitized['system_instruction'];
      final sysText = _extractText(sys);
      if (sysText.isNotEmpty) systems.add(capText(sysText));
      final contents = sanitized['contents'];
      if (contents is List) {
        for (final entry in contents) {
          if (entry is Map) {
            parsedMessages.add(
              _parseMessageMap(Map<String, dynamic>.from(entry), capText),
            );
          }
        }
      }
    } else if (protocol == 'openai-responses' ||
        sanitized.containsKey('instructions') ||
        sanitized.containsKey('input')) {
      final instructions = _extractText(sanitized['instructions']);
      if (instructions.isNotEmpty) systems.add(capText(instructions));
      final input = sanitized['input'];
      if (input is String && input.trim().isNotEmpty) {
        parsedMessages.add(
          OxSentPromptMessage(role: 'user', text: capText(input)),
        );
      } else if (input is List) {
        for (final entry in input) {
          if (entry is! Map) continue;
          final map = Map<String, dynamic>.from(entry);
          final role = (map['role'] is String)
              ? (map['role'] as String)
              : (map['type'] is String ? map['type'] as String : 'input');
          if (role == 'system' || role == 'developer') {
            final sysText = _extractText(map['content'] ?? map);
            if (sysText.isNotEmpty) systems.add(capText(sysText));
          } else {
            parsedMessages.add(_parseMessageMap(map, capText));
          }
        }
      }
    } else {
      // openai / anthropic 及兼容格式
      final sys = sanitized['system'];
      if (sys != null) {
        final sysText = _extractText(sys);
        if (sysText.isNotEmpty) systems.add(capText(sysText));
      }
      final rawMessages = sanitized['messages'];
      if (rawMessages is List) {
        for (final entry in rawMessages) {
          if (entry is! Map) continue;
          final map = Map<String, dynamic>.from(entry);
          final role = map['role'] is String ? map['role'] as String : 'user';
          if (role == 'system' || role == 'developer') {
            final sysText = _extractText(map['content']);
            if (sysText.isNotEmpty) systems.add(capText(sysText));
          } else {
            parsedMessages.add(_parseMessageMap(map, capText));
          }
        }
      }
    }

    var jsonText = const JsonEncoder.withIndent('  ').convert(sanitized);
    if (jsonText.length > maxJsonChars) {
      truncated = true;
      jsonText =
          '${jsonText.substring(0, maxJsonChars)}\n... [JSON 已截断，原长 ${jsonText.length} 字符]';
    }

    final totalChars = systems.fold<int>(0, (sum, s) => sum + s.length) +
        parsedMessages.fold<int>(0, (sum, m) => sum + m.text.length);

    return OxSentPromptSnapshot(
      protocol: protocol,
      model: model,
      capturedAtIso: (capturedAt ?? DateTime.now()).toIso8601String(),
      systemPrompts: List<String>.unmodifiable(systems),
      messages: List<OxSentPromptMessage>.unmodifiable(parsedMessages),
      toolNames: List<String>.unmodifiable(toolNames),
      toolSchemaCount: toolSchemaCount,
      truncated: truncated,
      totalChars: totalChars,
      sanitizedRequestJson: jsonText,
    );
  }

  String toPlainText() {
    final buf = StringBuffer()
      ..writeln('模型：$model')
      ..writeln('协议：$protocol')
      ..writeln('时间：$capturedAtIso')
      ..writeln('总字符数：$totalChars');
    if (truncated) buf.writeln('提示：超长内容或二进制载荷已截断/脱敏');
    buf.writeln();

    if (systemPrompts.isNotEmpty) {
      buf.writeln('=== 系统提示词 (${systemPrompts.length}) ===');
      for (final (index, sys) in systemPrompts.indexed) {
        if (systemPrompts.length > 1) buf.writeln('--- System #${index + 1} ---');
        buf.writeln(sys);
        buf.writeln();
      }
    }

    if (toolNames.isNotEmpty) {
      buf.writeln('=== 可用工具 ($toolSchemaCount) ===');
      buf.writeln(toolNames.join(', '));
      buf.writeln();
    }

    if (messages.isNotEmpty) {
      buf.writeln('=== 对话消息 (${messages.length}) ===');
      for (final (index, msg) in messages.indexed) {
        final meta = [
          msg.role,
          if (msg.name.isNotEmpty) msg.name,
          if (msg.toolCallId.isNotEmpty) 'call:${msg.toolCallId}',
        ].join(' · ');
        buf.writeln('[${index + 1}] $meta');
        if (msg.text.isNotEmpty) buf.writeln(msg.text);
        if (msg.toolCallsSummary.isNotEmpty) {
          buf.writeln('工具调用：${msg.toolCallsSummary.join('; ')}');
        }
        if (msg.mediaPlaceholders.isNotEmpty) {
          buf.writeln('媒体附件：${msg.mediaPlaceholders.join(', ')}');
        }
        buf.writeln();
      }
    }
    return buf.toString().trimRight();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'protocol': protocol,
        'model': model,
        'capturedAtIso': capturedAtIso,
        'systemPrompts': systemPrompts,
        'messages': messages.map((m) => m.toJson()).toList(),
        'toolNames': toolNames,
        'toolSchemaCount': toolSchemaCount,
        'truncated': truncated,
        'totalChars': totalChars,
        'sanitizedRequestJson': sanitizedRequestJson,
      };

  static OxSentPromptSnapshot? read(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final protocol = map['protocol'];
    final model = map['model'];
    final capturedAtIso = map['capturedAtIso'];
    final sanitizedRequestJson = map['sanitizedRequestJson'];
    if (protocol is! String ||
        model is! String ||
        capturedAtIso is! String ||
        sanitizedRequestJson is! String) {
      return null;
    }
    final rawMsgs = map['messages'];
    final messages = <OxSentPromptMessage>[
      if (rawMsgs is List)
        for (final item in rawMsgs)
          if (OxSentPromptMessage.read(item) case final msg?) msg,
    ];
    return OxSentPromptSnapshot(
      protocol: protocol,
      model: model,
      capturedAtIso: capturedAtIso,
      systemPrompts: map['systemPrompts'] is List
          ? List<String>.unmodifiable(
              (map['systemPrompts'] as List).whereType<String>(),
            )
          : const <String>[],
      messages: List<OxSentPromptMessage>.unmodifiable(messages),
      toolNames: map['toolNames'] is List
          ? List<String>.unmodifiable(
              (map['toolNames'] as List).whereType<String>(),
            )
          : const <String>[],
      toolSchemaCount:
          map['toolSchemaCount'] is int ? map['toolSchemaCount'] as int : 0,
      truncated: map['truncated'] == true,
      totalChars: map['totalChars'] is int ? map['totalChars'] as int : 0,
      sanitizedRequestJson: sanitizedRequestJson,
    );
  }

  static OxSentPromptMessage _parseMessageMap(
    Map<String, dynamic> map,
    String Function(String) capText,
  ) {
    final role = (map['role'] is String)
        ? map['role'] as String
        : (map['type'] is String ? map['type'] as String : 'message');
    final name = map['name'] is String ? map['name'] as String : '';
    final toolCallId = (map['tool_call_id'] is String)
        ? map['tool_call_id'] as String
        : (map['call_id'] is String ? map['call_id'] as String : '');
    final media = <String>[];
    final calls = <String>[];

    if (map['tool_calls'] is List) {
      for (final call in map['tool_calls'] as List) {
        if (call is Map && call['function'] is Map) {
          final fn = call['function'] as Map;
          if (fn['name'] is String) calls.add('${fn['name']}(...)');
        } else if (call is Map && call['name'] is String) {
          calls.add('${call['name']}(...)');
        }
      }
    }
    if (map['type'] == 'function_call' && map['name'] is String) {
      calls.add('${map['name']}(${map['arguments'] ?? ''})');
    }

    final text = _extractText(
      map['content'] ?? map['parts'] ?? map['output'] ?? map['text'],
      mediaOut: media,
      callsOut: calls,
    );
    return OxSentPromptMessage(
      role: role,
      text: capText(text),
      name: name,
      toolCallId: toolCallId,
      toolCallsSummary: List<String>.unmodifiable(calls),
      mediaPlaceholders: List<String>.unmodifiable(media),
    );
  }

  static String _extractText(
    Object? value, {
    List<String>? mediaOut,
    List<String>? callsOut,
  }) {
    if (value == null) return '';
    if (value is String) return value;
    if (value is List) {
      final parts = <String>[];
      for (final item in value) {
        final chunk = _extractText(item, mediaOut: mediaOut, callsOut: callsOut);
        if (chunk.isNotEmpty) parts.add(chunk);
      }
      return parts.join('\n');
    }
    if (value is Map) {
      final map = Map<String, dynamic>.from(value);
      if (map['parts'] != null) {
        return _extractText(
          map['parts'],
          mediaOut: mediaOut,
          callsOut: callsOut,
        );
      }
      if (map['text'] is String) return map['text'] as String;
      if (map['type'] == 'image_url' || map['type'] == 'input_image') {
        mediaOut?.add('[图片附件]');
        return '';
      }
      if (map['type'] == 'image' ||
          map.containsKey('inlineData') ||
          map.containsKey('inline_data')) {
        mediaOut?.add('[图片/二进制附件]');
        return '';
      }
      if (map['type'] == 'tool_use') {
        callsOut?.add('${map['name'] ?? 'tool'}(...)');
        return '';
      }
      if (map['type'] == 'tool_result') {
        return _extractText(
          map['content'],
          mediaOut: mediaOut,
          callsOut: callsOut,
        );
      }
      if (map.containsKey('functionCall')) {
        final fc = map['functionCall'];
        if (fc is Map && fc['name'] is String) {
          callsOut?.add('${fc['name']}(...)');
        }
        return '';
      }
      if (map.containsKey('functionResponse')) {
        final fr = map['functionResponse'];
        if (fr is Map) {
          return '${fr['name'] ?? 'tool'}: ${jsonEncode(fr['response'])}';
        }
      }
      if (map['content'] != null) {
        return _extractText(
          map['content'],
          mediaOut: mediaOut,
          callsOut: callsOut,
        );
      }
    }
    return '';
  }

  static Object? _sanitizeValue(Object? value, {String? key}) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _sanitizeValue(
            entry.value,
            key: entry.key.toString(),
          ),
      };
    }
    if (value is List) {
      return [for (final item in value) _sanitizeValue(item, key: key)];
    }
    if (value is String) {
      if (value.startsWith('data:') && value.contains(';base64,')) {
        return '[binary data-uri omitted: ${value.length} chars]';
      }
      if ((key == 'data' || key == 'bytes' || key == 'audio') &&
          value.length > 256) {
        return '[binary omitted: ${value.length} chars]';
      }
    }
    return value;
  }
}
