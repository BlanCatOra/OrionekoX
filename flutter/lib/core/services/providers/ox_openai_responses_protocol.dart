import 'dart:convert';

import 'package:orionekox/core/services/providers/ox_openai_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';

/// OpenAI Responses 协议实现（`/responses`）。
class OxOpenAiResponsesProtocol extends OxProviderProtocol {
  const OxOpenAiResponsesProtocol();

  @override
  OxAgentSamplingSupport agentSamplingSupport(
    String model,
    OxProviderRequestOptions options,
  ) => const OxOpenAiProtocol().agentSamplingSupport(model, options);

  @override
  String get id => 'openai-responses';

  @override
  String get displayName => 'OpenAI Responses';

  @override
  OxProviderAuthType get authType => OxProviderAuthType.bearer;

  @override
  String chatUrl(String baseUrl) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.endsWith('/responses')) return base;
    return '$base/responses';
  }

  @override
  Map<String, dynamic> buildRequestBody({
    required String model,
    required List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools = const <Map<String, dynamic>>[],
    double? temperature,
    int? maxTokens,
    bool stream = true,
    OxProviderRequestOptions? options,
  }) {
    final instructions = StringBuffer();
    final input = <Map<String, dynamic>>[];

    for (final m in messages) {
      final role = m['role']?.toString() ?? 'user';
      final contentText = m['content']?.toString() ?? '';

      if (role == 'system') {
        if (contentText.isNotEmpty) {
          if (instructions.isNotEmpty) instructions.write('\n\n');
          instructions.write(contentText);
        }
        continue;
      }

      if (role == 'assistant') {
        final rawCalls = m['tool_calls'];
        if (rawCalls is List && rawCalls.isNotEmpty) {
          if (contentText.isNotEmpty) {
            input.add(<String, dynamic>{
              'role': 'assistant',
              'content': contentText,
            });
          }
          for (final rawCall in rawCalls) {
            if (rawCall is! Map) continue;
            final fn = rawCall['function'];
            if (fn is! Map) continue;
            final callId = rawCall['id']?.toString() ?? '';
            final name = fn['name']?.toString() ?? '';
            final args = fn['arguments']?.toString() ?? '{}';
            input.add(<String, dynamic>{
              'type': 'function_call',
              'call_id': callId,
              'name': name,
              'arguments': args.isEmpty ? '{}' : args,
            });
          }
          continue;
        }
        input.add(<String, dynamic>{
          'role': 'assistant',
          'content': contentText,
        });
        continue;
      }

      if (role == 'tool') {
        input.add(<String, dynamic>{
          'type': 'function_call_output',
          'call_id': m['tool_call_id']?.toString() ?? '',
          'output': contentText,
        });
        continue;
      }

      final rawImages = m['images'];
      if (role == 'user' && rawImages is List && rawImages.isNotEmpty) {
        final parts = <Map<String, dynamic>>[];
        if (contentText.isNotEmpty) {
          parts.add(<String, dynamic>{
            'type': 'input_text',
            'text': contentText,
          });
        }
        for (final item in rawImages) {
          if (item is! Map) continue;
          final mime = item['mime']?.toString().trim() ?? 'image/png';
          final data = item['data']?.toString().trim() ?? '';
          if (data.isEmpty) continue;
          parts.add(<String, dynamic>{
            'type': 'input_image',
            'image_url': 'data:$mime;base64,$data',
          });
        }
        if (parts.isNotEmpty) {
          input.add(<String, dynamic>{'role': 'user', 'content': parts});
          continue;
        }
      }
      input.add(<String, dynamic>{'role': role, 'content': contentText});
    }

    final effectiveTemp = temperature ?? options?.temperature;
    final effectiveMaxTokens = maxTokens ?? options?.maxTokens;
    final effectiveToolChoice = (options?.toolChoice ?? 'auto').trim();

    final body = <String, dynamic>{
      if (model.isNotEmpty) 'model': model,
      'stream': stream,
      if (instructions.isNotEmpty) 'instructions': instructions.toString(),
      'input': input,
    };

    if (tools.isNotEmpty) {
      final flatTools = <Map<String, dynamic>>[];
      for (final t in tools) {
        final fn = t['function'];
        if (fn is Map) {
          final entry = <String, dynamic>{
            'type': 'function',
            'name': fn['name']?.toString() ?? '',
            if (fn['description'] is String &&
                (fn['description'] as String).isNotEmpty)
              'description': fn['description'],
            if (fn['parameters'] is Map)
              'parameters': Map<String, dynamic>.from(fn['parameters'] as Map),
          };
          flatTools.add(entry);
        } else if (t['name'] is String) {
          flatTools.add(Map<String, dynamic>.from(t));
        }
      }
      if (flatTools.isNotEmpty) {
        body['tools'] = flatTools;
        body['tool_choice'] = effectiveToolChoice.isEmpty
            ? 'auto'
            : effectiveToolChoice;
        if (options != null && !options.parallelToolCalls) {
          body['parallel_tool_calls'] = false;
        }
      }
    }

    final bareModel = _bareModelName(model);
    final isReasoningOnly = _isOpenAiReasoningModel(bareModel);
    final isNonReasoningStandard = _isOpenAiStandardModel(bareModel);

    if (!isReasoningOnly) {
      if (effectiveTemp != null) body['temperature'] = effectiveTemp;
      if (options?.topP != null) body['top_p'] = options!.topP;
    }
    if (effectiveMaxTokens != null && effectiveMaxTokens > 0) {
      body['max_output_tokens'] = effectiveMaxTokens;
    }

    final effort = (options?.reasoningEffort ?? 'auto').trim().toLowerCase();
    if (!isNonReasoningStandard) {
      if (effort.isNotEmpty && effort != 'auto' && effort != 'none') {
        body['reasoning'] = <String, dynamic>{
          'effort': effort == 'max' ? 'high' : effort,
          'summary': 'auto',
        };
      } else if (effort == 'auto' &&
          options?.includeThoughts == true &&
          isReasoningOnly) {
        body['reasoning'] = const <String, dynamic>{'summary': 'auto'};
      }
    }

    if (options != null) {
      final extra = options.decodeExtraBody();
      for (final entry in extra.entries) {
        if (entry.key == 'input' ||
            entry.key == 'instructions' ||
            entry.key == 'stream') {
          continue;
        }
        body[entry.key] = entry.value;
      }
    }

    return body;
  }

  static String _bareModelName(String raw) {
    final trimmed = raw.trim().toLowerCase();
    final slash = trimmed.lastIndexOf('/');
    return slash >= 0 ? trimmed.substring(slash + 1) : trimmed;
  }

  static bool _isOpenAiReasoningModel(String bare) {
    return bare == 'o1' ||
        bare.startsWith('o1-') ||
        bare == 'o3' ||
        bare.startsWith('o3-') ||
        bare == 'o4' ||
        bare.startsWith('o4-') ||
        bare == 'gpt-5' ||
        bare.startsWith('gpt-5-') ||
        bare.startsWith('gpt-5.') ||
        bare == 'gpt-6' ||
        bare.startsWith('gpt-6-') ||
        bare.startsWith('gpt-6.');
  }

  static bool _isOpenAiStandardModel(String bare) {
    return bare.startsWith('gpt-4') ||
        bare.startsWith('gpt-3.5') ||
        bare.startsWith('chatgpt-');
  }

  @override
  String parseStreamLine(String data) {
    return parseStreamEvent(data)?.text ?? '';
  }

  @override
  List<OxProviderToolCall> parseStreamToolCalls(String data) {
    final trimmed = data.trim();
    if (trimmed.isEmpty || trimmed == '[DONE]') {
      return const <OxProviderToolCall>[];
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const <OxProviderToolCall>[];
    }
    if (decoded is! Map) return const <OxProviderToolCall>[];

    final type = decoded['type']?.toString() ?? '';
    if (type == 'response.output_item.done' ||
        type == 'response.output_item.added') {
      final item = decoded['item'];
      if (item is Map && item['type']?.toString() == 'function_call') {
        final name = item['name']?.toString() ?? '';
        if (name.isEmpty) return const <OxProviderToolCall>[];
        final callId = _extractCallId(item);
        final args = item['arguments'] is String
            ? item['arguments'] as String
            : '';
        return <OxProviderToolCall>[
          OxProviderToolCall(
            id: callId,
            name: name,
            arguments: args.isEmpty ? '{}' : args,
          ),
        ];
      }
    }

    final output = decoded['output'];
    if (output is List) {
      return _parseOutputToolCalls(output);
    }
    return const <OxProviderToolCall>[];
  }

  List<OxProviderToolCall> _parseOutputToolCalls(List<Object?> output) {
    final calls = <OxProviderToolCall>[];
    for (final raw in output) {
      if (raw is! Map) continue;
      if (raw['type']?.toString() != 'function_call') continue;
      final name = raw['name']?.toString() ?? '';
      if (name.isEmpty) continue;
      final args = raw['arguments'] is String ? raw['arguments'] as String : '';
      calls.add(
        OxProviderToolCall(
          id: _extractCallId(raw),
          name: name,
          arguments: args.isEmpty ? '{}' : args,
        ),
      );
    }
    return calls;
  }

  static String _extractCallId(Map<dynamic, dynamic> item) {
    final callId = item['call_id']?.toString() ?? '';
    if (callId.isNotEmpty) return callId;
    return item['id']?.toString() ?? '';
  }

  @override
  OxProviderStreamEvent? parseStreamEvent(String data) {
    final trimmed = data.trim();
    if (trimmed.isEmpty || trimmed == '[DONE]') return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    final type = map['type']?.toString() ?? '';

    if (type == 'response.created' || type == 'response.completed') {
      final response = map['response'];
      if (response is Map<String, dynamic>) {
        final completed = type == 'response.completed';
        return OxProviderStreamEvent(
          responseBoundary: (response: response, completed: completed, streamed: true),
          usage: completed ? _usage(response) : null,
        );
      }
    }
    if (type == 'error') {
      final detail = extractProtocolErrorDetail(trimmed);
      return OxProviderStreamEvent(
        error: detail.isEmpty ? 'Responses stream error' : detail,
      );
    }

    if (type == 'response.failed') {
      final resp = map['response'];
      if (resp is Map && resp['error'] is Map) {
        final msg = (resp['error'] as Map)['message']?.toString().trim() ?? '';
        return OxProviderStreamEvent(
          error: msg.isEmpty ? 'Responses failed' : msg,
        );
      }
      return const OxProviderStreamEvent(error: 'Responses failed');
    }

    if (type == 'response.output_text.delta') {
      final delta = map['delta'];
      if (delta is String && delta.isNotEmpty) {
        return OxProviderStreamEvent(text: delta);
      }
      return null;
    }

    if (type == 'response.reasoning_summary_text.delta' ||
        type == 'response.reasoning_text.delta' ||
        type == 'response.reasoning.delta') {
      final delta = map['delta'];
      if (delta is String && delta.isNotEmpty) {
        return OxProviderStreamEvent(thinking: delta);
      }
      return null;
    }

    final hasOutputIndex = map['output_index'] is num;
    final outputIndex = hasOutputIndex
        ? (map['output_index'] as num).toInt()
        : 0;

    if (type == 'response.output_item.added') {
      final item = map['item'];
      if (item is Map && item['type']?.toString() == 'function_call') {
        final callId = _extractCallId(item);
        final name = item['name']?.toString() ?? '';
        final args = item['arguments'] is String
            ? item['arguments'] as String
            : '';
        return OxProviderStreamEvent(
          toolCalls: <OxProviderToolCallDelta>[
            OxProviderToolCallDelta(
              index: outputIndex,
              hasExplicitIndex: hasOutputIndex,
              id: callId,
              name: name,
              arguments: args,
            ),
          ],
        );
      }
      return null;
    }

    if (type == 'response.function_call_arguments.delta') {
      final delta = map['delta'];
      if (delta is String && delta.isNotEmpty) {
        return OxProviderStreamEvent(
          toolCalls: <OxProviderToolCallDelta>[
            OxProviderToolCallDelta(
              index: outputIndex,
              hasExplicitIndex: hasOutputIndex,
              arguments: delta,
            ),
          ],
        );
      }
      return null;
    }

    if (type == 'response.function_call_arguments.done') {
      final arguments = map['arguments'];
      if (arguments is String && arguments.isNotEmpty) {
        return OxProviderStreamEvent(
          toolCalls: <OxProviderToolCallDelta>[
            OxProviderToolCallDelta(
              index: outputIndex,
              hasExplicitIndex: hasOutputIndex,
              arguments: arguments,
              replaceArguments: true,
            ),
          ],
        );
      }
      return null;
    }

    if (type == 'response.output_item.done') {
      final item = map['item'];
      if (item is Map && item['type']?.toString() == 'function_call') {
        final callId = _extractCallId(item);
        final name = item['name']?.toString() ?? '';
        final args = item['arguments'] is String
            ? item['arguments'] as String
            : '';
        return OxProviderStreamEvent(
          toolCalls: <OxProviderToolCallDelta>[
            OxProviderToolCallDelta(
              index: outputIndex,
              hasExplicitIndex: hasOutputIndex,
              id: callId,
              name: name,
              arguments: args,
              replaceArguments: args.isNotEmpty,
            ),
          ],
        );
      }
      return null;
    }

    // 非流式完整响应（含顶层 output 数组，但不重放 response.completed 以免翻倍）。
    if (type.isEmpty && map['output'] is List) {
      return _parseFullResponse(map, map['output'] as List<Object?>);
    }

    if (type.isEmpty && map['error'] != null) {
      final detail = extractProtocolErrorDetail(trimmed);
      if (detail.isNotEmpty) return OxProviderStreamEvent(error: detail);
    }

    return null;
  }

  @override
  OxProviderStreamEvent? parseResponseBody(String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    if (map['error'] != null) {
      final detail = extractProtocolErrorDetail(trimmed);
      if (detail.isNotEmpty) return OxProviderStreamEvent(error: detail);
    }
    final output = map['output'];
    if (output is List) {
      return _parseFullResponse(map, output);
    }
    return parseStreamEvent(trimmed);
  }

  OxProviderUsage? _usage(Map response) => OxProviderUsage.read(
    response['usage'], input: 'input_tokens', output: 'output_tokens',
  );

  OxProviderStreamEvent _parseFullResponse(
    Map<String, dynamic> response,
    List<Object?> output,
  ) {
    final textBuf = StringBuffer();
    final thinkingBuf = StringBuffer();
    final toolCalls = <OxProviderToolCallDelta>[];

    for (var i = 0; i < output.length; i++) {
      final item = output[i];
      if (item is! Map) continue;
      final itemType = item['type']?.toString() ?? '';
      if (itemType == 'message') {
        final content = item['content'];
        if (content is List) {
          for (final part in content) {
            if (part is! Map) continue;
            if (part['type']?.toString() == 'output_text' &&
                part['text'] is String) {
              textBuf.write(part['text'] as String);
            }
          }
        }
      } else if (itemType == 'reasoning') {
        final summary = item['summary'];
        if (summary is List) {
          for (final part in summary) {
            if (part is! Map) continue;
            if (part['text'] is String) {
              thinkingBuf.write(part['text'] as String);
            }
          }
        }
      } else if (itemType == 'function_call') {
        final name = item['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final args = item['arguments'] is String
            ? item['arguments'] as String
            : '{}';
        toolCalls.add(
          OxProviderToolCallDelta(
            index: i,
            hasExplicitIndex: true,
            id: _extractCallId(item),
            name: name,
            arguments: args,
            replaceArguments: true,
          ),
        );
      }
    }

    return OxProviderStreamEvent(
      text: textBuf.toString(),
      thinking: thinkingBuf.toString(),
      toolCalls: toolCalls,
      usage: _usage(response),
      responseBoundary: (response: response, completed: true, streamed: false),
    );
  }

  @override
  Map<String, String> buildAuthHeaders({
    required String apiKey,
    String? headerName,
    String? authTypeOverride,
    Map<String, String>? customHeaders,
  }) {
    const openai = OxOpenAiProtocol();
    return openai.buildAuthHeaders(
      apiKey: apiKey,
      headerName: headerName,
      authTypeOverride: authTypeOverride,
      customHeaders: customHeaders,
    );
  }
}
