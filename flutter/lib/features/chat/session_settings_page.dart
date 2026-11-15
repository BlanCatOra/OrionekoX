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
                Wrap(
                  spacing: sp.sm,
                  runSpacing: sp.sm,
                  children: agents.map((ag) {
                    return OxButton(
                      label: ag.name,
                      tone: _agentId == ag.id
                          ? OxButtonTone.primary
                          : OxButtonTone.secondary,
                      onPressed: () => _applyAgentBinding(ag.id),
                    );
                  }).toList(),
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
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: modelChoices.map((m) {
                  return OxButton(
                    label: m.isEmpty ? '跟随 Agent 默认' : m,
                    tone: _model == m
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () => _applyModelOverride(m),
                  );
                }).toList(),
              ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  Expanded(child: Text('温度参数', style: t.typography.label)),
                  Text(_temp.toStringAsFixed(2), style: t.typography.mono),
                ],
              ),
              Slider(
                value: _temp,
                min: 0.0,
                max: 1.0,
                divisions: 20,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _temp = v),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '记忆检索范围',
                subtitle: _memoryScope,
                trailing: OxButton(
                  label: '切换',
                  tone: OxButtonTone.ghost,
                  onPressed: () => setState(() {
                    _memoryScope = _memoryScope == '全局 + 本会话'
                        ? '仅本会话'
                        : '全局 + 本会话';
                  }),
                ),
              ),
              OxListTile(
                title: '工具白名单：shell_runner',
                subtitle: _allowShell ? '允许本会话执行终端命令' : '已禁止',
                trailing: Switch(
                  value: _allowShell,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _allowShell = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
