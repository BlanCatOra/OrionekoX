import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_pipeline.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_preview.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_prompt.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

part 'operit_prompt_trial.dart';

Future<void> showOperitPromptSettings(
  BuildContext context,
  OxAppProviders providers,
  OxInstalledOperitPackage installed, {
  required bool Function() isCurrentPage,
  String? agentId,
  bool toolLifecycle = false,
}) async {
  final pipeline = providers.operitPromptPipeline;
  if (pipeline == null) return;
  await OxSheet.show<void>(
    context,
    title: toolLifecycle ? '工具调用生命周期' : '对话预处理',
    child: _PromptSettings(
      providers: providers,
      installed: installed,
      pipeline: pipeline,
      isCurrentPage: isCurrentPage,
      agentId: agentId,
      toolLifecycle: toolLifecycle,
    ),
  );
}

class _PromptSettings extends StatefulWidget {
  const _PromptSettings({
    required this.providers,
    required this.installed,
    required this.pipeline,
    required this.isCurrentPage,
    required this.agentId,
    required this.toolLifecycle,
  });
  final OxAppProviders providers;
  final OxInstalledOperitPackage installed;
  final OxOperitPromptPipeline pipeline;
  final bool Function() isCurrentPage;
  final String? agentId;
  final bool toolLifecycle;

  @override
  State<_PromptSettings> createState() => _PromptSettingsState();
}

class _PromptSettingsState extends State<_PromptSettings> {
  String? _agent;
  List<OxOperitPromptHookId> _hooks = const [];
  Map<OxOperitPromptHookId, OxOperitPromptGrant> _saved = const {};
  String? _discoveryError, _saveError, _readError;
  bool _loading = false;
  late int _revision;

  @override
  void initState() {
    super.initState();
    _agent = widget.providers.currentAgentId;
    _selectAvailableAgent();
    _readGrants();
    _revision = widget.providers.operitPackagesRevision;
    widget.providers.addListener(_providersChanged);
    _discover();
  }

  @override
  void dispose() {
    widget.providers.removeListener(_providersChanged);
    super.dispose();
  }

  void _selectAvailableAgent() {
    final fixedAgent = widget.agentId;
    if (fixedAgent != null) {
      _agent = widget.providers.activeAgentById(fixedAgent)?.id;
    } else if (_agent == null ||
        widget.providers.activeAgentById(_agent!) == null) {
      _agent = widget.providers.agents.firstOrNull?.id;
    }
  }

  void _providersChanged() {
    if (!mounted) return;
    setState(() {
      final owner = _agent;
      _selectAvailableAgent();
      if (owner != _agent) _readGrants();
      if (_revision != widget.providers.operitPackagesRevision) {
        _revision = widget.providers.operitPackagesRevision;
        try {
          widget.pipeline.runner.store.currentInstallation(widget.installed);
        } on FormatException catch (e) {
          _hooks = const [];
          _discoveryError = e.message;
        }
      }
    });
  }

  void _readGrants() {
    final agent = _agent;
    _readError = null;
    try {
      _saved = {
        if (agent != null)
          for (final g in widget.pipeline.grants.forInstallation(
            agent,
            widget.installed,
          ))
            if (g.family.isPrompt != widget.toolLifecycle) g.hook: g,
      };
    } on Exception {
      _saved = const {};
      _readError = '无法读取已保存的授权，请重试。';
    }
  }

