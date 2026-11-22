import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'agent_list_page.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_row.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';

class PaperInkSettingsPage extends StatefulWidget {
  const PaperInkSettingsPage({super.key, this.providers});

  /// 全局状态容器；传入后工具入口进入真实工具页。
  final OxAppProviders? providers;

  @override
  State<PaperInkSettingsPage> createState() => _PaperInkSettingsPageState();
}

class _PaperInkSettingsPageState extends State<PaperInkSettingsPage> {
  final _searchCtrl = TextEditingController();

  /// 打开工具与 MCP 页面，带上全局状态容器。
  void _openTools(BuildContext context) {
    Navigator.of(context).push(
      OxPageRoute<void>(
        builder: (_) => ToolsPage(providers: widget.providers),
      ),
    );
  }
  String _query = '';
  String _themeMode = '深墨';
  String _sendKey = 'Enter 发送';
  bool _bgWake = true;
  bool _autoDraft = true;
  bool _reduceMotion = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_GroupSpec> _buildGroups(BuildContext context) {
    return [
      _GroupSpec('01', '接入', '模型服务、凭据与局域网节点', [
        PaperInkSettingItem(
          id: 'provider',
          groupTitle: '接入',
          title: '模型服务商',
          kind: PaperInkRowKind.navigation,
          valueText: 'Anthropic / OpenAI',
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'api_cred',
          groupTitle: '接入',
          title: 'API 凭据',
          kind: PaperInkRowKind.navigation,
          valueText: '3 组有效',
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'endpoint',
          groupTitle: '接入',
          title: '端点配置',
          kind: PaperInkRowKind.navigation,
          valueText: 'api.anthropic.com',
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'lan',
          groupTitle: '接入',
          title: '局域网连接',
          kind: PaperInkRowKind.toggle,
          boolValue: _bgWake,
          onToggle: (v) => setState(() => _bgWake = v),
        ),
      ]),
      _GroupSpec('02', 'Agent', '智能体名录与全局默认策略', [
        PaperInkSettingItem(
          id: 'agent_list',
          groupTitle: 'Agent',
          title: '智能体列表',
          kind: PaperInkRowKind.navigation,
          valueText: '2 个已配置',
          onTap: () => Navigator.push(
            context,
            OxPageRoute<void>(
              builder: (_) => const PaperInkAgentListPage(),
            ),
          ),
        ),
        PaperInkSettingItem(
          id: 'default_model',
          groupTitle: 'Agent',
          title: '默认模型',
          kind: PaperInkRowKind.picker,
          valueText: 'Claude 3.7 Sonnet',
          options: const ['Claude 3.7 Sonnet', 'GPT-4.1', 'DeepSeek-R1'],
          onPick: (_) {},
        ),
        PaperInkSettingItem(
          id: 'sys_prompt',
          groupTitle: 'Agent',
          title: '系统提示词',
          kind: PaperInkRowKind.navigation,
          valueText: '全局基线',
          onTap: () {},
        ),
      ]),
      _GroupSpec('03', '对话', '阅读排版、输入键位与草稿保留', [
        PaperInkSettingItem(
          id: 'msg_look',
          groupTitle: '对话',
          title: '消息外观',
          kind: PaperInkRowKind.picker,
          valueText: '书页流',
          options: const ['书页流', '紧凑气泡', '双栏对照'],
          onPick: (_) {},
        ),
        PaperInkSettingItem(
          id: 'font_size',
          groupTitle: '对话',
          title: '字号',
          kind: PaperInkRowKind.picker,
          valueText: '15.5 pt',
          options: const ['14 pt', '15.5 pt', '17 pt'],
          onPick: (_) {},
        ),
        PaperInkSettingItem(
          id: 'send_key',
          groupTitle: '对话',
          title: '发送行为',
          kind: PaperInkRowKind.picker,
          valueText: _sendKey,
          options: const ['Enter 发送', '⌘+Enter 发送'],
          onPick: (v) => setState(() => _sendKey = v),
        ),
        PaperInkSettingItem(
          id: 'draft_policy',
          groupTitle: '对话',
          title: '草稿策略',
          kind: PaperInkRowKind.toggle,
          boolValue: _autoDraft,
          onToggle: (v) => setState(() => _autoDraft = v),
        ),
      ]),
      _GroupSpec('04', '外观', '纸基明暗、背景与动效节制', [
        PaperInkSettingItem(
          id: 'theme',
          groupTitle: '外观',
          title: '主题',
          kind: PaperInkRowKind.picker,
          valueText: _themeMode,
          options: const ['深墨', '宣纸浅', '跟随系统'],
          onPick: (v) => setState(() => _themeMode = v),
        ),
        PaperInkSettingItem(
          id: 'wallpaper',
          groupTitle: '外观',
          title: '壁纸与背景强度',
          kind: PaperInkRowKind.navigation,
          valueText: '素纸纹理 · 12%',
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'motion',
          groupTitle: '外观',
          title: '减弱动效',
          kind: PaperInkRowKind.toggle,
          boolValue: _reduceMotion,
          onToggle: (v) => setState(() => _reduceMotion = v),
        ),
        PaperInkSettingItem(
          id: 'font_family',
          groupTitle: '外观',
          title: '字体',
          kind: PaperInkRowKind.picker,
          valueText: '思源宋体 / 系统等宽',
          options: const ['思源宋体 / 系统等宽', '苹方黑体'],
          onPick: (_) {},
        ),
      ]),
      _GroupSpec('05', '数据', '记忆索引、备份与清理边界', [
        PaperInkSettingItem(
          id: 'memory_mgr',
          groupTitle: '数据',
          title: '记忆管理',
          kind: PaperInkRowKind.navigation,
          valueText: '42 条事实',
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'backup_time',
          groupTitle: '数据',
          title: '最近备份时间',
          kind: PaperInkRowKind.readOnly,
          valueText: '昨天 03:12',
        ),
        PaperInkSettingItem(
          id: 'export_import',
          groupTitle: '数据',
          title: '导出备份 / 导入',
          kind: PaperInkRowKind.navigation,
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'clear_scope',
          groupTitle: '数据',
          title: '清空缓存与会话',
          kind: PaperInkRowKind.navigation,
          isDanger: true,
          requiresConfirm: true,
          dangerScope: '影响范围：清除全部本地对话与未归档草稿，保留 API 凭据。',
          onTap: () {},
        ),
      ]),
      _GroupSpec('06', '工具', 'MCP 服务、Skills 与自动化边界', [
        PaperInkSettingItem(
          id: 'mcp',
          groupTitle: '工具',
          title: 'MCP 服务器',
          kind: PaperInkRowKind.navigation,
          valueText: widget.providers == null
              ? '4 个运行中'
              : '${widget.providers!.toolRegistry.tools.where((t) => t.source == OxToolSource.mcp).length} 个已登记',
          onTap: () => _openTools(context),
        ),
        PaperInkSettingItem(
          id: 'skills',
          groupTitle: '工具',
          title: 'Skills 与工作流',
          kind: PaperInkRowKind.navigation,
          valueText: '11 项启用',
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'perms',
          groupTitle: '工具',
          title: '执行权限策略',
          kind: PaperInkRowKind.picker,
          valueText: '写入前询问',
          options: const ['写入前询问', '沙箱自动放行', '仅只读'],
          onPick: (_) => _openTools(context),
        ),
      ]),
      _GroupSpec('07', '关于', null, [
        const PaperInkSettingItem(
          id: 'version',
          groupTitle: '关于',
          title: '版本',
          kind: PaperInkRowKind.readOnly,
          valueText: 'OrionekoX 2.4.0 (350)',
        ),
        PaperInkSettingItem(
          id: 'license',
          groupTitle: '关于',
          title: '开源许可与法律信息',
          kind: PaperInkRowKind.navigation,
          onTap: () {},
        ),
        PaperInkSettingItem(
          id: 'diag',
          groupTitle: '关于',
          title: '运行诊断日志',
          kind: PaperInkRowKind.navigation,
          onTap: () {},
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paper = isDark ? const Color(0xFF171614) : const Color(0xFFF7F4EC);
    final ink = isDark ? const Color(0xFFEBE6DC) : const Color(0xFF1C1B18);
    final groups = _buildGroups(context);

    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? groups
        : groups
            .map((g) => _GroupSpec(
                  g.indexLabel,
                  g.title,
                  g.subtitle,
                  g.items
                      .where((i) =>
                          i.title.toLowerCase().contains(q) ||
                          (i.valueText?.toLowerCase().contains(q) ?? false))
                      .toList(),
                ))
            .where((g) => g.items.isNotEmpty)
            .toList();

    return Scaffold(
      backgroundColor: paper,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: paper,
            foregroundColor: ink,
            elevation: 0,
            title: const Text('设置'),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(54),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(color: ink, fontSize: 14.5),
                  decoration: InputDecoration(
                    hintText: '检索设置项…',
                    hintStyle: TextStyle(color: ink.withValues(alpha: 0.45)),
                    prefixIcon: Icon(Icons.search, color: ink, size: 20),
                    isDense: true,
                    filled: true,
                    fillColor: ink.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(4),
                      borderSide: BorderSide(color: ink.withValues(alpha: 0.25)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final g = filtered[index];
              return PaperInkSettingsGroup(
                indexLabel: g.indexLabel,
                title: g.title,
                subtitle: g.subtitle,
                items: g.items,
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
    );
  }
}

class _GroupSpec {
  const _GroupSpec(this.indexLabel, this.title, this.subtitle, this.items);
  final String indexLabel;
  final String title;
  final String? subtitle;
  final List<PaperInkSettingItem> items;
}
