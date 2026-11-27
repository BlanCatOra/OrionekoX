import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/tools/operit_input_menu_sheet.dart';

Future<void> showChatPluginMenu(
  BuildContext context,
  OxChatRuntimeController chat,
  List<OxInstalledOperitPackage> packages,
  String? Function(String, String, String) appendDraft,
) async {
  final providers = chat.appProviders;
  if (providers == null) return;
  final owner = chat.activeSession.agentId, session = chat.activeSessionId;
  final servers = providers.currentAgentId == owner
      ? providers.mcpChatTools.promptServers(owner)
      : <OxMcpCatalog>[];
  if (servers.isEmpty) {
    if (packages.isNotEmpty) await showOperitInputMenu(context, chat, packages);
    return;
  }
  final changes = Listenable.merge([chat, providers]);
  var valid = true;
  void checkOwner() {
    if (chat.activeSessionId != session ||
        chat.activeSession.agentId != owner ||
        providers.currentAgentId != owner ||
        providers.activeAgentById(owner) == null) {
      valid = false;
    }
  }

  changes.addListener(checkOwner);
  try {
    final options = <Object>[...servers, ...packages];
    final choice = options.length == 1
        ? options.single
        : await OxSheet.show<Object>(
            context,
            title: '聊天插件',
            child: Builder(
              builder: (sheet) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final server in servers)
                    OxListTile(
                      title: server.config.name,
                      subtitle: 'MCP 提示词模板',
                      showChevron: true,
                      onTap: () => Navigator.pop(sheet, server),
                    ),
                  for (final package in packages)
                    OxListTile(
                      title: package.package.name.isEmpty
                          ? package.package.id
                          : package.package.name,
                      showChevron: true,
                      onTap: () => Navigator.pop(sheet, package),
                    ),
                ],
              ),
            ),
          );
    checkOwner();
    if (!context.mounted || !valid || choice == null) return;
    if (choice is OxInstalledOperitPackage) {
      await showOperitInputMenu(context, chat, [choice]);
      return;
    }
    final server = choice as OxMcpCatalog;
    await OxSheet.show<void>(
      context,
      title: 'MCP 提示词模板',
      child: _PromptPanel(
        server: server,
        changes: changes,
        available: () {
          checkOwner();
          return valid && providers.mcpChatTools.canReadPrompts(server, owner);
        },
        append: (text) => appendDraft(session, owner, text),
      ),
    );
  } finally {
    changes.removeListener(checkOwner);
  }
}

class _PromptPanel extends StatefulWidget {
  const _PromptPanel({
    required this.server,
    required this.changes,
    required this.available,
    required this.append,
  });
  final OxMcpCatalog server;
  final Listenable changes;
  final bool Function() available;
  final String? Function(String) append;
  @override
  State<_PromptPanel> createState() => _PromptPanelState();
}

