import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showOxAgentMcp(
  BuildContext context,
  OxAppProviders providers,
  String agentId,
) => OxSheet.show<void>(
  context,
  title: 'MCP',
  child: _AgentMcpControls(providers: providers, agentId: agentId),
);

class _AgentMcpControls extends StatefulWidget {
  const _AgentMcpControls({required this.providers, required this.agentId});

  final OxAppProviders providers;
  final String agentId;

  @override
  State<_AgentMcpControls> createState() => _AgentMcpControlsState();
}

class _AgentMcpControlsState extends State<_AgentMcpControls> {
  final _changing = <String>{};

  Future<void> _setAllowed(OxMcpServerConfig server, bool allowed) async {
    final app = widget.providers;
    final agent = app.activeAgentById(widget.agentId);
    if (agent == null || _changing.contains(server.id)) return;
    setState(() => _changing.add(server.id));
    try {
      final grant = allowed && server.enabled && server.hasTarget;
      if (grant) {
        final accepted = await OxDialog.confirm(
          context,
          title: '授权 ${server.name}？',
          message: '${agent.name} 将可以使用此 MCP 服务器的工具。',
          confirmLabel: '授权',
        );
        if (!accepted || !mounted) return;
      }
      final agents = <String>{...server.agentIds};
      if (allowed) {
        agents.add(agent.id);
      } else {
        agents.remove(agent.id);
      }
      final saved = await app.saveMcpServer(
        server.copyWith(agentIds: Set.unmodifiable(agents)),
        expected: server,
        approveLaunch: agents.isNotEmpty && (grant || server.approved),
        stillCurrent: () => mounted && app.activeAgentById(agent.id) != null,
      );
      if (mounted && !saved) {
        OxToast.show(context, '无法保存 MCP 授权，请重新打开后重试。');
      }
    } finally {
      if (mounted) setState(() => _changing.remove(server.id));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.providers,
    builder: (context, _) {
      final app = widget.providers;
      final agent = app.activeAgentById(widget.agentId);
      final servers = app.mcpServers;
      final t = OxThemeScope.of(context);
      if (agent == null || servers.isEmpty) {
        return Padding(
          padding: EdgeInsets.symmetric(vertical: t.spacing.md),
          child: Text(
            agent == null ? '此 Agent 已移除' : '暂无 MCP 服务器',
            style: t.typography.bodyMuted,
          ),
        );
      }
      return OxCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final server in servers)
              OxListTile(
                title: server.name,
                subtitle: !server.hasTarget
                    ? '待配置'
                    : !server.enabled
                    ? '已停用'
                    : null,
                showDivider: server != servers.last,
                trailing: OxSwitch(
                  value: server.agentIds.contains(agent.id),
                  semanticLabel: '允许使用 ${server.name}',
                  onChanged: !server.hasTarget || _changing.contains(server.id)
                      ? null
                      : (allowed) => _setAllowed(server, allowed),
                ),
              ),
          ],
        ),
      );
    },
  );
}
