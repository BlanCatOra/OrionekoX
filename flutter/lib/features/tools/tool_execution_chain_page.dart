import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'package:ox_chat/ox_chat.dart';

enum _ToolViewTab { catalog, chain, matrix }

enum _ToolSource { builtin, mcp, skills }

enum _ChainStepStatus { success, pendingDanger, failed, abandoned }

class _ToolCatalogItem {
  _ToolCatalogItem({
    required this.id,
    required this.name,
    required this.source,
    required this.description,
    required this.capabilities,
    this.dangerous = false,
    this.enabled = true,
  });

  final String id;
  final String name;
  final _ToolSource source;
  final String description;
  final List<String> capabilities;
  final bool dangerous;
  bool enabled;
}

class _ChainStep {
  _ChainStep({
    required this.id,
    required this.stepNumber,
    required this.toolName,
    required this.capability,
    required this.args,
    required this.output,
    required this.durationMs,
    required this.status,
    this.failureCategory,
    this.dangerous = false,
  });

  final String id;
  final int stepNumber;
  final String toolName;
  final String capability;
  final String args;
  String output;
  int durationMs;
  _ChainStepStatus status;
  String? failureCategory;
  String retryStrategy = '指数退避 (最多 2 次)';
  final bool dangerous;
}

class ToolExecutionChainPage extends StatefulWidget {
  const ToolExecutionChainPage({super.key, this.providers, this.runtime});

  /// 共享状态；传入后工具目录读真实注册表。
  final OxAppProviders? providers;

  /// 聊天运行时；传入后链路读当前会话的真实工具调用。
  final OxChatRuntimeController? runtime;

  @override
  State<ToolExecutionChainPage> createState() => _ToolExecutionChainPageState();
}

class _ToolExecutionChainPageState extends State<ToolExecutionChainPage> {
  _ToolViewTab _viewTab = _ToolViewTab.catalog;
  _ToolSource _sourceTab = _ToolSource.builtin;
  final Set<String> _expandedSteps = <String>{'st2', 'st3'};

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

  /// 工具目录：有 providers 时来自真实注册表，否则用演示条目。
  List<_ToolCatalogItem> get _catalog {
    final registry = widget.providers?.toolRegistry;
    if (registry == null) return _demoCatalog;
    return registry.tools.map((spec) {
      return _ToolCatalogItem(
        id: spec.name,
        name: spec.name,
        source: _sourceOf(spec.source),
        description: spec.description,
        capabilities: spec.permissions,
        dangerous: spec.policy == OxToolPolicy.deny,
        enabled: spec.enabled,
      );
    }).toList();
  }

  /// 链路步骤：有 runtime 时来自当前会话的真实工具调用。
  List<_ChainStep> get _chainSteps {
    final runtime = widget.runtime;
    if (runtime == null) return _demoChainSteps;
    final steps = <_ChainStep>[];
    var index = 0;
    for (final message in runtime.messages) {
      for (final trace in message.toolChain) {
        index++;
        steps.add(
          _ChainStep(
            id: trace.callId.isEmpty ? 'step-$index' : trace.callId,
            stepNumber: index,
            toolName: trace.toolName,
            capability: trace.argsSummary,
            args: trace.argsSummary,
            output: trace.outputSummary,
            durationMs: trace.durationMs,
            status: trace.success
                ? _ChainStepStatus.success
                : _ChainStepStatus.failed,
            failureCategory: trace.isError ? '执行错误' : null,
          ),
        );
      }
    }
    return steps;
  }

  /// 注册表来源映射到页面来源。
  _ToolSource _sourceOf(OxToolSource source) {
    switch (source) {
      case OxToolSource.builtin:
        return _ToolSource.builtin;
      case OxToolSource.mcp:
        return _ToolSource.mcp;
      case OxToolSource.skill:
        return _ToolSource.skills;
    }
  }

  /// 演示目录：仅在没有 providers 时使用。
  List<_ToolCatalogItem> get _demoCatalog => _demoCatalogData;

