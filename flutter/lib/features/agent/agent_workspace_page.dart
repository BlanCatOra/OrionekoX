import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_file_templates.dart';
import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _AgentTab { list, personaAndDocs, quiz, stats }

class _AgentProfile {
  _AgentProfile({
    required this.id,
    required this.name,
    required this.avatarCode,
    required this.model,
    required this.status,
    required this.roleDesc,
    required this.docs,
    required this.tools,
    required this.dialogCount,
    required this.tokenCountK,
    required this.toolCallCount,
  });

  final String id;
  String name;
  String avatarCode;
  String model;
  String status;
  String roleDesc;
  final Map<String, String> docs;
  final List<String> tools;
  final int dialogCount;
  final int tokenCountK;
  final int toolCallCount;
}

class AgentWorkspacePage extends StatefulWidget {
  const AgentWorkspacePage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<AgentWorkspacePage> createState() => _AgentWorkspacePageState();
}

class _AgentWorkspacePageState extends State<AgentWorkspacePage> {
  _AgentTab _tab = _AgentTab.list;
  bool _gridCards = true;
  int _selectedIndex = 0;
  final Set<String> _expandedTrayIds = <String>{};
  bool _structuredMode = true;
  String _activeDocKey = 'agents.md';

  final TextEditingController _structRoleCtrl =
      TextEditingController(text: '严谨的 Flutter 架构与前端协作者');
  final TextEditingController _structRuleCtrl =
      TextEditingController(text: '禁止使用 flutter/material.dart；360dp 下绝不溢出。');
  final TextEditingController _structToneCtrl =
      TextEditingController(text: '直接、克制、零废话。');

  final Map<int, String> _quizAnswers = <int, String>{};

  static const Map<String, String> _docExplanations = <String, String>{
    'agents.md': '定义 Agent 的核心职责、可用工具契约与协作边界。',
    'memory.md': '仅归属当前 Agent 的私有长期记忆事实源，与其他 Agent 严格隔离。',
    'core.md': '由 L3 条目派生的常驻精华，程序维护，不预置模板。',
    'waifu.md': '可选的情感陪伴与互动语气设定文件，不影响工程工具链。',
  };

  static const List<Map<String, Object>> _quizQuestions = <Map<String, Object>>[
    <String, Object>{'q': '1. 回复长度偏好', 'opts': <String>['精炼要点', '详细展开']},
    <String, Object>{'q': '2. 遇到信息缺口时', 'opts': <String>['先追问确认', '先给方案再标假设']},
    <String, Object>{'q': '3. 语气温度', 'opts': <String>['冷静专业', '温和同伴']},
    <String, Object>{'q': '4. 代码交付习惯', 'opts': <String>['完整可编译文件', '关键 diff 片段']},
    <String, Object>{'q': '5. 纠错反馈方式', 'opts': <String>['直接指出错误', '委婉建议']},
    <String, Object>{'q': '6. 记忆写入策略', 'opts': <String>['高置信自动记', '每次询问确认']},
    <String, Object>{'q': '7. 工具调用倾向', 'opts': <String>['先检索再回答', '仅明确要求时调用']},
    <String, Object>{'q': '8. 思考过程展示', 'opts': <String>['默认折叠', '默认展开']},
    <String, Object>{'q': '9. 风险操作态度', 'opts': <String>['严格二次确认', '低风险自动放行']},
    <String, Object>{'q': '10. 引用标注风格', 'opts': <String>['每条附来源', '仅总结附出处']},
    <String, Object>{'q': '11. 创意发散度', 'opts': <String>['保守求稳', '适度发散']},
    <String, Object>{'q': '12. 夜间静默偏好', 'opts': <String>['减少主动打扰', '保持实时通知']},
  ];

