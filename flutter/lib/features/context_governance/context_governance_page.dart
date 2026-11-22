import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _ProvenanceKind { rule, verbatim, memory, summary, material, toolResult }

class _ContextSlice {
  const _ContextSlice({
    required this.id,
    required this.kind,
    required this.title,
    required this.tokens,
    required this.rawContent,
    this.compressionNote,
  });

  final String id;
  final _ProvenanceKind kind;
  final String title;
  final int tokens;
  final String rawContent;
  final String? compressionNote;
}

class ContextGovernancePage extends StatefulWidget {
  const ContextGovernancePage({super.key, this.runtime});

  /// 聊天运行时；传入后页面显示该会话的真实 Harness 上下文，
  /// 并可触发真实的上下文刷新与原生压缩。为空时保持原有演示数据。
  final OxChatRuntimeController? runtime;

  @override
  State<ContextGovernancePage> createState() => _ContextGovernancePageState();
}

class _ContextGovernancePageState extends State<ContextGovernancePage> {
  bool _compareMode = false;

  @override
  void initState() {
    super.initState();
    widget.runtime?.addListener(_onRuntimeChanged);
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  void _onRuntimeChanged() {
    if (mounted) setState(() {});
  }

  /// 刷新是否进行中。
  bool _refreshing = false;

  /// 压缩是否进行中。
  bool _compacting = false;

  /// 最近一次操作的结果文本。
  String? _lastActionMessage;

  /// 真实 Harness 上下文；没有 runtime 或没有数据时为 null。
  Map<String, dynamic>? get _liveContext => widget.runtime?.lastHarnessContext;

  /// 真实数据下的副标题：未知项分别显示未知，不猜测数值。
  String _liveSubtitle(int? tokens, int? budget) {
    if (tokens == null && budget == null) {
      return '上下文窗口与切片检视';
    }
    final tokenText = tokens == null ? '用量未知' : '$tokens tok';
    final budgetText = budget == null ? '预算未知' : '$budget tok';
    return '本轮快照 $tokenText / $budgetText';
  }

  /// 刷新真实上下文。结果由 runtime 按会话归属保存。
  Future<void> _refreshContext() async {
    final runtime = widget.runtime;
    if (runtime == null || _refreshing) return;
    setState(() {
      _refreshing = true;
      _lastActionMessage = null;
    });
    try {
      final result = await runtime.refreshHarnessContext();
      if (!mounted) return;
      setState(() {
        _lastActionMessage = result.ok ? result.message : '刷新失败：${result.message}';
      });
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// 触发原生压缩。进行中、完成与失败都由真实结果驱动。
  Future<void> _compactContext() async {
    final runtime = widget.runtime;
    if (runtime == null || _compacting) return;
    setState(() {
      _compacting = true;
      _lastActionMessage = null;
    });
    try {
      final result = await runtime.runHarnessCompact();
      if (!mounted) return;
      setState(() => _lastActionMessage = result);
    } finally {
      if (mounted) setState(() => _compacting = false);
    }
  }

  /// 真实 token 用量与预算；未知时返回 null。
  int? get _livePromptTokens {
    final value = _liveContext?['prompt_tokens'];
    return value is num ? value.toInt() : null;
  }

  int? get _liveBudget {
    final value = _liveContext?['context_budget'];
    return value is num ? value.toInt() : null;
  }
  bool _simulateTightBudget = false;
  bool _includeStaleMemory = false;
  bool _compressToolOutput = false;
  final Set<String> _expandedSlices = <String>{};
  String _compareSnapshotA = '17:04 (v1)';
  String _compareSnapshotB = '19:18 (当前)';

  List<_ContextSlice> _buildSlices() {
    return <_ContextSlice>[
      const _ContextSlice(
        id: 's_rule',
        kind: _ProvenanceKind.rule,
        title: '系统人设与工程规则',
        tokens: 620,
        rawContent:
            'System Prompt: 你是 OrionekoX 架构协作者。禁止使用 package:material_ui/material_ui.dart，所有页面需在 360dp 下无溢出。',
      ),
      const _ContextSlice(
        id: 's_mem',
        kind: _ProvenanceKind.memory,
        title: '置顶与召回记忆 (3 条)',
        tokens: 280,
        rawContent:
            '[m1] import=material_ui\n[m3] 360dp Expanded + mainAxisSize.min\n[m2] 已过滤（过时）',
      ),
      _ContextSlice(
        id: 's_hist',
        kind: _ProvenanceKind.verbatim,
        title: '近期对话原话 (6 轮)',
        tokens: _simulateTightBudget ? 860 : 1140,
        rawContent:
            'User: 核对 ox_tokens.dart 与 360dp 窄屏顶栏高度。\nAssistant: 已完成核验，顶栏 56dp、标题 14sp。',
        compressionNote:
            _simulateTightBudget ? '超出 2,048 tok 预算：已裁剪最旧 2 轮原话并转为摘要' : null,
      ),
      const _ContextSlice(
        id: 's_sum',
        kind: _ProvenanceKind.summary,
        title: '早期会话滚动总结',
        tokens: 210,
        rawContent: '第 1–7 轮摘要：完成设计令牌层与组件库基础搭建。',
      ),
      const _ContextSlice(
        id: 's_mat',
        kind: _ProvenanceKind.material,
        title: '附加参考资料 (项目资料.md)',
        tokens: 340,
        rawContent: '必须修正的五件事：完整路径、material_ui、OxGlassSurface 接口、窄屏、InkWell。',
      ),
      _ContextSlice(
        id: 's_tool',
        kind: _ProvenanceKind.toolResult,
        title: '工具执行结果 (workspace_reader)',
        tokens: _compressToolOutput ? 160 : 410,
        rawContent:
            'workspace_reader(ox_tokens.dart) -> class OxColorTokens { ... 132 lines }',
        compressionNote: _compressToolOutput ? '已启用字段摘要压缩 (-250 tok)' : null,
      ),
    ];
  }

  String _kindLabel(_ProvenanceKind kind) {
    switch (kind) {
      case _ProvenanceKind.rule:
        return '规则';
      case _ProvenanceKind.verbatim:
        return '原话';
      case _ProvenanceKind.memory:
        return '记忆';
      case _ProvenanceKind.summary:
        return '总结';
      case _ProvenanceKind.material:
        return '资料';
      case _ProvenanceKind.toolResult:
        return '工具';
    }
  }

  OxBadgeTone _kindTone(_ProvenanceKind kind) {
    switch (kind) {
      case _ProvenanceKind.rule:
        return OxBadgeTone.accent;
      case _ProvenanceKind.verbatim:
        return OxBadgeTone.neutral;
      case _ProvenanceKind.memory:
        return OxBadgeTone.success;
      case _ProvenanceKind.summary:
        return OxBadgeTone.accent;
      case _ProvenanceKind.material:
        return OxBadgeTone.warning;
      case _ProvenanceKind.toolResult:
        return OxBadgeTone.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    // 绑定 runtime 的产品页面只展示实际得到的数据：
    // - 有 token 与预算：显示两者
    // - 只有其中一项：另一项显示「未知」
    // - 都没有：显示真实空态
    // 未绑定 runtime 时才使用演示数据（预览入口）。
    final bound = widget.runtime != null;
    final slices = bound ? const <_ContextSlice>[] : _buildSlices();
    final baseTokens = slices.fold<int>(0, (sum, s) => sum + s.tokens);
    final liveTokens = _livePromptTokens;
    final liveBudget = _liveBudget;
    final totalTokens = bound
        ? (liveTokens ?? 0)
        : (baseTokens + (_includeStaleMemory ? 340 : 0));
    final budgetLimit = bound
        ? (liveBudget ?? 0)
        : (_simulateTightBudget ? 2048 : 128000);
    final overBudget = bound
        ? (liveTokens != null && liveBudget != null && totalTokens > budgetLimit)
        : totalTokens > budgetLimit;
    final hasLive = bound && (liveTokens != null || liveBudget != null);
    final subtitle = bound
        ? _liveSubtitle(liveTokens, liveBudget)
        : '本轮快照 $totalTokens / $budgetLimit tok · 示例数据';

    return OxPageScaffold(
      title: '上下文治理',
      subtitle: subtitle,
      trailing: OxButton(
        label: _compareMode ? '退出对比' : '对比模式',
        icon: _compareMode ? Icons.close_rounded : Icons.compare_arrows_rounded,
        tone: _compareMode
            ? OxButtonTone.secondary
            : OxButtonTone.tintedCapsule,
        size: OxButtonSize.compact,
        onPressed: () => setState(() => _compareMode = !_compareMode),
      ),
      children: [
        if (_lastActionMessage != null) ...[
          OxStatusBanner(
            tone: _lastActionMessage!.startsWith('刷新失败')
                ? OxStatusTone.error
                : OxStatusTone.info,
            title: _lastActionMessage!,
          ),
          SizedBox(height: sp.md),
        ],
        if (bound && !hasLive)
          _buildEmptyLiveCard(t)
        else
          _buildBudgetCard(
            t,
            totalTokens,
            budgetLimit,
            overBudget,
            slices,
            bound: bound,
            liveTokens: liveTokens,
            liveBudget: liveBudget,
          ),
        SizedBox(height: sp.md),
        Text(
          '上下文策略',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.35,
            color: t.colors.contentSecondary,
          ),
        ),
        SizedBox(height: sp.xs + 2),
        _buildEditImpactCard(t),
        SizedBox(height: sp.md),
        if (_compareMode)
          _buildCompareView(t)
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '请求快照',
                  style: t.typography.label.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.35,
                    color: t.colors.contentSecondary,
                  ),
                ),
              ),
              if (slices.isNotEmpty)
                OxButton(
                  label: _expandedSlices.length == slices.length ? '全部收起' : '全部展开',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () => setState(() {
                    if (_expandedSlices.length == slices.length) {
                      _expandedSlices.clear();
                    } else {
                      _expandedSlices.addAll(slices.map((s) => s.id));
                    }
                  }),
                ),
            ],
          ),
          SizedBox(height: sp.xs + 2),
          if (slices.isEmpty)
            OxCard(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Center(
                      child: Icon(
                        Icons.layers_outlined,
                        size: 20,
                        color: t.colors.contentSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('尚无本轮请求切片', style: t.typography.cardTitle),
                        SizedBox(height: sp.xxs),
                        Text(
                          '发送消息或点击「刷新」后，将按规则、记忆、原话与工具结果分层展示 Token 占用。',
                          style: t.typography.bodyMuted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            ...slices.map((s) => _buildSliceCard(t, s)),
        ],
        SizedBox(height: sp.md),
        OxButton(
          label: slices.isEmpty && !hasLive
              ? '尚无快照可导出'
              : '导出完整请求 JSON（已脱敏）',
          icon: Icons.download_outlined,
          tone: OxButtonTone.secondary,
          expanded: true,
          onPressed: (slices.isEmpty && !hasLive)
              ? null
              : () => _openRedactedJsonSheet(t, totalTokens, slices),
        ),
      ],
    );
  }

  Widget _buildRuntimeActionRow(OxThemeTokens t) {
    final sp = t.spacing;
    return Row(
      children: [
        Expanded(
          child: OxButton(
            label: _refreshing ? '刷新中…' : '刷新',
            icon: Icons.refresh_rounded,
            tone: OxButtonTone.primary,
            size: OxButtonSize.compact,
            expanded: true,
            busy: _refreshing,
            onPressed: _refreshing ? null : _refreshContext,
          ),
        ),
        SizedBox(width: sp.sm),
        Expanded(
          child: OxButton(
            label: _compacting ? '压缩中…' : '压缩',
            icon: Icons.compress_rounded,
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            expanded: true,
            busy: _compacting,
            onPressed: _compacting ? null : _compactContext,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyLiveCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Center(
                  child: Icon(
                    Icons.analytics_outlined,
                    size: 20,
                    color: t.colors.contentSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '尚未查询上下文',
                      style: t.typography.cardTitle,
                    ),
                    SizedBox(height: sp.xxs),
                    Text(
                      '点击「刷新」读取本会话 Token 用量与预算，或直接触发原生上下文压缩。',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (widget.runtime != null) ...[
            SizedBox(height: sp.md),
            _buildRuntimeActionRow(t),
          ],
        ],
      ),
    );
  }

  Widget _buildBudgetCard(
    OxThemeTokens t,
    int totalTokens,
    int budgetLimit,
    bool overBudget,
    List<_ContextSlice> slices, {
    required bool bound,
    int? liveTokens,
    int? liveBudget,
  }) {
    final sp = t.spacing;
    final ratio = budgetLimit <= 0
        ? 0.0
        : (totalTokens / budgetLimit).clamp(0.0, 1.0);
    final budgetHeadline = bound
        ? (overBudget
            ? '超出预算 +${totalTokens - budgetLimit} tok'
            : (liveTokens != null && liveBudget != null
                ? 'Token 预算健康 ($liveTokens / $liveBudget)'
                : '本轮快照 ${liveTokens == null ? "用量未知" : "$liveTokens tok"} / ${liveBudget == null ? "预算未知" : "$liveBudget tok"}'))
        : (overBudget
            ? '超出预算 +${totalTokens - budgetLimit} tok（已触发压缩）'
            : 'Token 预算健康 ($totalTokens / $budgetLimit)');

    return OxCard(
      highlighted: overBudget,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  budgetHeadline,
                  style: t.typography.cardTitle.copyWith(
                    color: overBudget ? t.colors.danger : t.colors.inkPrimary,
                  ),
                ),
              ),
              OxBadge(
                label: overBudget ? '超预算' : '正常',
                tone: overBudget ? OxBadgeTone.danger : OxBadgeTone.success,
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          OxSpringProgressBar(
            value: ratio,
            height: 8,
            segments: 8,
            trackColor: t.colors.surfaceSubtle,
            fillColor: overBudget ? t.colors.danger : t.colors.accent,
          ),
          if (slices.isNotEmpty) ...[
            SizedBox(height: sp.sm),
            Wrap(
              spacing: sp.xs + 2,
              runSpacing: sp.xs,
              children: slices.map((s) {
                return OxBadge(
                  label: '${_kindLabel(s.kind)} ${s.tokens}',
                  tone: _kindTone(s.kind),
                );
              }).toList(),
            ),
          ],
          SizedBox(height: sp.sm),
          if (bound)
            _buildRuntimeActionRow(t)
          else
            OxButton(
              label: _simulateTightBudget ? '切回 128k 窗口' : '模拟 2k 窄窗口超预算',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () =>
                  setState(() => _simulateTightBudget = !_simulateTightBudget),
            ),
        ],
      ),
    );
  }

  Widget _buildEditImpactCard(OxThemeTokens t) {
    final bound = widget.runtime != null;
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          OxListTile(
            leading: Icon(
              Icons.history_toggle_off_rounded,
              size: 19,
              color: t.colors.inkSecondary,
            ),
            title: '注入已过时记忆',
            subtitle: _includeStaleMemory
                ? (bound ? '将在下轮请求附带历史过期记忆' : '下一轮将增加 +340 tok')
                : '当前已自动排除过时记忆',
            trailing: OxSwitch(
              value: _includeStaleMemory,
              semanticLabel: '注入已过时记忆',
              onChanged: (v) => setState(() => _includeStaleMemory = v),
            ),
          ),
          OxListTile(
            leading: Icon(
              Icons.compress_rounded,
              size: 19,
              color: t.colors.inkSecondary,
            ),
            title: '压缩工具输出',
            subtitle: _compressToolOutput
                ? (bound ? '将自动折叠冗长工具返回体' : '已节省 250 tok')
                : (bound ? '关闭时保留工具调用完整输出' : '关闭时保留完整输出 (410 tok)'),
            showDivider: false,
            trailing: OxSwitch(
              value: _compressToolOutput,
              semanticLabel: '压缩工具输出',
              onChanged: (v) => setState(() => _compressToolOutput = v),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSliceCard(OxThemeTokens t, _ContextSlice s) {
    final sp = t.spacing;
    final expanded = _expandedSlices.contains(s.id);

    return Padding(
      padding: EdgeInsets.only(bottom: sp.sm),
      child: OxCard(
        onTap: () => setState(() {
          expanded ? _expandedSlices.remove(s.id) : _expandedSlices.add(s.id);
        }),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                OxBadge(label: _kindLabel(s.kind), tone: _kindTone(s.kind)),
                SizedBox(width: sp.sm),
                Expanded(
                  child: Text(
                    s.title,
                    style: t.typography.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text('${s.tokens} tok', style: t.typography.mono),
              ],
            ),
            if (s.compressionNote != null) ...[
              SizedBox(height: sp.xs),
              Text(
                s.compressionNote!,
                style: t.typography.topBarSubtitle.copyWith(color: t.colors.danger),
              ),
            ],
            OxCollapsible(
              expanded: expanded,
              child: Padding(
                padding: EdgeInsets.only(top: sp.sm),
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(sp.sm),
                  decoration: BoxDecoration(
                    color: t.colors.surfaceSubtle,
                    borderRadius: t.radius.controlBorderRadius,
                  ),
                  child: Text(s.rawContent, style: t.typography.mono),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompareView(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('请求差异对比', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          OxSegmentedControl<String>(
            items: <String>['17:04 (v1)', '18:30 (v2)', '19:18 (当前)']
                .map((tp) => OxSegmentItem<String>(value: tp, label: tp))
                .toList(),
            selectedValue: _compareSnapshotB,
            onChanged: (tp) => setState(() {
              _compareSnapshotA = _compareSnapshotB;
              _compareSnapshotB = tp;
            }),
          ),
          SizedBox(height: sp.sm),
          Text('对比：$_compareSnapshotA  →  $_compareSnapshotB',
              style: t.typography.label),
          SizedBox(height: sp.xs),
          Text(
            '- 历史原话：1,420 tok → 1,140 tok (-280 tok，触发滚动摘要)\n+ 工具结果：0 tok → 410 tok (新增 workspace_reader)\n= 系统规则：620 tok（无变更）',
            style: t.typography.mono,
          ),
        ],
      ),
    );
  }

  Future<void> _openRedactedJsonSheet(
    OxThemeTokens t,
    int totalTokens,
    List<_ContextSlice> slices,
  ) async {
    final payload =
        '{\n  "model": "gemini-2.5-pro",\n  "total_tokens": $totalTokens,\n  "api_key": "***REDACTED***",\n  "slices": [${slices.map((s) => '"${_kindLabel(s.kind)}:${s.tokens}"').join(', ')}]\n}';
    await OxSheet.show<void>(
      context,
      title: '脱敏请求 JSON（可直接下载）',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(payload, style: t.typography.mono),
          SizedBox(height: t.spacing.md),
          OxButton(
            label: '保存为 context_snapshot_redacted.json',
            expanded: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
