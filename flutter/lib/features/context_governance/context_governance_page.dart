import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_motion/ox_motion.dart';

class ContextGovernancePage extends StatefulWidget {
  const ContextGovernancePage({super.key, this.runtime});

  final OxChatRuntimeController? runtime;

  @override
  State<ContextGovernancePage> createState() => _ContextGovernancePageState();
}

class _ContextGovernancePageState extends State<ContextGovernancePage> {
  int _keepRecent = 4;
  bool _refreshing = false;
  bool _compacting = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _keepRecent = widget.runtime?.appProviders?.compactKeepRecent ?? 4;
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  bool get _usesHarness => widget.runtime?.activeAgentUsesHarness ?? false;

  int _estimateTokens(String text) {
    if (text.isEmpty) return 0;
    return (text.length / 2.2).ceil();
  }

  Future<void> _refreshHarness() async {
    final rt = widget.runtime;
    if (rt == null || _refreshing) return;
    setState(() {
      _refreshing = true;
      _statusMessage = null;
    });
    try {
      final res = await rt.refreshHarnessContext();
      if (!mounted) return;
      setState(() {
        _statusMessage = res.ok ? res.message : '刷新失败：${res.message}';
      });
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _compactNow() async {
    final rt = widget.runtime;
    if (rt == null || _compacting) return;
    setState(() {
      _compacting = true;
      _statusMessage = null;
    });
    try {
      if (_usesHarness) {
        final msg = await rt.runHarnessCompact();
        if (!mounted) return;
        setState(() => _statusMessage = msg);
        OxToast.show(context, msg);
      } else {
        final res = rt.compactLocalSessionHistory(keepRecent: _keepRecent);
        if (!mounted) return;
        setState(() => _statusMessage = res.message);
        OxToast.show(context, res.message);
      }
    } finally {
      if (mounted) setState(() => _compacting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final rt = widget.runtime;
    final messages = rt?.messages ?? const [];
    final historyChars = messages.fold<int>(0, (s, m) => s + m.text.length);
    final historyTokens = (historyChars / 2.2).ceil();
    final attachmentCount =
        messages.fold<int>(0, (s, m) => s + m.attachments.length);
    final liveCtx = rt?.lastHarnessContext;
    final liveTokens = liveCtx?['prompt_tokens'] is num
        ? (liveCtx!['prompt_tokens'] as num).toInt()
        : null;
    final liveBudget = liveCtx?['context_budget'] is num
        ? (liveCtx!['context_budget'] as num).toInt()
        : null;
    final tokenSummary = liveTokens != null && liveBudget != null
        ? '$liveTokens / $liveBudget tok'
        : (liveTokens != null ? '$liveTokens tok' : '~$historyTokens tok');
    final effectiveBudget =
        (liveBudget != null && liveBudget > 0) ? liveBudget : 32000;
    final effectiveUsed = liveTokens ?? historyTokens;
    final usageRatio =
        (effectiveUsed / effectiveBudget).clamp(0.0, 1.0);
    final usageColor = usageRatio >= 0.85
        ? c.statusError
        : (usageRatio >= 0.65 ? c.statusWarning : c.brandPrimary);
    final keepFromIndex =
        messages.length > _keepRecent ? messages.length - _keepRecent : 0;

    return OxPageScaffold(
      title: '上下文压缩',
      children: [
        if (_statusMessage != null) ...[
          OxStatusBanner(
            tone: _statusMessage!.startsWith('刷新失败')
                ? OxStatusTone.error
                : OxStatusTone.info,
            title: _statusMessage!,
          ),
          SizedBox(height: sp.md),
        ],
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('当前会话占用', style: t.typography.sectionTitle),
                  ),
                  Flexible(
                    child: Text(
                      tokenSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.mono.copyWith(
                        fontWeight: FontWeight.w600,
                        color: c.accentInk,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              OxSpringProgressBar(
                value: usageRatio,
                trackColor: c.surfaceMuted,
                fillColor: usageColor,
                height: 7,
                segments: 4,
                segmentDividerColor: c.surface,
                minVisibleFraction: effectiveUsed > 0 ? 0.04 : 0.0,
              ),
              SizedBox(height: sp.xs),
              Text(
                liveBudget != null
                    ? '已用 ${(usageRatio * 100).toStringAsFixed(1)}%（参考窗口 $effectiveBudget tok）'
                    : '按 32k 窗口估算约 ${(usageRatio * 100).toStringAsFixed(1)}%',
                style: t.typography.label.copyWith(color: c.inkMuted),
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.xs,
                runSpacing: sp.xs,
                children: [
                  OxBadge(label: '消息 ${messages.length} 条'),
                  OxBadge(label: '附件 $attachmentCount 个'),
                  if (!_usesHarness)
                    OxBadge(
                      label:
                          '可压缩 ${messages.length > _keepRecent ? messages.length - _keepRecent : 0} 条',
                      tone: messages.length > _keepRecent
                          ? OxBadgeTone.accent
                          : OxBadgeTone.neutral,
                    ),
                ],
              ),
              if (_usesHarness && liveTokens == null && liveBudget == null) ...[
                SizedBox(height: sp.xs),
                Text('尚未查询上下文', style: t.typography.bodyMuted),
              ],
              if (_usesHarness) ...[
                SizedBox(height: sp.md),
                Row(
                  children: [
                    Expanded(
                      child: OxButton(
                        label: _refreshing ? '刷新中…' : '刷新',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        expanded: true,
                        busy: _refreshing,
                        onPressed: _refreshing ? null : _refreshHarness,
                      ),
                    ),
                    SizedBox(width: sp.sm),
                    Expanded(
                      child: OxButton(
                        label: _compacting ? '压缩中…' : '压缩',
                        tone: OxButtonTone.primary,
                        size: OxButtonSize.compact,
                        expanded: true,
                        busy: _compacting,
                        onPressed: _compacting ? null : _compactNow,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (!_usesHarness) ...[
          SizedBox(height: sp.md),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('压缩后保留最近消息', style: t.typography.sectionTitle),
                          const SizedBox(height: 2),
                          Text(
                            '更早消息将按结构化交接摘要收拢，保留最近 $_keepRecent 条原文',
                            style: t.typography.bodyMuted,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: sp.sm),
                    OxSpringStepper(
                      value: _keepRecent.clamp(2, 30),
                      min: 2,
                      max: 30,
                      step: 1,
                      formatValue: (v) => '$v 条',
                      surfaceColor: c.surfaceSubtle,
                      buttonColor: c.surface,
                      borderColor: c.borderDefault,
                      foregroundColor: c.contentPrimary,
                      accentColor: c.brandPrimary,
                      disabledColor: c.contentSecondary.withValues(alpha: 0.35),
                      minValueWidth: 60,
                      semanticLabel: '压缩后保留最近消息条数',
                      onChanged: (v) {
                        setState(() => _keepRecent = v);
                        widget.runtime?.appProviders?.updateCompactKeepRecent(v);
                      },
                      onValueTap: () async {
                        final entered = await OxDialog.promptInt(
                          context,
                          title: '自定义保留条数',
                          initialValue: _keepRecent,
                          min: 2,
                          max: 30,
                          unit: '条',
                        );
                        if (!mounted || entered == null) return;
                        setState(() => _keepRecent = entered);
                        widget.runtime?.appProviders
                            ?.updateCompactKeepRecent(entered);
                      },
                    ),
                  ],
                ),
                SizedBox(height: sp.md),
                OxButton(
                  label: _compacting ? '正在压缩…' : '立即压缩上下文',
                  icon: Icons.compress_rounded,
                  expanded: true,
                  busy: _compacting,
                  onPressed: rt == null || _compacting ? null : _compactNow,
                ),
              ],
            ),
          ),
        ],
        if (messages.isNotEmpty) ...[
          SizedBox(height: sp.md),
          OxSectionHeader(
            title: '会话消息明细',
            trailing: Text(
              '共 ${messages.length} 条',
              style: t.typography.label.copyWith(color: c.inkMuted),
            ),
          ),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < messages.length; i++)
                  Builder(
                    builder: (_) {
                      final m = messages[i];
                      final willKeep = _usesHarness || i >= keepFromIndex;
                      return OxListTile(
                        leading: OxAvatar(
                          name: m.isUser ? '用户' : '助手',
                          size: 30,
                          isAssistant: !m.isUser,
                        ),
                        title: m.isUser ? '用户' : '助手',
                        subtitle: m.text.replaceAll('\n', ' '),
                        showDivider: i < messages.length - 1,
                        trailing: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '~${_estimateTokens(m.text)} tok',
                              style: t.typography.mono.copyWith(
                                color: c.contentSecondary,
                              ),
                            ),
                            if (!_usesHarness) ...[
                              const SizedBox(height: 3),
                              OxBadge(
                                label: willKeep ? '保留' : '待压缩',
                                tone: willKeep
                                    ? OxBadgeTone.success
                                    : OxBadgeTone.neutral,
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