  final List<_AgentProfile> _agents = <_AgentProfile>[
    _AgentProfile(
      id: 'ox',
      name: 'Ox 助手',
      avatarCode: 'OX',
      model: 'gpt-6.2-sol',
      status: '在线',
      roleDesc: '本地优先主助手 · 通用对话与任务拆解',
      docs: <String, String>{
        'agents.md': '# Ox 助手\n\n你是 OrionekoX 本地优先的智能助手，回答清晰、诚实、直接。',
        'memory.md': '# memory.md\n- 记录当前用户的长期偏好与上下文要点。',
        'core.md': '',
        'waifu.md': '# waifu.md\n- 自然平和、支持型协作者。',
      },
      tools: <String>['workspace_reader'],
      dialogCount: 12,
      tokenCountK: 64,
      toolCallCount: 28,
    ),
    _AgentProfile(
      id: 'architect',
      name: '架构审阅者',
      avatarCode: 'AR',
      model: 'gemini-4-neon',
      status: '在线',
      roleDesc: '令牌系统 · 静态分析 · 接口校验',
      docs: <String, String>{
        'agents.md': '# agents.md\n- 职责：代码结构与接口约束审阅\n- 工具：workspace_reader, flutter_analyze',
        'memory.md': '# memory.md\n- 本 Agent 仅记录工程架构与编译规范。',
        'core.md': '',
        'waifu.md': '# waifu.md\n- 未启用陪伴模式，保持技术协作语气。',
      },
      tools: <String>['workspace_reader', 'flutter_analyze'],
      dialogCount: 42,
      tokenCountK: 246,
      toolCallCount: 129,
    ),
    _AgentProfile(
      id: 'researcher',
      name: '文献综述助手',
      avatarCode: 'RS',
      model: 'claude-sonnet-5-5',
      status: '待命',
      roleDesc: '一手来源核验 · 结构化摘要',
      docs: <String, String>{
        'agents.md': '# agents.md\n- 职责：深度检索与对比分析',
        'memory.md': '# memory.md\n- 私有文献索引与引用偏好。',
        'core.md': '',
        'waifu.md': '# waifu.md\n- 平和、克制、条理清晰。',
      },
      tools: <String>['fetch-server', 'report-writing'],
      dialogCount: 19,
      tokenCountK: 118,
      toolCallCount: 64,
    ),
  ];

  @override
  void initState() {
    super.initState();
    final store = widget.providers;
    if (store != null) {
      // 有真实状态时清空演示项：页面只显示实际 Agent，避免演示数据
      // 与真实 Agent 混在一起。
      _agents.clear();
      for (final saved in store.agents) {
        final idx = _agents.indexWhere((a) => a.id == saved.id);
        if (idx >= 0) {
          _agents[idx].name = saved.name;
          if (saved.model.isNotEmpty) _agents[idx].model = saved.model;
          if (saved.systemPrompt.isNotEmpty) {
            _agents[idx].docs['agents.md'] = saved.systemPrompt;
          }
          // memory.md 与 core.md 由程序维护，不在此处填占位。
          _agents[idx].docs.putIfAbsent('memory.md', () => '');
          _agents[idx].docs.putIfAbsent('core.md', () => '');
          _agents[idx].docs.putIfAbsent('waifu.md', waifuMdTemplate);
        } else {
          _agents.add(
            _AgentProfile(
              id: saved.id,
              name: saved.name,
              avatarCode: saved.id == 'ox' || saved.name.startsWith('Ox')
                  ? 'Ox'
                  : (saved.name.isNotEmpty
                      ? saved.name.substring(0, 1).toUpperCase()
                      : 'AG'),
              model: saved.model.isEmpty ? 'gpt-6.2-sol' : saved.model,
              status: '在线',
              roleDesc: saved.systemPrompt.isEmpty ? '自定义 Agent' : saved.systemPrompt,
              docs: <String, String>{
                // AGENTS.md 是系统提示词的人类可读镜像。
                'agents.md': saved.systemPrompt.isEmpty
                    ? agentsMdTemplate(saved.name)
                    : saved.systemPrompt,
                // memory.md 与 core.md 由程序维护，不预置模板；
                // 空串表示「尚无内容」，界面据此显示未生成。
                'memory.md': '',
                'core.md': '',
                // waifu.md 是用户可编辑的空骨架。
                'waifu.md': waifuMdTemplate(),
              },
              tools: const <String>['workspace_reader'],
              dialogCount: 0,
              tokenCountK: 0,
              toolCallCount: 0,
            ),
          );
        }
      }
      final activeIdx = _agents.indexWhere((a) => a.id == store.currentAgentId);
      if (activeIdx >= 0) {
        _selectedIndex = activeIdx;
      }
    }
  }

