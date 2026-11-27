import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/tools/operit_input_menu_sheet.dart';

part 'chat_resource_panel.dart';
part 'chat_skill_panel.dart';

enum _LocalMenu { skills }

enum _McpSection {
  prompts('MCP 提示词模板'),
  resources('MCP 资源');

  const _McpSection(this.label);
  final String label;
}

typedef _McpChoice = ({OxMcpCatalog server, _McpSection section});

Future<void> showChatPluginMenu(
  BuildContext context,
  OxChatRuntimeController chat,
  List<OxInstalledOperitPackage> packages,
  String? Function(String, String, String) appendDraft,
) async {
  final providers = chat.appProviders;
  if (providers == null) return;
  final owner = chat.activeSession.agentId, session = chat.activeSessionId;
  final tools = providers.mcpChatTools;
  final features = <_McpChoice>[
    if (providers.currentAgentId == owner) ...[
      for (final server in tools.promptServers(owner))
        (server: server, section: _McpSection.prompts),
      for (final server in tools.resourceServers(owner))
        (server: server, section: _McpSection.resources),
    ],
  ];
  final hasSkills = providers.skillStore.enabledDocuments.isNotEmpty;
  if (features.isEmpty && !hasSkills) {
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
    final options = <Object>[
      if (hasSkills) _LocalMenu.skills,
      ...features,
      ...packages,
    ];
    final choice = options.length == 1
        ? options.single
        : await OxSheet.show<Object>(
            context,
            title: '聊天插件',
            child: Builder(
              builder: (sheet) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasSkills)
                    OxListTile(
                      title: 'Skills',
                      showChevron: true,
                      onTap: () => Navigator.pop(sheet, _LocalMenu.skills),
                    ),
                  for (final feature in features)
                    OxListTile(
                      title: feature.section.label,
                      subtitle: feature.server.config.name,
                      showChevron: true,
                      onTap: () => Navigator.pop(sheet, feature),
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
    if (choice == _LocalMenu.skills) {
      await OxSheet.show<void>(
        context,
        title: '选择 Skill',
        bodyHandlesScroll: true,
        child: _ChatSkillPanel(
          store: providers.skillStore,
          changes: changes,
          current: () {
            checkOwner();
            return valid;
          },
          append: (text) => appendDraft(session, owner, text),
        ),
      );
      return;
    }
    if (choice is OxInstalledOperitPackage) {
      await showOperitInputMenu(context, chat, [choice]);
      return;
    }
    final (:server, :section) = choice as _McpChoice;
    bool available() {
      checkOwner();
      return valid &&
          switch (section) {
            _McpSection.prompts => tools.canReadPrompts(server, owner),
            _McpSection.resources => tools.canReadResources(server, owner),
          };
    }

    String? append(String text) => appendDraft(session, owner, text);
    await OxSheet.show<void>(
      context,
      title: section.label,
      child: switch (section) {
        _McpSection.prompts => _PromptPanel(
          server: server,
          changes: changes,
          available: available,
          append: append,
        ),
        _McpSection.resources => _ResourcePanel(
          server: server,
          changes: changes,
          available: available,
          append: append,
        ),
      },
    );
  } finally {
    changes.removeListener(checkOwner);
  }
}

abstract class _McpPanel extends StatefulWidget {
  const _McpPanel({
    required this.server,
    required this.changes,
    required this.available,
    required this.append,
  });
  final OxMcpCatalog server;
  final Listenable changes;
  final bool Function() available;
  final String? Function(String) append;
}

abstract class _McpPanelState<W extends _McpPanel, E, P> extends State<W> {
  List<E> _entries = [];
  E? _selected;
  P? _preview;
  int _request = 0;
  late int _revision;
  bool _busy = false, _invalid = false;
  String? _error;

  String get _label;
  int get _catalogRevision;
  Future<List<E>> _list(bool Function() current);
  Future<P> _read(E selection, bool Function() current);
  void _clearSelection();

  @override
  void initState() {
    super.initState();
    _revision = _catalogRevision;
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
    final available = widget.available(), revision = _catalogRevision;
    if (available && revision == _revision) return;
    setState(() {
      _invalid = !available;
      _revision = revision;
      _request++;
      _busy = false;
      _selected = null;
      _preview = null;
      _clearSelection();
      _entries = [];
      _error = available ? '$_label列表已更改，请重新读取' : '会话或服务器连接已更改';
    });
  }

  bool _current(int token) =>
      mounted &&
      token == _request &&
      !_invalid &&
      widget.available() &&
      _revision == _catalogRevision &&
      ModalRoute.of(context)?.isCurrent == true;

  Future<void> _load() async {
    _check();
    if (_invalid || _busy || !_current(_request)) return;
    final selection = _selected, token = ++_request;
    bool current() => _current(token);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (selection == null) {
        final rows = await _list(current);
        if (current()) setState(() => _entries = rows);
      } else {
        final result = await _read(selection, current);
        if (current()) setState(() => _preview = result);
      }
    } catch (error) {
      if (_current(token)) {
        setState(
          () => _error = switch (error) {
            OxMcpProtocolException e => e.message,
            TimeoutException() => '读取$_label超时',
            _ => '无法读取服务器的$_label',
          },
        );
      }
    } finally {
      if (_current(token)) setState(() => _busy = false);
    }
  }

  void _select(E? selection) {
    setState(() {
      _request++;
      _busy = false;
      _selected = selection;
      _clearSelection();
      _preview = null;
      _error = null;
    });
  }

  void _appendText(String text) {
    if (!_current(_request) || text.isEmpty) return;
    final error = widget.append(text);
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }
}

class _PromptPanel extends _McpPanel {
  const _PromptPanel({
    required super.server,
    required super.changes,
    required super.available,
    required super.append,
  });
  @override
  State<_PromptPanel> createState() => _PromptPanelState();
}

class _PromptPanelState
    extends _McpPanelState<_PromptPanel, OxMcpPrompt, OxMcpPromptPreview> {
  final _arguments = <String, String>{};
  @override
  String get _label => '模板';
  @override
  int get _catalogRevision => widget.server.process.promptRevision;
  @override
  Future<List<OxMcpPrompt>> _list(bool Function() current) =>
      widget.server.process.listPrompts();
  @override
  Future<OxMcpPromptPreview> _read(
    OxMcpPrompt selection,
    bool Function() current,
  ) => widget.server.process.getPrompt(selection, Map.of(_arguments));
  @override
  void _clearSelection() => _arguments.clear();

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
          if (!_busy && _error == null && _entries.isEmpty)
            Text('此服务器没有可用模板', style: t.typography.bodyMuted),
          for (final p in _entries)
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
                onPressed: _busy ? null : () => _appendText(preview.draftText),
              ),
            ),
        ],
      ],
    );
  }
}
