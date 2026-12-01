import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';

import 'ox_operit_prompt_family.dart';
import 'ox_operit_prompt_grants.dart';
import 'ox_operit_prompt_pipeline.dart';
import 'ox_operit_prompt_runner.dart';

/// 一次本地 API 摘要的授权快照。脚本只能修改摘要请求和摘要正文。
class OxOperitSummaryRun {
  OxOperitSummaryRun._(this._pipeline, this._grants);

  static const _family = OxOperitPromptFamily.summary;
  static const _stageBudget = Duration(seconds: 10);
  final OxOperitPromptPipeline _pipeline;
  final List<OxOperitPromptGrant> _grants;
  final _modules = <String, OxOperitPromptModule>{};
  OxOperitPromptCancellation? _activeHook;
  OxChatStreamService? _stream;
  bool _cancelled = false;

  static OxOperitSummaryRun? start(
    OxOperitPromptPipeline? pipeline,
    String agentId,
  ) {
    if (pipeline == null) return null;
    final enabled = pipeline.grants.forAgent(agentId, family: _family);
    return enabled.isEmpty ? null : OxOperitSummaryRun._(pipeline, enabled);
  }

  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _activeHook?.cancel();
    _stream?.stop();
  }

  void checkAuthorization() {
    if (_grants.any((grant) => !_pipeline.grants.isCurrent(grant))) {
      throw const FormatException('摘要回调授权已更改，请重新压缩。');
    }
    for (final module in _modules.values) {
      _pipeline.runner.ensureCurrent(module);
    }
  }

  Future<String> generate({
    required String sessionId,
    required String model,
    required String systemPrompt,
    int? summaryTokenBudget,
    required String? previousSummary,
    required List<Map<String, dynamic>> chatHistory,
    required OxChatStreamService stream,
    required OxProviderProtocol protocol,
    required Uri endpoint,
    required Map<String, String> headers,
    required OxProviderRequestOptions options,
    required int timeoutSec,
    required void Function() checkCurrent,
  }) async {
    void validate() {
      checkCurrent();
      if (cancelled) throw const FormatException('已取消上下文压缩。');
      checkAuthorization();
    }

    final runner = _pipeline.runner;
    for (final grant in _grants) {
      if (_modules.containsKey(grant.packageKey)) continue;
      validate();
      final installed = runner.store.find(grant.packageKey);
      if (installed == null ||
          installed.installation != grant.installation ||
          installed.sourceDigest != grant.sourceDigest) {
        throw const FormatException('摘要工具包已更改，请检查授权。');
      }
      final module = await runner.open(installed);
      if (module == null) throw const FormatException('工具包缺少摘要回调入口。');
      _modules[grant.packageKey] = module;
      validate();
    }
    final ordered = [..._grants]
      ..sort((a, b) {
        final byPackage = _modules[a.packageKey]!.installed.package.id
            .compareTo(_modules[b.packageKey]!.installed.package.id);
        return byPackage != 0 ? byPackage : a.hookId.compareTo(b.hookId);
      });
    final languageTag = runner.languageTag;
    final useEnglish = !languageTag.toLowerCase().startsWith('zh');
    final metadata = <String, dynamic>{
      'providerModel': model,
      'sourceMessageCount': chatHistory.length,
    };
    final context = _SummaryContext({
      'functionType': 'SUMMARY',
      'useEnglish': useEnglish,
      'previousSummary': previousSummary,
      'chatHistory': chatHistory,
      'preparedHistory': const <Map<String, dynamic>>[],
      'systemPrompt': [
        useEnglish
            ? 'Summarize the older conversation for a later turn. Preserve the goal, constraints, progress, decisions, tool and file details, and next steps. Use only information in the conversation.'
            : systemPrompt.trim(),
        if (summaryTokenBudget != null)
          useEnglish
              ? 'Write a compact summary within about $summaryTokenBudget tokens. Omit empty sections.'
              : '摘要控制在约 $summaryTokenBudget tok 内，略去没有内容的章节。',
        if (previousSummary != null)
          '${useEnglish ? 'Previous summary' : '上次摘要'}\n$previousSummary',
      ].join('\n\n'),
      'summaryPrompt': useEnglish
          ? 'Write the updated summary.'
          : '请写出更新后的会话摘要。',
      'summaryResult': null,
      'modelParameters': _modelParameters(options),
    });

    Future<void> dispatch(String stage, Map<String, dynamic> metadata) async {
      context.payload['metadata'] = metadata;
      final budget = Stopwatch()..start();
      for (final grant in ordered) {
        validate();
        final remaining = _stageBudget - budget.elapsed;
        if (remaining <= Duration.zero) break;
        final module = _modules[grant.packageKey]!;
        final packageId = module.installed.package.id;
        final cancellation = OxOperitPromptCancellation();
        _activeHook = cancellation;
        final deadline = Timer(remaining, cancellation.cancel);
        try {
          final value = await runner.run(
            module,
            {
              ...oxOperitPromptEvent(
                stage: stage,
                packageId: packageId,
                hookId: grant.hookId,
                payload: context.payload,
              ),
              'containerPackageName': packageId,
              'pluginId': grant.hookId,
            },
            family: _family,
            checkCurrent: validate,
            cancellation: cancellation,
            languageTag: languageTag,
          );
          validate();
          if (cancellation.cancelled || budget.elapsed >= _stageBudget) break;
          context.apply(value, stage);
        } on Exception catch (error) {
          validate();
          debugPrint('摘要回调执行未完成 [$packageId:${grant.hookId}] $stage');
          if (cancellation.cancelled ||
              error is FormatException && error.message == 'Operit 脚本执行超时') {
            break;
          }
        } finally {
          deadline.cancel();
          _activeHook = null;
        }
      }
    }

    await dispatch(_family.stages[0], metadata);
    context.buildHistoryIfNeeded();
    final sourceBeforeSend = context.source;
    final preparedBeforeSend = context.preparedHistory;
    await dispatch(_family.stages[1], {
      ...metadata,
      'preparedMessageCount': preparedBeforeSend.length,
    });
    if (identical(preparedBeforeSend, context.preparedHistory) &&
        context.source != sourceBeforeSend) {
      context.buildHistory();
    }
    validate();
    final messages = context.requestMessages;
    if (messages.isEmpty) throw const FormatException('摘要请求没有可发送的消息。');
    final body = protocol.buildRequestBody(
      model: model,
      messages: messages,
      options: options,
    );
    final text = StringBuffer();
    OxProviderUsage? usage;
    OxStreamCompletion? completion;
    var receivedBytes = 0;
    var failed = false;
    var exceeded = false;
    _stream = stream;
    try {
      await stream
          .streamWithProtocol(
            protocol: protocol,
            timeoutSec: timeoutSec,
            beforeRequestWrite: validate,
            onProtocolEnd: (result) => completion = result,
            onUsage: (_, update) => usage = usage?.updated(update) ?? update,
            endpoint: endpoint,
            headers: headers,
            body: body,
            sessionId: sessionId,
            onDelta: (_, delta) {
              receivedBytes += utf8.encode(delta).length;
              if (receivedBytes > 1024 * 1024) {
                exceeded = true;
                stream.stop();
                return;
              }
              text.write(delta);
            },
            onDone: (_) {},
            onError: (_, _) => failed = true,
          )
          .timeout(
            Duration(seconds: timeoutSec > 0 ? timeoutSec : 120),
            onTimeout: () {
              stream.stop();
              throw const FormatException('模型摘要请求超时，请重试。');
            },
          );
    } finally {
      _stream = null;
    }
    validate();
    if (exceeded) throw const FormatException('模型摘要超过 1 MiB 的正文上限。');
    if (failed || completion != OxStreamCompletion.completed) {
      throw const FormatException('模型未完成摘要，请检查服务商后重试。');
    }
    context.payload['summaryResult'] = text.toString().trim();
    await dispatch(_family.stages[2], {
      ...metadata,
      'preparedMessageCount': messages.length,
      'inputTokens': ?usage?.inputTokens,
      'cachedInputTokens': ?usage?.cacheRead,
      'outputTokens': ?usage?.outputTokens,
    });
    validate();
    final result = context.payload['summaryResult'] as String;
    if (result.trim().isEmpty) throw const FormatException('模型未返回摘要正文。');
    return result;
  }

  static List<Map<String, dynamic>> _modelParameters(
    OxProviderRequestOptions options,
  ) => [
    for (final (name, value) in [
      ('temperature', options.temperature),
      ('top_p', options.topP),
      ('top_k', options.topK),
      ('max_tokens', options.maxTokens),
      ('presence_penalty', options.presencePenalty),
      ('frequency_penalty', options.frequencyPenalty),
      ('seed', options.seed),
    ])
      {
        'id': name,
        'name': name,
        'apiName': name,
        'valueType': value is double ? 'FLOAT' : 'INT',
        'isEnabled': value != null,
        'currentValue': value,
      },
  ];
}

