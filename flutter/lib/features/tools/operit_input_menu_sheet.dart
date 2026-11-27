import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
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
    await OxSheet.show<void>(
      context,
      title: package.package.name.isEmpty
          ? package.package.id
          : package.package.name,
      child: _MenuPanel(
        runner: runner,
        package: package,
        session: session,
        isCurrent: () => valid,
        changes: Listenable.merge([chat, providers]),
      ),
    );
  } finally {
    chat.removeListener(checkOwner);
    providers.removeListener(checkOwner);
  }
}

class _MenuPanel extends StatefulWidget {
  const _MenuPanel({
    required this.runner,
    required this.package,
    required this.session,
    required this.isCurrent,
    required this.changes,
  });
  final OxOperitPromptRunner runner;
  final OxInstalledOperitPackage package;
  final String session;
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
          const Center(
            child: CircularProgressIndicator(semanticsLabel: '正在读取插件菜单'),
          )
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
