import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'mcp_connection_card.dart';
import 'mcp_connection_sheet.dart';

class McpServersPage extends StatefulWidget {
  const McpServersPage({super.key, this.providers});
  final OxAppProviders? providers;
  @override
  State<McpServersPage> createState() => _McpServersPageState();
}

class _McpServersPageState extends State<McpServersPage> {
  final _busy = <String>{};

  Future<void> _toolSearch(
    OxAppProviders app,
    List<OxProviderConfig> providers,
  ) {
    var selected = providers.first.id;
    var saving = false;
    return OxSheet.show<void>(
      context,
      title: '工具搜索',
      child: StatefulBuilder(
        builder: (sheet, update) {
          final t = OxThemeScope.of(sheet);
          final provider = app.visibleProviders
              .where((entry) => entry.id == selected)
              .firstOrNull;
          final enabled = provider?.protocol == 'anthropic'
              ? provider!.nativeToolSearch
              : provider?.responsesToolSearch ?? false;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxSelectField(
                label: 'Provider',
                options: {for (final entry in providers) entry.id: entry.name},
                value: selected,
                onChanged: saving ? null : (id) => update(() => selected = id),
              ),
              SizedBox(height: t.spacing.sm),
              OxListTile(
                title: '按需加载工具',
                horizontalPadding: 0,
                showDivider: false,
                trailing: OxSwitch(
                  value: enabled,
                  semanticLabel: '按需加载工具',
                  onChanged: saving || provider == null
                      ? null
                      : (next) async {
                          update(() => saving = true);
                          final saved = await app.setProviderToolSearch(
                            provider.id,
                            next,
                          );
                          if (!sheet.mounted) return;
                          update(() => saving = false);
                          if (!saved) OxToast.show(sheet, '工具搜索设置未保存。');
                        },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit(OxAppProviders app, [OxMcpServerConfig? initial]) =>
      OxSheet.show<void>(
        context,
        title: initial == null ? '添加 MCP 服务器' : '编辑 MCP 服务器',
        child: _Editor(app: app, initial: initial),
      );

  bool _remoteCurrent(OxAppProviders app, String agentId) =>
      mounted &&
      widget.providers == app &&
      app.currentAgentId == agentId &&
      app.activeAgentById(agentId) != null;

  Future<void> _addRemote(OxAppProviders app) async {
    final agentId = app.currentAgentId;
    if (!_remoteCurrent(app, agentId)) return;
    final choice = await OxSheet.show<String>(
      context,
      title: '添加远端 MCP',
      child: Builder(
        builder: (sheet) => Column(
          children: [
            for (final preset in OxMcpConnectorPreset.values)
              OxListTile(
                title: preset.label,
                subtitle: preset.description,
                showChevron: true,
                onTap: () => Navigator.of(sheet).pop(preset.name),
              ),
            OxListTile(
              title: '自定义 Streamable HTTP',
              showChevron: true,
              showDivider: false,
              onTap: () => Navigator.of(sheet).pop(''),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted || !_remoteCurrent(app, agentId)) return;
    await showOxMcpConnectionSheet(
      context,
      app: app,
      agentId: agentId,
      preset: OxMcpConnectorPreset.fromId(choice),
      stillCurrent: () => _remoteCurrent(app, agentId),
    );
  }

  Future<void> _remoteForm(
    OxAppProviders app,
    OxMcpServerConfig cfg,
    String agentId, {
    bool edit = false,
    bool reauthorize = false,
  }) async {
    if (!_remoteCurrent(app, agentId)) return;
    await showOxMcpConnectionSheet(
      context,
      app: app,
      agentId: agentId,
      connection: cfg,
      edit: edit || cfg.agentIds.isEmpty,
      reauthorize: reauthorize,
      stillCurrent: () => _remoteCurrent(app, agentId),
    );
  }

  Future<void> _action(
    OxAppProviders app,
    OxMcpServerConfig cfg,
    Future<bool> Function() run,
  ) async {
    if (_busy.contains(cfg.id)) return;
    final agentId = app.currentAgentId;
    setState(() => _busy.add(cfg.id));
    try {
      final saved = await run();
      if (!saved &&
          mounted &&
          widget.providers == app &&
          (!cfg.usesHttp || _remoteCurrent(app, agentId))) {
        final reason =
            app.mcpOAuthFailure(cfg.id)?.message ??
            app.mcpChatTools.blockReason?.call(cfg.id) ??
            (cfg.usesHttp
                ? '远端连接操作未完成，请检查设置后重试。'
                : app.mcpChatTools.catalog(cfg.id)?.failure ??
                      app.lastCredentialError ??
                      '配置已变更，请重新打开后重试');
        OxToast.show(context, reason);
      }
    } finally {
      if (mounted) setState(() => _busy.remove(cfg.id));
    }
  }

  Future<void> _enable(OxAppProviders app, OxMcpServerConfig cfg) async {
    if (cfg.agentIds.isEmpty) {
      await _edit(app, cfg);
      return;
    }
    final owners = app.agents
        .where((a) => cfg.agentIds.contains(a.id))
        .map((a) => a.name)
        .join('、');
    final accepted = await OxDialog.confirm(
      context,
      title: '运行这个 MCP 服务器？',
      message:
          '${cfg.command} ${jsonEncode(cfg.arguments)}'
          '${cfg.env.isEmpty ? '' : '\n环境变量 · ${cfg.env.keys.join('、')}'}'
          '\n\n授权给 $owners。之后这些 Agent 聊天时可以启动此程序，每次调用工具都需要确认。',
      confirmLabel: '启用并连接',
    );
    if (!accepted || !mounted || widget.providers != app) return;
    await _action(app, cfg, () async {
      if (!await app.saveMcpServer(
        cfg.copyWith(enabled: true),
        expected: cfg,
        approveLaunch: true,
      )) {
        return false;
      }
      return app.mcpChatTools.connect(cfg.id, retry: true);
    });
  }

  Future<void> _remove(OxAppProviders app, OxMcpServerConfig cfg) async {
    final agentId = app.currentAgentId;
    final ok = await OxDialog.confirm(
      context,
      title: '删除 MCP 服务器？',
      message: cfg.name,
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok || !mounted || widget.providers != app) return;
    if (cfg.usesHttp && !_remoteCurrent(app, agentId)) return;
    await _action(
      app,
      cfg,
      () => app.removeMcpServerAsync(cfg.id, expected: cfg),
    );
  }

  Future<void> _test(
    BuildContext sheet,
    OxAppProviders app,
    OxToolSpec tool,
    OxAgentSummary owner,
  ) async {
    final entered = await OxDialog.prompt(
      sheet,
      title: '运行 ${tool.displayName}',
      label: 'JSON 参数 · ${owner.name}',
      initialValue: '{}',
      confirmLabel: '运行工具',
    );
    if (entered == null || !sheet.mounted) return;
    final Object? args;
    try {
      args = jsonDecode(entered);
    } on FormatException {
      OxToast.show(sheet, '参数需要使用 JSON 对象');
      return;
    }
    if (args is! Map<String, dynamic>) {
      OxToast.show(sheet, '参数需要使用 JSON 对象');
      return;
    }
    final result = await app.toolExecutor.execute(
      callId: 'mcp-test-${DateTime.now().microsecondsSinceEpoch}',
      toolName: tool.name,
      context: (agentId: owner.id, sessionId: ''),
      arguments: args,
      confirmed: true,
    );
    if (!sheet.mounted) return;
    await OxSheet.show<void>(
      sheet,
      title: result.ok ? '工具结果' : '工具执行失败',
      child: SelectableText(result.ok ? result.output : result.error),
    );
  }

  Future<void> _tools(OxAppProviders app, OxMcpServerConfig cfg) async {
    final catalog = app.mcpChatTools.catalog(cfg.id);
    if (catalog == null || !catalog.ready) return;
    final tools = catalog.tools.values.toList();
    final owner = app.activeAgentById(app.currentAgentId);
    await OxSheet.show<void>(
      context,
      title: cfg.name,
      child: Builder(
        builder: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MCP ${catalog.process.protocolVersion} · ${tools.length} 项工具',
            ),
            for (final tool in tools)
              OxListTile(
                title: tool.displayName,
                subtitle: [
                  tool.description,
                  if (tool.requiredParameters.isNotEmpty)
                    '必填参数 · ${tool.requiredParameters.join('、')}',
                ].where((s) => s.isNotEmpty).join('\n'),
                showChevron: owner != null && cfg.agentIds.contains(owner.id),
                onTap: owner != null && cfg.agentIds.contains(owner.id)
                    ? () => _test(sheet, app, tool, owner)
                    : null,
              ),
            if (tools.isNotEmpty &&
                (owner == null || !cfg.agentIds.contains(owner.id)))
              const Text('切换到已授权的 Agent 即可测试工具。'),
          ],
        ),
      ),
    );
  }

  Widget _content(OxAppProviders? app) {
    final t = OxThemeScope.of(context);
    final agentId = app?.currentAgentId;
    final searchProviders =
        app?.visibleProviders
            .where(
              (entry) =>
                  entry.protocol == 'anthropic' ||
                  entry.protocol == 'openai-responses',
            )
            .toList() ??
        const <OxProviderConfig>[];
    final configs =
        app?.mcpServers.where(
          (cfg) =>
              !cfg.usesHttp ||
              cfg.agentIds.isEmpty ||
              cfg.agentIds.contains(agentId),
        ) ??
        const <OxMcpServerConfig>[];
    return OxPageScaffold(
      title: 'MCP 服务器管理',
      children: [
        if (app != null)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxButton(
                label: '添加服务器',
                icon: Icons.add_rounded,
                onPressed: () => _edit(app),
              ),
              OxButton(
                label: '添加远端',
                icon: Icons.link_rounded,
                tone: OxButtonTone.secondary,
                onPressed: () => _addRemote(app),
              ),
            ],
          ),
        if (app != null && searchProviders.isNotEmpty) ...[
          SizedBox(height: t.spacing.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: '工具搜索',
              leading: const Icon(Icons.search_rounded, size: 20),
              showChevron: true,
              showDivider: false,
              onTap: () => _toolSearch(app, searchProviders),
            ),
          ),
        ],
        if (configs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Text('还没有 MCP 服务器', style: t.typography.bodyMuted),
          ),
        for (final cfg in configs)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: cfg.usesHttp
                ? _remoteCard(app!, cfg, agentId!)
                : _serverCard(app!, cfg),
          ),
      ],
    );
  }

  Widget _remoteCard(
    OxAppProviders app,
    OxMcpServerConfig cfg,
    String agentId,
  ) {
    final catalog = app.mcpChatTools.catalog(cfg.id);
    final busy = _busy.contains(cfg.id);
    final connecting = busy || catalog?.pending != null;
    final account = cfg.agentIds.contains(agentId) ? cfg.oauth : null;
    final oauthFailure = app.mcpOAuthFailure(cfg.id);
    final blockReason = app.mcpChatTools.blockReason?.call(cfg.id);
    final failed = blockReason ?? catalog?.failure;
    final authorizationRequired =
        catalog?.process.authorizationRequired == true;
    final reauthorize =
        cfg.usesOAuth &&
        (cfg.oauth == null ||
            oauthFailure?.reauthorize == true ||
            (authorizationRequired && oauthFailure == null));
    final ready =
        cfg.approved &&
        catalog?.ready == true &&
        failed == null &&
        cfg.sameGrant(catalog!.config);
    final detailError = cfg.enabled && !ready
        ? oauthFailure?.message ?? blockReason
        : null;
    final status = !cfg.enabled
        ? OxMcpConnectionCardStatus.disabled
        : connecting
        ? OxMcpConnectionCardStatus.connecting
        : failed != null
        ? OxMcpConnectionCardStatus.failed
        : ready
        ? OxMcpConnectionCardStatus.connected
        : OxMcpConnectionCardStatus.waiting;
    return OxMcpConnectionCard(
      label: cfg.name,
      status: status,
      accountLabel: account?.accountLabel ?? '',
      workspaceLabel: account?.workspaceLabel ?? '',
      detail: [
        if (cfg.remoteUri case final uri?) uri.host,
        if (ready) '${catalog.tools.length} 项工具',
        if (detailError case final error?)
          error
        else if (authorizationRequired)
          '服务器拒绝授权，请检查凭据和权限。',
      ].join(' · '),
      connectLabel: reauthorize
          ? '重新授权'
          : authorizationRequired && !cfg.usesOAuth
          ? '更新凭据'
          : !cfg.approved
          ? '连接并授权'
          : ready
          ? '测试连接'
          : '重连',
      onConnect: connecting
          ? null
          : reauthorize
          ? () => _remoteForm(app, cfg, agentId, reauthorize: true)
          : authorizationRequired && !cfg.usesOAuth
          ? () => _remoteForm(app, cfg, agentId, edit: true)
          : !cfg.approved
          ? () => _remoteForm(app, cfg, agentId)
          : () => _action(app, cfg, () async {
              if (!_remoteCurrent(app, agentId) ||
                  !app.mcpServers.any((current) => identical(current, cfg))) {
                return false;
              }
              return app.connectMcpServer(
                cfg.id,
                stillCurrent: () => _remoteCurrent(app, agentId),
              );
            }),
      actions: [
        if (ready)
          OxButton(
            label: '查看工具',
            size: OxButtonSize.compact,
            tone: OxButtonTone.secondary,
            onPressed: busy ? null : () => _tools(app, cfg),
          ),
        if (cfg.approved)
          OxButton(
            label: '停用',
            size: OxButtonSize.compact,
            tone: OxButtonTone.secondary,
            onPressed: busy
                ? null
                : () => _action(
                    app,
                    cfg,
                    () => app.saveMcpServer(
                      cfg.copyWith(enabled: false),
                      expected: cfg,
                      stillCurrent: () => _remoteCurrent(app, agentId),
                    ),
                  ),
          ),
        OxButton(
          label: '编辑',
          size: OxButtonSize.compact,
          tone: OxButtonTone.ghost,
          onPressed: busy
              ? null
              : () => _remoteForm(app, cfg, agentId, edit: true),
        ),
        OxButton(
          label: '删除',
          size: OxButtonSize.compact,
          tone: OxButtonTone.ghost,
          onPressed: busy ? null : () => _remove(app, cfg),
        ),
      ],
    );
  }

  Widget _serverCard(OxAppProviders app, OxMcpServerConfig cfg) {
    final t = OxThemeScope.of(context);
    final cat = app.mcpChatTools.catalog(cfg.id);
    final busy = _busy.contains(cfg.id);
    final failed = app.mcpChatTools.blockReason?.call(cfg.id) ?? cat?.failure;
    final ready = cat?.ready == true;
    final status = !cfg.enabled
        ? '已停用'
        : !cfg.approved
        ? '待确认'
        : failed != null
        ? '连接失败'
        : ready
        ? '已连接 · ${cat!.tools.length} 项工具${cat.process.supportsPrompts ? ' · 提示词模板' : ''}${cat.process.supportsResources ? ' · 资源' : ''}'
        : cat?.process.status == OxMcpProcessStatus.starting ||
              cat?.pending != null
        ? '正在连接'
        : '尚未连接';
    final owners = app.agents
        .where((a) => cfg.agentIds.contains(a.id))
        .map((a) => a.name)
        .join('、');
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(cfg.name, style: t.typography.cardTitle),
          Text(status, style: t.typography.label),
          if (cfg.description.isNotEmpty)
            Text(cfg.description, style: t.typography.bodyMuted),
          const SizedBox(height: 6),
          SelectableText(
            [cfg.command, ...cfg.arguments.map(jsonEncode)].join(' '),
            style: t.typography.mono,
          ),
          if (owners.isNotEmpty)
            Text('Agent · $owners', style: t.typography.bodyMuted),
          if (failed != null) Text(failed, style: t.typography.bodyMuted),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (!cfg.approved)
                OxButton(
                  label: cfg.agentIds.isEmpty ? '选择 Agent' : '启用并连接',
                  onPressed: busy ? null : () => _enable(app, cfg),
                ),
              if (cfg.approved)
                OxButton(
                  label: ready
                      ? '测试连接'
                      : failed != null
                      ? '重试连接'
                      : '连接服务器',
                  onPressed: busy
                      ? null
                      : () => _action(
                          app,
                          cfg,
                          () => app.mcpChatTools.connect(cfg.id, retry: true),
                        ),
                ),
              if (ready)
                OxButton(
                  label: '查看工具',
                  tone: OxButtonTone.secondary,
                  onPressed: () => _tools(app, cfg),
                ),
              if (cfg.approved)
                OxButton(
                  label: '停用',
                  tone: OxButtonTone.secondary,
                  onPressed: busy
                      ? null
                      : () => _action(
                          app,
                          cfg,
                          () => app.saveMcpServer(
                            cfg.copyWith(enabled: false),
                            expected: cfg,
                          ),
                        ),
                ),
              OxButton(
                label: '编辑',
                tone: OxButtonTone.ghost,
                onPressed: busy ? null : () => _edit(app, cfg),
              ),
              OxButton(
                label: '删除',
                tone: OxButtonTone.ghost,
                onPressed: busy ? null : () => _remove(app, cfg),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.providers;
    return app == null
        ? _content(null)
        : ListenableBuilder(listenable: app, builder: (_, _) => _content(app));
  }
}

class _Editor extends StatefulWidget {
  const _Editor({required this.app, this.initial});
  final OxAppProviders app;
  final OxMcpServerConfig? initial;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final name = TextEditingController(text: widget.initial?.name);
  late final command = TextEditingController(text: widget.initial?.command);
  late final arguments = TextEditingController(
    text: jsonEncode(widget.initial?.arguments ?? []),
  );
  late final env = TextEditingController(
    text: jsonEncode(widget.initial?.env ?? {}),
  );
  late final owners = Set<String>.of(
    widget.initial?.agentIds.isNotEmpty == true
        ? widget.initial!.agentIds
        : {widget.app.currentAgentId},
  );
  String? error;
  bool busy = false;
  @override
  void dispose() {
    for (final c in [name, command, arguments, env]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pasteConfig() async {
    final raw = await OxDialog.prompt(
      context,
      title: '粘贴 stdio 配置',
      label: 'MCP 服务器 JSON',
      confirmLabel: '填入表单',
    );
    if (raw == null || !mounted) return;
    try {
      final parsed = jsonDecode(raw);
      if (parsed is! Map<String, dynamic>) {
        throw const FormatException('需要 MCP 服务器 JSON 对象');
      }
      final servers = parsed['mcpServers'];
      var label = '';
      var spec = parsed;
      if (servers != null) {
        if (servers is! Map<String, dynamic> || servers.isEmpty) {
          throw const FormatException('mcpServers 需要包含服务器名称和配置');
        }
        if (servers.length == 1) {
          label = servers.keys.single;
        } else {
          final chosen = await OxSheet.show<String>(
            context,
            title: '选择服务器',
            child: Builder(
              builder: (sheet) => Column(
                children: [
                  for (final key in servers.keys)
                    OxListTile(
                      title: key,
                      showChevron: true,
                      onTap: () => Navigator.of(sheet).pop(key),
                    ),
                ],
              ),
            ),
          );
          if (!mounted || chosen == null) return;
          label = chosen;
        }
        final entry = servers[label];
        if (entry is! Map<String, dynamic>) {
          throw const FormatException('服务器配置需要使用 JSON 对象');
        }
        spec = entry;
      }
      final program = spec['command'],
          args = spec['args'] ?? [],
          vars = spec['env'] ?? {};
      if (program is! String ||
          program.trim().isEmpty ||
          (spec['type'] != null && spec['type'] != 'stdio') ||
          spec.containsKey('url')) {
        throw const FormatException('请选择包含 command 的本地 stdio 服务器');
      }
      if (args is! List ||
          !args.every((a) => a is String) ||
          vars is! Map ||
          !vars.entries.every((e) => e.key is String && e.value is String)) {
        throw const FormatException('args 需为字符串数组，env 需为字符串键值对象');
      }
      setState(() {
        if (label.isNotEmpty || name.text.trim().isEmpty) {
          name.text = label.isEmpty ? program : label;
        }
        command.text = program;
        arguments.text = jsonEncode(args);
        env.text = jsonEncode(vars);
        error = null;
      });
    } on FormatException catch (e) {
      if (mounted) {
        setState(() => error = e.source == null ? e.message : '请检查 JSON 格式');
      }
    }
  }

  Future<void> _save() async {
    if (busy) return;
    try {
      final args = jsonDecode(
        arguments.text.trim().isEmpty ? '[]' : arguments.text,
      );
      final vars = jsonDecode(env.text.trim().isEmpty ? '{}' : env.text);
      if (name.text.trim().isEmpty || command.text.trim().isEmpty) {
        throw const FormatException('请填写名称和程序');
      }
      if (args is! List ||
          args.any((a) => a is! String || a.contains('\u0000'))) {
        throw const FormatException('参数需使用 JSON 字符串数组');
      }
      if (vars is! Map<String, dynamic> ||
          vars.entries.any(
            (e) =>
                e.value is! String ||
                e.key.isEmpty ||
                e.key.contains('=') ||
                e.key.contains('\u0000') ||
                (e.value as String).contains('\u0000'),
          )) {
        throw const FormatException('环境变量需使用 JSON 键值对象，键和值均为文本');
      }
      if (owners.isEmpty) throw const FormatException('请选择允许使用工具的 Agent');
      setState(() {
        busy = true;
        error = null;
      });
      final old = widget.initial;
      final draft =
          (old ??
                  OxMcpServerConfig(
                    id: 'mcp-${OxMcpServerConfig.newGrant()}',
                    name: '',
                    command: '',
                    enabled: false,
                  ))
              .copyWith(
                name: name.text.trim(),
                command: command.text.trim(),
                arguments: args.cast<String>(),
                env: vars.cast<String, String>(),
                agentIds: owners,
              );
      final saved = await widget.app.saveMcpServer(
        draft,
        expected: old,
        createOnly: old == null,
      );
      if (!mounted) return;
      if (!saved) {
        setState(() {
          busy = false;
          error = widget.app.lastCredentialError ?? '配置已变更，请重新打开后重试';
        });
        return;
      }
      Navigator.of(context).pop();
    } on FormatException catch (e) {
      if (mounted) {
        setState(() => error = e.source == null ? e.message : '请检查 JSON 格式');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.initial == null)
          Align(
            alignment: Alignment.centerLeft,
            child: OxButton(
              label: '粘贴配置',
              tone: OxButtonTone.ghost,
              onPressed: busy ? null : _pasteConfig,
            ),
          ),
        OxTextField(label: '名称', controller: name),
        OxTextField(
          label: '服务器程序',
          controller: command,
          hint: '程序名或绝对路径',
          mono: true,
        ),
        OxTextField(
          label: '参数',
          controller: arguments,
          helperText: '按顺序填写 JSON 字符串数组',
          mono: true,
          maxLines: 3,
        ),
        OxTextField(
          label: '环境变量',
          controller: env,
          helperText: 'JSON 对象，单独保存到凭据库',
          obscureText: true,
          mono: true,
        ),
        const SizedBox(height: 8),
        Text('允许使用的 Agent', style: t.typography.cardTitle),
        for (final agent in widget.app.agents)
          OxListTile(
            title: agent.name,
            trailing: OxSwitch(
              value: owners.contains(agent.id),
              semanticLabel: agent.name,
              onChanged: busy
                  ? null
                  : (allowed) => setState(() {
                      if (allowed) {
                        owners.add(agent.id);
                      } else {
                        owners.remove(agent.id);
                      }
                    }),
            ),
          ),
        if (error != null) Text(error!, style: t.typography.bodyMuted),
        OxButton(label: '保存配置', onPressed: busy ? null : _save),
      ],
    );
  }
}
