import 'dart:convert';

import 'package:orionekox/core/services/providers/ox_anthropic_tool_search.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';

/// Anthropic Messages 协议实现（`/messages`）。
class OxAnthropicProtocol extends OxProviderProtocol {
  const OxAnthropicProtocol();

  static const String apiVersion = '2023-06-01';
  static const int defaultMaxTokens = 4096;

  static const _samplingModels = {
    'claude-3-opus-latest', 'claude-3-opus-20240229', 'claude-3-sonnet-20240229',
    'claude-3-haiku-20240307', 'claude-3-5-sonnet-20240620', 'claude-3-5-sonnet-20241022',
    'claude-3-5-haiku-latest', 'claude-3-5-haiku-20241022',
    'claude-3-7-sonnet-latest', 'claude-3-7-sonnet-20250219',
    'claude-sonnet-4-0', 'claude-sonnet-4-20250514', 'claude-opus-4-0',
    'claude-opus-4-20250514', 'claude-opus-4-1-20250805', 'claude-haiku-4-5',
    'claude-haiku-4-5-20251001', 'claude-sonnet-4-5', 'claude-sonnet-4-5-20250929',
    'claude-opus-4-5', 'claude-opus-4-5-20251101', 'claude-sonnet-4-6', 'claude-opus-4-6',
  };

  @override
  OxAgentSamplingSupport agentSamplingSupport(
    String model,
    OxProviderRequestOptions options,
  ) {
    final id = model.trim().toLowerCase().split('/').last;
    if (!_samplingModels.contains(id)) return const OxAgentSamplingSupport();
    final thinking = _resolveThinkingBudget(options) != null;
    return OxAgentSamplingSupport(
      minimumTopP: thinking ? 0.95 : 0.0,
      topK: !thinking,
      temperatureExcludesTopP: !thinking && _claude4Plus.hasMatch(id),
    );
  }

  static final _claude4Plus = RegExp(r'claude-(?:sonnet|opus|haiku|fable|mythos)-[4-9]');

  @override
  String get id => 'anthropic';

  @override
  String get displayName => 'Anthropic Messages';

  @override
  OxProviderAuthType get authType => OxProviderAuthType.header;

