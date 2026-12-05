import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import '../../../../core/design_tokens/ox_theme_scope.dart';
import '../../../../core/design_tokens/ox_tokens.dart';
import '../../../../core/services/home_apps/ox_home_apps_store.dart';
import '../../widgets/home_apps_stream.dart';

class PaperInkHomePage extends StatefulWidget {
  const PaperInkHomePage({
    super.key,
    this.onOpenAgentEdit,
    this.onOpenSearch,
    this.onSelectSession,
    this.providers,
    this.runtime,
  });

  /// 共享状态；传入后 Agent 列表读真实数据。
  final OxAppProviders? providers;

  /// 聊天运行时；传入后会话列表读真实数据。
  final OxChatRuntimeController? runtime;

  final VoidCallback? onOpenAgentEdit;
  final VoidCallback? onOpenSearch;
  final ValueChanged<String>? onSelectSession;

  @override
  State<PaperInkHomePage> createState() => _PaperInkHomePageState();
}

class _PaperInkHomePageState extends State<PaperInkHomePage> {
  int _selectedFilterIndex = 0;

  /// 首页微应用卡片流数据。首次安装为空，不伪造任何卡片。
  final OxHomeAppsStore _homeApps = OxHomeAppsStore();

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// Agent 列表：有 providers 时读真实 Agent，否则用演示。
  List<_HomeAgentSummary> get _agents {
    final providers = widget.providers;
    if (providers == null) return _demoAgents;
    final agents = providers.agents;
    if (agents.isEmpty) return const <_HomeAgentSummary>[];
    return agents
        .map(
          (a) => _HomeAgentSummary(
            id: a.id,
            name: a.name,
            role: a.systemPrompt.isEmpty
                ? '未设置系统提示'
                : _firstLineOf(a.systemPrompt),
            status: a.usesHarness ? '宿主桥接' : '本地模型',
            updatedAt: a.model.isEmpty ? '未指定模型' : a.model,
          ),
        )
        .toList();
  }

  /// 会话列表：有 runtime 时读真实会话，否则用演示。
  List<_HomeSessionItem> get _sessions {
    final runtime = widget.runtime;
    if (runtime == null) return _demoSessions;
    final now = DateTime.now().millisecondsSinceEpoch;
    return runtime.recentSessions.map((s) {
      final messages = runtime.messagesOf(s.id);
      final last = messages.lastOrNull;
      final visible = last?.visibleTextAt(now) ?? '';
      return _HomeSessionItem(
        id: s.id,
        title: runtime.sessionLibraryTitle(s),
        snippet: last == null
            ? '还没有消息'
            : (visible.isEmpty ? '（无正文）' : _firstLineOf(visible)),
        time: [if (s.isPinned) '已置顶', runtime.sessionLibraryTimeLabel(s)]
            .where((label) => label.isNotEmpty).join(' · '),
        tag: messages.isEmpty ? '空会话' : '进行中',
      );
    }).toList();
  }

  /// 取首行，超长截断。
  String _firstLineOf(String text) {
    final line = text.trim().split('\n').first.trim();
    if (line.length <= 32) return line;
    return '${line.substring(0, 32)}…';
  }

  static const List<String> _filters = <String>[
    '全部',
    '进行中',
    '草稿',
  ];

  /// 演示 Agent：仅在没有 providers 时使用。
  static const List<_HomeAgentSummary> _demoAgents = <_HomeAgentSummary>[
    _HomeAgentSummary(
      id: 'researcher',
      name: '文献与综述助手',
      role: '深度检索 · 结构化摘要',
      status: '在线',
      updatedAt: '10 分钟前',
    ),
    _HomeAgentSummary(
      id: 'architect',
      name: '系统架构审阅者',
      role: '接口校验 · 约束检查',
      status: '待命',
      updatedAt: '2 小时前',
    ),
  ];

