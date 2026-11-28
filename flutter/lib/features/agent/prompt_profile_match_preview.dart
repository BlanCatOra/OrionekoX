import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_profile_delivery.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_motion/ox_motion.dart';

import 'prompt_profile_import_sheet.dart' show oxProfileRuleLabel;

String oxProfileMatchSummary(
  OxPromptProfiles profiles,
  OxProfileMatch? result,
) {
  if (result != null) {
    final profile = result.profile;
    return '${profile.name} · v${profile.version} · ${oxProfileMatchLabels[result.level]}';
  }
  if (profiles.unreadable != null) return '配置格式暂不可识别';
  return profiles.enabled ? '无匹配，沿用已有人设' : '沿用已有人设';
}

Future<void> showOxPromptMatchPreview(
  BuildContext context, {
  required OxAppProviders providers,
  required String agentId,
  required OxPromptProfiles draft,
  bool Function(OxMemoryRecord)? sourceAvailable,
}) => OxSheet.show<void>(
  context,
  title: '预览匹配与请求',
  child: _MatchPreview(
    providers: providers,
    agentId: agentId,
    draft: draft,
    sourceAvailable: sourceAvailable,
  ),
);

const _sourceLabels = {
  'chat': '对话',
  'tool': '工具轮',
  'voice': '语音',
  'workflow': '工作流',
};

enum _Detail { match, layout, request }

typedef _Preview = ({
  OxProfileContext inputs,
  OxPromptProfiles saved,
  OxProfileSelection? savedMatch,
  OxProfileSelection? draftMatch,
  OxProfileDelivery plan,
  bool isHarness,
  String destination,
  String wire,
});

class _MatchPreview extends StatefulWidget {
  const _MatchPreview({
    required this.providers,
    required this.agentId,
    required this.draft,
    required this.sourceAvailable,
  });

  final OxAppProviders providers;
  final String agentId;
  final OxPromptProfiles draft;
  final bool Function(OxMemoryRecord)? sourceAvailable;

  @override
  State<_MatchPreview> createState() => _MatchPreviewState();
}

class _MatchPreviewState extends State<_MatchPreview> {
  final _model = TextEditingController();
  final _input = TextEditingController();
  String _source = 'chat';
  _Preview? _result;
  _Detail? _expanded;
  bool _notesOpen = false;

  @override
  void dispose() {
    _model.dispose();
    _input.dispose();
    super.dispose();
  }

  void _reset() {
    _result = null;
    _expanded = null;
    _notesOpen = false;
  }

