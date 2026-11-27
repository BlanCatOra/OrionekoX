import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/features/agent/agent_sampling_fields.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent_edit/variants/obsidian_glass/agent_edit_page.dart';
import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';
import 'package:orionekox/features/agent_edit/variants/terminal_mono/agent_edit_page.dart';

/// Agent 编辑器的三个视觉变体入口。
///
/// 三个变体页各自是完整实现，但此前没有任何路由引用，用户无法进入。
/// 这里按当前 Agent 的真实字段初始化，保存后写回同一个 Agent。
class AgentEditVariantsPage extends StatefulWidget {
  const AgentEditVariantsPage({super.key, this.providers, this.agentId, this.sourceAvailable});

  /// 共享状态；为空时只展示变体，不写回。
  final OxAppProviders? providers;

  /// 要编辑的 Agent；为空时使用当前 Agent。
  final String? agentId;
  final bool Function(OxMemoryRecord)? sourceAvailable;

  @override
  State<AgentEditVariantsPage> createState() => _AgentEditVariantsPageState();
}

class _AgentEditVariantsPageState extends State<AgentEditVariantsPage> {
  OxAppProviders? get _providers => widget.providers;

  String get _targetId =>
      widget.agentId ?? _providers?.currentAgentId ?? '';

  OxAgentSummary? get _agent => _providers?.agents
      .where((agent) => agent.id == _targetId && !agent.archived)
      .firstOrNull;

