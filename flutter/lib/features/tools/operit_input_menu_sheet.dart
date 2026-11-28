import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

Future<void> showOperitInputMenu(
  BuildContext context,
  OxChatRuntimeController chat,
  List<OxInstalledOperitPackage> packages,
) async {
  final providers = chat.appProviders;
  final store = providers?.operitChatTools?.store;
  if (providers == null || store == null || packages.isEmpty) return;
  final runner = OxOperitPromptRunner(store);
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
    final grants = providers.operitPromptPipeline?.grants;
    final plan = grants != null && OxOperitPlanSession.supports(package);
    await OxSheet.show<void>(
      context,
      title: package.package.name.isEmpty
          ? package.package.id
          : package.package.name,
      child: plan
          ? _PlanPanel(
              read: () => grants.planSession(
                session,
                grants.forInstallation(owner, package),
              ),
              isCurrent: () => valid,
              usesApi: () => !chat.activeAgentUsesHarness,
              changes: Listenable.merge([chat, providers]),
            )
          : _MenuPanel(
              runner: runner,
              package: package,
              session: session,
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
    required this.read,
    required this.isCurrent,
    required this.usesApi,
    required this.changes,
  });
  final OxOperitPlanSession? Function() read;
  final bool Function() isCurrent, usesApi;
  final Listenable changes;

  @override
  State<_PlanPanel> createState() => _PlanPanelState();
}

class _PlanPanelState extends State<_PlanPanel> {
  OxOperitPlanSession? _session;
  String? _error;
  late (bool, bool) _availability;

  @override
  void initState() {
    super.initState();
    _availability = (widget.isCurrent(), widget.usesApi());
    widget.changes.addListener(_ownerChanged);
    _read();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_ownerChanged);
    super.dispose();
  }

  void _ownerChanged() {
    final availability = (widget.isCurrent(), widget.usesApi());
    if (mounted && availability != _availability) {
      setState(() {
        _availability = availability;
        _read();
      });
    }
  }

  void _read() {
    _session = null;
    try {
      if (widget.isCurrent() && widget.usesApi()) _session = widget.read();
    } on Exception {
      _error = '无法读取计划提示设置。';
    }
  }

  void _save(bool enabled) {
    setState(() {
      _error = null;
      try {
        if (!widget.isCurrent() ||
            !widget.usesApi() ||
            ModalRoute.of(context)?.isCurrent != true) {
          throw const FormatException('当前会话或菜单已关闭');
        }
        _session?.setEnabled(enabled);
      } on FormatException catch (error) {
        _error = error.message;
      } on Exception {
        _error = '计划提示设置未能保存。';
      }
      _read();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final session = _session;
    final availability = !widget.isCurrent()
        ? '当前会话已更改。'
        : !widget.usesApi()
        ? '计划提示适用于 API 对话。'
        : '请在工具包的「对话预处理」中，为当前 Agent 开启「系统提示词组合」和「工具提示词组合」。';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (session == null)
          Text(availability, style: t.typography.bodyMuted)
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
        if (_error case final message?)
          Semantics(
            liveRegion: true,
            child: Text(message, style: t.typography.bodyMuted),
          ),
      ],
    );
  }
}

class _MenuPanel extends StatefulWidget {
  const _MenuPanel({
    required this.runner,
    required this.package,
    required this.session,
    required this.locale,
    required this.isCurrent,
    required this.changes,
  });
  final OxOperitPromptRunner runner;
  final OxInstalledOperitPackage package;
  final String session;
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