  /// 当前选中的 Agent；列表为空时返回占位对象，避免越界。
  _AgentProfile get _current {
    if (_agents.isEmpty) {
      return _AgentProfile(
        id: '',
        name: '尚无 Agent',
        avatarCode: 'AG',
        model: '',
        status: '未配置',
        roleDesc: '先在设置里创建一个 Agent。',
        docs: const <String, String>{},
        tools: const <String>[],
        dialogCount: 0,
        tokenCountK: 0,
        toolCallCount: 0,
      );
    }
    final idx = _selectedIndex.clamp(0, _agents.length - 1);
    return _agents[idx];
  }

  void _selectAgentAt(int index) {
    if (index < 0 || index >= _agents.length) return;
    setState(() => _selectedIndex = index);
    final ag = _agents[index];
    widget.providers?.upsertAgent(
      OxAgentSummary(
        id: ag.id,
        name: ag.name,
        model: ag.model,
        systemPrompt: ag.docs['agents.md'] ?? ag.roleDesc,
        pinned: ag.id == 'ox',
        builtIn: ag.id == 'ox' || ag.id == 'architect' || ag.id == 'researcher',
      ),
    );
    widget.providers?.setAgent(ag.id);
  }

  @override
  void dispose() {
    _structRoleCtrl.dispose();
    _structRuleCtrl.dispose();
    _structToneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: 'Agent 工作区',
      subtitle: '${_current.name} · ${_current.model} · 独立记忆',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxButton(
            label: '编辑',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: _current.id.isEmpty ? null : _openEditPage,
          ),
          SizedBox(width: sp.xs),
          OxButton(
            label: '新建',
            icon: Icons.add_rounded,
            tone: OxButtonTone.tintedCapsule,
            size: OxButtonSize.compact,
            onPressed: _openCreateWizard,
          ),
        ],
      ),
      children: [
        _buildTopTabs(t),
        SizedBox(height: sp.md),
        OxAnimatedTabBody(
          tabKey: _tab,
          child: switch (_tab) {
            _AgentTab.list => _buildListTab(t),
            _AgentTab.personaAndDocs => _buildPersonaDocsTab(t),
            _AgentTab.quiz => _buildQuizTab(t),
            _AgentTab.stats => _buildStatsTab(t),
          },
        ),
      ],
    );
  }

  Widget _buildTopTabs(OxThemeTokens t) {
    return OxSegmentedControl<_AgentTab>(
      items: const <OxSegmentItem<_AgentTab>>[
        OxSegmentItem(value: _AgentTab.list, label: '列表'),
        OxSegmentItem(value: _AgentTab.personaAndDocs, label: '人设设定'),
        OxSegmentItem(value: _AgentTab.quiz, label: '性格问卷'),
        OxSegmentItem(value: _AgentTab.stats, label: '使用统计'),
      ],
      selectedValue: _tab,
      onChanged: (tab) => setState(() => _tab = tab),
    );
  }

  Widget _buildListTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '全部 Agent (${_agents.length})',
                style: t.typography.label.copyWith(
                  fontSize: 13.0,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.35,
                  color: t.colors.contentSecondary,
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _gridCards = !_gridCards),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      _gridCards
                          ? Icons.table_rows_outlined
                          : Icons.view_agenda_outlined,
                      size: 16,
                      color: t.colors.contentSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _gridCards ? '紧凑视图' : '展开卡片',
                      style: t.typography.label.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: t.colors.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        ...List<Widget>.generate(_agents.length, (i) {
          final a = _agents[i];
          final active = i == _selectedIndex;
          if (!_gridCards) {
            return Padding(
              padding: EdgeInsets.only(bottom: sp.xs),
              child: OxCard(
                padding: EdgeInsets.zero,
                highlighted: active,
                child: OxListTile(
                  leading: _buildAvatar(t, a.avatarCode, index: i),
                  title: a.name,
                  subtitle: '${a.model} · ${a.status}',
                  trailing: OxBadge(
                    label: active ? '当前' : '切换',
                    tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
                  ),
                  onTap: () => _selectAgentAt(i),
                ),
              ),
            );
          }

          final trayExpanded = _expandedTrayIds.contains(a.id);
          final isLight = t.brightness == Brightness.light;
          final shellBg = active
              ? (isLight ? t.colors.surfaceTinted : t.colors.surfaceElevated)
              : t.colors.surface;
          final shellBorder = active
              ? t.colors.brandPrimary.withValues(alpha: isLight ? 0.26 : 0.42)
              : t.colors.borderDefault;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.md),
            child: OxExpandableTrayCard(
              unifiedShell: true,
              headerColor: shellBg,
              boxShadow: t.resolvedCardShadows,
              expanded: trayExpanded,
              trayLabel: trayExpanded ? '收起工具与用量明细' : '展开工具与用量明细',
              trayLabelAlignment: MainAxisAlignment.start,
              dividerColor: t.colors.borderSubtle,
              trayLabelStyle: t.typography.label.copyWith(
                fontSize: 12.0,
                fontWeight: FontWeight.w500,
                color: t.colors.contentSecondary,
              ),
              trailingIcon: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: t.colors.contentSecondary,
              ),
              trayColor: shellBg,
              borderColor: shellBorder,
              borderRadius: t.radius.cardBorderRadius,
              onToggle: () => setState(() {
                trayExpanded
                    ? _expandedTrayIds.remove(a.id)
                    : _expandedTrayIds.add(a.id);
              }),
              headerCard: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _selectAgentAt(i),
                child: Padding(
                  padding: EdgeInsets.all(sp.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _buildAvatar(t, a.avatarCode, index: i),
                          SizedBox(width: sp.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.name, style: t.typography.cardTitle),
                                Text(
                                  a.model,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.mono.copyWith(
                                    fontSize: 12.0,
                                    color: t.colors.contentSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OxBadge(
                            label: active ? '使用中' : a.status,
                            tone: active ? OxBadgeTone.accent : OxBadgeTone.success,
                          ),
                        ],
                      ),
                      SizedBox(height: sp.sm),
                      Padding(
                        padding: const EdgeInsets.only(left: 48),
                        child: Text(
                          a.roleDesc.replaceAll('诚实、直接', '诚实直接'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.bodyMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              trayBody: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      OxBadge(label: '对话 ${a.dialogCount} 次'),
                      OxBadge(label: '上下文 ${a.tokenCountK}K'),
                      OxBadge(label: '工具调用 ${a.toolCallCount}'),
                    ],
                  ),
                  if (a.tools.isNotEmpty) ...<Widget>[
                    SizedBox(height: sp.xs),
                    Text(
                      '已授权工具：${a.tools.join(' · ')}',
                      style: t.typography.mono.copyWith(
                        fontSize: 11.5,
                        color: t.colors.contentSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.shield_outlined,
                size: 14,
                color: t.colors.contentSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '共 ${_agents.length} 个 Agent · 对话历史、设定文件与记忆存储完全隔离',
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: 12.0,
                    color: t.colors.contentSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAvatar(OxThemeTokens t, String code, {int index = 0}) {
    final isDark = t.brightness == Brightness.dark;
    final palette = <Color>[
      t.colors.brandPrimary,
      t.colors.statusInfo,
      t.colors.statusSuccess,
      t.colors.statusWarning,
    ];
    final tint = palette[index % palette.length];
    final fg = isDark
        ? Color.lerp(tint, const Color(0xFFFFFFFF), 0.30)!
        : Color.lerp(tint, const Color(0xFF000000), 0.22)!;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: isDark ? 0.20 : 0.12),
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(
          color: tint.withValues(alpha: isDark ? 0.50 : 0.36),
          width: 0.9,
        ),
      ),
      child: Text(
        code,
        style: t.typography.body.copyWith(
          fontSize: code.length > 1 ? 13.0 : 14.5,
          fontWeight: FontWeight.w700,
          height: 1.0,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildPersonaDocsTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('人设编辑模式', style: t.typography.sectionTitle),
            ),
            OxButton(
              label: _structuredMode ? '切为自由文本' : '切为结构化区块',
              tone: OxButtonTone.secondary,
              onPressed: () => setState(() => _structuredMode = !_structuredMode),
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        if (_structuredMode)
          OxCard(
            child: Column(
              children: [
                OxTextField(label: '身份定位', controller: _structRoleCtrl, maxLines: 2),
                SizedBox(height: sp.sm),
                OxTextField(label: '行为约束', controller: _structRuleCtrl, maxLines: 2),
                SizedBox(height: sp.sm),
                OxTextField(label: '表达风格', controller: _structToneCtrl, maxLines: 2),
              ],
            ),
          )
        else
          OxCard(
            child: OxTextField(
              label: '自由文本 System Prompt',
              initialValue:
                  '${_structRoleCtrl.text}\n\n${_structRuleCtrl.text}\n\n${_structToneCtrl.text}',
              maxLines: 6,
              mono: true,
            ),
          ),
        SizedBox(height: sp.md),
        Text('四个设定文件（按 Agent 隔离）', style: t.typography.sectionTitle),
        SizedBox(height: sp.sm),
        OxChoiceChipGroup<String>(
          items: _current.docs.keys
              .map((key) => OxSegmentItem<String>(value: key, label: key))
              .toList(),
          selectedValue: _activeDocKey,
          onChanged: (key) => setState(() => _activeDocKey = key),
        ),
        SizedBox(height: sp.sm),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _docExplanations[_activeDocKey] ?? '',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                key: ValueKey<String>('${_current.id}_$_activeDocKey'),
                label: '${_current.id} / $_activeDocKey',
                initialValue: _current.docs[_activeDocKey],
                maxLines: 5,
                mono: true,
                onChanged: (v) {
                  _current.docs[_activeDocKey] = v;
                  if (_activeDocKey == 'agents.md') {
                    widget.providers?.upsertAgent(
                      OxAgentSummary(
                        id: _current.id,
                        name: _current.name,
                        model: _current.model,
                        systemPrompt: v,
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuizTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '性格问卷（已答 ${_quizAnswers.length}/${_quizQuestions.length} 题）',
          style: t.typography.sectionTitle,
        ),
        SizedBox(height: sp.sm),
        ...List<Widget>.generate(_quizQuestions.length, (i) {
          final q = _quizQuestions[i];
          final opts = q['opts']! as List<String>;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(q['q']! as String, style: t.typography.cardTitle),
                  SizedBox(height: sp.xs),
                  Wrap(
                    spacing: sp.sm,
                    runSpacing: sp.xs,
                    children: opts.map((opt) {
                      return OxButton(
                        label: opt,
                        tone: _quizAnswers[i] == opt
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => setState(() => _quizAnswers[i] = opt),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          );
        }),
        OxButton(
          label: '根据问卷生成并写入人设',
          expanded: true,
          onPressed: () {
            final summary = _quizAnswers.values.isEmpty
                ? '默认均衡风格'
                : _quizAnswers.values.join(' · ');
            setState(() {
              _structToneCtrl.text = summary;
              _tab = _AgentTab.personaAndDocs;
            });
          },
        ),
      ],
    );
  }

  Widget _buildStatsTab(OxThemeTokens t) {
    final sp = t.spacing;
    const hourlyBars = <int>[12, 18, 9, 26, 44, 68, 82, 54];
    const hourLabels = <String>['09', '11', '13', '15', '17', '19', '21', '23'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('总对话数', style: t.typography.label),
                    Text('${_current.dialogCount}', style: t.typography.display),
                  ],
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Token 消耗', style: t.typography.label),
                    Text('${_current.tokenCountK}k', style: t.typography.display),
                  ],
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('工具调用', style: t.typography.label),
                    Text('${_current.toolCallCount}', style: t.typography.display),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('近期活跃时段分布', style: t.typography.sectionTitle),
              SizedBox(height: sp.md),
              SizedBox(
                height: 96,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List<Widget>.generate(hourlyBars.length, (i) {
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              height: hourlyBars[i].toDouble() * 0.85,
                              decoration: BoxDecoration(
                                color: hourlyBars[i] > 60
                                    ? t.colors.accent
                                    : t.colors.accentSoft,
                                borderRadius: t.radius.chipBorderRadius,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(hourLabels[i], style: t.typography.topBarSubtitle),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 打开 Agent 编辑页，保存后写回全局状态。
  void _openEditPage() {
    final current = _current;
    if (current.id.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PaperInkAgentEditPage(
          initialName: current.name,
          initialRole: current.roleDesc,
          initialPrompt: current.docs['agents.md'] ?? '',
          onSave: (draft) {
            final name = draft['name']?.toString() ?? current.name;
            final prompt = draft['prompt']?.toString() ?? '';
            widget.providers?.upsertAgent(
              OxAgentSummary(
                id: current.id,
                name: name,
                systemPrompt: prompt,
                model: current.model,
              ),
            );
            widget.providers?.persistNow();
            // 同步本地展示对象。
            setState(() {
              current.name = name;
              if (prompt.isNotEmpty) current.docs['agents.md'] = prompt;
            });
            Navigator.of(context).maybePop();
          },
          onCancel: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }

  Future<void> _openCreateWizard() async {
    int step = 0;
    String avatarCode = 'NX';
    String model = 'gemini-4-neon';
    bool allowReader = true;

    await OxSheet.show<void>(
      context,
      title: '创建 Agent 向导',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: '新协作者'),
          TextEditingController(text: '简洁、诚实、优先核验上下文。'),
        ],
        builder: (_, ctrls) {
          final nameCtrl = ctrls[0];
          final promptCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
          final t = OxThemeScope.of(ctx);
          final sp = t.spacing;
          const stepTitles = <String>[
            '1/6 头像与裁剪',
            '2/6 命名',
            '3/6 选择模型',
            '4/6 初始人设',
            '5/6 工具授权',
            '6/6 确认完成',
          ];

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxBadge(label: stepTitles[step], tone: OxBadgeTone.accent),
              SizedBox(height: sp.md),
              if (step == 0)
                OxChoiceChipGroup<String>(
                  items: <String>['NX', 'AI', 'OX', 'DEV']
                      .map((code) =>
                          OxSegmentItem<String>(value: code, label: '裁切头像: $code'))
                      .toList(),
                  selectedValue: avatarCode,
                  onChanged: (code) => setSheetState(() => avatarCode = code),
                )
              else if (step == 1)
                OxTextField(label: 'Agent 名称', controller: nameCtrl)
              else if (step == 2)
                OxSegmentedControl<String>(
                  items: <String>['gemini-4-neon', 'claude-sonnet-5-5']
                      .map((m) => OxSegmentItem<String>(value: m, label: m))
                      .toList(),
                  selectedValue: model,
                  onChanged: (m) => setSheetState(() => model = m),
                )
              else if (step == 3)
                OxTextField(label: '初始系统指令', controller: promptCtrl, maxLines: 3)
              else if (step == 4)
                OxListTile(
                  title: 'workspace_reader (读文件)',
                  showDivider: false,
                  trailing: OxSwitch(
                    value: allowReader,
                    semanticLabel: 'workspace_reader',
                    onChanged: (v) => setSheetState(() => allowReader = v),
                  ),
                )
              else
                Text(
                  '即将创建：${nameCtrl.text} ($model)',
                  style: t.typography.body,
                ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  if (step > 0)
                    OxButton(
                      label: '上一步',
                      tone: OxButtonTone.secondary,
                      onPressed: () => setSheetState(() => step -= 1),
                    ),
                  const Spacer(),
                  OxButton(
                    label: step == 5 ? '完成创建' : '下一步',
                    onPressed: () {
                      if (step < 5) {
                        setSheetState(() => step += 1);
                      } else {
                        final newId = 'ag_${DateTime.now().millisecondsSinceEpoch}';
                        final newName = nameCtrl.text.trim().isEmpty
                            ? '新协作者'
                            : nameCtrl.text.trim();
                        final newPrompt = promptCtrl.text.trim();
                        setState(() {
                          _agents.add(
                            _AgentProfile(
                              id: newId,
                              name: newName,
                              avatarCode: avatarCode,
                              model: model,
                              status: '在线',
                              roleDesc: newPrompt,
                              docs: <String, String>{
                                'agents.md': newPrompt,
                                'memory.md': '# 私有记忆',
                                'core.md': '',
                                'waifu.md': '# 互动风格',
                              },
                              tools: allowReader
                                  ? <String>['workspace_reader']
                                  : <String>[],
                              dialogCount: 0,
                              tokenCountK: 0,
                              toolCallCount: 0,
                            ),
                          );
                          _selectedIndex = _agents.length - 1;
                        });
                        widget.providers?.upsertAgent(
                          OxAgentSummary(
                            id: newId,
                            name: newName,
                            model: model,
                            systemPrompt: newPrompt,
                          ),
                        );
                        widget.providers?.setAgent(newId);
                        Navigator.of(ctx).pop();
                      }
                    },
                  ),
                ],
              ),
            ],
          );
            },
          );
        },
      ),
    );
  }
}
