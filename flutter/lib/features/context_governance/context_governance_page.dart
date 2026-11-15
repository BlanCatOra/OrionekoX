import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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
  const ContextGovernancePage({super.key});

  @override
  State<ContextGovernancePage> createState() => _ContextGovernancePageState();
}

class _ContextGovernancePageState extends State<ContextGovernancePage> {
  bool _compareMode = false;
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
    final slices = _buildSlices();
    final baseTokens = slices.fold<int>(0, (sum, s) => sum + s.tokens);
    final totalTokens = baseTokens + (_includeStaleMemory ? 340 : 0);
    final budgetLimit = _simulateTightBudget ? 2048 : 128000;
    final overBudget = totalTokens > budgetLimit;

    return OxPageScaffold(
      title: '上下文治理',
      subtitle: '本轮快照 $totalTokens / $budgetLimit tok',
      trailing: OxButton(
        label: _compareMode ? '退出对比' : '对比模式',
        tone: OxButtonTone.ghost,
        onPressed: () => setState(() => _compareMode = !_compareMode),
      ),
      children: [
        _buildBudgetCard(t, totalTokens, budgetLimit, overBudget, slices),
        SizedBox(height: sp.md),
        _buildEditImpactCard(t),
        SizedBox(height: sp.md),
        if (_compareMode)
          _buildCompareView(t)
        else ...[
          Row(
            children: [
              Expanded(child: Text('本轮请求快照（点击展开原文）', style: t.typography.sectionTitle)),
              OxButton(
                label: _expandedSlices.length == slices.length ? '全部收起' : '全部展开',
                tone: OxButtonTone.ghost,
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
          SizedBox(height: sp.sm),
          ...slices.map((s) => _buildSliceCard(t, s)),
        ],
        SizedBox(height: sp.md),
        OxButton(
          label: '导出完整请求 JSON（已脱敏）',
          tone: OxButtonTone.secondary,
          expanded: true,
          onPressed: () => _openRedactedJsonSheet(t, totalTokens, slices),
        ),
      ],
    );
  }

  Widget _buildBudgetCard(
    OxThemeTokens t,
    int totalTokens,
    int budgetLimit,
    bool overBudget,
    List<_ContextSlice> slices,
  ) {
    final sp = t.spacing;
    final ratio = (totalTokens / budgetLimit).clamp(0.0, 1.0);

    return OxCard(
      highlighted: overBudget,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  overBudget
                      ? '超出预算 +${totalTokens - budgetLimit} tok（已触发压缩）'
                      : 'Token 预算健康 ($totalTokens / $budgetLimit)',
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
          ClipRRect(
            borderRadius: t.radius.chipBorderRadius,
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              backgroundColor: t.colors.surfaceSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(
                overBudget ? t.colors.danger : t.colors.accent,
              ),
            ),
          ),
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
          SizedBox(height: sp.sm),
          OxButton(
            label: _simulateTightBudget ? '切回 128k 窗口' : '模拟 2k 窄窗口超预算',
            tone: OxButtonTone.ghost,
            onPressed: () =>
                setState(() => _simulateTightBudget = !_simulateTightBudget),
          ),
        ],
      ),
    );
  }

  Widget _buildEditImpactCard(OxThemeTokens t) {
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          OxListTile(
            title: '编辑影响：注入已过时记忆',
            subtitle: _includeStaleMemory ? '下一轮将增加 +340 tok' : '当前已自动排除',
            trailing: Switch(
              value: _includeStaleMemory,
              activeThumbColor: t.colors.accent,
              onChanged: (v) => setState(() => _includeStaleMemory = v),
            ),
          ),
          OxListTile(
            title: '编辑影响：压缩工具输出',
            subtitle: _compressToolOutput ? '已节省 250 tok' : '保留完整工具输出 (410 tok)',
            trailing: Switch(
              value: _compressToolOutput,
              activeThumbColor: t.colors.accent,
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
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('请求差异对比', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: <String>['17:04 (v1)', '18:30 (v2)', '19:18 (当前)'].map((tp) {
              return OxButton(
                label: tp,
                tone: (_compareSnapshotA == tp || _compareSnapshotB == tp)
                    ? OxButtonTone.primary
                    : OxButtonTone.secondary,
                onPressed: () => setState(() {
                  _compareSnapshotA = _compareSnapshotB;
                  _compareSnapshotB = tp;
                }),
              );
            }).toList(),
          ),
          SizedBox(height: sp.sm),
          Text('对比：$_compareSnapshotA  →  $_compareSnapshotB',
              style: t.typography.label),
          SizedBox(height: sp.xs),
          Text(
            '- 历史原话：1,420 tok -> 1,140 tok (-280 tok，触发滚动摘要)\n+ 工具结果：0 tok -> 410 tok (新增 workspace_reader)\n= 系统规则：620 tok（无变更）',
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