  void _generate() {
    final providers = widget.providers;
    final agent = providers.activeAgentById(widget.agentId);
    if (agent == null) {
      setState(_reset);
      OxToast.show(context, '此 Agent 已归档或移除。');
      return;
    }
    FocusScope.of(context).unfocus();
    final model = _model.text.trim();
    final parameters = providers.promptProfileContext(
      agent,
      model: model.isEmpty ? null : model,
      source: _source,
    );
    final owner = agent.copyWith(promptProfiles: widget.draft);
    final plan =
        providers.captureTurnPrompt(
          owner,
          model: parameters.model,
          sourceAvailable: widget.sourceAvailable,
        )(owner, _source, [
          if (_input.text.isNotEmpty) {'role': 'user', 'content': _input.text},
        ]);
    final isHarness = providers.agentUsesHarness(owner);
    final provider = providers.resolveProviderForAgent(owner);
    final protocol = OxProviderRegistry.resolve(provider?.protocol);
    final payload = isHarness
        ? {'system': plan.hostText}
        : protocol.buildRequestBody(
            model: parameters.model,
            messages: plan.messages,
          );
    final wire = const JsonEncoder.withIndent('  ').convert({
      for (final key in [
        'system',
        'instructions',
        'messages',
        'input',
        'systemInstruction',
        'contents',
      ])
        if (payload.containsKey(key)) key: payload[key],
    });
    setState(() {
      _reset();
      _result = (
        inputs: parameters,
        saved: agent.promptProfiles,
        savedMatch: agent.promptProfiles.selectRule(parameters),
        draftMatch: widget.draft.selectRule(parameters),
        isHarness: isHarness,
        destination: isHarness
            ? '宿主系统上下文'
            : provider == null || !provider.isConfigured
            ? '${protocol.displayName} · 服务商未配置'
            : protocol.displayName,
        plan: plan,
        wire: wire,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final agent = widget.providers.activeAgentById(widget.agentId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxTextField(
          label: '模型',
          hint: agent == null
              ? '未指定'
              : widget.providers.promptProfileContext(agent).model,
          controller: _model,
          onChanged: (_) {
            if (_result != null) setState(_reset);
          },
        ),
        SizedBox(height: t.spacing.sm),
        OxChoiceChipGroup<String>(
          items: [
            for (final entry in _sourceLabels.entries)
              OxSegmentItem(value: entry.key, label: entry.value),
          ],
          selectedValue: _source,
          onChanged: (value) => setState(() {
            _source = value;
            _reset();
          }),
          compact: true,
        ),
        OxTextField(
          label: '本轮输入',
          controller: _input,
          onChanged: (_) {
            if (_result != null) setState(_reset);
          },
        ),
        OxButton(label: '生成预览', onPressed: _generate),
        if (_result case final result?) ...[
          SizedBox(height: t.spacing.md),
          Text(
            '草稿 · ${oxProfileMatchSummary(widget.draft, result.draftMatch?.match)}',
            style: t.typography.label,
          ),
          Text(
            '已保存 · ${oxProfileMatchSummary(result.saved, result.savedMatch?.match)}',
            style: t.typography.bodyMuted,
          ),
          _section(_Detail.match, '匹配详情', _matchingDetails(context, result)),
          if (result.plan.profileReceipt.profile != null ||
              result.plan.notes.isNotEmpty)
            _section(_Detail.layout, '区块布局', _layout(context, result)),
          _section(
            _Detail.request,
            '请求上下文',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(result.destination, style: t.typography.label),
                Text(
                  result.isHarness
                      ? '回复完成后，可在消息详情的「本轮提示词配置」查看记录。'
                      : '发送后的配置记录见消息详情的「首次请求提示词配置」。',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: t.spacing.sm),
                SelectableText(result.wire, style: t.typography.body),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _section(_Detail section, String title, Widget body) => _accordion(
    title,
    _expanded == section,
    () => setState(() => _expanded = _expanded == section ? null : section),
    body,
  );

  Widget _accordion(
    String title,
    bool expanded,
    VoidCallback toggle,
    Widget body,
  ) {
    final t = OxThemeScope.of(context);
    return OxElasticAccordion(
      title: title,
      expanded: expanded,
      onToggle: toggle,
      titleStyle: t.typography.label,
      chevronColor: t.colors.contentSecondary,
      headerPadding: EdgeInsets.symmetric(vertical: t.spacing.md),
      bodyPadding: EdgeInsets.only(bottom: t.spacing.sm),
      body: body,
    );
  }

  Widget _matchingDetails(BuildContext context, _Preview result) {
    final t = OxThemeScope.of(context);
    final fields = result.inputs;
    final draftMatch = result.draftMatch;
    final savedMatch = result.savedMatch;
    String value(String text) => text.isEmpty ? '未指定' : text;
    String ruleLabel(OxProfileSelection selected) {
      final rule = selected.rule;
      final label = oxProfileRuleLabel(rule);
      return selected.match.level == 'global_default'
          ? label
          : '$label · 优先级 ${rule.priority}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${result.isHarness ? 'Harness' : '服务商 ID'} · ${value(fields.provider)}',
          style: t.typography.bodyMuted,
        ),
        Text('模型 · ${value(fields.model)}', style: t.typography.bodyMuted),
        Text(
          '思考等级 · ${value(fields.reasoning)}',
          style: t.typography.bodyMuted,
        ),
        Text(
          '请求来源 · ${_sourceLabels[fields.source]}',
          style: t.typography.bodyMuted,
        ),
        if (draftMatch != null)
          Text('草稿命中 · ${ruleLabel(draftMatch)}', style: t.typography.body),
        if (savedMatch != null)
          Text(
            draftMatch != null &&
                    mapEquals(
                      savedMatch.rule.toJson(),
                      draftMatch.rule.toJson(),
                    )
                ? '已保存命中同一条规则'
                : '已保存命中 · ${ruleLabel(savedMatch)}',
            style: t.typography.body,
          ),
      ],
    );
  }

  Widget _layout(BuildContext context, _Preview result) {
    final t = OxThemeScope.of(context);
    final receipt = result.plan.profileReceipt;
    final rows = receipt.placements ?? const [];
    final placed = {for (final row in rows) row.key};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (receipt.profile != null && receipt.enabledBlocks.isEmpty)
          Text('无启用区块', style: t.typography.bodyMuted),
        for (final row in rows)
          Text(
            '${oxProfileBlockNames[row.key]} · ${row.role} · ${result.isHarness && row.key != 'user' ? '宿主系统上下文' : switch (row.position) {
                    'before_system' => '系统指令前',
                    'before_user' => '本轮输入前',
                    'current_user' => '本轮输入',
                    _ => '系统指令后',
                  }}',
            style: t.typography.body,
          ),
        for (final key in receipt.enabledBlocks)
          if (!placed.contains(key))
            Text(
              '${oxProfileBlockNames[key]} · 已启用，本次预览未加入',
              style: t.typography.bodyMuted,
            ),
        if (result.plan.notes.isNotEmpty)
          _accordion(
            '组装说明',
            _notesOpen,
            () => setState(() => _notesOpen = !_notesOpen),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final note in result.plan.notes)
                  Padding(
                    padding: EdgeInsets.only(bottom: t.spacing.xs),
                    child: Text(note, style: t.typography.bodyMuted),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