class _PromptPanelState extends State<_PromptPanel> {
  List<OxMcpPrompt> _prompts = const [];
  OxMcpPrompt? _selected;
  OxMcpPromptPreview? _preview;
  final _arguments = <String, String>{};
  int _request = 0;
  late int _revision;
  bool _busy = false, _invalid = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _revision = widget.server.process.promptRevision;
    widget.changes.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    widget.changes.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!mounted || _invalid) return;
    final available = widget.available(),
        revision = widget.server.process.promptRevision;
    if (available && revision == _revision) return;
    setState(() {
      _invalid = !available;
      _revision = revision;
      _request++;
      _busy = false;
      _selected = null;
      _preview = null;
      _arguments.clear();
      _prompts = const [];
      _error = available ? '模板列表已更改，请重新读取' : '会话或服务器连接已更改';
    });
  }

  bool _current(int token) =>
      mounted &&
      token == _request &&
      !_invalid &&
      widget.available() &&
      _revision == widget.server.process.promptRevision &&
      ModalRoute.of(context)?.isCurrent == true;

  Future<void> _load() async {
    _check();
    if (_invalid || _busy || !_current(_request)) return;
    final prompt = _selected, token = ++_request;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (prompt == null) {
        final rows = await widget.server.process.listPrompts();
        if (_current(token)) setState(() => _prompts = rows);
      } else {
        final result = await widget.server.process.getPrompt(
          prompt,
          Map.of(_arguments),
        );
        if (_current(token)) setState(() => _preview = result);
      }
    } catch (error) {
      if (_current(token)) {
        setState(
          () => _error = switch (error) {
            OxMcpProtocolException e => e.message,
            TimeoutException() => '读取模板超时',
            _ => '无法读取服务器的模板',
          },
        );
      }
    } finally {
      if (_current(token)) setState(() => _busy = false);
    }
  }

  void _select(OxMcpPrompt? prompt) {
    setState(() {
      _request++;
      _busy = false;
      _selected = prompt;
      _arguments.clear();
      _preview = null;
      _error = null;
    });
  }

  void _append() {
    final text = _preview?.draftText ?? '';
    if (!_current(_request) || text.isEmpty) return;
    final error = widget.append(text);
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context), prompt = _selected, preview = _preview;
    final ready =
        prompt != null &&
        prompt.arguments.every(
          (a) =>
              !a.required || (_arguments[a.name]?.trim().isNotEmpty ?? false),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.server.config.name, style: t.typography.label),
        if (_error case final message?)
          Semantics(
            liveRegion: true,
            child: Text(message, style: t.typography.bodyMuted),
          ),
        if (!_invalid && prompt == null) ...[
          if (!_busy && _error == null && _prompts.isEmpty)
            Text('此服务器没有可用模板', style: t.typography.bodyMuted),
          for (final p in _prompts)
            OxListTile(
              title: p.title,
              subtitle: p.description.isEmpty ? null : p.description,
              showChevron: true,
              onTap: () => _select(p),
            ),
          OxButton(
            label: '重新读取',
            tone: OxButtonTone.ghost,
            onPressed: _busy ? null : _load,
          ),
        ] else if (!_invalid && prompt != null) ...[
          Text(prompt.title, style: t.typography.cardTitle),
          if (prompt.description.isNotEmpty)
            Text(prompt.description, style: t.typography.bodyMuted),
          for (final arg in prompt.arguments)
            Padding(
              padding: EdgeInsets.only(top: t.spacing.sm),
              child: OxTextField(
                key: ValueKey((prompt.name, arg.name)),
                label: '${arg.title}${arg.required ? '（必填）' : ''}',
                helperText: arg.description.isEmpty ? null : arg.description,
                enabled: !_busy,
                maxLines: 3,
                onChanged: (value) => setState(() {
                  if (value.isEmpty) {
                    _arguments.remove(arg.name);
                  } else {
                    _arguments[arg.name] = value;
                  }
                  _preview = null;
                  _error = null;
                }),
              ),
            ),
          Wrap(
            spacing: t.spacing.sm,
            children: [
              OxButton(
                label: '预览模板',
                onPressed: _busy || !ready ? null : _load,
              ),
              OxButton(
                label: '返回模板列表',
                tone: OxButtonTone.ghost,
                onPressed: () => _select(null),
              ),
            ],
          ),
        ],
        if (_busy)
          const Center(
            child: CircularProgressIndicator(semanticsLabel: '正在读取模板'),
          ),
        if (preview != null) ...[
          if (preview.description.isNotEmpty &&
              preview.description != prompt?.description)
            Text(preview.description, style: t.typography.bodyMuted),
          for (final message in preview.messages)
            Padding(
              padding: EdgeInsets.only(top: t.spacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${message.role == 'user' ? '用户' : '助手'} · ${message.kind}',
                    style: t.typography.label,
                  ),
                  SelectableText(message.display),
                ],
              ),
            ),
          if (preview.draftText.isEmpty)
            Text('此模板没有可加入草稿的用户文本', style: t.typography.bodyMuted)
          else
            Padding(
              padding: EdgeInsets.only(top: t.spacing.sm),
              child: OxButton(
                label: '将用户文本加入草稿',
                onPressed: _busy ? null : _append,
              ),
            ),
        ],
      ],
    );
  }
}
