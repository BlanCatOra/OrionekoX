import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_estimate.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_motion/ox_motion.dart';

import 'context_compaction_originals.dart';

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
  int _viewRevision = 0;
  int _visibleMessages = 30;
  (String, String, String?)? _owner;
  OxOperitPromptEstimate? _estimate;
  OxOperitEstimateResult? _estimateResult;
  String? _estimateError;

  (String, String, String?)? get _currentOwner {
    final rt = widget.runtime;
    if (rt == null) return null;
    final providers = rt.appProviders;
    final agentId = rt.activeSession.agentId;
    final binding = rt.activeAgentUsesHarness && providers != null
        ? providers
              .resolveHarnessConfig(providers.resolveAgent(agentId))
              .binding
        : null;
    return (rt.activeSessionId, agentId, binding);
  }

  @override
  void initState() {
    super.initState();
    _keepRecent = widget.runtime?.appProviders?.compactKeepRecent ?? 4;
    _owner = _currentOwner;
    _addListeners(widget.runtime);
  }

  @override
  void didUpdateWidget(ContextGovernancePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime == widget.runtime) return;
    _removeListeners(oldWidget.runtime);
    _addListeners(widget.runtime);
    _resetView();
  }

  void _addListeners(OxChatRuntimeController? runtime) {
    final providers = runtime?.appProviders;
    runtime?.addListener(_onChanged);
    providers?.addListener(_onChanged);
    providers?.operitPromptPipeline?.grants.addListener(_onChanged);
  }

  void _removeListeners(OxChatRuntimeController? runtime) {
    final providers = runtime?.appProviders;
    runtime?.removeListener(_onChanged);
    providers?.removeListener(_onChanged);
    providers?.operitPromptPipeline?.grants.removeListener(_onChanged);
  }

  void _resetView() {
    _clearEstimate();
    _owner = _currentOwner;
    _viewRevision++;
    _refreshing = false;
    _compacting = false;
    _statusMessage = null;
    _visibleMessages = 30;
    _keepRecent = widget.runtime?.appProviders?.compactKeepRecent ?? 4;
  }

  @override
  void dispose() {
    _clearEstimate();
    _removeListeners(widget.runtime);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {
      if (_owner != _currentOwner) {
        _resetView();
      } else if (_estimate?.isCurrent == false) {
        _clearEstimate();
      }
    });
  }

  bool get _usesHarness => widget.runtime?.activeAgentUsesHarness ?? false;

  void _clearEstimate() {
    _estimate?.cancel();
    _estimate = null;
    _estimateResult = null;
    _estimateError = null;
  }

  Future<void> _updateEstimate() async {
    final OxOperitPromptEstimate? run;
    try {
      run = widget.runtime?.startLocalContextEstimate();
    } on Exception {
      setState(() => _estimateError = 'Operit 估算未完成，请重试。');
      return;
    }
    if (run == null) return;
    setState(() {
      _clearEstimate();
      _estimate = run;
    });
    try {
      final result = await run.calculate();
      if (!mounted || !identical(_estimate, run)) return;
      final current = run.isCurrent;
      setState(() {
        if (current) {
          _estimateResult = result;
        } else {
          _clearEstimate();
        }
      });
    } on Exception {
      if (!mounted || !identical(_estimate, run)) return;
      final current = run.isCurrent;
      setState(() {
        _clearEstimate();
        if (current) _estimateError = 'Operit 估算未完成，请重试。';
      });
    }
  }

  int _estimateTokens(String text) {
    if (text.isEmpty) return 0;
    return (text.length / 2.2).ceil();
  }

  Future<void> _refreshHarness() async {
    final rt = widget.runtime;
    if (rt == null || _refreshing) return;
    final revision = _viewRevision;
    setState(() {
      _refreshing = true;
      _statusMessage = null;
    });
    try {
      final res = await rt.refreshHarnessContext();
      if (!mounted || revision != _viewRevision) return;
      setState(() {
        _statusMessage = res.ok
            ? (res.message.isEmpty ? null : res.message)
            : '刷新失败：${res.message}';
      });
    } finally {
      if (mounted && revision == _viewRevision) {
        setState(() => _refreshing = false);
      }
    }
  }

  Future<void> _compactNow() async {
    final rt = widget.runtime;
    if (rt == null || _compacting) return;
    final revision = _viewRevision;
    setState(() {
      _compacting = true;
      _statusMessage = null;
    });
    try {
      if (_usesHarness) {
        final msg = await rt.runHarnessCompact();
        if (!mounted || revision != _viewRevision) return;
        setState(() => _statusMessage = msg);
        OxToast.show(context, msg);
      } else {
        final res = await rt.requestLocalSessionCompaction(keepRecent: _keepRecent);
        if (!mounted || revision != _viewRevision) return;
        setState(() => _statusMessage = res.message);
        OxToast.show(context, res.message);
      }
    } finally {
      if (mounted && revision == _viewRevision) {
        setState(() => _compacting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final rt = widget.runtime;
    final generatingSummary = rt?.isGeneratingLocalSummary ?? false;
    final messages = rt?.messages ?? const [];
    final historyChars = messages.fold<int>(0, (s, m) => s + m.text.length);
    final historyTokens = (historyChars / 2.2).ceil();
    final canEstimate = rt?.hasOperitLocalContextEstimate ?? false;
    final estimating = _estimate != null && _estimateResult == null;
    final attachmentCount = messages.fold<int>(
      0,
      (s, m) => s + m.attachments.length,
    );
    final liveCtx = rt?.lastHarnessContext;
    int? readCount(String key, {bool positive = false}) {
      final value = liveCtx?[key];
      return value is int && value >= (positive ? 1 : 0) ? value : null;
    }

    final tokenCount = readCount('prompt_tokens');
    final tokenLimit = readCount('context_budget', positive: true);
    final charCount = readCount('prompt_chars');
    final charLimit = readCount('context_budget_chars', positive: true);
    final hasTokens = tokenCount != null || tokenLimit != null;
    final used = hasTokens ? tokenCount : charCount;
    final budget = hasTokens ? tokenLimit : charLimit;
    final unit = hasTokens ? 'tok' : '字符';
    final tokenSummary = !_usesHarness
        ? '~${_estimateResult?.tokens ?? historyTokens} tok'
        : switch ((used, budget)) {
            (final int u, final int b) => '$u / $b $unit',
            (final int u, null) => '$u $unit',
            (null, final int b) => '窗口 $b $unit',
            _ => null,
          };
    final usageRatio = used != null && budget != null ? used / budget : null;
    final lastReply = messages.reversed.where((m) => !m.isUser).firstOrNull;
    final keepFromIndex = messages.length > _keepRecent
        ? messages.length - _keepRecent
        : 0;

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
                    child: Text(
                      _usesHarness
                          ? '当前会话占用'
                          : _estimateResult != null
                          ? '上下文估算（Operit）'
                          : '聊天正文估算',
                      style: t.typography.sectionTitle,
                    ),
                  ),
                  if (tokenSummary != null)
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
              if (_usesHarness && usageRatio != null) ...[
                SizedBox(height: sp.sm),
                OxSpringProgressBar(
                  value: usageRatio.clamp(0.0, 1.0),
                  trackColor: c.surfaceMuted,
                  fillColor: usageRatio >= .85
                      ? c.statusError
                      : usageRatio >= .65
                      ? c.statusWarning
                      : c.brandPrimary,
                  height: 7,
                  segments: 4,
                  segmentDividerColor: c.surface,
                ),
                SizedBox(height: sp.xs),
                Text(
                  '已用 ${(usageRatio * 100).toStringAsFixed(1)}%',
                  style: t.typography.bodyMuted,
                ),
              ],
              if (!_usesHarness &&
                  lastReply != null &&
                  lastReply.hasInputUsage) ...[
                SizedBox(height: sp.xs),
                Text(
                  '最近回复累计输入 ${lastReply.inputTokens} tok',
                  style: t.typography.bodyMuted,
                ),
              ],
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
              if (_usesHarness && tokenSummary == null) ...[
                SizedBox(height: sp.xs),
                Text(
                  liveCtx == null ? '尚未查询上下文' : '主机未返回上下文用量',
                  style: t.typography.bodyMuted,
                ),
              ],
              if (canEstimate) ...[
                SizedBox(height: sp.sm),
                OxButton(
                  label: estimating ? '取消估算' : '更新估算',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: estimating
                      ? () => setState(_clearEstimate)
                      : _updateEstimate,
                ),
                if ((_estimateResult?.failed ?? 0) > 0 || _estimateError != null)
                  Text(
                    _estimateError ?? '部分 Operit 回调未完成。',
                    style: t.typography.bodyMuted,
                  ),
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
                        widget.runtime?.appProviders?.updateCompactKeepRecent(
                          v,
                        );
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
                        widget.runtime?.appProviders?.updateCompactKeepRecent(
                          entered,
                        );
                      },
                    ),
                  ],
                ),
                if (messages.isNotEmpty) ...[
                  SizedBox(height: sp.sm),
                  Text(
                    '将收拢 $keepFromIndex / ${messages.length} 条消息',
                    style: t.typography.label,
                  ),
                  SizedBox(height: sp.xs),
                  OxSpringProgressBar(
                    value: keepFromIndex / messages.length,
                    trackColor: c.surfaceMuted,
                    fillColor: c.brandPrimary,
                    height: 7,
                  ),
                ],
                SizedBox(height: sp.md),
                OxButton(
                  label: generatingSummary ? '取消摘要生成' : _compacting ? '正在压缩…' : '立即压缩上下文',
                  icon: Icons.compress_rounded,
                  expanded: true,
                  busy: _compacting && !generatingSummary,
                  onPressed: generatingSummary
                      ? rt!.cancelLocalSummary
                      : rt == null || _compacting || keepFromIndex == 0
                      ? null
                      : _compactNow,
                ),
              ],
            ),
          ),
        ],
        if (!_usesHarness && rt != null)
          for (final summary in rt.messages.where((row) => row.isLocalSummary))
            OxCompactionOriginalsTile(runtime: rt, summary: summary),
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
                for (
                  var i = messages.length - 1;
                  i >= 0 && i >= messages.length - _visibleMessages;
                  i--
                )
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
                        showDivider:
                            i > 0 && i > messages.length - _visibleMessages,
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
          if (messages.length > _visibleMessages)
            OxButton(
              label: '显示更早的消息',
              tone: OxButtonTone.ghost,
              onPressed: () => setState(() => _visibleMessages += 30),
            ),
        ],
      ],
    );
  }
}
