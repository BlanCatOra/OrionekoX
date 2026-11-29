import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/tools/operit_prompt_sheet.dart';

Future<void> showOperitInputMenu(
  BuildContext context,
  OxChatRuntimeController chat,
  List<OxInstalledOperitPackage> packages,
) async {
  final providers = chat.appProviders;
  final store = providers?.operitChatTools?.store;
  if (providers == null || store == null || packages.isEmpty) return;
  final pipeline = providers.operitPromptPipeline;
  final runner = pipeline?.runner ?? OxOperitPromptRunner(store);
  final session = chat.activeSessionId;
  final owner = chat.activeSession.agentId;
  var valid = true;
  void checkOwner() {
    if (chat.activeSessionId != session ||
        chat.activeSession.agentId != owner ||
        providers.activeAgentById(owner) == null) {
      valid = false;
    }
  }

  chat.addListener(checkOwner);
  providers.addListener(checkOwner);
  try {
    final package = packages.length == 1
        ? packages.single
        : await OxSheet.show<OxInstalledOperitPackage>(
            context,
            title: '聊天插件',
            child: Builder(
              builder: (picker) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final p in packages)
                    OxListTile(
                      title: p.package.name.isEmpty
                          ? p.package.id
                          : p.package.name,
                      showChevron: true,
                      onTap: () => Navigator.pop(picker, p),
                    ),
                ],
              ),
            ),
          );
    checkOwner();
    if (!context.mounted || !valid || package == null) return;
    final grants = pipeline?.grants;
    final plan = grants != null && OxOperitPlanSession.supports(package);
    await OxSheet.show<void>(
      context,
      title: package.package.name.isEmpty
          ? package.package.id
          : package.package.name,
      child: plan
          ? _PlanPanel(
              chat: chat,
              providers: providers,
              package: package,
              grants: grants,
              session: session,
              owner: owner,
              isCurrent: () => valid,
            )
          : _MenuPanel(
              runner: runner,
              package: package,
              session: session,
              owner: owner,
              grants: grants,
              locale: providers.appLanguage,
              isCurrent: () => valid,
              changes: Listenable.merge([chat, providers]),
            ),
    );
  } finally {
    chat.removeListener(checkOwner);
    providers.removeListener(checkOwner);
  }
}

class _PlanPanel extends StatefulWidget {
  const _PlanPanel({
    required this.chat,
    required this.providers,
    required this.package,
    required this.grants,
    required this.session,
    required this.owner,
    required this.isCurrent,
  });
  final OxChatRuntimeController chat;
  final OxAppProviders providers;
  final OxInstalledOperitPackage package;
  final OxOperitPromptGrants grants;
  final String session, owner;
  final bool Function() isCurrent;

  @override
  State<_PlanPanel> createState() => _PlanPanelState();
}

class _PlanPanelState extends State<_PlanPanel> {
  OxOperitPlanSession? _session;
  String? _readError, _saveError;
  late final _changes = Listenable.merge([widget.chat, widget.providers]);
  late (bool, bool, int) _availability;

  bool get _usesApi => !widget.chat.activeAgentUsesHarness;
  (bool, bool, int) get _currentAvailability =>
      (widget.isCurrent(), _usesApi, widget.providers.operitPackagesRevision);

  @override
  void initState() {
    super.initState();
    _availability = _currentAvailability;
    _changes.addListener(_availabilityChanged);
    widget.grants.addListener(_reload);
    _read();
  }

  @override
  void dispose() {
    _changes.removeListener(_availabilityChanged);
    widget.grants.removeListener(_reload);
    super.dispose();
  }