  Future<void> _discover() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _hooks = const [];
      _discoveryError = null;
      _saveError = null;
      _readGrants();
    });
    try {
      final hooks = await widget.pipeline.runner.discover(
        widget.installed,
        prompt: !widget.toolLifecycle,
      );
      if (!mounted) return;
      widget.pipeline.runner.store.currentInstallation(widget.installed);
      setState(() => _hooks = hooks);
    } on FormatException catch (e) {
      if (mounted) setState(() => _discoveryError = e.message);
    } on Exception {
      if (mounted) setState(() => _discoveryError = '未能读取工具包的回调清单。');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _change(
    String owner,
    OxOperitPromptHookId hook,
    bool enabled,
    OxOperitPromptGrant? previous,
  ) {
    setState(() {
      _saveError = null;
      try {
        if (!widget.isCurrentPage() ||
            ModalRoute.isCurrentOf(context) != true ||
            owner != _agent ||
            widget.providers.activeAgentById(owner) == null) {
          throw const FormatException('Agent 或页面已更改，请重新打开工具包。');
        }
        if (enabled && !_hooks.contains(hook)) {
          throw const FormatException('请重新读取回调清单。');
        }
        widget.pipeline.grants.setEnabled(
          owner,
          widget.installed,
          hook.id,
          enabled: enabled,
          family: hook.family,
          expectedToken: previous?.token,
        );
      } on FormatException catch (e) {
        _saveError = e.message;
      } on Exception {
        _saveError = '授权未能保存，请重试。';
      }
      _readGrants();
    });
  }

  Widget _hookRow(String owner, OxOperitPromptHookId hook) {
    final t = OxThemeScope.of(context);
    final saved = _saved[hook];
    final enabled = saved != null;
    void toggle(bool value) => _change(owner, hook, value, saved);
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              excludeFromSemantics: true,
              onTap: _readError == null ? () => toggle(!enabled) : null,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: t.spacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hook.id, style: t.typography.body),
                    Text(hook.family.label, style: t.typography.bodyMuted),
                    if (!_loading &&
                        _discoveryError == null &&
                        !_hooks.contains(hook))
                      Text('本次未发现，仍可撤销授权。', style: t.typography.bodyMuted),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(width: t.spacing.sm),
          OxSwitch(
            value: enabled,
            semanticLabel: '${hook.id} · ${hook.family.label}',
            onChanged: _readError == null ? toggle : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final agents = widget.providers.agents, owner = _agent;
    final hooks = {..._hooks, ..._saved.keys};
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.toolLifecycle
              ? '获准的回调可读取所选 Agent 在 API 对话中的工具名称、参数和文字结果，也可在审批前阻止调用。'
              : '获准的回调可以处理所选 Agent 发给 API 的提示词、对话或工具声明。',
          style: t.typography.body,
        ),
        if (hooks.any((hook) => hook.family == OxOperitPromptFamily.summary))
          Text(
            '启用摘要生成后，手动压缩本地 API 会话时，回调可读取待压缩的会话文字，并交给当前模型生成摘要。',
            style: t.typography.bodyMuted,
          ),
        if (hooks.any((hook) => hook.family.isEstimate))
          Text(
            '启用估算回调后，可在本地 API 会话的「上下文压缩」中更新估算。回调使用当前会话正文的副本。',
            style: t.typography.bodyMuted,
          ),
        SizedBox(height: t.spacing.md),
        if (agents.isEmpty || owner == null)
          Text(
            widget.agentId == null ? '请先添加 Agent。' : '当前会话的 Agent 已不可用。',
            style: t.typography.bodyMuted,
          )
        else ...[
          if (widget.agentId == null)
            OxChoiceChipGroup<String>(
              items: [
                for (final a in agents)
                  OxSegmentItem(value: a.id, label: a.name),
              ],
              selectedValue: owner,
              onChanged: (id) => setState(() {
                _agent = id;
                _saveError = null;
                _readGrants();
              }),
            )
          else
            Text(
              widget.providers.activeAgentById(owner)!.name,
              style: t.typography.label,
            ),
          SizedBox(height: t.spacing.sm),
          for (final hook in hooks) _hookRow(owner, hook),
        ],
        if (_loading) Text('正在读取回调清单…', style: t.typography.bodyMuted),
        if (!_loading && _discoveryError == null && hooks.isEmpty)
          Text(
            widget.toolLifecycle ? '工具包没有声明工具调用回调。' : '工具包没有声明对话预处理。',
            style: t.typography.bodyMuted,
          ),
        for (final message in [
          _discoveryError,
          _readError,
          _saveError,
        ].whereType<String>())
          Semantics(
            liveRegion: true,
            child: Text(message, style: t.typography.body),
          ),
        if (!_loading && (_discoveryError != null || _readError != null))
          OxButton(
            label: '重新读取',
            tone: OxButtonTone.secondary,
            onPressed: _discover,
          ),
        if (!widget.toolLifecycle &&
            owner != null &&
            !_loading &&
            _discoveryError == null &&
            _readError == null &&
            _saved.keys.any((hook) => hook.family.isChatPrompt)) ...[
          SizedBox(height: t.spacing.md),
          _PromptTrial(
            key: ValueKey(owner),
            agentId: owner,
            installed: widget.installed,
            pipeline: widget.pipeline,
            defaultModel:
                widget.providers.activeAgentById(owner)?.model.trim() ?? '',
            hasToolCompose: _saved.keys.any(
              (hook) => hook.family == OxOperitPromptFamily.toolCompose,
            ),
            canTryPlan: OxOperitPlanSession.canPreview(
              widget.installed,
              _hooks.where(_saved.containsKey),
            ),
            ownsPreview: () =>
                mounted &&
                _agent == owner &&
                widget.isCurrentPage() &&
                widget.providers.activeAgentById(owner) != null,
          ),
        ],
      ],
    );
  }
}
