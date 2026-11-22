import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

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
        : (liveTokens != null
            ? '$liveTokens tok'
            : '~$historyTokens tok');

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
                  Text(
                    tokenSummary,
                    style: t.typography.mono.copyWith(
                      fontWeight: FontWeight.w600,
                      color: t.colors.accentInk,
                    ),
                  ),
                ],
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
                Text('压缩后保留最近消息', style: t.typography.sectionTitle),
                SizedBox(height: sp.sm),
                OxChoiceChipGroup<int>(
                  scrollable: false,
                  compact: true,
                  items: const <OxSegmentItem<int>>[
                    OxSegmentItem(value: 2, label: '最近 2 条'),
                    OxSegmentItem(value: 4, label: '最近 4 条'),
                    OxSegmentItem(value: 6, label: '最近 6 条'),
                    OxSegmentItem(value: 8, label: '最近 8 条'),
                  ],
                  selectedValue: _keepRecent,
                  onChanged: (v) => setState(() => _keepRecent = v),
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
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    sp.cardPadding,
                    sp.cardPadding,
                    sp.cardPadding,
                    sp.xs,
                  ),
                  child: Text('会话消息明细', style: t.typography.sectionTitle),
                ),
                for (var i = 0; i < messages.length; i++)
                  OxListTile(
                    title: messages[i].isUser ? '用户' : '助手',
                    subtitle: messages[i].text.replaceAll('\n', ' '),
                    showDivider: i < messages.length - 1,
                    trailing: Text(
                      '~${_estimateTokens(messages[i].text)} tok',
                      style: t.typography.mono.copyWith(
                        fontSize: 11.5,
                        color: t.colors.contentSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
