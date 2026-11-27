import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

typedef AgentEditorSamplingBuilder = Widget Function(
  String model,
  double? temperature,
  ValueChanged<double?> onChanged,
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
    this.showSlider = true,
  });

  final OxAgentSummary agent;
  final OxProviderConfig? provider;
  final String model;
  final ValueChanged<double?> onTemperature;
  final ValueChanged<int?>? onMaxTokens;
  final bool showSlider;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final options = provider?.toRequestOptions(agent: agent);
    final protocol = provider?.protocol;
    final extra = options?.decodeExtraBody() ?? const {};
    final gemini = protocol == 'gemini';
    final customGeneration = gemini && extra.containsKey('generationConfig');
    // 只在本地查看同一请求适配器的输出。给温度控件一个候选值，使未填写时也能识别被协议省略的字段。
    final body = OxProviderRegistry.resolve(protocol).buildRequestBody(
      model: model,
      messages: const [],
      options: options,
      temperature: options?.temperature ?? 0.7,
    );
    final payload = gemini ? body['generationConfig'] : body;
    final values = payload is Map ? payload : const {};
    final outputKey = switch (protocol) {
      'gemini' => 'maxOutputTokens',
      'openai-responses' => 'max_output_tokens',
      'openai' when body.containsKey('max_completion_tokens') =>
        'max_completion_tokens',
      _ => 'max_tokens',
    };
    final customTemp =
        customGeneration || !gemini && extra.containsKey('temperature');
    final customMax =
        customGeneration || !gemini && extra.containsKey(outputKey);
    final tempSupported = values.containsKey('temperature');
    final tempMax = provider?.agentTemperatureMax ?? 2.0;
    final temp = agent.temperatureOverride;
    final limit = agent.maxTokensOverride;
    final wireTemp = values['temperature'];
    final wireMax = values[outputKey];

    final editableTemp = !customTemp && tempSupported;
    final tempSource = !customTemp && !tempSupported
        ? '当前模型请求省略温度'
        : _source(
            agentValue: temp?.toStringAsFixed(2),
            providerValue: provider?.temperature?.toStringAsFixed(2),
            sent:
                (options?.temperature != null || customTemp) && wireTemp is num
                ? wireTemp.toStringAsFixed(2)
                : null,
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
