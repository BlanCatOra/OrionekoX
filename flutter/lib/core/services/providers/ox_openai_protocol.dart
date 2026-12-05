import 'dart:convert';

import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';

/// OpenAI Chat Completions 协议实现（`/chat/completions`）。
class OxOpenAiProtocol extends OxProviderProtocol {
  const OxOpenAiProtocol();

  static const _samplingModels = {
    'gpt-4.1', 'gpt-4.1-2025-04-14', 'gpt-4.1-mini', 'gpt-4.1-mini-2025-04-14',
    'gpt-4.1-nano', 'gpt-4.1-nano-2025-04-14', 'gpt-4o', 'gpt-4o-2024-05-13',
    'gpt-4o-2024-08-06', 'gpt-4o-2024-11-20', 'gpt-4o-mini', 'gpt-4o-mini-2024-07-18',
    'gpt-4', 'gpt-4-0613', 'gpt-4-turbo', 'gpt-4-turbo-2024-04-09',
    'gpt-3.5-turbo', 'gpt-3.5-turbo-0125', 'gpt-3.5-turbo-1106',
  };

  @override
  OxAgentSamplingSupport agentSamplingSupport(
    String model,
    OxProviderRequestOptions options,
  ) => OxAgentSamplingSupport(
    minimumTopP: _samplingModels.contains(_bareModelName(model)) ? 0.0 : null,
  );

  @override
  String get id => 'openai';

  @override
  String get displayName => 'OpenAI Chat Completions';

  @override
  OxProviderAuthType get authType => OxProviderAuthType.bearer;

