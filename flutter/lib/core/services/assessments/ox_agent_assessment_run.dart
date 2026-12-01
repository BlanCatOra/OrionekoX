import 'dart:convert';

import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_block.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';

import 'ox_assessment_catalog.dart';
import 'ox_assessment_store.dart';

/// 使用 Agent 的 Provider 进行一次独立作答，应用按原量表在本机计分。
class OxAgentAssessmentRun {
  OxAgentAssessmentRun(this.providers, this.agentId);

  final OxAppProviders providers;
  final String agentId;
  final _stream = OxChatStreamService();
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _stream.stop();
  }

  Future<OxAssessmentRun> answer(
    OxAssessmentStore store,
    String instrumentId,
  ) async {
    final agent = providers.activeAgentById(agentId);
    if (agent == null || providers.agentUsesHarness(agent)) {
      throw const FormatException('请选择已配置 API 的 Agent。');
    }
    final provider = providers.resolveProviderForAgent(agent);
    final model = providers.resolveEffectiveModel(agentId: agent.id);
    if (provider == null || !provider.isConfigured || model.isEmpty) {
      throw const FormatException('请先为此 Agent 配置 Provider 和模型。');
    }
    void checkCurrent() {
      final liveAgent = providers.activeAgentById(agent.id);
      if (_cancelled ||
          !identical(liveAgent, agent) ||
          !provider.hasSameChatDestination(
            providers.resolveProviderForAgent(agent),
          ) ||
          providers.resolveEffectiveModel(agentId: agent.id) != model) {
        throw const FormatException('作答已停止，请重新开始。');
      }
    }

    final run = await store.start(instrumentId);
    checkCurrent();
    final definition = run.definition;
    final protocol = OxProviderRegistry.resolve(provider.protocol);
    final variables = providers.promptVariablesForAgent(agent);
    final persona = [
      OxPromptBlock.expand(
        title: agent.name,
        source: agent.systemPrompt,
        values: variables,
        syntax: OxPromptSyntax.persona,
      ).text,
      for (final module in agent.promptModules)
        if (module.enabled && !module.isOxMd && module.writingStyle == null)
          OxPromptBlock.expand(
            title: module.title,
            source: module.content,
            values: variables,
            syntax: OxPromptSyntax.module,
            tokenBudget: module.tokenBudget,
          ).text,
    ].where((text) => text.isNotEmpty).join('\n\n');
    final messages = [
      {
        'role': 'system',
        'content':
            '你是 ${agent.name}。请根据下列人物设定回答量表。'
            '对每道题按自己的角色作答，返回一个 JSON 对象，键为题号，值为选项整数。'
            '给全部题号各选一个选项。\n\n$persona',
      },
      {
        'role': 'user',
        'content': jsonEncode({
          'name': definition.name,
          'options': {
            for (final option in definition.options)
              '${option.value}': option.label,
          },
          'items': {
            for (final item in definition.items) '${item.id}': item.text,
          },
        }),
      },
    ];
    final body = StringBuffer();
    var received = false;
    String? failure;
    await _stream.streamWithProtocol(
      protocol: protocol,
      timeoutSec: provider.timeoutSec,
      endpoint: protocol.resolveChatUri(
        baseUrl: provider.endpoint,
        model: model,
        apiKey: provider.apiKey,
        authTypeOverride: provider.authType,
      ),
      headers: protocol.buildAuthHeaders(
        apiKey: provider.apiKey,
        headerName: provider.authHeaderName,
        authTypeOverride: provider.authType,
        customHeaders: provider.customHeaders,
      ),
      body: protocol.buildRequestBody(
        model: model,
        messages: messages,
        maxTokens: 4096,
      ),
      sessionId: run.runId,
      beforeRequestWrite: checkCurrent,
      onDelta: (_, delta) {
        if (body.length + delta.length > 32000) {
          failure = '模型输出过长，请重新作答。';
          _stream.stop();
        } else {
          body.write(delta);
        }
      },
      onDone: (_) => received = true,
      onError: (_, __) => failure = '模型请求失败，请检查 Provider 连接后重试。',
    );
    checkCurrent();
    if (!received || failure != null) {
      throw FormatException(failure ?? '模型响应中断，请重新作答。');
    }
    return store.completeFromModel(
      run,
      modelLabel: model,
      answers: _answers(definition, body.toString()),
      checkCurrent: checkCurrent,
    );
  }

  static Map<int, int> _answers(
    OxAssessmentDefinition definition,
    String body,
  ) {
    const invalid = FormatException('模型没有为每道题返回有效选项，请重新作答。');
    final text = body
        .trim()
        .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '');
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw invalid;
    }
    if (decoded is! Map || decoded.length != definition.items.length)
      throw invalid;
    final answers = <int, int>{};
    for (final item in definition.items) {
      final value = decoded['${item.id}'];
      if (value is! int || !definition.allowsValue(value)) throw invalid;
      answers[item.id] = value;
    }
    return answers;
  }
}
