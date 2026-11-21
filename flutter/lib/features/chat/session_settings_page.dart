import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class SessionSettingsPage extends StatefulWidget {
  const SessionSettingsPage({
    super.key,
    this.providers,
    this.runtime,
  });

  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;

  @override
  State<SessionSettingsPage> createState() => _SessionSettingsPageState();
}

class _SessionSettingsPageState extends State<SessionSettingsPage> {
  String _model = '';
  String _agentId = 'ox';
  double _temp = 0.3;
  String _memoryScope = '全局 + 本会话';
  bool _allowShell = false;

  @override
  void initState() {
    super.initState();
    final rt = widget.runtime;
    final pv = widget.providers;
    if (rt != null) {
      _model = rt.activeSession.modelOverride;
      _agentId = rt.activeSession.agentId;
    } else if (pv != null) {
      _agentId = pv.currentAgentId;
    }
  }

  List<String> _resolveAvailableModels() {
    final pv = widget.providers;
    if (pv == null) return const <String>[];
    final agent = pv.resolveAgent(_agentId);
    final boundProvider = pv.resolveProviderForAgent(agent);
    final models = <String>{
      if (agent.model.trim().isNotEmpty) agent.model.trim(),
      ...(boundProvider?.models ?? const <String>[]),
      if (_model.trim().isNotEmpty) _model.trim(),
    };
    return models.toList();
  }

  void _applyModelOverride(String nextModel) {
    setState(() => _model = nextModel);
    widget.runtime?.updateActiveSessionBinding(modelOverride: nextModel);
    OxToast.show(
      context,
      nextModel.isEmpty
          ? '已恢复跟随智能体默认模型，下一条消息起生效'
          : '已切换为 $nextModel，下一条消息起生效',
      tone: OxToastTone.info,
    );
  }

  String _temperatureHint(double temp) {
    if (temp <= 0.25) {
      return '低随机性：输出更严谨一致，适合代码排查与事实检索';
    }
    if (temp <= 0.65) {
      return '均衡模式：兼顾准确性与自然表达，适合日常对话';
    }
    return '高随机性：回答更发散多变，适合创意构思';
  }

  void _applyAgentBinding(String nextAgentId) {
    setState(() {
      _agentId = nextAgentId;
      final available = _resolveAvailableModels();
      if (_model.isNotEmpty && !available.contains(_model)) {
        _model = '';
      }
    });
    widget.providers?.setAgent(nextAgentId);
    widget.runtime?.updateActiveSessionBinding(
      agentId: nextAgentId,
      modelOverride: _model,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final agents = widget.providers?.agents ?? const <OxAgentSummary>[];
    final providerModels = _resolveAvailableModels();
    final modelChoices = <String>['', ...providerModels];

    return OxPageScaffold(
      title: '会话设置',
      subtitle: '仅覆盖当前会话参数',
      children: [
        if (agents.isNotEmpty) ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('绑定智能体 (Agent)', style: t.typography.sectionTitle),
                SizedBox(height: sp.sm),
                OxChoiceChipGroup<String>(
                  items: agents
                      .map(
                        (ag) => OxSegmentItem<String>(
                          value: ag.id,
                          label: ag.name,
                        ),
                      )
                      .toList(),
                  selectedValue: _agentId,
                  onChanged: _applyAgentBinding,
                ),
              ],
            ),
          ),
          SizedBox(height: sp.md),
        ],
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('模型覆盖', style: t.typography.sectionTitle),
              const SizedBox(height: 2),
              Text(
                '切换后仅对当前会话的下一条消息生效',
                style: t.typography.topBarSubtitle,
              ),
              SizedBox(height: sp.sm),
              OxChoiceChipGroup<String>(
                items: modelChoices
                    .map(
                      (m) => OxSegmentItem<String>(
                        value: m,
                        label: m.isEmpty ? '跟随 Agent 默认' : m,
                      ),
                    )
                    .toList(),
                selectedValue: _model,
                onChanged: _applyModelOverride,
              ),
              SizedBox(height: sp.md),
              OxParameterSlider(
                label: '温度参数',
                value: _temp,
                min: 0.0,
                max: 1.0,
                divisions: 20,
                defaultValue: 0.30,
                valueLabel: _temp.toStringAsFixed(2),
                description: _temperatureHint(_temp),
                lowHint: '严谨 0.0',
                highHint: '创意 1.0',
                onChanged: (v) => setState(() => _temp = v),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.psychology_outlined,
                    size: 18,
                    color: t.colors.contentSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('记忆检索范围', style: t.typography.cardTitle),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: '全局 + 本会话', label: '全局 + 本会话'),
                  OxSegmentItem(value: '仅本会话', label: '仅本会话'),
                ],
                selectedValue: _memoryScope,
                onChanged: (v) => setState(() => _memoryScope = v),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            leading: Icon(
              Icons.terminal_rounded,
              size: 20,
              color: t.colors.contentSecondary,
            ),
            title: '工具白名单：shell_runner',
            subtitle: _allowShell ? '允许本会话执行终端命令' : '已禁止',
            showDivider: false,
            trailing: OxSwitch(
              value: _allowShell,
              semanticLabel: '允许终端命令工具',
              onChanged: (v) => setState(() => _allowShell = v),
            ),
          ),
        ),
      ],
    );
  }
}
