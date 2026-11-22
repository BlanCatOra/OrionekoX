import 'package:material_ui/material_ui.dart';
import 'agent_list_page.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_row.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';

class InstrumentTerminalSettingsPage extends StatefulWidget {
  const InstrumentTerminalSettingsPage({super.key});

  @override
  State<InstrumentTerminalSettingsPage> createState() =>
      _InstrumentTerminalSettingsPageState();
}

class _InstrumentTerminalSettingsPageState
    extends State<InstrumentTerminalSettingsPage> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _lanEnabled = true;
  bool _draftEnabled = true;
  bool _motionOff = false;
  String _theme = '深炭';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_TerminalGroupSpec> _groups(BuildContext context) {
    return [
      _TerminalGroupSpec('CH-01', '接入', '服务商、凭据与局域网链路', [
        TerminalSettingItem(
          code: 'NET.PROV',
          title: '模型服务商',
          kind: TerminalRowKind.navigation,
          valueText: 'Anthropic',
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'NET.KEY',
          title: 'API 凭据',
          kind: TerminalRowKind.navigation,
          valueText: '3 KEYS',
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'NET.URI',
          title: '端点配置',
          kind: TerminalRowKind.navigation,
          valueText: ':443/v1',
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'NET.LAN',
          title: '局域网连接',
          kind: TerminalRowKind.toggle,
          boolValue: _lanEnabled,
          onToggle: (v) => setState(() => _lanEnabled = v),
        ),
      ]),
      _TerminalGroupSpec('CH-02', 'Agent', '进程表与全局基线', [
        TerminalSettingItem(
          code: 'AGT.LIST',
          title: '智能体列表',
          kind: TerminalRowKind.navigation,
          valueText: '2 ACTIVE',
          onTap: () => Navigator.push(
            context,
            OxPageRoute<void>(
              builder: (_) => const TerminalAgentListPage(),
            ),
          ),
        ),
        TerminalSettingItem(
          code: 'AGT.MDL',
          title: '默认模型',
          kind: TerminalRowKind.picker,
          valueText: 'Claude 3.7',
          options: const ['Claude 3.7', 'GPT-4.1', 'DeepSeek-R1'],
          onPick: (_) {},
        ),
        TerminalSettingItem(
          code: 'AGT.SYS',
          title: '系统提示词',
          kind: TerminalRowKind.navigation,
          valueText: 'base.md',
          onTap: () {},
        ),
      ]),
      _TerminalGroupSpec('CH-03', '对话', '渲染密度与发送行为', [
        TerminalSettingItem(
          code: 'MSG.VIEW',
          title: '消息外观',
          kind: TerminalRowKind.picker,
          valueText: 'Log',
          options: const ['Log', 'Split', 'Compact'],
          onPick: (_) {},
        ),
        TerminalSettingItem(
          code: 'MSG.SIZE',
          title: '字号',
          kind: TerminalRowKind.picker,
          valueText: '14px',
          options: const ['13px', '14px', '16px'],
          onPick: (_) {},
        ),
        TerminalSettingItem(
          code: 'MSG.SEND',
          title: '发送行为',
          kind: TerminalRowKind.picker,
          valueText: 'Ctrl+Enter',
          options: const ['Enter', 'Ctrl+Enter'],
          onPick: (_) {},
        ),
        TerminalSettingItem(
          code: 'MSG.DRFT',
          title: '草稿策略',
          kind: TerminalRowKind.toggle,
          boolValue: _draftEnabled,
          onToggle: (v) => setState(() => _draftEnabled = v),
        ),
      ]),
      _TerminalGroupSpec('CH-04', '外观', '显示模式与排版参数', [
        TerminalSettingItem(
          code: 'UI.THEME',
          title: '主题',
          kind: TerminalRowKind.picker,
          valueText: _theme,
          options: const ['深炭', '工程灰', '系统'],
          onPick: (v) => setState(() => _theme = v),
        ),
        TerminalSettingItem(
          code: 'UI.BG',
          title: '壁纸与背景强度',
          kind: TerminalRowKind.navigation,
          valueText: 'Grid 8%',
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'UI.ANIM',
          title: '停用过渡动效',
          kind: TerminalRowKind.toggle,
          boolValue: _motionOff,
          onToggle: (v) => setState(() => _motionOff = v),
        ),
        TerminalSettingItem(
          code: 'UI.FONT',
          title: '字体',
          kind: TerminalRowKind.picker,
          valueText: 'JetBrains Mono',
          options: const ['JetBrains Mono', 'SF Mono'],
          onPick: (_) {},
        ),
      ]),
      _TerminalGroupSpec('CH-05', '数据', '持久化、快照与清除', [
        TerminalSettingItem(
          code: 'DAT.MEM',
          title: '记忆管理',
          kind: TerminalRowKind.navigation,
          valueText: '42 KEYS',
          onTap: () {},
        ),
        const TerminalSettingItem(
          code: 'DAT.SYNC',
          title: '备份时间',
          kind: TerminalRowKind.readOnly,
          valueText: '昨天 03:12',
        ),
        TerminalSettingItem(
          code: 'DAT.IO',
          title: '导出备份 / 导入',
          kind: TerminalRowKind.navigation,
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'DAT.WIPE',
          title: '清空工作区数据',
          kind: TerminalRowKind.navigation,
          isDanger: true,
          requiresConfirm: true,
          dangerScope: '影响范围：销毁本地对话库与记忆索引，保留配置文件。',
          onTap: () {},
        ),
      ]),
      _TerminalGroupSpec('CH-06', '工具', 'MCP、Skills 与权限矩阵', [
        TerminalSettingItem(
          code: 'TLS.MCP',
          title: 'MCP 服务器',
          kind: TerminalRowKind.navigation,
          valueText: '4 UP',
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'TLS.SKL',
          title: 'Skills 与工作流',
          kind: TerminalRowKind.navigation,
          valueText: '11 LOADED',
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'TLS.ACL',
          title: '权限',
          kind: TerminalRowKind.picker,
          valueText: 'ASK_WRITE',
          options: const ['ASK_WRITE', 'READ_ONLY', 'SANDBOX_AUTO'],
          onPick: (_) {},
        ),
      ]),
      _TerminalGroupSpec('CH-07', '关于', null, [
        const TerminalSettingItem(
          code: 'SYS.VER',
          title: '版本',
          kind: TerminalRowKind.readOnly,
          valueText: '2.4.0+350',
        ),
        TerminalSettingItem(
          code: 'SYS.LIC',
          title: '开源许可与法律信息',
          kind: TerminalRowKind.navigation,
          onTap: () {},
        ),
        TerminalSettingItem(
          code: 'SYS.DIAG',
          title: '诊断',
          kind: TerminalRowKind.navigation,
          onTap: () {},
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E1110) : const Color(0xFFF0F2EF);
    final fg = isDark ? const Color(0xFFE2E6E1) : const Color(0xFF141815);
    final q = _query.trim().toLowerCase();

    final groups = _groups(context)
        .map((g) => _TerminalGroupSpec(
              g.channel,
              g.title,
              g.desc,
              q.isEmpty
                  ? g.items
                  : g.items
                      .where((i) =>
                          i.title.toLowerCase().contains(q) ||
                          i.code.toLowerCase().contains(q) ||
                          (i.valueText?.toLowerCase().contains(q) ?? false))
                      .toList(),
            ))
        .where((g) => g.items.isNotEmpty)
        .toList();

    return Scaffold(
      backgroundColor: bg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: bg,
            foregroundColor: fg,
            elevation: 0,
            title: const Text(
              'SYS.CONFIG',
              style: TextStyle(fontFamily: 'monospace', fontSize: 16),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(50),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13.5,
                    color: fg,
                  ),
                  decoration: InputDecoration(
                    hintText: 'grep config key...',
                    prefixIcon: Icon(Icons.search, size: 18, color: fg),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2),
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
              return TerminalSettingsGroup(
                channel: g.channel,
                title: g.title,
                description: g.desc,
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

class _TerminalGroupSpec {
  const _TerminalGroupSpec(this.channel, this.title, this.desc, this.items);
  final String channel;
  final String title;
  final String? desc;
  final List<TerminalSettingItem> items;
}
