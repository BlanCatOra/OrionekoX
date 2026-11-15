import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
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
  const ToolsPage({super.key});

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  final List<_ToolEntry> _tools = <_ToolEntry>[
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
                  ..._tools.map(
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
                                  onPressed: () =>
                                      setState(() => tool.enabled = !tool.enabled),
                                ),
                              ],
                            ),
                            SizedBox(height: sp.sm),
                            Wrap(
                              spacing: sp.xs + 2,
                              runSpacing: sp.xs,
                              children: tool.permissions
                                  .map(
                                    (p) => OxBadge(
                                      label: p,
                                      tone: _permTone(p),
                                    ),
                                  )
                                  .toList(),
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