class _SummaryContext {
  _SummaryContext(this.payload);
  final Map<String, dynamic> payload;

  (String, List<Map<String, dynamic>>, String) get source => (
    payload['systemPrompt'] as String,
    payload['chatHistory'] as List<Map<String, dynamic>>,
    payload['summaryPrompt'] as String,
  );

  List<Map<String, dynamic>> get preparedHistory =>
      payload['preparedHistory'] as List<Map<String, dynamic>>;

  void buildHistoryIfNeeded() {
    if (preparedHistory.isEmpty) buildHistory();
  }

  void buildHistory() {
    final (system, chat, prompt) = source;
    payload['preparedHistory'] = <Map<String, dynamic>>[
      {
        'kind': 'SYSTEM',
        'content': system,
        'toolName': null,
        'metadata': const {},
      },
      ...chat,
      {
        'kind': 'USER',
        'content': prompt,
        'toolName': null,
        'metadata': const {},
      },
    ];
  }

  List<Map<String, dynamic>> get requestMessages => [
    for (final turn in preparedHistory)
      {
        'role': switch (turn['kind']) {
          'SYSTEM' => 'system',
          'USER' => 'user',
          _ => 'assistant',
        },
        'content': turn['content'],
      },
  ];

  void apply(Object? value, String stage) {
    if (value is String) {
      payload[stage == 'after_generate_summary'
              ? 'summaryResult'
              : 'summaryPrompt'] =
          value;
    } else if (value is Map<String, dynamic>) {
      for (final key in ['systemPrompt', 'summaryPrompt', 'summaryResult']) {
        if (value[key] case final String text when text.trim().isNotEmpty) {
          payload[key] = text;
        }
      }
      for (final key in ['chatHistory', 'preparedHistory']) {
        if (value[key] case final List rows) {
          payload[key] = [
            for (final row in rows.whereType<Map<String, dynamic>>())
              ?oxOperitReadPromptTurn(row),
          ];
        }
      }
      if (value['metadata'] case final Map<String, dynamic> metadata) {
        payload['metadata'] = {...payload['metadata'] as Map, ...metadata};
      }
    }
  }
}
