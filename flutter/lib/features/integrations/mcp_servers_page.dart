import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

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
    final c = t.colors;
    final sp = t.spacing;
    final configs = _configs;
    final hasLive = widget.providers != null;
    final runningCount = configs.where((cfg) {
      final svc = _processes[cfg.id];
      return svc?.status == OxMcpProcessStatus.running;
    }).length;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: t.typography.sp(12.5, max: 17.2),
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: 'MCP 服务器管理',
      subtitle: configs.isEmpty
          ? '模型上下文协议 · 本地 stdio 与 SSE 端点'
          : '运行中 $runningCount / ${configs.length}',
      children: [
        if (hasLive) ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.hub_outlined,
                        size: 19,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('服务器配置', style: t.typography.cardTitle),
                          SizedBox(height: sp.xxs),
                          Text(
                            '配置保存在本地，重启后保留。停用的服务器不会被启动。',
                            style: t.typography.bodyMuted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.md),
                OxButton(
                  label: '添加服务器',
                  icon: Icons.add_rounded,
                  tone: OxButtonTone.primary,
                  expanded: true,
                  onPressed: _addServer,
                ),
              ],
            ),
          ),
          SizedBox(height: sp.md),
        ],
        if (configs.isEmpty)
          OxDashedBorderBox(
            borderColor: c.borderStrong.withValues(alpha: 0.45),
            borderRadius: t.radius.cardBorderRadius,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.borderDefault, width: 0.9),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.dns_outlined,
                    size: 20,
                    color: c.contentSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '还没有 MCP 服务器',
                  textAlign: TextAlign.center,
                  style: t.typography.cardTitle,
                ),
                const SizedBox(height: 5),
                Text(
                  '支持本地 stdio 进程与 SSE 模型上下文协议端点，添加后可按需启停。',
                  textAlign: TextAlign.center,
                  style: t.typography.bodyMuted,
                ),
              ],
            ),
          )
        else ...[
          Text('已配置节点', style: sectionStyle),
          SizedBox(height: sp.xs),
          ...configs.map((config) {
            final svc = _processFor(config);
            final cmdLine = config.arguments.isEmpty
                ? config.command
                : '${config.command} ${config.arguments.join(' ')}';
            return Padding(
              padding: EdgeInsets.only(bottom: sp.sm),
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.terminal_rounded,
                          size: 18,
                          color: config.enabled
                              ? c.contentPrimary
                              : c.contentSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            config.name,
                            style: t.typography.cardTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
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
                    if (config.description.isNotEmpty) ...[
                      SizedBox(height: sp.xs),
                      Text(
                        config.description,
                        style: t.typography.bodyMuted,
                      ),
                    ],
                    SizedBox(height: sp.xs),
                    OxMaterialBevelFrame(
                      backgroundColor: c.surfaceSubtle,
                      borderRadius: 9,
                      isDark: t.brightness == Brightness.dark,
                      padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '\$ $cmdLine',
                              style: t.typography.mono.copyWith(
                                fontSize: t.typography.sp(11.5, max: 15.9),
                                color: c.contentPrimary,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          OxCopyFeedbackButton.clipboard(
                            textToCopy: cmdLine,
                            copiedLabel: '已复制命令',
                            badgeBackgroundColor: c.contentPrimary,
                            badgeTextColor: c.surface,
                            idleIcon: Icon(
                              Icons.copy_rounded,
                              size: 14.5,
                              color: c.contentSecondary,
                            ),
                            copiedIcon: Icon(
                              Icons.check_rounded,
                              size: 15.0,
                              color: c.statusSuccess,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (svc.lastError != null) ...[
                      SizedBox(height: sp.xs),
                      Text(
                        svc.lastError!,
                        style: t.typography.topBarSubtitle
                            .copyWith(color: c.danger),
                      ),
                    ],
                    SizedBox(height: sp.sm),
                    Wrap(
                      spacing: sp.xs + 2,
                      runSpacing: sp.xs + 2,
                      children: [
                        OxButton(
                          label: svc.status == OxMcpProcessStatus.running
                              ? '停止'
                              : '启动',
                          tone: OxButtonTone.tintedCapsule,
                          size: OxButtonSize.compact,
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
                          size: OxButtonSize.compact,
                          onPressed: config.enabled
                              ? () async {
                                  await svc.restart();
                                  if (mounted) setState(() {});
                                }
                              : null,
                        ),
                        OxButton(
                          label: config.enabled ? '停用' : '启用',
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: hasLive
                              ? () {
                                  widget.providers!.setMcpServerEnabled(
                                    config.id,
                                    !config.enabled,
                                  );
                                }
                              : null,
                        ),
                        if (hasLive)
                          OxButton(
                            label: '删除',
                            tone: OxButtonTone.ghost,
                            size: OxButtonSize.compact,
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
      ],
    );
  }
}
