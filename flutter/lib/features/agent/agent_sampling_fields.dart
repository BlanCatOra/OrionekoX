import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

typedef AgentEditorSamplingDraft = ({
  double? temperature,
  double? topP,
  int? topK,
});
typedef AgentEditorSamplingBuilder = Widget Function(
  String model,
  AgentEditorSamplingDraft draft,
  ValueChanged<AgentEditorSamplingDraft> onChanged,
);

/// Agent 编辑与聊天快捷设置使用同一组采样来源与选项。
class AgentSamplingFields extends StatelessWidget {
  const AgentSamplingFields({
    super.key,
    required this.agent,
    required this.provider,
    required this.model,
    required this.onTemperature,
    this.onMaxTokens,
    this.onTopP,
    this.onTopK,
    this.showSlider = true,
  });

  final OxAgentSummary agent;
  final OxProviderConfig? provider;
  final String model;
  final ValueChanged<double?> onTemperature;
  final ValueChanged<int?>? onMaxTokens;
  final ValueChanged<double?>? onTopP;
  final ValueChanged<int?>? onTopK;
  final bool showSlider;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final options = provider?.toRequestOptions(agent: agent, model: model);
    final protocol = provider?.protocol;
    final extra = options?.decodeExtraBody() ?? const {};
    final gemini = protocol == 'gemini';
    final customGeneration = gemini && extra.containsKey('generationConfig');
    final adapter = OxProviderRegistry.resolve(protocol);
    Map fields(double? temperature) {
      final body = adapter.buildRequestBody(
        model: model,
        messages: const [],
        options: options,
        temperature: temperature,
      );
      final payload = gemini ? body['generationConfig'] : body;
      return payload is Map ? payload : const {};
    }

    final values = fields(null);
    final outputKey = switch (protocol) {
      'gemini' => 'maxOutputTokens',
      'openai-responses' => 'max_output_tokens',
      'openai' when values.containsKey('max_completion_tokens') =>
        'max_completion_tokens',
      _ => 'max_tokens',
    };
    final customTemp =
        customGeneration || !gemini && extra.containsKey('temperature');
    final customMax =
        customGeneration || !gemini && extra.containsKey(outputKey);
    final tempSupported =
        values.containsKey('temperature') ||
        (options?.temperature == null &&
            fields(0.7).containsKey('temperature'));
    final tempMax = provider?.agentTemperatureMax ?? 2.0;
    final temp = agent.temperatureOverride;
    final limit = agent.maxTokensOverride;
    final wireTemp = values['temperature'];
    final wireMax = values[outputKey];

