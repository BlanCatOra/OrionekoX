import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:ox_glass/ox_glass.dart';

class _ToolEntry {
  _ToolEntry({
    required this.name,
    required this.source,
    required this.permissions,
    this.enabled = true,
  });

  final String name;
  final String source;
  final List<String> permissions;
  bool enabled;
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key, this.providers});

  /// 全局状态容器；传入后显示真实工具注册表。
  final OxAppProviders? providers;

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  /// 演示数据：仅在没有 providers 时使用。
  final List<_ToolEntry> _demoTools = <_ToolEntry>[
    _ToolEntry(
      name: 'workspace_reader',
      source: '内置',
      permissions: <String>['读文件'],
    ),
    _ToolEntry(
      name: 'shell_runner',
      source: '内置',
      permissions: <String>['读文件', '写文件', '执行命令'],
      enabled: false,
    ),
    _ToolEntry(
      name: 'web_fetch_mcp',
      source: 'MCP · fetch-server',
      permissions: <String>['访问网络'],
    ),
    _ToolEntry(
      name: 'report_writing',
      source: 'Skill',
      permissions: <String>['读文件', '写文件'],
    ),
  ];

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onProvidersChanged);
    _seedRegistryIfEmpty();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onProvidersChanged);
    super.dispose();
  }

  void _onProvidersChanged() {
    if (mounted) setState(() {});
  }

  /// 首次进入时把内置工具登记进注册表，避免空表。
  void _seedRegistryIfEmpty() {
    final registry = widget.providers?.toolRegistry;
    if (registry == null || registry.tools.isNotEmpty) return;
    registry.upsert(
      const OxToolSpec(
        name: 'workspace_reader',
        description: '读取工作区文件',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.auto,
        permissions: <String>['读文件'],
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'path': <String, dynamic>{
              'type': 'string',
              'description': '工作区内的文件路径',
            },
          },
          'required': <String>['path'],
        },
      ),
    );
    registry.upsert(
      const OxToolSpec(
        name: 'shell_runner',
        description: '执行本地命令',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
        enabled: false,
        permissions: <String>['读文件', '写文件', '执行命令'],
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'command': <String, dynamic>{
              'type': 'string',
              'description': '要执行的命令',
            },
          },
          'required': <String>['command'],
        },
      ),
    );
  }

  /// 真实工具列表；没有 providers 时用演示数据。
  List<OxToolSpec> get _liveTools =>
      widget.providers?.toolRegistry.tools ?? const <OxToolSpec>[];

  /// 切换启用状态：真实工具写回注册表。
  void _toggleEnabled(String name, bool enabled) {
    final registry = widget.providers?.toolRegistry;
    if (registry != null) {
      registry.setEnabled(name, enabled);
      widget.providers!.persistNow();
      if (mounted) setState(() {});
    }
  }

  /// 切换授权策略。
  void _cyclePolicy(String name, OxToolPolicy current) {
    final registry = widget.providers?.toolRegistry;
    if (registry == null) return;
    final next = switch (current) {
      OxToolPolicy.auto => OxToolPolicy.ask,
      OxToolPolicy.ask => OxToolPolicy.deny,
      OxToolPolicy.deny => OxToolPolicy.auto,
    };
    registry.setPolicy(name, next);
    widget.providers!.persistNow();
    if (mounted) setState(() {});
  }

  OxBadgeTone _permTone(String p) {
    if (p == '执行命令') return OxBadgeTone.danger;
    if (p == '写文件' || p == '访问网络') return OxBadgeTone.warning;
    return OxBadgeTone.neutral;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  Text('可用工具与权限边界', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  if (widget.providers == null)
                    ..._demoTools.map((tool) => _buildDemoTool(t, tool))
                  else if (_liveTools.isEmpty)
                    OxEmptyState(
                      title: '尚无已登记工具',
                      actionHint: '工具在首次连接后端或加载 MCP 服务器后出现。',
                      actionLabel: '返回',
                      onAction: () => Navigator.of(context).maybePop(),
                    )
                  else
                    ..._liveTools.map(
                      (tool) => Padding(
                        padding: EdgeInsets.only(bottom: sp.sm),
                        child: OxCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tool.server.isEmpty
                                          ? '${tool.name} · ${tool.source.label}'
                                          : '${tool.name} · ${tool.source.label} · ${tool.server}',
                                      style: t.typography.cardTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  OxButton(
                                    label: tool.enabled ? '已启用' : '已停用',
                                    tone: tool.enabled
                                        ? OxButtonTone.primary
                                        : OxButtonTone.secondary,
                                    onPressed: () => _toggleEnabled(
                                      tool.name,
                                      !tool.enabled,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: sp.xs),
                              Text(
                                tool.description,
                                style: t.typography.bodyMuted,
                              ),
                              SizedBox(height: sp.sm),
                              Wrap(
                                spacing: sp.xs + 2,
                                runSpacing: sp.xs,
                                children: [
                                  OxButton(
                                    label: '策略：${tool.policy.label}',
                                    tone: tool.policy == OxToolPolicy.deny
                                        ? OxButtonTone.secondary
                                        : OxButtonTone.ghost,
                                    onPressed: () =>
                                        _cyclePolicy(tool.name, tool.policy),
                                  ),
                                  ...tool.permissions.map(
                                    (p) =>
                                        OxBadge(label: p, tone: _permTone(p)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  SizedBox(height: sp.sectionGap),
                  Text('MCP 服务器', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: OxListTile(
                      title: 'fetch-server (stdio)',
                      subtitle: 'uvx mcp-server-fetch · 状态正常',
                      trailing: const OxBadge(
                        label: '在线',
                        tone: OxBadgeTone.success,
                      ),
                      onTap: () {},
                    ),
                  ),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 演示工具卡片：只在没有 providers 时使用。
  Widget _buildDemoTool(OxThemeTokens t, _ToolEntry tool) {
    final sp = t.spacing;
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
                    '${tool.name} · ${tool.source}',
                    style: t.typography.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                OxButton(
                  label: tool.enabled ? '已启用' : '已停用',
                  tone: tool.enabled
                      ? OxButtonTone.primary
                      : OxButtonTone.secondary,
                  onPressed: () => setState(() => tool.enabled = !tool.enabled),
                ),
              ],
            ),
            SizedBox(height: sp.sm),
            Wrap(
              spacing: sp.xs + 2,
              runSpacing: sp.xs,
              children: tool.permissions
                  .map((p) => OxBadge(label: p, tone: _permTone(p)))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '工具与 MCP',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '权限按能力显式标注',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.live,
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        child: inner,
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: inner,
    );
  }
}