  @override
  String chatUrl(String baseUrl) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.endsWith('/messages')) return base;
    return '$base/messages';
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
    final convertedMessages = <Map<String, dynamic>>[];
    final toolSearch = OxAnthropicToolSearch.plan(model, tools, options);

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
          final blocks = <Map<String, dynamic>>[];
          for (final rb in rawBlocks) {
            if (rb is! Map) continue;
            final bType = rb['type']?.toString() ?? '';
            if (bType == 'thinking') {
              final sig = rb['signature']?.toString() ?? '';
              if (sig.isNotEmpty) {
                blocks.add(<String, dynamic>{
                  'type': 'thinking',
                  'thinking': rb['thinking']?.toString() ?? '',
                  'signature': sig,
                });
              }
            } else if (bType == 'redacted_thinking') {
              final data = rb['data']?.toString() ?? '';
              if (data.isNotEmpty) {
                blocks.add(<String, dynamic>{
                  'type': 'redacted_thinking',
                  'data': data,
                });
              }
            } else if (bType == 'text') {
              final t = rb['text']?.toString() ?? '';
              if (t.isNotEmpty) {
                blocks.add(<String, dynamic>{'type': 'text', 'text': t});
              }
            } else if (bType == 'tool_use') {
              blocks.add(<String, dynamic>{
                'type': 'tool_use',
                'id': rb['id']?.toString() ?? '',
                'name': rb['name']?.toString() ?? '',
                'input': _decodeToolInputObject(rb['arguments']),
              });
            } else if (toolSearch != null &&
                OxAnthropicToolSearch.isSearchBlock(rb)) {
              blocks.add(Map<String, dynamic>.from(rb));
            }
          }
          if (blocks.isNotEmpty) {
            if (toolSearch != null) {
              OxAnthropicToolSearch.discoveredNames(blocks, toolSearch.names);
            }
            convertedMessages.add(<String, dynamic>{
              'role': 'assistant',
              'content': blocks,
            });
            idx += 1;
            continue;
          }
        }

        final text = m['content']?.toString() ?? '';
        final rawCalls = m['tool_calls'];
        if (rawCalls is List && rawCalls.isNotEmpty) {
          final blocks = <Map<String, dynamic>>[];
          if (text.isNotEmpty) {
            blocks.add(<String, dynamic>{'type': 'text', 'text': text});
          }
          for (final rawCall in rawCalls) {
            if (rawCall is! Map) continue;
            final fn = rawCall['function'];
            if (fn is! Map) continue;
            blocks.add(<String, dynamic>{
              'type': 'tool_use',
              'id': rawCall['id']?.toString() ?? '',
              'name': fn['name']?.toString() ?? '',
              'input': _decodeToolInputObject(fn['arguments']),
            });
          }
          convertedMessages.add(<String, dynamic>{
            'role': 'assistant',
            'content': blocks,
          });
        } else {
          convertedMessages.add(<String, dynamic>{
            'role': 'assistant',
            'content': text,
          });
        }
        idx += 1;
        continue;
      }

      if (role == 'tool') {
        // 同一轮连续多条工具结果合并为单条 user 消息的 tool_result 块数组。
        final resultBlocks = <Map<String, dynamic>>[];
        while (idx < messages.length &&
            messages[idx]['role']?.toString() == 'tool') {
          final tm = messages[idx];
          final isError = tm['is_error'] == true;
          resultBlocks.add(<String, dynamic>{
            'type': 'tool_result',
            'tool_use_id': tm['tool_call_id']?.toString() ?? '',
            'content': tm['content']?.toString() ?? '',
            if (isError) 'is_error': true,
          });
          idx += 1;
        }
        convertedMessages.add(<String, dynamic>{
          'role': 'user',
          'content': resultBlocks,
        });
        continue;
      }

      final rawImages = m['images'];
      if (rawImages is List && rawImages.isNotEmpty) {
        final blocks = <Map<String, dynamic>>[];
        for (final item in rawImages) {
          if (item is! Map) continue;
          final mime = item['mime']?.toString().trim() ?? 'image/png';
          final data = item['data']?.toString().trim() ?? '';
          if (data.isEmpty) continue;
          blocks.add(<String, dynamic>{
            'type': 'image',
            'source': <String, dynamic>{
              'type': 'base64',
              'media_type': mime,
              'data': data,
            },
          });
        }
        final text = m['content']?.toString() ?? '';
        if (text.isNotEmpty) {
          blocks.add(<String, dynamic>{'type': 'text', 'text': text});
        }
        if (blocks.isNotEmpty) {
          convertedMessages.add(<String, dynamic>{
            'role': 'user',
            'content': blocks,
          });
          idx += 1;
          continue;
        }
      }
      convertedMessages.add(<String, dynamic>{
        'role': 'user',
        'content': m['content']?.toString() ?? '',
      });
      idx += 1;
    }

    final effectiveTemp = temperature ?? options?.temperature;
    final requestedMax = maxTokens ?? options?.maxTokens;
    final thinkingBudget = _resolveThinkingBudget(options);
    var resolvedMaxTokens = (requestedMax != null && requestedMax > 0)
        ? requestedMax
        : defaultMaxTokens;
    if (thinkingBudget != null && resolvedMaxTokens <= thinkingBudget) {
      final headroom =
          requestedMax != null && requestedMax > 0 ? requestedMax : 4096;
      resolvedMaxTokens = thinkingBudget + headroom;
    }

    final body = <String, dynamic>{
      if (model.isNotEmpty) 'model': model,
      'max_tokens': resolvedMaxTokens,
      'stream': stream,
      if (systemBuf.isNotEmpty) 'system': systemBuf.toString(),
      'messages': convertedMessages,
    };

    if (tools.isNotEmpty) {
      final convertedTools = <Map<String, dynamic>>[
        if (toolSearch != null) OxAnthropicToolSearch.declaration,
      ];
      for (final t in tools) {
        final fn = t['function'];
        if (fn is Map) {
          final schema = fn['parameters'];
          convertedTools.add(<String, dynamic>{
            'name': fn['name']?.toString() ?? '',
            if (fn['description'] is String &&
                (fn['description'] as String).isNotEmpty)
              'description': fn['description'],
            'input_schema': schema is Map
                ? Map<String, dynamic>.from(schema)
                : <String, dynamic>{'type': 'object'},
            if (toolSearch?.deferred.contains(fn['name']) == true)
              'defer_loading': true,
          });
        } else if (t['name'] is String && t['input_schema'] is Map) {
          convertedTools.add(Map<String, dynamic>.from(t));
        }
      }
      if (convertedTools.isNotEmpty) {
        body['tools'] = convertedTools;
        final choice = (options?.toolChoice ?? 'auto').trim().toLowerCase();
        final disableParallel = options != null && !options.parallelToolCalls;
        if (choice == 'required' || choice == 'any') {
          body['tool_choice'] = <String, dynamic>{
            'type': 'any',
            if (disableParallel) 'disable_parallel_tool_use': true,
          };
        } else if (choice == 'none') {
          body['tool_choice'] = <String, dynamic>{'type': 'none'};
        } else if (disableParallel) {
          body['tool_choice'] = <String, dynamic>{
            'type': 'auto',
            'disable_parallel_tool_use': true,
          };
        }
      }
    }

    final lowerModel = model.trim().toLowerCase();
    final isOfficialClaude = lowerModel.contains('claude-');
    final isClaude4Plus = _claude4Plus.hasMatch(lowerModel);
    final isClaude5Plus = RegExp(
      r'claude-(?:sonnet|opus|haiku|fable|mythos)-[5-9]',
    ).hasMatch(lowerModel);
    // Claude 4.7+ / 5.x 起上游移除 temperature/top_p/top_k，传入即返回 HTTP 400。
    final isClaudeSamplingDeprecated = RegExp(
      r'claude-(?:sonnet|opus|haiku|fable|mythos)-(?:4-[7-9]|[5-9])',
    ).hasMatch(lowerModel);

    final explicitBudget =
        (options?.reasoningBudget != null && options!.reasoningBudget! > 0)
            ? options.reasoningBudget
            : null;
    final rawEffort = (options?.reasoningEffort ?? 'auto').trim().toLowerCase();
    final useOutputEffort = isClaude5Plus &&
        explicitBudget == null &&
        rawEffort.isNotEmpty &&
        rawEffort != 'auto' &&
        rawEffort != 'none';

    if (useOutputEffort) {
      // Claude 5.x 原生支持 output_config.effort（low/medium/high/xhigh/max）。
      body['output_config'] = <String, dynamic>{'effort': rawEffort};
    } else if (thinkingBudget != null) {
      body['thinking'] = <String, dynamic>{
        'type': 'enabled',
        'budget_tokens': thinkingBudget,
      };
      // Anthropic 启用 extended thinking 时：禁止传入非 1.0 的 temperature，且 Claude 官方模型禁用 top_k；
      // 仅旧代 Claude 允许 top_p >= 0.95。
      if (!isClaudeSamplingDeprecated &&
          options?.topP != null &&
          options!.topP! >= 0.95) {
        body['top_p'] = options.topP;
      }
      if (!isOfficialClaude && options?.topK != null && options!.topK! > 0) {
        body['top_k'] = options.topK;
      }
    } else if (!isClaudeSamplingDeprecated) {
      if (effectiveTemp != null) {
        body['temperature'] = effectiveTemp;
      }
      // Claude 4+ 要求 temperature 与 top_p 互斥，同时传入会返回 HTTP 400。
      if (options?.topP != null && !(isClaude4Plus && effectiveTemp != null)) {
        body['top_p'] = options!.topP;
      }
      if (options?.topK != null && options!.topK! > 0) {
        body['top_k'] = options.topK;
      }
    }
    if (options != null && options.stop.isNotEmpty) {
      body['stop_sequences'] = options.stop;
    }

    if (options != null) {
      final extra = options.decodeExtraBody();
      for (final entry in extra.entries) {
        if (entry.key == 'messages' ||
            entry.key == 'system' ||
            entry.key == 'stream') {
          continue;
        }
        body[entry.key] = entry.value;
      }
    }

    return body;
  }

  static int? _resolveThinkingBudget(OxProviderRequestOptions? options) {
    if (options == null) return null;
    if (options.reasoningBudget != null && options.reasoningBudget! > 0) {
      return options.reasoningBudget! < 1024 ? 1024 : options.reasoningBudget!;
    }
    switch (options.reasoningEffort.trim().toLowerCase()) {
      case 'none':
        return null;
      case 'low':
        return 1024;
      case 'medium':
        return 4096;
      case 'high':
        return 8192;
      case 'xhigh':
        return 16384;
      case 'max':
        return 32768;
      default:
        return null;
    }
  }

  static Map<String, dynamic> _decodeToolInputObject(Object? rawArgs) {
    if (rawArgs is Map) return Map<String, dynamic>.from(rawArgs);
    if (rawArgs is String && rawArgs.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawArgs);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // 非对象参数回退为空对象结构，避免破坏请求体 schema。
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
    if (type == 'content_block_start') {
      final block = decoded['content_block'];
      if (block is Map && block['type']?.toString() == 'tool_use') {
        final name = block['name']?.toString() ?? '';
        if (name.isEmpty) return const <OxProviderToolCall>[];
        final input = block['input'];
        final args = input is Map ? jsonEncode(input) : '{}';
        return <OxProviderToolCall>[
          OxProviderToolCall(
            id: block['id']?.toString() ?? '',
            name: name,
            arguments: args,
          ),
        ];
      }
    }

    final content = decoded['content'];
    if (content is List) {
      final out = <OxProviderToolCall>[];
      for (final block in content) {
        if (block is! Map || block['type']?.toString() != 'tool_use') continue;
        final name = block['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final input = block['input'];
        out.add(
          OxProviderToolCall(
            id: block['id']?.toString() ?? '',
            name: name,
            arguments: input is Map ? jsonEncode(input) : '{}',
          ),
        );
      }
      return out;
    }

    return const <OxProviderToolCall>[];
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

    if (type == 'error') {
      final detail = extractProtocolErrorDetail(trimmed);
      return OxProviderStreamEvent(
        error: detail.isEmpty ? 'Anthropic stream error' : detail,
      );
    }

    final blockIndex = (map['index'] as num?)?.toInt() ?? 0;

    if (type == 'content_block_start') {
      final block = map['content_block'];
      if (block is! Map) return null;
      final blockType = block['type']?.toString() ?? '';
      if (OxAnthropicToolSearch.isSearchBlock(block)) {
        return OxProviderStreamEvent(
          contentBlocks: [_toolSearchBlock(blockIndex, block)],
        );
      }
      if (blockType == 'tool_use') {
        final id = block['id']?.toString() ?? '';
        final name = block['name']?.toString() ?? '';
        final input = block['input'];
        final initialArgs = (input is Map && input.isNotEmpty)
            ? jsonEncode(input)
            : '';
        return OxProviderStreamEvent(
          toolCalls: <OxProviderToolCallDelta>[
            OxProviderToolCallDelta(
              index: blockIndex,
              hasExplicitIndex: true,
              id: id,
              name: name,
              arguments: initialArgs,
            ),
          ],
          contentBlocks: <OxProviderContentBlockDelta>[
            OxProviderContentBlockDelta(
              index: blockIndex,
              hasExplicitIndex: true,
              type: 'tool_use',
              id: id,
              hasExplicitId: id.isNotEmpty,
              name: name,
              arguments: initialArgs,
            ),
          ],
        );
      }
      if (blockType == 'thinking') {
        final t = block['thinking'] is String
            ? block['thinking'] as String
            : '';
        final sig = block['signature'] is String
            ? block['signature'] as String
            : '';
        return OxProviderStreamEvent(
          thinking: t,
          contentBlocks: <OxProviderContentBlockDelta>[
            OxProviderContentBlockDelta(
              index: blockIndex,
              hasExplicitIndex: true,
              type: 'thinking',
              thinking: t,
              signature: sig,
            ),
          ],
        );
      }
      if (blockType == 'redacted_thinking') {
        final data = block['data'] is String ? block['data'] as String : '';
        return OxProviderStreamEvent(
          contentBlocks: <OxProviderContentBlockDelta>[
            OxProviderContentBlockDelta(
              index: blockIndex,
              hasExplicitIndex: true,
              type: 'redacted_thinking',
              data: data,
            ),
          ],
        );
      }
      if (blockType == 'text') {
        final t = block['text'] is String ? block['text'] as String : '';
        return OxProviderStreamEvent(
          text: t,
          contentBlocks: <OxProviderContentBlockDelta>[
            OxProviderContentBlockDelta(
              index: blockIndex,
              hasExplicitIndex: true,
              type: 'text',
              text: t,
              hasTextField: true,
            ),
          ],
        );
      }
      return null;
    }

    if (type == 'content_block_delta') {
      final delta = map['delta'];
      if (delta is! Map) return null;
      final deltaType = delta['type']?.toString() ?? '';

      if (deltaType == 'thinking_delta' || delta['thinking'] is String) {
        final thinking = delta['thinking'];
        if (thinking is String && thinking.isNotEmpty) {
          return OxProviderStreamEvent(
            thinking: thinking,
            contentBlocks: <OxProviderContentBlockDelta>[
              OxProviderContentBlockDelta(
                index: blockIndex,
                hasExplicitIndex: true,
                type: 'thinking',
                thinking: thinking,
              ),
            ],
          );
        }
        return null;
      }

      if (deltaType == 'signature_delta' || delta['signature'] is String) {
        final sig = delta['signature'];
        if (sig is String && sig.isNotEmpty) {
          return OxProviderStreamEvent(
            contentBlocks: <OxProviderContentBlockDelta>[
              OxProviderContentBlockDelta(
                index: blockIndex,
                hasExplicitIndex: true,
                type: 'thinking',
                signature: sig,
              ),
            ],
          );
        }
        return null;
      }

      if (deltaType == 'input_json_delta' || delta['partial_json'] is String) {
        final partial = delta['partial_json'];
        if (partial is String && partial.isNotEmpty) {
          return OxProviderStreamEvent(
            toolCalls: <OxProviderToolCallDelta>[
              OxProviderToolCallDelta(
                index: blockIndex,
                hasExplicitIndex: true,
                arguments: partial,
              ),
            ],
            contentBlocks: <OxProviderContentBlockDelta>[
              OxProviderContentBlockDelta(
                index: blockIndex,
                hasExplicitIndex: true,
                type: 'tool_use',
                arguments: partial,
              ),
            ],
          );
        }
        return null;
      }

      if (deltaType == 'text_delta' || delta['text'] is String) {
        final text = delta['text'];
        if (text is String && text.isNotEmpty) {
          return OxProviderStreamEvent(
            text: text,
            contentBlocks: <OxProviderContentBlockDelta>[
              OxProviderContentBlockDelta(
                index: blockIndex,
                hasExplicitIndex: true,
                type: 'text',
                text: text,
                hasTextField: true,
              ),
            ],
          );
        }
      }
      return null;
    }

    if (type == 'message_start') {
      final message = map['message'];
      if (message is! Map) return null;
      final blocks = message['content'];
      return OxProviderStreamEvent.withUsage(
        blocks is List ? _parseContentBlocks(blocks) : null, _usage(message),
      );
    }
    if (type == 'message_delta') {
      return OxProviderStreamEvent.withUsage(null, _usage(map));
    }

    // 非流式完整 message 响应。
    if (map['content'] is List) {
      return OxProviderStreamEvent.withUsage(_parseContentBlocks(map['content'] as List<Object?>), _usage(map));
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
    final content = map['content'];
    if (content is List) {
      return OxProviderStreamEvent.withUsage(_parseContentBlocks(content), _usage(map));
    }
    return parseStreamEvent(trimmed);
  }

  static OxProviderContentBlockDelta _toolSearchBlock(int index, Map block) =>
      OxProviderContentBlockDelta(
        index: index,
        type: block['type'] as String,
        serverBlock: Map<String, dynamic>.from(block),
      );

  OxProviderUsage? _usage(Map message) => OxProviderUsage.read(
    message['usage'], input: 'input_tokens', output: 'output_tokens',
    cacheRead: 'cache_read_input_tokens', cacheWrite: 'cache_creation_input_tokens',
  );

  OxProviderStreamEvent? _parseContentBlocks(List<Object?> content) {
    final textBuf = StringBuffer();
    final thinkingBuf = StringBuffer();
    final toolCalls = <OxProviderToolCallDelta>[];
    final contentBlocks = <OxProviderContentBlockDelta>[];

    for (var i = 0; i < content.length; i++) {
      final block = content[i];
      if (block is! Map) continue;
      final blockType = block['type']?.toString() ?? '';
      if (OxAnthropicToolSearch.isSearchBlock(block)) {
        contentBlocks.add(_toolSearchBlock(i, block));
      } else if (blockType == 'text' && block['text'] is String) {
        final t = block['text'] as String;
        textBuf.write(t);
        contentBlocks.add(
          OxProviderContentBlockDelta(
            index: i,
            hasExplicitIndex: true,
            type: 'text',
            text: t,
            hasTextField: true,
          ),
        );
      } else if (blockType == 'thinking') {
        final t = block['thinking'] is String
            ? block['thinking'] as String
            : '';
        final sig = block['signature'] is String
            ? block['signature'] as String
            : '';
        thinkingBuf.write(t);
        contentBlocks.add(
          OxProviderContentBlockDelta(
            index: i,
            hasExplicitIndex: true,
            type: 'thinking',
            thinking: t,
            signature: sig,
          ),
        );
      } else if (blockType == 'redacted_thinking') {
        final data = block['data'] is String ? block['data'] as String : '';
        contentBlocks.add(
          OxProviderContentBlockDelta(
            index: i,
            hasExplicitIndex: true,
            type: 'redacted_thinking',
            data: data,
          ),
        );
      } else if (blockType == 'tool_use') {
        final name = block['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final id = block['id']?.toString() ?? '';
        final input = block['input'];
        final encoded = input is Map ? jsonEncode(input) : '{}';
        toolCalls.add(
          OxProviderToolCallDelta(
            index: i,
            hasExplicitIndex: true,
            id: id,
            name: name,
            arguments: encoded,
            replaceArguments: true,
          ),
        );
        contentBlocks.add(
          OxProviderContentBlockDelta(
            index: i,
            hasExplicitIndex: true,
            type: 'tool_use',
            id: id,
            hasExplicitId: id.isNotEmpty,
            name: name,
            arguments: encoded,
            replaceArguments: true,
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
    final base = <String, String>{'anthropic-version': apiVersion};

    if (mode == 'none' || mode == 'query') {
      // 保留版本头，不附带密钥头。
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
        base['x-api-key'] = trimmedKey;
      }
    }

    return sanitizeAndMergeHeaders(base, customHeaders, apiKey: trimmedKey);
  }
}