  static final List<_ToolCatalogItem> _demoCatalogData = <_ToolCatalogItem>[
    _ToolCatalogItem(
      id: 't1',
      name: 'workspace_reader',
      source: _ToolSource.builtin,
      description: '按行范围只读检索本地工作区源码与配置文件。',
      capabilities: <String>['读文件'],
    ),
    _ToolCatalogItem(
      id: 't2',
      name: 'workspace_writer',
      source: _ToolSource.builtin,
      description: '写入或修补指定工作区文件，触发变更快照。',
      capabilities: <String>['读文件', '写文件'],
      dangerous: true,
    ),
    _ToolCatalogItem(
      id: 't3',
      name: 'shell_runner',
      source: _ToolSource.builtin,
      description: '在沙箱容器内执行终端命令并返回退出码。',
      capabilities: <String>['读文件', '写文件', '执行命令'],
      dangerous: true,
      enabled: false,
    ),
    _ToolCatalogItem(
      id: 't4',
      name: 'fetch-server',
      source: _ToolSource.mcp,
      description: '通过 stdio MCP 协议抓取公开网页正文并转为 Markdown。',
      capabilities: <String>['访问网络'],
    ),
    _ToolCatalogItem(
      id: 't5',
      name: 'sqlite-inspector',
      source: _ToolSource.mcp,
      description: '只读查询本地 SQLite 索引库结构与统计行数。',
      capabilities: <String>['读文件'],
    ),
    _ToolCatalogItem(
      id: 't6',
      name: 'report-writing',
      source: _ToolSource.skills,
      description: '结构化研究报告编排与引用核验技能包。',
      capabilities: <String>['读文件', '写文件'],
    ),
    _ToolCatalogItem(
      id: 't7',
      name: 'device-clipboard',
      source: _ToolSource.skills,
      description: '读取或写入系统剪贴板文本片段。',
      capabilities: <String>['设备权限'],
    ),
  ];

  /// 演示链路：仅在没有 runtime 时使用。
  List<_ChainStep> get _demoChainSteps => _demoChainData;

  static final List<_ChainStep> _demoChainData = <_ChainStep>[
    _ChainStep(
      id: 'st1',
      stepNumber: 1,
      toolName: 'workspace_reader',
      capability: '读文件',
      args: '{"path":"lib/core/design_tokens/ox_tokens.dart","range":"1-140"}',
      output: 'OK: 132 lines read, 0 syntax warnings.',
      durationMs: 36,
      status: _ChainStepStatus.success,
    ),
    _ChainStep(
      id: 'st2',
      stepNumber: 2,
      toolName: 'fetch-server',
      capability: '访问网络',
      args: '{"url":"https://docs.flutter.dev/release/breaking-changes"}',
      output: 'ERROR: 30s timeout waiting for TLS handshake.',
      durationMs: 30012,
      status: _ChainStepStatus.failed,
      failureCategory: '网络超时 (ETIMEDOUT)',
    ),
    _ChainStep(
      id: 'st3',
      stepNumber: 3,
      toolName: 'shell_runner',
      capability: '执行命令',
      args: '{"cmd":"flutter analyze --no-pub"}',
      output: '等待用户二次确认后执行高危命令。',
      durationMs: 0,
      status: _ChainStepStatus.pendingDanger,
      dangerous: true,
    ),
  ];

  final List<String> _agents = <String>['architect', 'researcher', 'life_companion'];
  final List<String> _permColumns = <String>['读', '写', '执行', '网络', '设备'];
  late final Map<String, Map<String, bool>> _matrix =
      <String, Map<String, bool>>{
    'architect': <String, bool>{'读': true, '写': true, '执行': false, '网络': true, '设备': false},
    'researcher': <String, bool>{'读': true, '写': false, '执行': false, '网络': true, '设备': false},
    'life_companion': <String, bool>{'读': true, '写': true, '执行': false, '网络': false, '设备': true},
  };