  void _availabilityChanged() {
    final availability = _currentAvailability;
    if (availability == _availability) return;
    _availability = availability;
    _reload();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _saveError = null;
      _read();
    });
  }

  void _read() {
    _session = null;
    _readError = null;
    if (!widget.isCurrent() || !_usesApi) return;
    try {
      final installed = widget.providers.operitChatTools!.store
          .currentInstallation(widget.package);
      _session = widget.grants.planSession(
        widget.session,
        widget.grants.forInstallation(widget.owner, installed),
      );
    } on FormatException catch (error) {
      _readError = error.message;
    } on Exception {
      _readError = '无法读取计划提示设置。';
    }
  }

  void _save(bool enabled) {
    final session = _session;
    if (session == null || !_canInteract) return;
    final String error;
    try {
      session.setEnabled(enabled);
      return;
    } on FormatException catch (e) {
      error = e.message;
    } on Exception {
      error = '计划提示设置未能保存。';
    }
    setState(() {
      _saveError = error;
      _read();
    });
  }

  bool get _canInteract =>
      mounted &&
      widget.isCurrent() &&
      _usesApi &&
      ModalRoute.isCurrentOf(context) == true;

  Future<void> _manageAuthorization() async {
    if (!_canInteract || _readError != null) return;
    await showOperitPromptSettings(
      context,
      widget.providers,
      widget.package,
      agentId: widget.owner,
      isCurrentPage: () => mounted && widget.isCurrent() && _usesApi,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final session = _session;
    final availability = !widget.isCurrent()
        ? '当前会话已更改。'
        : !_usesApi
        ? '计划提示适用于 API 对话。'
        : '为当前 Agent 授权「系统提示词组合」和「工具提示词组合」后，可在本会话开启计划提示。';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (session == null)
          Semantics(
            liveRegion: true,
            child: Text(
              _readError ?? availability,
              style: t.typography.bodyMuted,
            ),
          )
        else
          OxListTile(
            title: '本会话使用计划提示',
            subtitle: '后续请求会加入计划提示，并暂停内置的工作区写入和 Shell 工具。',
            trailing: OxSwitch(
              value: session.enabled,
              semanticLabel: '本会话使用计划提示',
              onChanged: _save,
            ),
          ),
        if (_saveError case final message?)
          Semantics(
            liveRegion: true,
            child: Text(message, style: t.typography.bodyMuted),
          ),
        if (widget.isCurrent() && _usesApi && _readError == null) ...[
          SizedBox(height: t.spacing.sm),
          OxButton(
            label: '管理对话预处理授权',
            tone: OxButtonTone.secondary,
            onPressed: _manageAuthorization,
          ),
        ],
      ],
    );
  }
}

class _MenuPanel extends StatefulWidget {
  const _MenuPanel({
    required this.runner,
    required this.package,
    required this.session,
    required this.owner,
    required this.grants,
    required this.locale,
    required this.isCurrent,
    required this.changes,
  });
  final OxOperitPromptRunner runner;
  final OxInstalledOperitPackage package;
  final String session, owner;
  final OxOperitPromptGrants? grants;
  final String locale;
  final bool Function() isCurrent;
  final Listenable changes;

  @override
  State<_MenuPanel> createState() => _MenuPanelState();
}

class _MenuPanelState extends State<_MenuPanel> {
  OxOperitInputMenu? _menu;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_ownerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _update();
    });
  }

  @override
  void dispose() {
    widget.changes.removeListener(_ownerChanged);
    super.dispose();
  }

  void _ownerChanged() {
    if (mounted && !widget.isCurrent() && _error != '当前会话已更改') {
      setState(() {
        _menu = null;
        _error = '当前会话已更改';
      });
    }
  }

  void _checkCurrent() {
    if (!mounted ||
        !widget.isCurrent() ||
        ModalRoute.of(context)?.isCurrent != true) {
      throw const FormatException('当前会话或菜单已关闭');
    }
  }

  Future<void> _update([OxOperitMenuItem? item]) async {
    if (item != null && _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _checkCurrent();
      if (item != null) {
        await _menu!.activate(item, checkCurrent: _checkCurrent);
        _checkCurrent();
      }
      final current = widget.runner.store.currentInstallation(widget.package);
      final menu = await OxOperitInputMenu.open(
        widget.runner,
        current,
        widget.session,
        checkCurrent: _checkCurrent,
        locale: widget.locale,
        agentId: widget.owner,
        grants: widget.grants,
      );
      _checkCurrent();
      setState(() => _menu = menu);
    } catch (e) {
      if (mounted && widget.isCurrent()) {
        setState(() {
          _menu = null;
          _error = e is FormatException ? e.message : '读取插件菜单失败';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final items = _menu?.items ?? const [];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error case final message?) ...[
          Semantics(
            liveRegion: true,
            child: Text(message, style: t.typography.bodyMuted),
          ),
          if (widget.isCurrent())
            OxButton(
              label: '重新读取',
              tone: OxButtonTone.ghost,
              onPressed: _busy ? null : () => _update(),
            ),
        ] else if (_busy && items.isEmpty)
          const OxLoadingTrack(label: '正在读取插件菜单')
        else if (items.isEmpty)
          Text('此工具包没有聊天菜单', style: t.typography.bodyMuted)
        else
          for (final item in items)
            Semantics(
              container: true,
              excludeSemantics: true,
              label: item.description.isEmpty
                  ? item.title
                  : '${item.title}，${item.description}',
              button: true,
              enabled: !_busy,
              toggled: item.checked,
              onTap: _busy ? null : () => _update(item),
              child: OxListTile(
                title: item.title,
                subtitle: item.description.isEmpty ? null : item.description,
                trailing: item.checked == null
                    ? null
                    : Icon(
                        item.checked!
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: item.checked!
                            ? t.colors.accent
                            : t.colors.contentSecondary,
                      ),
                onTap: _busy ? null : () => _update(item),
              ),
            ),
      ],
    );
  }
}
