import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/integrations/mcp_connection_sheet.dart';

Future<void> showOxAgentMcp(
  BuildContext context,
  OxAppProviders providers,
  String agentId,
) => oxPushPage<void>(
  context,
  ListenableBuilder(
    listenable: providers,
    builder: (context, _) {
      final t = OxThemeScope.of(context);
      final agent = providers.activeAgentById(agentId);
      if (agent == null) {
        return const OxPageScaffold(
          title: 'MCP 授权',
          children: [Text('此 Agent 已归档或删除')],
        );
      }
      final servers = providers.mcpServers;
      return OxPageScaffold(
        title: 'MCP 授权',
        children: [
          OxSectionHeader(title: agent.name),
          if (servers.isEmpty)
            Text('暂无 MCP 服务器', style: t.typography.bodyMuted)
          else
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final server in servers)
                    OxListTile(
                      title: server.name,
                      leading: Icon(
                        server.usesHttp
                            ? Icons.link_rounded
                            : Icons.hub_outlined,
                        size: 20,
                      ),
                      trailing: Text(
                        server.agentIds.contains(agentId) ? '已授权' : '未授权',
                        style: t.typography.label.copyWith(
                          color: server.agentIds.contains(agentId)
                              ? t.colors.accentInk
                              : t.colors.contentSecondary,
                        ),
                      ),
                      showDivider: server != servers.last,
                      showChevron: true,
                      onTap: () => showOxAgentMcpServer(
                        context,
                        providers,
                        agentId,
                        server,
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(height: t.spacing.md),
          OxButton(
            label: '添加远端',
            icon: Icons.add_rounded,
            tone: OxButtonTone.secondary,
            expanded: true,
            onPressed: () => showOxMcpRemotePicker(context, providers, agentId),
          ),
        ],
      );
    },
  ),
);

Future<void> showOxAgentMcpServer(
  BuildContext context,
  OxAppProviders providers,
  String agentId,
  OxMcpServerConfig server,
) => oxPushPage<void>(
  context,
  _ServerAccess(providers: providers, agentId: agentId, id: server.id),
);

class _ServerAccess extends StatefulWidget {
  const _ServerAccess({
    required this.providers,
    required this.agentId,
    required this.id,
  });

  final OxAppProviders providers;
  final String agentId;
  final String id;

  @override
  State<_ServerAccess> createState() => _ServerAccessState();
}

class _ServerAccessState extends State<_ServerAccess> {
  bool _busy = false;
  OxAppProviders get _app => widget.providers;
  String get _agentId => widget.agentId;
  OxMcpServerConfig? get _server =>
      _app.mcpServers.where((s) => s.id == widget.id).firstOrNull;
  bool _current() => mounted && _app.activeAgentById(_agentId) != null;

  Future<void> _setAccess(OxMcpServerConfig server, bool allowed) async {
    if (_busy || !_current() || !identical(server, _server)) {
      return;
    }
    if (allowed && !server.hasTarget) {
      OxToast.show(context, '请先在 MCP 服务器管理中完成连接配置');
      return;
    }
    setState(() => _busy = true);
    try {
      if (allowed) {
        final agent = _app.activeAgentById(_agentId)!;
        final accepted = await OxDialog.confirm(
          context,
          title: '允许 ${agent.name} 使用此服务器？',
          message: [
            server.name,
            if (server.remoteUri case final uri?) uri.host,
            if (server.oauth?.accountLabel case final label?
                when label.isNotEmpty)
              label,
            if (!server.usesHttp)
              [server.command, ...server.arguments.map(jsonEncode)].join(' '),
          ].join('\n'),
          confirmLabel: '授权',
        );
        if (!accepted || !_current()) return;
      }
      final owners = {...server.agentIds};
      if (allowed) {
        owners.add(_agentId);
      } else {
        owners.remove(_agentId);
      }
      final saved = await _app.saveMcpServer(
        server.copyWith(agentIds: Set.unmodifiable(owners)),
        expected: server,
        approveLaunch:
            owners.isNotEmpty &&
            ((allowed && server.enabled) || server.approved),
        stillCurrent: _current,
      );
      if (mounted && !saved) {
        OxToast.show(context, 'MCP 授权未保存，请重新打开后重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(OxMcpServerConfig server) async {
    if (_busy || !_current()) return;
    setState(() => _busy = true);
    try {
      final connected = await _app.connectMcpServer(
        server.id,
        stillCurrent: _current,
      );
      if (mounted && !connected) {
        OxToast.show(
          context,
          _app.mcpChatTools.blockReason?.call(server.id) ??
              _app.mcpChatTools.catalog(server.id)?.failure ??
              '连接失败',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _app,
    builder: (context, _) {
      final server = _server;
      final agent = _app.activeAgentById(_agentId);
      final t = OxThemeScope.of(context);
      if (server == null || agent == null) {
        return const OxPageScaffold(
          title: 'MCP 授权',
          children: [Text('服务器或 Agent 已移除')],
        );
      }
      final allowed = server.agentIds.contains(_agentId);
      final tools = _app
          .registeredForAgent(_agentId)
          .where(
            (tool) =>
                tool.source == OxToolSource.mcp && tool.server == server.id,
          )
          .toList();
      final catalog = _app.mcpChatTools.catalog(server.id);
      final ready = catalog?.ready == true && server.sameGrant(catalog!.config);
      final block = _app.mcpChatTools.blockReason?.call(server.id);
      final canConnect = server.approved && !ready;
      final confirmAccess =
          allowed && server.enabled && server.hasTarget && !server.approved;
      final oauthRequired =
          server.enabled &&
          server.usesOAuth &&
          (server.oauth == null ||
              _app.mcpOAuthFailure(server.id)?.reauthorize == true ||
              catalog?.process.authorizationRequired == true);
      final status = !server.enabled
          ? '服务器已停用'
          : confirmAccess
          ? '待确认授权'
          : !server.approved
          ? block ?? '待完成服务器配置'
          : ready && block == null
          ? '此服务器没有可用工具'
          : (_busy || catalog?.pending != null)
          ? '正在读取工具'
          : block ?? catalog?.failure ?? '工具尚未读取';
      return OxPageScaffold(
        title: server.name,
        children: [
          OxSectionHeader(title: agent.name),
          OxSegmentedControl<bool>(
            items: const [
              OxSegmentItem(value: true, label: '允许使用'),
              OxSegmentItem(value: false, label: '禁止使用'),
            ],
            selectedValue: allowed,
            onChanged: (value) => _setAccess(server, value),
          ),
          if (allowed) ...[
            OxSectionHeader(title: '工具审批', topPadding: t.spacing.lg),
            if (tools.isEmpty) ...[
              Text(status, style: t.typography.bodyMuted),
              if (canConnect || oauthRequired || confirmAccess) ...[
                SizedBox(height: t.spacing.sm),
                OxButton(
                  label: oauthRequired
                      ? '重新授权'
                      : confirmAccess
                      ? '确认授权'
                      : '读取工具',
                  tone: OxButtonTone.secondary,
                  expanded: true,
                  busy: _busy || catalog?.pending != null,
                  onPressed: _busy || catalog?.pending != null
                      ? null
                      : oauthRequired
                      ? () => showOxMcpConnectionSheet(
                          context,
                          app: _app,
                          agentId: _agentId,
                          connection: server,
                          reauthorize: true,
                          stillCurrent: _current,
                        )
                      : confirmAccess
                      ? () => _setAccess(server, true)
                      : () => _connect(server),
                ),
              ],
            ] else
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final tool in tools)
                      OxListTile(
                        title: tool.displayName,
                        trailing: Text(
                          _app.toolRegistry.denyReason(tool.name) != null
                              ? '已停用'
                              : _app.mcpToolApprovalFor(_agentId, tool).label,
                          style: t.typography.label,
                        ),
                        showDivider: tool != tools.last,
                        showChevron:
                            _app.toolRegistry.denyReason(tool.name) == null,
                        onTap: _app.toolRegistry.denyReason(tool.name) != null
                            ? null
                            : () => OxSheet.show<void>(
                                context,
                                title: tool.displayName,
                                child: _ToolApproval(
                                  app: _app,
                                  agentId: _agentId,
                                  tool: tool,
                                ),
                              ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      );
    },
  );
}

class _ToolApproval extends StatefulWidget {
  const _ToolApproval({
    required this.app,
    required this.agentId,
    required this.tool,
  });

  final OxAppProviders app;
  final String agentId;
  final OxToolSpec tool;

  @override
  State<_ToolApproval> createState() => _ToolApprovalState();
}

class _ToolApprovalState extends State<_ToolApproval> {
  bool _saving = false;

  Future<void> _save(OxToolPolicy policy) async {
    final app = widget.app;
    if (_saving ||
        app.mcpToolApprovalFor(widget.agentId, widget.tool) == policy) {
      return;
    }
    setState(() => _saving = true);
    try {
      if (!await app.setMcpToolApproval(widget.agentId, widget.tool, policy) &&
          mounted) {
        OxToast.show(context, '工具审批未保存，请重新打开后重试');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final t = OxThemeScope.of(context);
      final tool = widget.tool;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tool.description.trim().isNotEmpty) ...[
            Text(tool.description, style: t.typography.bodyMuted),
            SizedBox(height: t.spacing.md),
          ],
          OxSegmentedControl<OxToolPolicy>(
            items: [
              for (final policy in OxToolPolicy.values)
                OxSegmentItem(value: policy, label: policy.label),
            ],
            selectedValue: widget.app.mcpToolApprovalFor(widget.agentId, tool),
            onChanged: _save,
          ),
        ],
      );
    },
  );
}
