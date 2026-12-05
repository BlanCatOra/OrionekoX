import 'dart:convert';

import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';

/// Google Gemini GenerateContent 协议实现（`:streamGenerateContent?alt=sse`）。
class OxGeminiProtocol extends OxProviderProtocol {
  const OxGeminiProtocol();

  static const _adjustableTopP = {
    'gemini-2.5-flash', 'gemini-2.5-flash-lite', 'gemini-2.5-pro', 'gemini-3.5-flash',
  };

  @override
  OxAgentSamplingSupport agentSamplingSupport(
    String model,
    OxProviderRequestOptions options,
  ) {
    final id = model.trim().toLowerCase().split('/').last;
    return OxAgentSamplingSupport(minimumTopP: _adjustableTopP.contains(id) ? 0.0 : null);
  }

  @override
  String get id => 'gemini';

  @override
  String get displayName => 'Gemini GenerateContent';

  @override
  OxProviderAuthType get authType => OxProviderAuthType.header;

  @override
  String chatUrl(String baseUrl) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.contains(':streamGenerateContent') ||
        base.contains(':generateContent')) {
      return base;
    }
    return '$base/models/{model}:streamGenerateContent?alt=sse';
  }

  /// 生成带具体模型名的端点 URL。
  String chatUrlFor(String baseUrl, String model, {bool stream = true}) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final rawModel = model.trim();
    final cleanModel = rawModel.startsWith('models/')
        ? rawModel.substring(7)
        : rawModel;
    if (base.contains('{model}')) {
      return base.replaceAll('{model}', cleanModel);
    }
    if (base.contains(':streamGenerateContent') ||
        base.contains(':generateContent')) {
      return base;
    }
    final action = stream
        ? ':streamGenerateContent?alt=sse'
        : ':generateContent';
    return '$base/models/$cleanModel$action';
  }

  @override
  Uri resolveChatUri({
    required String baseUrl,
    required String model,
    String apiKey = '',
    String? authTypeOverride,
    bool stream = true,
  }) {
    final raw = chatUrlFor(baseUrl, model, stream: stream);
    return appendQueryKeyIfNeeded(
      OxProviderProtocol.parseHttpUri(raw, baseUrl),
      apiKey: apiKey,
      authTypeOverride: authTypeOverride,
    );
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
    final systemBuf = StringBuffer();
    final contents = <Map<String, dynamic>>[];
    final callIdToName = <String, String>{};

    var idx = 0;
    while (idx < messages.length) {
      final m = messages[idx];
      final role = m['role']?.toString() ?? 'user';

      if (role == 'system') {
        final sysText = m['content']?.toString() ?? '';
        if (sysText.isNotEmpty) {
          if (systemBuf.isNotEmpty) systemBuf.write('\n\n');
          systemBuf.write(sysText);
        }
        idx += 1;
        continue;
      }

      if (role == 'assistant') {
        final rawBlocks = m['content_blocks'];
        if (rawBlocks is List && rawBlocks.isNotEmpty) {
          final parts = <Map<String, dynamic>>[];
          for (final rb in rawBlocks) {
            if (rb is! Map) continue;
            final bType = rb['type']?.toString() ?? '';
            final sig = rb['signature']?.toString() ?? '';
            if (bType == 'thinking') {
              final thinking = rb['thinking']?.toString() ?? '';
              final hasText = rb['has_text_field'] == true;
              parts.add(<String, dynamic>{
                'thought': true,
                if (thinking.isNotEmpty || hasText) 'text': thinking,
                if (sig.isNotEmpty) 'thoughtSignature': sig,
              });
            } else if (bType == 'text') {
              final t = rb['text']?.toString() ?? '';
              final hasText = rb['has_text_field'] == true;
              if (t.isNotEmpty || sig.isNotEmpty) {
                parts.add(<String, dynamic>{
                  if (t.isNotEmpty || hasText) 'text': t,
                  if (sig.isNotEmpty) 'thoughtSignature': sig,
                });
              }
            } else if (bType == 'tool_use') {
              final callId = rb['id']?.toString() ?? '';
              final hasExplicitId = rb['has_explicit_id'] == true;
              final fnName = rb['name']?.toString() ?? '';
              if (callId.isNotEmpty && fnName.isNotEmpty) {
                callIdToName[callId] = fnName;
              }
              parts.add(<String, dynamic>{
                'functionCall': <String, dynamic>{
                  if (hasExplicitId && callId.isNotEmpty) 'id': callId,
                  'name': fnName,
                  'args': _decodeArgsObject(rb['arguments']),
                },
                if (sig.isNotEmpty) 'thoughtSignature': sig,
              });
            }
          }
          if (parts.isNotEmpty) {
            contents.add(<String, dynamic>{'role': 'model', 'parts': parts});
            idx += 1;
            continue;
          }
        }

        final text = m['content']?.toString() ?? '';
        final rawCalls = m['tool_calls'];
        if (rawCalls is List && rawCalls.isNotEmpty) {
          final parts = <Map<String, dynamic>>[];
          if (text.isNotEmpty) {
            parts.add(<String, dynamic>{'text': text});
          }
          for (final rawCall in rawCalls) {
            if (rawCall is! Map) continue;
            final fn = rawCall['function'];
            if (fn is! Map) continue;
            final callId = rawCall['id']?.toString() ?? '';
            final fnName = fn['name']?.toString() ?? '';
            if (callId.isNotEmpty && fnName.isNotEmpty) {
              callIdToName[callId] = fnName;
            }
            parts.add(<String, dynamic>{
              'functionCall': <String, dynamic>{
                if (callId.isNotEmpty) 'id': callId,
                'name': fnName,
                'args': _decodeArgsObject(fn['arguments']),
              },
            });
          }
          contents.add(<String, dynamic>{'role': 'model', 'parts': parts});
        } else {
          contents.add(<String, dynamic>{
            'role': 'model',
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': text},
            ],
          });
        }
        idx += 1;
        continue;
      }

      if (role == 'tool') {
        // 连续工具结果合并在同一条 user 角色消息的 parts 数组中。
        final responseParts = <Map<String, dynamic>>[];
        while (idx < messages.length &&
            messages[idx]['role']?.toString() == 'tool') {
          final tm = messages[idx];
          final callId = tm['tool_call_id']?.toString() ?? '';
          final explicitName = tm['name']?.toString() ?? '';
          final resolvedName = explicitName.isNotEmpty
              ? explicitName
              : (callIdToName[callId] ?? 'tool');
          final isError = tm['is_error'] == true;
          final contentStr = tm['content']?.toString() ?? '';
          responseParts.add(<String, dynamic>{
            'functionResponse': <String, dynamic>{
              if (callId.isNotEmpty) 'id': callId,
              'name': resolvedName,
              'response': isError
                  ? <String, dynamic>{'error': contentStr}
                  : <String, dynamic>{'result': contentStr},
            },
          });
          idx += 1;
        }
        contents.add(<String, dynamic>{'role': 'user', 'parts': responseParts});
        continue;
      }

      final rawImages = m['images'];
      final userParts = <Map<String, dynamic>>[];
      if (rawImages is List && rawImages.isNotEmpty) {
        for (final item in rawImages) {
          if (item is! Map) continue;
          final mime = item['mime']?.toString().trim() ?? 'image/png';
          final data = item['data']?.toString().trim() ?? '';
          if (data.isEmpty) continue;
          userParts.add(<String, dynamic>{
            'inlineData': <String, dynamic>{'mimeType': mime, 'data': data},
          });
        }
      }
      final userText = m['content']?.toString() ?? '';
      if (userText.isNotEmpty || userParts.isEmpty) {
        userParts.add(<String, dynamic>{'text': userText});
      }
      contents.add(<String, dynamic>{'role': 'user', 'parts': userParts});
      idx += 1;
    }

    final body = <String, dynamic>{
      if (systemBuf.isNotEmpty)
        'systemInstruction': <String, dynamic>{
          'parts': <Map<String, dynamic>>[
            <String, dynamic>{'text': systemBuf.toString()},
          ],
        },
      'contents': contents,
    };

    if (tools.isNotEmpty) {
      final declarations = <Map<String, dynamic>>[];
      for (final t in tools) {
        final fn = t['function'];
        if (fn is Map) {
          declarations.add(<String, dynamic>{
            'name': fn['name']?.toString() ?? '',
            if (fn['description'] is String &&
                (fn['description'] as String).isNotEmpty)
              'description': fn['description'],
            if (fn['parameters'] is Map)
              'parameters': Map<String, dynamic>.from(fn['parameters'] as Map),
          });
        } else if (t['functionDeclarations'] is List) {
          final nested = t['functionDeclarations'] as List;
          for (final d in nested) {
            if (d is Map) declarations.add(Map<String, dynamic>.from(d));
          }
        }
      }
      if (declarations.isNotEmpty) {
        body['tools'] = <Map<String, dynamic>>[
          <String, dynamic>{'functionDeclarations': declarations},
        ];
        final choice = (options?.toolChoice ?? 'auto').trim().toLowerCase();
        if (choice == 'required' || choice == 'any') {
          body['toolConfig'] = <String, dynamic>{
            'functionCallingConfig': <String, dynamic>{'mode': 'ANY'},
          };
        } else if (choice == 'none') {
          body['toolConfig'] = <String, dynamic>{
            'functionCallingConfig': <String, dynamic>{'mode': 'NONE'},
          };
        }
      }
    }

    final effectiveTemp = temperature ?? options?.temperature;
    final effectiveMaxTokens = maxTokens ?? options?.maxTokens;
    final generationConfig = <String, dynamic>{};

    if (effectiveTemp != null) generationConfig['temperature'] = effectiveTemp;
    if (options?.topP != null) generationConfig['topP'] = options!.topP;
    if (options?.topK != null && options!.topK! > 0) {
      generationConfig['topK'] = options.topK;
    }
    if (effectiveMaxTokens != null && effectiveMaxTokens > 0) {
      generationConfig['maxOutputTokens'] = effectiveMaxTokens;
    }
    if (options?.presencePenalty != null && options!.presencePenalty != 0) {
      generationConfig['presencePenalty'] = options.presencePenalty;
    }
    if (options?.frequencyPenalty != null && options!.frequencyPenalty != 0) {
      generationConfig['frequencyPenalty'] = options.frequencyPenalty;
    }
    if (options?.seed != null && options!.seed! >= 0) {
      generationConfig['seed'] = options.seed;
    }
    if (options != null && options.stop.isNotEmpty) {
      generationConfig['stopSequences'] = options.stop;
    }

    final thinkingConfig = _buildThinkingConfig(model, options);
    if (thinkingConfig != null) {
      generationConfig['thinkingConfig'] = thinkingConfig;
    }

    if (generationConfig.isNotEmpty) {
      body['generationConfig'] = generationConfig;
    }

    if (options != null) {
      final extra = options.decodeExtraBody();
      for (final entry in extra.entries) {
        if (entry.key == 'contents' || entry.key == 'systemInstruction') {
          continue;
        }
        body[entry.key] = entry.value;
      }
    }

    return body;
  }

  static Map<String, dynamic>? _buildThinkingConfig(
    String model,
    OxProviderRequestOptions? options,
  ) {
    if (options == null) return null;
    final lower = model.trim().toLowerCase();
    final isGemini25 = lower.contains('gemini-2.5');
    final isGemini3Plus = RegExp(r'gemini-[3-9]').hasMatch(lower);
    final budget = options.reasoningBudget;
    final effort = options.reasoningEffort.trim().toLowerCase();

    // Gemini 2.5 仅支持整数 thinkingBudget（传入 thinkingLevel 会触发 HTTP 400）。
    if (isGemini25) {
      if (effort == 'none') {
        return <String, dynamic>{'thinkingBudget': 0};
      }
      if (budget != null && budget > 0) {
        return <String, dynamic>{
          'includeThoughts': true,
          'thinkingBudget': budget,
        };
      }
      final mappedBudget = switch (effort) {
        'low' => 1024,
        'medium' => 8192,
        'high' => 16384,
        'xhigh' || 'max' => 24576,
        _ => null,
      };
      if (mappedBudget != null) {
        return <String, dynamic>{
          'includeThoughts': true,
          'thinkingBudget': mappedBudget,
        };
      }
      if (options.includeThoughts) {
        return const <String, dynamic>{'includeThoughts': true};
      }
      return null;
    }

    // Gemini 3+ / 4+ 仅支持分档 thinkingLevel（传入 thinkingBudget 会触发 HTTP 400）。
    if (isGemini3Plus) {
      if (effort == 'none') return null;
      if (effort.isNotEmpty && effort != 'auto') {
        final level = (effort == 'xhigh' || effort == 'max') ? 'high' : effort;
        return <String, dynamic>{
          'includeThoughts': true,
          'thinkingLevel': level,
        };
      }
      if (budget != null && budget > 0) {
        final mappedLevel = budget <= 2048
            ? 'low'
            : (budget <= 8192 ? 'medium' : 'high');
        return <String, dynamic>{
          'includeThoughts': true,
          'thinkingLevel': mappedLevel,
        };
      }
      if (options.includeThoughts) {
        return const <String, dynamic>{'includeThoughts': true};
      }
      return null;
    }

    if (effort == 'none') return null;
    if (budget != null && budget > 0) {
      return <String, dynamic>{
        'includeThoughts': true,
        'thinkingBudget': budget,
      };
    }
    if (effort.isNotEmpty && effort != 'auto') {
      final level = (effort == 'xhigh' || effort == 'max') ? 'high' : effort;
      return <String, dynamic>{
        'includeThoughts': true,
        'thinkingLevel': level,
      };
    }
    if (options.includeThoughts) {
      return const <String, dynamic>{'includeThoughts': true};
    }
    return null;
  }

  static Map<String, dynamic> _decodeArgsObject(Object? rawArgs) {
    if (rawArgs is Map) return Map<String, dynamic>.from(rawArgs);
    if (rawArgs is String && rawArgs.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawArgs);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // 损坏 JSON 回退为空对象结构。
      }
    }
    return <String, dynamic>{};
  }

  @override
  String parseStreamLine(String data) {
    return parseStreamEvent(data)?.text ?? '';
  }

  @override
  List<OxProviderToolCall> parseStreamToolCalls(String data) {
    final event = parseStreamEvent(data);
    if (event == null || event.toolCalls.isEmpty) {
      return const <OxProviderToolCall>[];
    }
    return <OxProviderToolCall>[
      for (var i = 0; i < event.toolCalls.length; i++)
        OxProviderToolCall(
          id: event.toolCalls[i].id.isNotEmpty
              ? event.toolCalls[i].id
              : 'gemini-$i',
          name: event.toolCalls[i].name,
          arguments: event.toolCalls[i].arguments.isEmpty
              ? '{}'
              : event.toolCalls[i].arguments,
        ),
    ];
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
    return _parseCandidateObject(Map<String, dynamic>.from(decoded));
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
    if (decoded is Map) {
      return _parseCandidateObject(Map<String, dynamic>.from(decoded));
    }
    if (decoded is List) {
      var usage = const OxProviderUsage();
      var hasUsage = false;
      final textBuf = StringBuffer();
      final thinkingBuf = StringBuffer();
      final calls = <OxProviderToolCallDelta>[];
      final blocks = <OxProviderContentBlockDelta>[];
      for (final chunk in decoded) {
        if (chunk is! Map) continue;
        final ev = _parseCandidateObject(Map<String, dynamic>.from(chunk));
        if (ev == null) continue;
        if (ev.error.isNotEmpty) return ev;
        if (ev.usage case final report?) {
          usage = usage.updated(report);
          hasUsage = true;
        }
        textBuf.write(ev.text);
        thinkingBuf.write(ev.thinking);
        calls.addAll(ev.toolCalls);
        blocks.addAll(ev.contentBlocks);
      }
      final merged = OxProviderStreamEvent(
        usage: hasUsage ? usage : null,
        text: textBuf.toString(),
        thinking: thinkingBuf.toString(),
        toolCalls: calls,
        contentBlocks: blocks,
      );
      return merged.isEmpty ? null : merged;
    }
    return null;
  }

  OxProviderStreamEvent? _parseCandidateObject(Map<String, dynamic> map) {
    return OxProviderStreamEvent.withUsage(
      _candidateContent(map), OxProviderUsage.read(map['usageMetadata'],
        input: 'promptTokenCount', output: 'candidatesTokenCount',
        toolPrompt: 'toolUsePromptTokenCount', thinking: 'thoughtsTokenCount'),
    );
  }

  OxProviderStreamEvent? _candidateContent(Map<String, dynamic> map) {
    if (map['error'] != null) {
      final detail = extractProtocolErrorDetail(jsonEncode(map));
      return OxProviderStreamEvent(
        error: detail.isEmpty ? 'Gemini stream error' : detail,
      );
    }

    final candidates = map['candidates'];
    if (candidates is! List || candidates.isEmpty) return null;
    final first = candidates.first;
    if (first is! Map) return null;
    final content = first['content'];
    if (content is! Map) return null;
    final parts = content['parts'];
    if (parts is! List || parts.isEmpty) return null;

    final textBuf = StringBuffer();
    final thinkingBuf = StringBuffer();
    final toolCalls = <OxProviderToolCallDelta>[];
    final contentBlocks = <OxProviderContentBlockDelta>[];

    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (part is! Map) continue;
      final rawSig = part['thoughtSignature'] ?? part['thought_signature'];
      final signature = rawSig is String ? rawSig : '';

      if (part['thought'] == true) {
        final hasText = part['text'] is String;
        final thoughtText = hasText ? part['text'] as String : '';
        if (thoughtText.isNotEmpty) {
          thinkingBuf.write(thoughtText);
        }
        contentBlocks.add(
          OxProviderContentBlockDelta(
            index: i,
            hasExplicitIndex: false,
            type: 'thinking',
            thinking: thoughtText,
            signature: signature,
            hasTextField: hasText,
          ),
        );
        continue;
      }

      if (part['functionCall'] is Map) {
        final fc = part['functionCall'] as Map;
        final name = fc['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final rawId = fc['id']?.toString() ?? '';
        final hasExplicitId = rawId.isNotEmpty;
        final args = fc['args'];
        final encodedArgs = args is Map ? jsonEncode(args) : '{}';
        toolCalls.add(
          OxProviderToolCallDelta(
            index: i,
            hasExplicitIndex: false,
            id: rawId,
            name: name,
            arguments: encodedArgs,
            replaceArguments: true,
          ),
        );
        contentBlocks.add(
          OxProviderContentBlockDelta(
            index: i,
            hasExplicitIndex: false,
            type: 'tool_use',
            id: rawId,
            hasExplicitId: hasExplicitId,
            name: name,
            arguments: encodedArgs,
            replaceArguments: true,
            signature: signature,
          ),
        );
        continue;
      }

      final hasText = part['text'] is String;
      final partText = hasText ? part['text'] as String : '';
      if (partText.isNotEmpty) {
        textBuf.write(partText);
      }
      if (partText.isNotEmpty || signature.isNotEmpty) {
        contentBlocks.add(
          OxProviderContentBlockDelta(
            index: i,
            hasExplicitIndex: false,
            type: 'text',
            text: partText,
            signature: signature,
            hasTextField: hasText,
          ),
        );
      }
    }

    final event = OxProviderStreamEvent(
      text: textBuf.toString(),
      thinking: thinkingBuf.toString(),
      toolCalls: toolCalls,
      contentBlocks: contentBlocks,
    );
    return event.isEmpty ? null : event;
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
      // query 模式通过 URL ?key= 传递密钥，不写请求头。
    } else if (mode == 'custom') {
      return sanitizeAndMergeHeaders(base, customHeaders, apiKey: trimmedKey);
    } else if (mode == 'header' &&
        headerName != null &&
        headerName.trim().isNotEmpty) {
      if (trimmedKey.isNotEmpty) {
        base[headerName.trim()] = trimmedKey;
      }
    } else {
      if (trimmedKey.isNotEmpty) {
        base['x-goog-api-key'] = trimmedKey;
      }
    }

    return sanitizeAndMergeHeaders(base, customHeaders, apiKey: trimmedKey);
  }
}
