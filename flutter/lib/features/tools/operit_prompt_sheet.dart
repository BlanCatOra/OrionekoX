import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showOperitPromptSettings(
  BuildContext context,
  OxAppProviders providers,
  OxInstalledOperitPackage installed, {
  required bool Function() isCurrentPage,
}) async {
  final store = providers.operitChatTools?.store;
  final path = providers.persistence?.filePath;
  if (store == null || path == null) return;
  await OxSheet.show<void>(
    context,
    title: '对话预处理',
    child: _PromptSettings(
      providers: providers,
      installed: installed,
      store: store,
      grants: OxOperitPromptGrants(path),
      isCurrentPage: isCurrentPage,
    ),
  );
}

class _PromptSettings extends StatefulWidget {
  const _PromptSettings({
    required this.providers,
    required this.installed,
    required this.store,
    required this.grants,
    required this.isCurrentPage,
  });
  final OxAppProviders providers;
  final OxInstalledOperitPackage installed;
  final OxOperitPackageStore store;
  final OxOperitPromptGrants grants;
  final bool Function() isCurrentPage;

  @override
  State<_PromptSettings> createState() => _PromptSettingsState();
}

class _PromptSettingsState extends State<_PromptSettings> {
  String? _agent;
  List<String> _hooks = const [];
  Map<String, OxOperitPromptGrant> _saved = const {};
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
    if (_agent == null || widget.providers.activeAgentById(_agent!) == null) {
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
          widget.store.currentInstallation(widget.installed);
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
          for (final g in widget.grants.forInstallation(
            agent,
            widget.installed,
          ))
            g.hookId: g,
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
      final hooks = await OxOperitPromptRunner(widget.store)
          .discover(widget.installed);
      if (!mounted) return;
      widget.store.currentInstallation(widget.installed);
      setState(() => _hooks = hooks);
    } on FormatException catch (e) {
      if (mounted) setState(() => _discoveryError = e.message);
    } on Exception {
      if (mounted) setState(() => _discoveryError = '未能读取工具包的预处理清单。');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _change(
    String owner,
    String hook,
    bool enabled,
    OxOperitPromptGrant? previous,
  ) {
    setState(() {
      _saveError = null;
      try {
        if (!widget.isCurrentPage() ||
            owner != _agent ||
            widget.providers.activeAgentById(owner) == null) {
          throw const FormatException('Agent 或页面已更改，请重新打开工具包。');
        }
        if (enabled && !_hooks.contains(hook)) {
          throw const FormatException('请重新读取预处理清单。');
        }
        widget.grants.setEnabled(
          owner,
          widget.installed,
          hook,
          enabled: enabled,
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

  Widget _hookRow(String owner, String hook) {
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
                    Text(hook, style: t.typography.body),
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
            semanticLabel: hook,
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
          '开启后，${widget.installed.package.name} 可以读取和调整所选 Agent 本轮发给 API 的对话。',
          style: t.typography.body,
        ),
        SizedBox(height: t.spacing.md),
        if (agents.isEmpty || owner == null)
          Text('请先添加 Agent。', style: t.typography.bodyMuted)
        else ...[
          OxChoiceChipGroup<String>(
            items: [
              for (final a in agents) OxSegmentItem(value: a.id, label: a.name),
            ],
            selectedValue: owner,
            onChanged: (id) => setState(() {
              _agent = id;
              _saveError = null;
              _readGrants();
            }),
          ),
          SizedBox(height: t.spacing.sm),
          for (final hook in hooks) _hookRow(owner, hook),
        ],
        if (_loading) Text('正在读取预处理清单…', style: t.typography.bodyMuted),
        if (!_loading && _discoveryError == null && hooks.isEmpty)
          Text('工具包没有声明对话预处理。', style: t.typography.bodyMuted),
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
      ],
    );
  }
}