  /// 演示会话：仅在没有 runtime 时使用。
  static const List<_HomeSessionItem> _demoSessions = <_HomeSessionItem>[
    _HomeSessionItem(
      id: 's1',
      title: '设计令牌迁移与窄屏适配检查',
      snippet: '已验证 360dp 宽度下顶栏与卡片行内溢出边界。',
      time: '17:10',
      tag: '进行中',
    ),
    _HomeSessionItem(
      id: 's2',
      title: 'Agent 系统提示词与工具权限矩阵',
      snippet: '完成只读检索与写入确认策略拆分。',
      time: '昨天',
      tag: '草稿',
    ),
  ];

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
                padding: EdgeInsets.symmetric(
                  horizontal: sp.pageHorizontal,
                  vertical: sp.md,
                ),
                children: [
                  _buildSearchBar(t),
                  SizedBox(height: sp.sectionGap),
                  _buildSectionHeader(
                    t,
                    title: '常用 Agent',
                    actionLabel: '新建 / 编辑',
                    onAction: widget.onOpenAgentEdit,
                  ),
                  SizedBox(height: sp.sm),
                  ..._agents.map((agent) => Padding(
                        padding: EdgeInsets.only(bottom: sp.sm),
                        child: _buildAgentCard(t, agent),
                      )),
                  SizedBox(height: sp.sectionGap - sp.sm),
                  _buildSectionHeader(t, title: '近期会话'),
                  SizedBox(height: sp.sm),
                  _buildFilterRow(t),
                  SizedBox(height: sp.md),
                  ..._filteredSessions().map((item) => Padding(
                        padding: EdgeInsets.only(bottom: sp.sm),
                        child: _buildSessionCard(t, item),
                      )),
                  SizedBox(height: sp.sectionGap),
                  _buildHomeAppsSection(t),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 首页微应用卡片流区块。
  ///
  /// 编辑态下显示「完成 / 取消」，非编辑态显示「编辑」。
  /// 卡片内容全部来自 [_homeApps]，首次安装为空。
  Widget _buildHomeAppsSection(OxThemeTokens t) {
    final editing = _homeApps.isEditing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionHeader(
          t,
          title: '首页微应用',
          actionLabel: editing ? '完成' : '编辑',
          onAction: () {
            setState(() {
              if (editing) {
                _homeApps.saveEdit();
              } else {
                _homeApps.beginEdit();
              }
            });
          },
        ),
        if (editing)
          Padding(
            padding: EdgeInsets.only(top: t.spacing.xs),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(_homeApps.cancelEdit);
              },
              child: Text(
                '取消编辑',
                style: t.typography.label.copyWith(color: t.colors.danger),
              ),
            ),
          ),
        SizedBox(height: t.spacing.sm),
        OxHomeAppsStream(
          store: _homeApps,
          onChanged: () {
            if (mounted) setState(() {});
          },
        ),
      ],
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '工作台 · 纸墨版',
                  style: ty.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'Token Driven Workspace',
                  style: ty.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: sp.sm),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpenAgentEdit,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.xs + 2),
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: t.radius.chipBorderRadius,
              ),
              child: Text(
                '编辑 Agent',
                style: ty.label.copyWith(color: c.accentOn),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onOpenSearch,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.md),
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: t.radius.controlBorderRadius,
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: [
            Icon(Icons.search, size: 18, color: c.inkMuted),
            SizedBox(width: sp.sm),
            Expanded(
              child: Text(
                '搜索会话、Agent 或命令…',
                style: ty.bodyMuted,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(width: sp.sm),
            Container(
              padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: 2),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: t.radius.chipBorderRadius,
              ),
              child: Text('⌘K', style: ty.label),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    OxThemeTokens t, {
    required String title,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final c = t.colors;
    final ty = t.typography;

    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: ty.sectionTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (actionLabel != null)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onAction,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
              child: Text(
                actionLabel,
                style: ty.label.copyWith(color: c.accent),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAgentCard(OxThemeTokens t, _HomeAgentSummary agent) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: t.radius.cardBorderRadius,
        onTap: widget.onOpenAgentEdit,
        child: Container(
          padding: EdgeInsets.all(sp.cardPadding),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: t.radius.cardBorderRadius,
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      agent.name,
                      style: ty.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: t.radius.chipBorderRadius,
                    ),
                    child: Text(
                      agent.status,
                      style: ty.label.copyWith(color: c.accent),
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.xs),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      agent.role,
                      style: ty.bodyMuted,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  Text(agent.updatedAt, style: ty.topBarSubtitle),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterRow(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Wrap(
      spacing: sp.sm,
      runSpacing: sp.sm,
      children: List<Widget>.generate(_filters.length, (index) {
        final selected = index == _selectedFilterIndex;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _selectedFilterIndex = index),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.xs + 2),
            decoration: BoxDecoration(
              color: selected ? c.inkPrimary : c.surfaceSubtle,
              borderRadius: t.radius.chipBorderRadius,
              border: Border.all(color: selected ? c.inkPrimary : c.border),
            ),
            child: Text(
              _filters[index],
              style: ty.label.copyWith(
                color: selected ? c.surface : c.inkSecondary,
              ),
            ),
          ),
        );
      }),
    );
  }

  List<_HomeSessionItem> _filteredSessions() {
    if (_selectedFilterIndex == 0) return _sessions;
    final target = _filters[_selectedFilterIndex];
    return _sessions.where((s) => s.tag == target).toList();
  }

  Widget _buildSessionCard(OxThemeTokens t, _HomeSessionItem item) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onSelectSession?.call(item.id),
      child: Container(
        padding: EdgeInsets.all(sp.cardPadding),
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.title,
                    style: ty.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(width: sp.sm),
                Text(item.time, style: ty.topBarSubtitle),
              ],
            ),
            SizedBox(height: sp.xs),
            Text(
              item.snippet,
              style: ty.bodyMuted,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeAgentSummary {
  const _HomeAgentSummary({
    required this.id,
    required this.name,
    required this.role,
    required this.status,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String role;
  final String status;
  final String updatedAt;
}

class _HomeSessionItem {
  const _HomeSessionItem({
    required this.id,
    required this.title,
    required this.snippet,
    required this.time,
    required this.tag,
  });

  final String id;
  final String title;
  final String snippet;
  final String time;
  final String tag;
}