  @override
  String chatUrl(String baseUrl) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.endsWith('/chat/completions')) return base;
    return '$base/chat/completions';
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
    final normalizedMessages = <Map<String, dynamic>>[
      for (final m in messages) _normalizeMessage(m),
    ];

    final effectiveTemp = temperature ?? options?.temperature;
    final effectiveMaxTokens = maxTokens ?? options?.maxTokens;
    final effectiveToolChoice = (options?.toolChoice ?? 'auto').trim();

    final body = <String, dynamic>{
      if (model.isNotEmpty) 'model': model,
      'messages': normalizedMessages,
      'stream': stream,
    };

    if (tools.isNotEmpty) {
      body['tools'] = tools;
      body['tool_choice'] = effectiveToolChoice.isEmpty
          ? 'auto'
          : effectiveToolChoice;
      if (options != null && !options.parallelToolCalls) {
        body['parallel_tool_calls'] = false;
      }
    }

    final normalizedModel = _bareModelName(model);
    final isOpenAiReasoning = _isOpenAiReasoningModel(normalizedModel);
    final isOpenAiStandard = _isOpenAiStandardModel(normalizedModel);
    final isOpenAiOfficial = isOpenAiReasoning || isOpenAiStandard;

    if (!isOpenAiReasoning) {
      if (effectiveTemp != null) body['temperature'] = effectiveTemp;
      if (options?.topP != null) body['top_p'] = options!.topP;
      if (options?.presencePenalty != null && options!.presencePenalty != 0) {
        body['presence_penalty'] = options.presencePenalty;
      }
      if (options?.frequencyPenalty != null && options!.frequencyPenalty != 0) {
        body['frequency_penalty'] = options.frequencyPenalty;
      }
    }
    // OpenAI 官方接口不支持 top_k；仅在兼容网关 / 本地推理服务透传。
    if (!isOpenAiOfficial && options?.topK != null && options!.topK! > 0) {
      body['top_k'] = options.topK;
    }
    if (effectiveMaxTokens != null && effectiveMaxTokens > 0) {
      if (isOpenAiReasoning) {
        body['max_completion_tokens'] = effectiveMaxTokens;
      } else {
        body['max_tokens'] = effectiveMaxTokens;
      }
    }
    if (options?.seed != null && options!.seed! >= 0) {
      body['seed'] = options.seed;
    }
    if (options != null && options.stop.isNotEmpty) {
      body['stop'] = options.stop;
    }
    final effort = (options?.reasoningEffort ?? 'auto').trim();
    // gpt-4.1 / gpt-4o 等非推理模型发送 reasoning_effort 会触发上游 400。
    if (!isOpenAiStandard && effort.isNotEmpty && effort != 'auto') {
      body['reasoning_effort'] = effort;
    }

    if (options != null) {
      final extra = options.decodeExtraBody();
      for (final entry in extra.entries) {
        if (entry.key == 'messages' || entry.key == 'stream') continue;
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

  /// OpenAI o1 / o3 / o4 与 GPT-5+ 系列推理模型（要求 max_completion_tokens 且禁用自定义采样参数）。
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

  /// OpenAI 标准非推理 Chat 模型（不支持 reasoning_effort 与 top_k）。
  static bool _isOpenAiStandardModel(String bare) {
    return bare.startsWith('gpt-4') ||
        bare.startsWith('gpt-3.5') ||
        bare.startsWith('chatgpt-');
  }

  static Map<String, dynamic> _normalizeMessage(Map<String, dynamic> m) {
    final role = m['role']?.toString() ?? 'user';
    if (role == 'tool') {
      return <String, dynamic>{
        'role': 'tool',
        'tool_call_id': m['tool_call_id']?.toString() ?? '',
        'content': m['content']?.toString() ?? '',
      };
    }
    if (role == 'assistant') {
      final out = <String, dynamic>{
        'role': 'assistant',
        'content': m['content'] ?? '',
      };
      final calls = m['tool_calls'];
      if (calls is List && calls.isNotEmpty) {
        out['tool_calls'] = calls;
      }
      return out;
    }
    final rawImages = m['images'];
    if (role == 'user' && rawImages is List && rawImages.isNotEmpty) {
      final parts = <Map<String, dynamic>>[];
      final text = m['content']?.toString() ?? '';
      if (text.isNotEmpty) {
        parts.add(<String, dynamic>{'type': 'text', 'text': text});
      }
      for (final item in rawImages) {
        if (item is! Map) continue;
        final mime = item['mime']?.toString().trim() ?? 'image/png';
        final data = item['data']?.toString().trim() ?? '';
        if (data.isEmpty) continue;
        parts.add(<String, dynamic>{
          'type': 'image_url',
          'image_url': <String, dynamic>{'url': 'data:$mime;base64,$data'},
        });
      }
      if (parts.isNotEmpty) {
        return <String, dynamic>{'role': 'user', 'content': parts};
      }
    }
    return <String, dynamic>{'role': role, 'content': m['content'] ?? ''};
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
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      return const <OxProviderToolCall>[];
    }
    final first = choices.first;
    if (first is! Map) return const <OxProviderToolCall>[];

    final delta = first['delta'];
    if (delta is Map) {
      final calls = delta['tool_calls'];
      if (calls is List) return _parseCompleteCalls(calls);
    }
    final message = first['message'];
    if (message is Map) {
      final calls = message['tool_calls'];
      if (calls is List) return _parseCompleteCalls(calls);
    }
    return const <OxProviderToolCall>[];
  }

  List<OxProviderToolCall> _parseCompleteCalls(List<Object?> calls) {
    final result = <OxProviderToolCall>[];
    for (final raw in calls) {
      if (raw is! Map) continue;
      final fn = raw['function'];
      if (fn is! Map) continue;
      final name = fn['name'];
      if (name is! String || name.isEmpty) continue;
      final args = fn['arguments'];
      result.add(
        OxProviderToolCall(
          id: raw['id']?.toString() ?? '',
          name: name,
          arguments: args is String && args.isNotEmpty ? args : '{}',
        ),
      );
    }
    return result;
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
    return OxProviderStreamEvent.withUsage(
      _parseDecodedMap(Map<String, dynamic>.from(decoded)),
      OxProviderUsage.read(decoded['usage'], input: 'prompt_tokens', output: 'completion_tokens'),
    );
  }

  @override
  OxProviderStreamEvent? parseResponseBody(String rawBody) {
    return parseStreamEvent(rawBody);
  }

  OxProviderStreamEvent? _parseDecodedMap(Map<String, dynamic> decoded) {
    final err = decoded['error'];
    if (err is Map || (err is String && err.trim().isNotEmpty)) {
      final detail = extractProtocolErrorDetail(jsonEncode(decoded));
      if (detail.isNotEmpty) {
        return OxProviderStreamEvent(error: detail);
      }
    }

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      final topDelta = decoded['delta'] ?? decoded['text'];
      if (topDelta is String && topDelta.isNotEmpty) {
        return OxProviderStreamEvent(text: topDelta);
      }
      final topContent = decoded['content'];
      if (topContent is String && topContent.isNotEmpty) {
        return OxProviderStreamEvent(text: topContent);
      }
      return null;
    }

    final first = choices.first;
    if (first is! Map) return null;

    final message = first['message'];
    if (message is Map) {
      return _eventFromDeltaMap(
        Map<String, dynamic>.from(message),
        replaceToolArguments: true,
      );
    }

    final delta = first['delta'];
    if (delta is Map) {
      return _eventFromDeltaMap(
        Map<String, dynamic>.from(delta),
        replaceToolArguments: false,
      );
    }
    return null;
  }

  OxProviderStreamEvent? _eventFromDeltaMap(
    Map<String, dynamic> delta, {
    required bool replaceToolArguments,
  }) {
    final content = delta['content'];
    final reasoning = _extractReasoningText(delta);
    final rawCalls = delta['tool_calls'];

    final toolDeltas = <OxProviderToolCallDelta>[];
    if (rawCalls is List) {
      for (var i = 0; i < rawCalls.length; i++) {
        final tc = rawCalls[i];
        if (tc is! Map) continue;
        final hasIndex = tc['index'] is num;
        final index = hasIndex ? (tc['index'] as num).toInt() : i;
        final id = tc['id'] is String ? tc['id'] as String : '';
        final fn = tc['function'];
        final fnMap = fn is Map ? fn : null;
        final name = fnMap?['name'] is String ? fnMap!['name'] as String : '';
        final args = fnMap?['arguments'] is String
            ? fnMap!['arguments'] as String
            : '';
        toolDeltas.add(
          OxProviderToolCallDelta(
            index: index,
            hasExplicitIndex: true,
            id: id,
            name: name,
            arguments: args,
            replaceArguments: replaceToolArguments,
          ),
        );
      }
    }

    final event = OxProviderStreamEvent(
      text: content is String ? content : '',
      thinking: reasoning,
      toolCalls: toolDeltas,
    );
    return event.isEmpty ? null : event;
  }

  static String _extractReasoningText(Map<String, dynamic> delta) {
    final direct =
        delta['reasoning_content'] ?? delta['reasoning'] ?? delta['thinking'];
    if (direct is String && direct.isNotEmpty) return direct;
    final details = delta['reasoning_details'];
    if (details is List) {
      final buf = StringBuffer();
      for (final item in details) {
        if (item is Map) {
          final text = item['text'] ?? item['summary'];
          if (text is String && text.isNotEmpty) buf.write(text);
        }
      }
      return buf.toString();
    }
    return '';
  }

  @override
  Map<String, String> buildAuthHeaders({
    required String apiKey,
    String? headerName,
    String? authTypeOverride,
    Map<String, String>? customHeaders,
  }) {
    final trimmedKey = apiKey.trim();
    final mode = (authTypeOverride ?? '').trim().toLowerCase();
    final base = <String, String>{};

    if (mode == 'none' || mode == 'query') {
      // 不写入默认鉴权头。
    } else if (mode == 'custom') {
      return sanitizeAndMergeHeaders(base, customHeaders, apiKey: trimmedKey);
    } else if (mode == 'header') {
      final name = (headerName == null || headerName.trim().isEmpty)
          ? 'X-API-Key'
          : headerName.trim();
      if (trimmedKey.isNotEmpty) {
        base[name] = trimmedKey;
      }
    } else {
      if (trimmedKey.isNotEmpty) {
        base['Authorization'] = 'Bearer $trimmedKey';
      }
    }

    return sanitizeAndMergeHeaders(base, customHeaders, apiKey: trimmedKey);
  }
}