    final support = provider?.agentSamplingSupport(model, extra: extra);
    final p = agent.topPOverride;
    final k = agent.topKOverride;
    final minP = support?.minimumTopP;
    final customP = customGeneration || !gemini && extra.containsKey('top_p');
    final customK = customGeneration || !gemini && extra.containsKey('top_k');
    final temperatureBlocksP =
        support?.temperatureExcludesTopP == true &&
        (temp != null || customTemp);
    final usingP =
        support?.temperatureExcludesTopP == true &&
        support!.acceptsTopP(p) &&
        !temperatureBlocksP &&
        !customP;
    final customPReplacesTemp =
        p != null &&
        support?.temperatureExcludesTopP == true &&
        customP &&
        wireTemp == null;
    final editableTemp = !customTemp && !customPReplacesTemp && tempSupported;
    final tempSource = customPReplacesTemp
        ? '当前请求使用服务商自定义 Top P'
        : usingP
        ? '当前请求使用本 Agent 的 Top P'
        : !customTemp && !tempSupported
        ? '当前模型请求省略温度'
        : _source(
            agentValue: temp?.toStringAsFixed(2),
            providerValue: provider?.temperature?.toStringAsFixed(2),
            sent: wireTemp is num ? wireTemp.toStringAsFixed(2) : null,
            custom: customTemp,
          );
    final limitSource = _source(
      agentValue: limit?.toString(),
      providerValue: (provider?.maxTokens ?? 0) > 0
          ? provider!.maxTokens.toString()
          : null,
      sent: wireMax is num ? wireMax.toString() : null,
      custom: customMax,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('采样温度 · $tempSource', style: t.typography.label),
        if (editableTemp || temp != null) ...[
          SizedBox(height: t.spacing.xs),
          OxChoiceChipGroup<double?>(
            key: const ValueKey('agent-temperature'),
            compact: true,
            items: [
              const OxSegmentItem(value: null, label: '继承'),
              if (editableTemp) ...[
                const OxSegmentItem(value: 0.25, label: '精准严谨'),
                const OxSegmentItem(value: 0.70, label: '均衡'),
                OxSegmentItem(value: 1.15.clamp(0.0, tempMax), label: '创意'),
              ],
            ],
            selectedValue: temp,
            onChanged: onTemperature,
          ),
          if (showSlider && temp != null && editableTemp)
            OxParameterSlider(
              label: '微调温度',
              value: temp.clamp(0.0, tempMax),
              min: 0,
              max: tempMax,
              divisions: (tempMax * 20).round(),
              formatValue: (v) => v.toStringAsFixed(2),
              onChanged: onTemperature,
            ),
        ],
        if (onTopP != null && (minP != null || p != null)) ...[
          SizedBox(height: t.spacing.sm),
          _FilterField(
            label: 'Top P',
            value: p,
            inherited: provider?.topP,
            sent: values[gemini ? 'topP' : 'top_p'],
            min: minP ?? 0.0,
            max: 1.0,
            initial: 0.95,
            custom: customP,
            blocked: minP == null
                ? '此模型未确认可调'
                : temperatureBlocksP
                ? (customTemp ? '服务商自定义请求体已指定温度' : '当前请求使用本 Agent 的温度')
                : null,
            onChange: onTopP!,
          ),
        ],
        if (onTopK != null && (support?.topK == true || k != null)) ...[
          SizedBox(height: t.spacing.sm),
          _FilterField(
            label: 'Top K',
            integer: true,
            value: k?.toDouble(),
            inherited: (provider?.topK ?? 0) > 0
                ? provider!.topK.toDouble()
                : null,
            sent: values[gemini ? 'topK' : 'top_k'],
            min: 1.0,
            max: math
                .max(200, math.max(provider?.topK ?? 0, k ?? 0))
                .toDouble(),
            initial: 40.0,
            custom: customK,
            blocked: support?.topK == true ? null : '此模型或思考模式未确认可调',
            onChange: (v) => onTopK!(v?.round()),
          ),
        ],
        if (onMaxTokens case final changeLimit?) ...[
          SizedBox(height: t.spacing.sm),
          Text('最大输出 Token · $limitSource', style: t.typography.label),
          if (!customMax || limit != null) ...[
            SizedBox(height: t.spacing.xs),
            OxChoiceChipGroup<int?>(
              key: const ValueKey('agent-output-limit'),
              compact: true,
              items: [
                const OxSegmentItem(value: null, label: '继承'),
                if (!customMax)
                  for (final n in [1024, 4096, 8192, 16384])
                    OxSegmentItem(value: n, label: '$n'),
              ],
              selectedValue: limit,
              onChanged: changeLimit,
            ),
          ],
        ],
      ],
    );
  }

  static String _source({
    required String? agentValue,
    required String? providerValue,
    required String? sent,
    required bool custom,
  }) {
    if (custom) return sent == null ? '服务商自定义请求体' : '服务商自定义请求体 · $sent';
    final chosen = agentValue ?? providerValue;
    if (chosen == null) {
      return sent == null ? '继承服务商 · 模型默认' : '继承服务商 · 协议默认 $sent';
    }
    final label = agentValue == null ? '继承服务商 $chosen' : '本 Agent $chosen';
    return sent != null && sent != chosen ? '$label · 请求 $sent' : label;
  }
}

class _FilterField extends StatelessWidget {
  const _FilterField({
    required this.label,
    required this.value,
    required this.inherited,
    required this.sent,
    required this.min,
    required this.max,
    required this.initial,
    required this.custom,
    required this.blocked,
    required this.onChange,
    this.integer = false,
  });

  final String label;
  final double? value;
  final double? inherited;
  final Object? sent;
  final double min;
  final double max;
  final double initial;
  final bool custom;
  final bool integer;
  final String? blocked;
  final ValueChanged<double?> onChange;

  String _format(double v) =>
      integer ? v.round().toString() : v.toStringAsFixed(2);

  String _status() {
    final wire = sent is num ? _format((sent as num).toDouble()) : null;
    final number = value;
    final requested = wire == null ? '本轮省略' : '请求 $wire';
    if (custom) return wire == null ? '服务商自定义请求体' : '服务商自定义请求体 · $wire';
    if (blocked case final reason?) {
      return number == null ? reason : '$reason · 已存 ${_format(number)}';
    }
    if (number != null && number < min) {
      return '已存 ${_format(number)} · 当前最低 ${_format(min)} · $requested';
    }
    if (wire == null && inherited != null && number == null) {
      return '继承服务商 ${_format(inherited!)} · 本轮省略';
    }
    return AgentSamplingFields._source(
      agentValue: number == null ? null : _format(number),
      providerValue: inherited == null ? null : _format(inherited!),
      sent: wire,
      custom: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final number = value;
    final canEdit = !custom && blocked == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('$label · ${_status()}', style: t.typography.label),
            ),
            OxSwitch(
              value: number != null,
              semanticLabel: '覆盖 $label',
              onChanged: canEdit || number != null
                  ? (on) => onChange(
                      on ? (inherited ?? initial).clamp(min, max) : null,
                    )
                  : null,
            ),
          ],
        ),
        if (number != null && canEdit)
          OxParameterSlider(
            label: '微调 $label',
            value: number.clamp(min, max),
            min: min,
            max: max,
            divisions: integer
                ? (max - min).round().clamp(1, 1000)
                : ((max - min) * 100).round().clamp(1, 100),
            formatValue: _format,
            onChanged: (v) => onChange(
              integer ? v.roundToDouble() : double.parse(v.toStringAsFixed(2)),
            ),
          ),
      ],
    );
  }
}
