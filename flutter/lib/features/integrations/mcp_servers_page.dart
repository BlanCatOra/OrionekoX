import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// MCP 服务器管理。
///
/// 配置来自全局状态并持久化；进程句柄按配置 id 懒创建、退出时回收。
/// 未传 providers 时退回内置演示条目，不写回任何状态。
class McpServersPage extends StatefulWidget {
  const McpServersPage({super.key, this.providers});

  /// 共享状态；传入后读写真实 MCP 配置。
  final OxAppProviders? providers;

  @override
  State<McpServersPage> createState() => _McpServersPageState();
}

class _McpServersPageState extends State<McpServersPage> {
  /// 演示条目：仅在没有 providers 时使用。
  static const List<OxMcpServerConfig> _demo = <OxMcpServerConfig>[
    OxMcpServerConfig(
      id: 'fetch-server',
      name: 'fetch-server',
      description: 'stdio · 网页抓取与正文提取工具',
      command: 'uvx',
      arguments: <String>['mcp-server-fetch'],
    ),
    OxMcpServerConfig(
      id: 'sqlite-inspector',
      name: 'sqlite-inspector',
      description: 'stdio · 本地 SQLite 只读查询工具',
      command: 'sqlite3',
      arguments: <String>['--version'],
    ),
  ];

  /// 按配置 id 缓存的进程句柄。
  final Map<String, OxMcpProcessService> _processes =
      <String, OxMcpProcessService>{};

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    for (final svc in _processes.values) {
      svc.stop();
    }
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 当前配置；没有 providers 时用演示条目。
  List<OxMcpServerConfig> get _configs =>
      widget.providers?.mcpServers ?? _demo;

  /// 取或建该配置对应的进程句柄。
  OxMcpProcessService _processFor(OxMcpServerConfig config) {
    return _processes.putIfAbsent(
      config.id,
      () => OxMcpProcessService(
        command: config.command,
        arguments: config.arguments,
        environment: config.env,
      ),
    );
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

  /// 新增一条配置；命令为空时不写入。
  Future<void> _addServer() async {
    final providers = widget.providers;
    if (providers == null) return;
    final id = 'mcp-${DateTime.now().millisecondsSinceEpoch}';
    await providers.saveMcpServer(
      OxMcpServerConfig(
        id: id,
        name: '新服务器',
        description: 'stdio · 待填写启动命令',
        command: 'uvx',
        arguments: const <String>['mcp-server-fetch'],
      ),
    );
  }

  /// 删除配置并停掉它的进程。
  Future<void> _removeServer(OxMcpServerConfig config) async {
    final svc = _processes.remove(config.id);
    await svc?.stop();
    await widget.providers?.removeMcpServerAsync(config.id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final configs = _configs;
    final hasLive = widget.providers != null;
    final runningCount = configs.where((c) {
      final svc = _processes[c.id];
      return svc?.status == OxMcpProcessStatus.running;
    }).length;

    return OxPageScaffold(
      title: 'MCP 服务器管理',
      subtitle: configs.isEmpty
          ? '尚未配置'
          : '运行中 $runningCount / ${configs.length}',
      children: [
        if (hasLive) ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('服务器配置', style: t.typography.cardTitle),
                SizedBox(height: sp.xs),
                Text(
                  '配置保存在本地，重启后保留。停用的服务器不会被启动。',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                OxButton(
                  label: '添加服务器',
                  tone: OxButtonTone.tintedCapsule,
                  onPressed: _addServer,
                ),
              ],
            ),
          ),
          SizedBox(height: sp.md),
        ],
        if (configs.isEmpty)
          OxCard(
            child: Text('还没有 MCP 服务器，点击上方添加。', style: t.typography.bodyMuted),
          )
        else
          ...configs.map((config) {
            final svc = _processFor(config);
            return Padding(
              padding: EdgeInsets.only(bottom: sp.sm),
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            config.name,
                            style: t.typography.cardTitle,
                          ),
                        ),
                        OxBadge(
                          label: config.enabled
                              ? _statusLabel(svc.status)
                              : '已停用',
                          tone: config.enabled
                              ? _statusTone(svc.status)
                              : OxBadgeTone.neutral,
                        ),
                      ],
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      '${config.description} · ${config.command} '
                      '${config.arguments.join(' ')}',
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
                      runSpacing: sp.sm,
                      children: [
                        OxButton(
                          label: config.enabled ? '停用' : '启用',
                          tone: OxButtonTone.secondary,
                          onPressed: hasLive
                              ? () {
                                  widget.providers!.setMcpServerEnabled(
                                    config.id,
                                    !config.enabled,
                                  );
                                }
                              : null,
                        ),
                        OxButton(
                          label: svc.status == OxMcpProcessStatus.running
                              ? '停止'
                              : '启动',
                          tone: OxButtonTone.tintedCapsule,
                          onPressed: config.enabled
                              ? () async {
                                  if (svc.status ==
                                      OxMcpProcessStatus.running) {
                                    await svc.stop();
                                  } else {
                                    await svc.start();
                                  }
                                  if (mounted) setState(() {});
                                }
                              : null,
                        ),
                        OxButton(
                          label: '重启',
                          tone: OxButtonTone.secondary,
                          onPressed: config.enabled
                              ? () async {
                                  await svc.restart();
                                  if (mounted) setState(() {});
                                }
                              : null,
                        ),
                        if (hasLive)
                          OxButton(
                            label: '删除',
                            tone: OxButtonTone.secondary,
                            onPressed: () => _removeServer(config),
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
