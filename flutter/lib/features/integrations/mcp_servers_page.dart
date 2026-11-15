import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class _McpServerEntry {
  _McpServerEntry({
    required this.name,
    required this.description,
    required this.service,
  });

  final String name;
  final String description;
  final OxMcpProcessService service;
}

class McpServersPage extends StatefulWidget {
  const McpServersPage({super.key});

  @override
  State<McpServersPage> createState() => _McpServersPageState();
}

class _McpServersPageState extends State<McpServersPage> {
  final List<_McpServerEntry> _servers = <_McpServerEntry>[
    _McpServerEntry(
      name: 'fetch-server',
      description: 'stdio · 网页抓取与正文提取工具',
      service: OxMcpProcessService(
        command: 'uvx',
        arguments: const <String>['mcp-server-fetch'],
      ),
    ),
    _McpServerEntry(
      name: 'sqlite-inspector',
      description: 'stdio · 本地 SQLite 只读查询工具',
      service: OxMcpProcessService(
        command: 'sqlite3',
        arguments: const <String>['--version'],
      ),
    ),
  ];

  @override
  void dispose() {
    for (final s in _servers) {
      s.service.stop();
    }
    super.dispose();
  }

  OxBadgeTone _statusTone(OxMcpProcessStatus s) {
    switch (s) {
      case OxMcpProcessStatus.running:
        return OxBadgeTone.success;
      case OxMcpProcessStatus.starting:
        return OxBadgeTone.accent;
      case OxMcpProcessStatus.stopped:
        return OxBadgeTone.neutral;
      case OxMcpProcessStatus.crashed:
        return OxBadgeTone.danger;
    }
  }

  String _statusLabel(OxMcpProcessStatus s) {
    switch (s) {
      case OxMcpProcessStatus.running:
        return '运行中';
      case OxMcpProcessStatus.starting:
        return '启动中';
      case OxMcpProcessStatus.stopped:
        return '已停止';
      case OxMcpProcessStatus.crashed:
        return '异常退出';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final runningCount = _servers
        .where((s) => s.service.status == OxMcpProcessStatus.running)
        .length;

    return OxPageScaffold(
      title: 'MCP 服务器管理',
      subtitle: '运行中 $runningCount / ${_servers.length}',
      children: [
        ..._servers.map((entry) {
          final svc = entry.service;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(entry.name, style: t.typography.cardTitle),
                      ),
                      OxBadge(
                        label: _statusLabel(svc.status),
                        tone: _statusTone(svc.status),
                      ),
                    ],
                  ),
                  SizedBox(height: sp.xs),
                  Text(
                    '${entry.description} · ${svc.command} ${svc.arguments.join(' ')}',
                    style: t.typography.bodyMuted,
                  ),
                  if (svc.lastError != null) ...[
                    SizedBox(height: sp.xs),
                    Text(
                      svc.lastError!,
                      style: t.typography.topBarSubtitle
                          .copyWith(color: t.colors.danger),
                    ),
                  ],
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.sm,
                    children: [
                      OxButton(
                        label: svc.status == OxMcpProcessStatus.running
                            ? '停止'
                            : '启动',
                        tone: OxButtonTone.tintedCapsule,
                        onPressed: () async {
                          if (svc.status == OxMcpProcessStatus.running) {
                            await svc.stop();
                          } else {
                            await svc.start();
                          }
                          if (mounted) setState(() {});
                        },
                      ),
                      OxButton(
                        label: '重启',
                        tone: OxButtonTone.secondary,
                        onPressed: () async {
                          await svc.restart();
                          if (mounted) setState(() {});
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