  Future<void> _save(
    BuildContext editorContext,
    OxAgentSummary? agent,
    Map<String, dynamic> draft,
  ) async {
    final providers = _providers;
    if (providers == null || agent == null) return;

    final name = (draft['name'] as String?)?.trim() ?? '';
    final editedTemperature = draft['temperatureChanged'] == true;
    final temperature = draft['temperature'];

    final saved = await providers.saveAgentProfile(
      agent,
      agent.copyWith(
        name: name.isEmpty ? null : name,
        systemPrompt: draft['prompt'] as String?,
        model: (draft['model'] as String?)?.trim(),
        temperature: editedTemperature && temperature is num
            ? temperature.toDouble()
            : null,
        inheritTemperature: editedTemperature && temperature == null,
        topPOverride: draft['topP'] as double?,
        inheritTopP: draft.containsKey('topP') && draft['topP'] == null,
        topKOverride: draft['topK'] as int?,
        inheritTopK: draft.containsKey('topK') && draft['topK'] == null,
      ),
    );
    if (!editorContext.mounted ||
        ModalRoute.of(editorContext)?.isCurrent != true) {
      return;
    }
    if (!saved) {
      OxToast.show(editorContext, '无法保存 Agent 资料，请重试');
      return;
    }
    Navigator.of(editorContext).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final agent = _agent;
    final provider =
        agent == null ? null : _providers?.resolveProviderForAgent(agent);
    final AgentEditorSamplingDraft? initialSampling = agent == null
        ? null
        : (temperature: agent.temperatureOverride, topP: agent.topPOverride, topK: agent.topKOverride);
    final AgentEditorSamplingBuilder? samplingBuilder = agent == null
        ? null
        : (model, draft, change) => _providers!.agentUsesHarness(agent)
            ? Text('采样由 ${oxHarnessLabel(agent.harness)} 管理')
            : AgentSamplingFields(
                agent: agent.copyWith(
                  temperature: draft.temperature,
                  inheritTemperature: draft.temperature == null,
                  topPOverride: draft.topP,
                  inheritTopP: draft.topP == null,
                  topKOverride: draft.topK,
                  inheritTopK: draft.topK == null,
                ),
                provider: provider,
                model: model.trim().isEmpty ? provider?.selectedModel ?? '' : model,
                onTemperature: (v) =>
                    change((temperature: v, topP: draft.topP, topK: draft.topK)),
                onTopP: (v) =>
                    change((temperature: draft.temperature, topP: v, topK: draft.topK)),
                onTopK: (v) =>
                    change((temperature: draft.temperature, topP: draft.topP, topK: v)),
              );
    final name = agent?.name ?? '文献与综述助手';
    final role = agent?.model.isNotEmpty == true ? agent!.model : '深度检索 · 结构化摘要';
    final prompt = agent?.systemPrompt ?? '请优先核验一手来源，输出结构化结论并保留出处链接。';
    final availableModels = agent == null
        ? null
        : <String>{
            '',
            agent.model,
            for (final provider in _providers!.providers.where((p) => p.isConfigured))
              ...provider.models,
          }.toList();

    return OxPageScaffold(
      title: '编辑 Agent',
      subtitle: agent == null ? '未选择 Agent' : '${agent.name} · 选择视觉变体',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('三种视觉变体', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(
                '同一份 Agent 配置，可切换不同主题样式预览与编辑。保存后写回同一个 Agent。',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        _VariantTile(
          title: '浅色纸墨',
          subtitle: '暖白底色与衬线标题',
          swatchBg: OxPalette.paperCanvas,
          swatchDot: OxPalette.paperAccent,
          onTap: () => _open(
            (_) => PaperInkAgentEditPage(
              agent: agent,
              sourceAvailable: widget.sourceAvailable,
              providers: _providers,
              initialName: name,
              initialRole: role,
              initialPrompt: prompt,
              availableModels: availableModels ?? const [],
              onCancel: () => Navigator.of(context).pop(),
            ),
            OxThemeVariant.paperInk,
          ),
        ),
        SizedBox(height: sp.sm),
        _VariantTile(
          title: '深色玻璃',
          subtitle: '深色半透明毛玻璃面板',
          swatchBg: OxPalette.obsidianCanvas,
          swatchDot: OxPalette.obsidianAccent,
          onTap: () => _open(
            (ctx) => ObsidianGlassAgentEditPage(
              initialName: name,
              initialRole: role,
              initialPrompt: prompt,
              initialModel: agent?.model,
              initialSampling: initialSampling,
              samplingBuilder: samplingBuilder,
              availableModels: availableModels,
              onSave: (draft) => _save(ctx, agent, draft),
              onCancel: () => Navigator.of(context).pop(),
            ),
            OxThemeVariant.obsidianGlass,
          ),
        ),
        SizedBox(height: sp.sm),
        _VariantTile(
          title: '深色终端',
          subtitle: '纯黑底色与等宽字体',
          swatchBg: OxPalette.terminalCanvas,
          swatchDot: OxPalette.terminalAccent,
          onTap: () => _open(
            (ctx) => TerminalMonoAgentEditPage(
              initialName: name,
              initialRole: role,
              initialPrompt: prompt,
              initialModel: agent?.model,
              initialSampling: initialSampling,
              samplingBuilder: samplingBuilder,
              availableModels: availableModels,
              onSave: (draft) => _save(ctx, agent, draft),
              onCancel: () => Navigator.of(context).pop(),
            ),
            OxThemeVariant.terminalMono,
          ),
        ),
      ],
    );
  }

  Future<void> _open(WidgetBuilder buildPage, OxThemeVariant variant) async {
    final tokens = OxThemes.of(variant);
    final isDark = tokens.brightness == Brightness.dark;
    await Navigator.of(context).push(
      OxPageRoute<void>(
        builder: (ctx) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: Theme(
            data: Theme.of(ctx).copyWith(
              brightness: tokens.brightness,
              scaffoldBackgroundColor: tokens.colors.canvas,
              extensions: <ThemeExtension<dynamic>>[tokens],
            ),
            child: OxThemeScope(
              tokens: tokens,
              child: Builder(builder: buildPage),
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

/// 单个变体入口。
class _VariantTile extends StatelessWidget {
  const _VariantTile({
    required this.title,
    required this.subtitle,
    required this.swatchBg,
    required this.swatchDot,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Color swatchBg;
  final Color swatchDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxCard(
      padding: EdgeInsets.zero,
      child: OxListTile(
        leading: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: swatchBg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: t.colors.borderStrong.withValues(alpha: 0.45)),
          ),
          alignment: Alignment.center,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: swatchDot,
            ),
          ),
        ),
        title: title,
        subtitle: subtitle,
        showChevron: true,
        showDivider: false,
        onTap: onTap,
      ),
    );
  }
}