  OxBadgeTone _capTone(String cap) {
    if (cap == '执行命令' || cap == '执行') return OxBadgeTone.danger;
    if (cap == '写文件' || cap == '写' || cap == '访问网络' || cap == '网络') {
      return OxBadgeTone.warning;
    }
    if (cap == '设备权限' || cap == '设备') return OxBadgeTone.accent;
    return OxBadgeTone.neutral;
  }

  String _sourceLabel(_ToolSource s) {
    switch (s) {
      case _ToolSource.builtin:
        return '内置工具';
      case _ToolSource.mcp:
        return 'MCP';
      case _ToolSource.skills:
        return 'Skills';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '工具与执行链',
      subtitle: '能力声明 · 证据留存 · 权限矩阵',
      children: [
        _buildTopViewTabs(t),
        SizedBox(height: sp.md),
        OxAnimatedTabBody(
          tabKey: _viewTab,
          child: switch (_viewTab) {
            _ToolViewTab.catalog => _buildCatalogTab(t),
            _ToolViewTab.chain => _buildChainTab(t),
            _ToolViewTab.matrix => _buildMatrixTab(t),
          },
        ),
        SizedBox(height: sp.md),
        Text(
          '扩展与服务管理',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: t.colors.contentSecondary,
            letterSpacing: 0.35,
          ),
        ),
        const SizedBox(height: 8),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.hub_outlined,
                  size: 20,
                  color: t.colors.contentSecondary,
                ),
                title: 'MCP 服务管理',
                subtitle: '配置 stdio / SSE 模型上下文服务连接',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => McpServersPage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.extension_outlined,
                  size: 20,
                  color: t.colors.contentSecondary,
                ),
                title: 'Skills 技能包',
                subtitle: '管理已安装的工作流技能与触发说明',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        SkillsManagePage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.checklist_rounded,
                  size: 20,
                  color: t.colors.contentSecondary,
                ),
                title: '已注册工具总览',
                subtitle: '查看全部工具权限声明与审批状态',
                showChevron: true,
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ToolsPage(providers: widget.providers),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopViewTabs(OxThemeTokens t) {
    return OxSegmentedControl<_ToolViewTab>(
      items: const <OxSegmentItem<_ToolViewTab>>[
        OxSegmentItem(value: _ToolViewTab.catalog, label: '工具目录'),
        OxSegmentItem(value: _ToolViewTab.chain, label: '执行链时间轴'),
        OxSegmentItem(value: _ToolViewTab.matrix, label: '权限矩阵'),
      ],
      selectedValue: _viewTab,
      onChanged: (next) => setState(() => _viewTab = next),
    );
  }

  Widget _buildCatalogTab(OxThemeTokens t) {
    final sp = t.spacing;
    final items = _catalog.where((e) => e.source == _sourceTab).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 二级分类降级为紧凑筛选胶囊，与顶部一级分段栏形成清晰主次层级
        OxChoiceChipGroup<_ToolSource>(
          scrollable: true,
          compact: true,
          fadeRightEdge: false,
          items: _ToolSource.values
              .map((s) => OxSegmentItem<_ToolSource>(value: s, label: _sourceLabel(s)))
              .toList(),
          selectedValue: _sourceTab,
          onChanged: (next) => setState(() => _sourceTab = next),
        ),
        SizedBox(height: sp.sm + 2),
        if (items.isEmpty)
          OxCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: t.colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.handyman_outlined,
                        size: 20,
                        color: t.colors.contentPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${_sourceLabel(_sourceTab)}分类暂无已注册工具',
                            style:
                                t.typography.cardTitle.copyWith(fontSize: 15.0),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '连接 MCP 服务或安装 Skills 技能包后即可扩展执行能力。',
                            style: t.typography.bodyMuted.copyWith(
                              fontSize: 13.0,
                              height: 1.48,
                              color: t.colors.contentSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OxButton(
                  label: '连接 MCP 服务',
                  icon: Icons.hub_outlined,
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          McpServersPage(providers: widget.providers),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ...items.map((tool) {
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              highlighted: tool.dangerous && tool.enabled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tool.name,
                          style: t.typography.cardTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (tool.dangerous) ...[
                        const OxBadge(label: '高危', tone: OxBadgeTone.danger),
                        SizedBox(width: sp.xs),
                      ],
                      OxSwitch(
                        value: tool.enabled,
                        semanticLabel: tool.name,
                        onChanged: (v) async {
                          if (v && tool.dangerous) {
                            final ok = await OxDialog.confirm(
                              context,
                              title: '启用高危工具：${tool.name}',
                              message:
                                  '该工具具备「${tool.capabilities.join(' / ')}」能力，请确认仅在受信任任务中调用。',
                              confirmLabel: '确认启用',
                              destructive: true,
                            );
                            if (!ok) return;
                          }
                          if (!mounted) return;
                          final providers = widget.providers;
                          if (providers != null) {
                            providers.toolRegistry.setEnabled(tool.name, v);
                            providers.persistNow();
                            setState(() {});
                          } else {
                            setState(() => tool.enabled = v);
                          }
                        },
                      ),
                    ],
                  ),
                  Text(tool.description, style: t.typography.bodyMuted),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.xs + 2,
                    runSpacing: sp.xs,
                    children: tool.capabilities
                        .map((cap) => OxBadge(label: cap, tone: _capTone(cap)))
                        .toList(),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildChainTab(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final steps = _chainSteps;
    if (steps.isEmpty) {
      return OxCard(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: c.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.timeline_rounded,
                size: 20,
                color: c.contentSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('本会话暂无工具调用记录', style: t.typography.cardTitle),
                  SizedBox(height: sp.xxs),
                  Text(
                    '当 Agent 调用文件读写、检索或 MCP 工具时，将按时间轴完整记录参数、耗时与输出。',
                    style: t.typography.bodyMuted,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OxToolTimeline(
          steps: steps
              .map(
                (s) => OxToolTimelineStep(
                  id: s.id,
                  toolName: s.toolName,
                  status: switch (s.status) {
                    _ChainStepStatus.success => OxToolTimelineStatus.success,
                    _ChainStepStatus.failed => OxToolTimelineStatus.failed,
                    _ChainStepStatus.pendingDanger =>
                      OxToolTimelineStatus.pending,
                    _ChainStepStatus.abandoned => OxToolTimelineStatus.failed,
                  },
                  summary: s.capability,
                  detail: s.output,
                  durationMs: s.durationMs,
                ),
              )
              .toList(),
          surfaceColor: c.surface,
          borderColor: c.borderDefault,
          textColor: c.contentPrimary,
          mutedColor: c.contentSecondary,
          accentColor: c.brandPrimary,
          successColor: c.statusSuccess,
          errorColor: c.statusError,
          warningColor: c.statusWarning,
          titleStyle: t.typography.label,
          monoStyle: t.typography.mono,
        ),
        SizedBox(height: sp.md),
        ...steps.map((step) {
        final expanded = _expandedSteps.contains(step.id);
        final statusBadge = switch (step.status) {
          _ChainStepStatus.success =>
            OxBadge(label: '成功 · ${step.durationMs}ms', tone: OxBadgeTone.success),
          _ChainStepStatus.pendingDanger =>
            const OxBadge(label: '高危待确认', tone: OxBadgeTone.danger),
          _ChainStepStatus.failed =>
            const OxBadge(label: '执行失败', tone: OxBadgeTone.danger),
          _ChainStepStatus.abandoned =>
            const OxBadge(label: '已放弃', tone: OxBadgeTone.neutral),
        };

        return Padding(
          padding: EdgeInsets.only(bottom: sp.sm),
          child: OxCard(
            highlighted: step.status == _ChainStepStatus.pendingDanger ||
                step.status == _ChainStepStatus.failed,
            onTap: () => setState(() {
              expanded
                  ? _expandedSteps.remove(step.id)
                  : _expandedSteps.add(step.id);
            }),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Step ${step.stepNumber} · ${step.toolName}',
                        style: t.typography.cardTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    statusBadge,
                  ],
                ),
                SizedBox(height: sp.xs),
                Wrap(
                  spacing: sp.xs + 2,
                  children: [
                    OxBadge(
                      label: step.capability,
                      tone: _capTone(step.capability),
                    ),
                    if (step.dangerous)
                      const OxBadge(label: '需二次确认', tone: OxBadgeTone.danger),
                  ],
                ),
                OxCollapsible(
                  expanded: expanded,
                  child: Padding(
                    padding: EdgeInsets.only(top: sp.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('参数：${step.args}', style: t.typography.mono),
                        SizedBox(height: sp.xs),
                        Text('输出：${step.output}', style: t.typography.mono),
                        if (step.status == _ChainStepStatus.failed) ...[
                          SizedBox(height: sp.sm),
                          Text(
                            '失败分类：${step.failureCategory} · 策略：${step.retryStrategy}',
                            style: t.typography.label.copyWith(
                              color: t.colors.danger,
                            ),
                          ),
                          SizedBox(height: sp.sm),
                          Wrap(
                            spacing: sp.sm,
                            children: [
                              OxButton(
                                label: '立即重试',
                                onPressed: () => setState(() {
                                  step.status = _ChainStepStatus.success;
                                  step.durationMs = 210;
                                  step.output = 'OK: 重试成功，已获取 4.2 KB 摘要。';
                                }),
                              ),
                              OxButton(
                                label: '放弃此步',
                                tone: OxButtonTone.secondary,
                                onPressed: () => setState(() {
                                  step.status = _ChainStepStatus.abandoned;
                                }),
                              ),
                            ],
                          ),
                        ],
                        if (step.status == _ChainStepStatus.pendingDanger) ...[
                          SizedBox(height: sp.sm),
                          OxButton(
                            label: '二次确认并执行',
                            tone: OxButtonTone.danger,
                            onPressed: () async {
                              final ok = await OxDialog.confirm(
                                context,
                                title: '高危命令二次确认',
                                message: '即将执行：${step.args}',
                                confirmLabel: '确认执行',
                                destructive: true,
                              );
                              if (!ok) return;
                              // 对话框关闭期间页面可能已被销毁，setState 前必须确认。
                              if (!mounted) return;
                              setState(() {
                                step.status = _ChainStepStatus.success;
                                step.durationMs = 418;
                                step.output = 'OK: No issues found!';
                              });
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
      ],
    );
  }

  Widget _buildMatrixTab(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Agent × 权限矩阵（点击切换）', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const FixedColumnWidth(58),
              columnWidths: const <int, TableColumnWidth>{
                0: FixedColumnWidth(116),
              },
              border: TableBorder.all(color: c.border),
              children: <TableRow>[
                TableRow(
                  decoration: BoxDecoration(color: c.surfaceSubtle),
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.all(sp.sm),
                      child: Text('Agent', style: t.typography.label),
                    ),
                    ..._permColumns.map(
                      (col) => Padding(
                        padding: EdgeInsets.all(sp.sm),
                        child: Text(
                          col,
                          style: t.typography.label,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
                ..._agents.map((agent) {
                  final rowMap = _matrix[agent]!;
                  return TableRow(
                    children: <Widget>[
                      Padding(
                        padding: EdgeInsets.all(sp.sm),
                        child: Text(
                          agent,
                          style: t.typography.mono,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ..._permColumns.map((col) {
                        final allowed = rowMap[col] ?? false;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () async {
                            if (!allowed && col == '执行') {
                              final ok = await OxDialog.confirm(
                                context,
                                title: '授予命令执行权限',
                                message: '确认允许 $agent 执行终端命令？',
                                destructive: true,
                              );
                              if (!ok) return;
                            }
                            // 对话框关闭期间页面可能已被销毁，setState 前必须确认。
                            if (!mounted) return;
                            setState(() => rowMap[col] = !allowed);
                          },
                          child: Container(
                            alignment: Alignment.center,
                            padding: EdgeInsets.all(sp.sm),
                            color: allowed ? c.accentSoft : null,
                            child: Text(
                              allowed ? '✓' : '—',
                              style: t.typography.label.copyWith(
                                color: allowed ? c.accent : c.inkMuted,
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
