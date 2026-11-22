import 'package:material_ui/material_ui.dart';
import 'agent_list_page.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_row.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';

class LiquidGlassSettingsPage extends StatefulWidget {
  const LiquidGlassSettingsPage({super.key});

  @override
  State<LiquidGlassSettingsPage> createState() =>
      _LiquidGlassSettingsPageState();
}

class _LiquidGlassSettingsPageState extends State<LiquidGlassSettingsPage> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _lan = true;
  bool _draft = true;
  bool _motion = true;
  String _theme = '深色玻璃';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_GlassGroupSpec> _groups(BuildContext context) {
    return [
      _GlassGroupSpec('接入', '模型服务商、API 凭据与局域网通道', [
        GlassSettingItem(
          id: 'gl_prov',
          title: '模型服务商',
          kind: GlassRowKind.navigation,
          valueText: 'Anthropic',
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_cred',
          title: 'API 凭据',
          kind: GlassRowKind.navigation,
          valueText: '已加密 3 组',
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_ep',
          title: '端点配置',
          kind: GlassRowKind.navigation,
          valueText: '默认网关',
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_lan',
          title: '局域网连接',
          kind: GlassRowKind.toggle,
          boolValue: _lan,
          onToggle: (v) => setState(() => _lan = v),
        ),
      ]),
      _GlassGroupSpec('Agent', '智能体身份、默认模型与人设', [
        GlassSettingItem(
          id: 'gl_ag_list',
          title: '智能体列表',
          kind: GlassRowKind.navigation,
          valueText: '2 位在线',
          onTap: () => Navigator.push(
            context,
            OxPageRoute<void>(
              builder: (_) => const GlassAgentListPage(),
            ),
          ),
        ),
        GlassSettingItem(
          id: 'gl_def_mdl',
          title: '默认模型',
          kind: GlassRowKind.picker,
          valueText: 'Claude 3.7 Sonnet',
          options: const ['Claude 3.7 Sonnet', 'GPT-4.1', 'DeepSeek-R1'],
          onPick: (_) {},
        ),
        GlassSettingItem(
          id: 'gl_sys',
          title: '系统提示词',
          kind: GlassRowKind.navigation,
          valueText: '全局基线',
          onTap: () {},
        ),
      ]),
      _GlassGroupSpec('对话', '消息质感、字号与草稿策略', [
        GlassSettingItem(
          id: 'gl_msg',
          title: '消息外观',
          kind: GlassRowKind.picker,
          valueText: '浮层气泡',
          options: const ['浮层气泡', '通透流式'],
          onPick: (_) {},
        ),
        GlassSettingItem(
          id: 'gl_sz',
          title: '字号',
          kind: GlassRowKind.picker,
          valueText: '15 pt',
          options: const ['14 pt', '15 pt', '16.5 pt'],
          onPick: (_) {},
        ),
        GlassSettingItem(
          id: 'gl_send',
          title: '发送行为',
          kind: GlassRowKind.picker,
          valueText: 'Enter 发送',
          options: const ['Enter 发送', '⌘+Enter 发送'],
          onPick: (_) {},
        ),
        GlassSettingItem(
          id: 'gl_drft',
          title: '草稿策略',
          kind: GlassRowKind.toggle,
          boolValue: _draft,
          onToggle: (v) => setState(() => _draft = v),
        ),
      ]),
      _GlassGroupSpec('外观', '主题、壁纸强度与折射动效', [
        GlassSettingItem(
          id: 'gl_thm',
          title: '主题',
          kind: GlassRowKind.picker,
          valueText: _theme,
          options: const ['深色玻璃', '浅色', '跟随系统'],
          onPick: (v) => setState(() => _theme = v),
        ),
        GlassSettingItem(
          id: 'gl_wp',
          title: '壁纸与背景强度',
          kind: GlassRowKind.navigation,
          valueText: '深色渐变 · 65%',
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_mot',
          title: '流动折射动效',
          kind: GlassRowKind.toggle,
          boolValue: _motion,
          onToggle: (v) => setState(() => _motion = v),
        ),
        GlassSettingItem(
          id: 'gl_fnt',
          title: '字体',
          kind: GlassRowKind.picker,
          valueText: '系统无衬线',
          options: const ['系统无衬线', '圆体'],
          onPick: (_) {},
        ),
      ]),
      _GlassGroupSpec('数据', '记忆边界、备份时间与清理', [
        GlassSettingItem(
          id: 'gl_mem',
          title: '记忆管理',
          kind: GlassRowKind.navigation,
          valueText: '42 条记忆',
          onTap: () {},
        ),
        const GlassSettingItem(
          id: 'gl_bkp',
          title: '备份时间',
          kind: GlassRowKind.readOnly,
          valueText: '昨天 03:12',
        ),
        GlassSettingItem(
          id: 'gl_io',
          title: '导出备份 / 导入',
          kind: GlassRowKind.navigation,
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_clr',
          title: '清空范围',
          kind: GlassRowKind.navigation,
          isDanger: true,
          requiresConfirm: true,
          dangerScope: '影响范围：清除全部本地会话与缓存，不影响云端备份。',
          onTap: () {},
        ),
      ]),
      _GlassGroupSpec('工具', 'MCP 服务、Skills 与权限', [
        GlassSettingItem(
          id: 'gl_mcp',
          title: 'MCP 服务器',
          kind: GlassRowKind.navigation,
          valueText: '4 个活跃',
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_skl',
          title: 'Skills 与工作流',
          kind: GlassRowKind.navigation,
          valueText: '11 项',
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_prm',
          title: '权限',
          kind: GlassRowKind.picker,
          valueText: '按次确认',
          options: const ['按次确认', '信任工作区'],
          onPick: (_) {},
        ),
      ]),
      _GlassGroupSpec('关于', null, [
        const GlassSettingItem(
          id: 'gl_ver',
          title: '版本',
          kind: GlassRowKind.readOnly,
          valueText: 'OrionekoX 2.4.0',
        ),
        GlassSettingItem(
          id: 'gl_lic',
          title: '开源许可与法律信息',
          kind: GlassRowKind.navigation,
          onTap: () {},
        ),
        GlassSettingItem(
          id: 'gl_diag',
          title: '诊断',
          kind: GlassRowKind.navigation,
          onTap: () {},
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgGradient = isDark
        ? const [Color(0xFF0B101B), Color(0xFF162238)]
        : const [Color(0xFFDCE7F3), Color(0xFFF2F6FA)];
    final fg = isDark ? Colors.white : const Color(0xFF10141A);
    final q = _query.trim().toLowerCase();

    final groups = _groups(context)
        .map((g) => _GlassGroupSpec(
              g.title,
              g.subtitle,
              q.isEmpty
                  ? g.items
                  : g.items
                      .where((i) =>
                          i.title.toLowerCase().contains(q) ||
                          (i.valueText?.toLowerCase().contains(q) ?? false))
                      .toList(),
            ))
        .where((g) => g.items.isNotEmpty)
        .toList();

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: bgGradient,
          ),
        ),
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: Colors.transparent,
              foregroundColor: fg,
              elevation: 0,
              title: const Text('设置'),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(54),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(color: fg),
                    decoration: InputDecoration(
                      hintText: '搜索设置项…',
                      hintStyle: TextStyle(color: fg.withValues(alpha: 0.5)),
                      prefixIcon: Icon(Icons.search, color: fg, size: 20),
                      isDense: true,
                      filled: true,
                      fillColor: fg.withValues(alpha: 0.08),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SliverList.builder(
              itemCount: groups.length,
              itemBuilder: (context, index) {
                final g = groups[index];
                return GlassSettingsGroup(
                  title: g.title,
                  subtitle: g.subtitle,
                  items: g.items,
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ),
      ),
    );
  }
}

class _GlassGroupSpec {
  const _GlassGroupSpec(this.title, this.subtitle, this.items);
  final String title;
  final String? subtitle;
  final List<GlassSettingItem> items;
}
