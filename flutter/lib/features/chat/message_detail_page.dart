import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/character_book_sheet.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/chat/widgets/first_request_parameters.dart';
import 'package:orionekox/features/chat/widgets/first_request_memory.dart';
import 'package:orionekox/features/chat/widgets/first_request_profile.dart';
import 'package:orionekox/features/chat/widgets/sent_prompt_preview_sheet.dart';

class MessageDetailPage extends StatefulWidget {
  const MessageDetailPage({super.key, this.runtime, this.messageId});

  /// 聊天运行时；传入后显示该消息的真实详情。
  final OxChatRuntimeController? runtime;

  /// 目标消息标识。
  final String? messageId;

  @override
  State<MessageDetailPage> createState() => _MessageDetailPageState();
}

class _MessageDetailPageState extends State<MessageDetailPage> {
  bool _showRawMarkdown = false;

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

  /// 目标消息；没有 runtime 或找不到时为空。
  OxChatMessage? get _message {
    final runtime = widget.runtime;
    final id = widget.messageId;
    if (runtime == null || id == null) return null;
    final idx = runtime.messages.indexWhere((m) => m.id == id);
    return idx == -1 ? null : runtime.messages[idx];
  }

  String _localizedDeliveryState(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty || s == 'sent' || s == 'done' || s == 'completed') {
      return '已完成';
    }
    if (s == 'streaming' || s == 'pending' || s == 'sending') {
      return '生成中';
    }
    if (s == 'error' || s == 'failed') {
      return '生成失败';
    }
    if (s == 'stopped' || s == 'cancelled') {
      return '已中止';
    }
    return raw;
  }

  /// 副标题：有真实消息时显示真实后端与状态。
  String get _subtitle {
    final msg = _message;
    if (msg == null) return '未指定消息 · 可从任意对话卡片点击「详情」进入';
    if (msg.fromTranscript) return '导入的对话记录';
    final backend = msg.backend.isEmpty ? '本地' : msg.backend;
    final latency = msg.formatLatency();
    final state = _localizedDeliveryState(msg.deliveryState);
    return latency.isEmpty ? '$backend · $state' : '$backend · $latency · $state';
  }

  /// 正文：真实消息优先，无消息时显示简洁提示。
  String get _body {
    final msg = _message;
    if (msg == null) {
      return _showRawMarkdown
          ? '## 暂无选定消息\n在对话中点击任意回复底部的「详情」即可查看完整源码、耗时与工具轨迹。'
          : '在对话中点击任意回复底部的「详情」即可查看完整源码、思考轨迹与工具执行明细。';
    }
    if (_showRawMarkdown) {
      return msg.rawMarkdown.isEmpty ? msg.text : msg.rawMarkdown;
    }
    return msg.text;
  }

  Future<void> _copyText(String content, String toastLabel) async {
    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    OxToast.show(context, toastLabel, tone: OxToastTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final msg = _message;
    final latencyLabel = msg?.formatLatency() ?? '';
    final senderLabel = msg == null
        ? '消息检查器'
        : msg.isCardGreeting
        ? '${msg.cardGreeting!.name} · 角色卡开场白'
        : msg.sourceAuthorLabel ?? (msg.isUser ? '用户消息' : (msg.backend.isEmpty ? '助手回复' : msg.backend));

    return OxPageScaffold(
      title: '消息详情',
      subtitle: _subtitle,
      children: [
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  OxAvatar(
                    name: senderLabel,
                    size: 34,
                    isAssistant: !(msg?.isUser ?? false),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          senderLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.sectionTitle,
                        ),
                        if (msg != null)
                          Text(
                            [msg.timestampDetail, msg.id].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              color: c.inkMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OxBadge(
                    label: msg == null
                        ? '状态 待选择'
                        : msg.fromTranscript ? '已导入' : _localizedDeliveryState(msg.deliveryState),
                    tone: msg?.deliveryState.toLowerCase() == 'error'
                        ? OxBadgeTone.danger
                        : OxBadgeTone.success,
                  ),
                  if (msg != null && msg.hasInputUsage)
                    OxBadge(
                      label: '输入 ${msg.inputTokens} tok',
                      tone: OxBadgeTone.neutral,
                    ),
                  if (msg != null && msg.hasOutputUsage)
                    OxBadge(
                      label: '输出 ${msg.outputTokens} tok',
                      tone: OxBadgeTone.accent,
                    ),
                  if (latencyLabel.isNotEmpty)
                    OxBadge(
                      label: '耗时 $latencyLabel',
                      tone: OxBadgeTone.neutral,
                    ),
                  if (msg != null && msg.toolChain.isNotEmpty)
                    OxBadge(
                      label: '工具 ${msg.toolChain.length} 次',
                      tone: OxBadgeTone.accent,
                    ),
                  if (msg != null &&
                      !msg.isCardGreeting &&
                      msg.inputTokens == 0 &&
                      msg.outputTokens == 0)
                    const OxBadge(
                      label: '字数统计由上游按需上报',
                      tone: OxBadgeTone.neutral,
                    ),
                ],
              ),
            ],
          ),
        ),
        if (msg?.firstRequest case final params?)
          OxCard(child: FirstRequestParameters(params)),
        if (msg != null && msg.hasPromptProfileDetails)
          OxCard(
            child: FirstRequestProfile(
              msg.firstPromptProfile,
              key: ValueKey(msg.id),
              operit: msg.firstOperitPrompt,
            ),
          ),
        if (msg?.sentPromptSnapshot case final snapshot?)
          SentPromptSnapshotTile(snapshot),
        if (msg != null &&
            (msg.firstCoreMemory != null ||
                msg.firstRecallMemory != null ||
                widget.runtime!.harnessMemoryReceiptFor(msg) != null))
          OxCard(
            child: FirstRequestMemory(widget.runtime!, msg, key: ValueKey(msg.id)),
          ),
        if (msg != null && msg.characterBookSources.isNotEmpty)
          CharacterBookSourcesTile(msg.characterBookSources),
        if (msg != null && msg.thinkingText.trim().isNotEmpty) ...[
          SizedBox(height: sp.md),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_outlined,
                      size: 16,
                      color: c.accentInk,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '思考过程（${msg.thinkingText.trim().length} 字）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.sectionTitle,
                      ),
                    ),
                    OxButton(
                      label: '复制',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () =>
                          _copyText(msg.thinkingText.trim(), '已复制思考过程'),
                    ),
                  ],
                ),
                SizedBox(height: sp.xs),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(sp.sm),
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle,
                    borderRadius: BorderRadius.circular(t.radius.sm),
                    border: Border(
                      left: BorderSide(color: c.accent, width: 2.5),
                    ),
                  ),
                  child: SelectableText(
                    msg.thinkingText.trim(),
                    style: t.typography.bodyMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('正文内容', style: t.typography.sectionTitle),
                  OxButton(
                    label: '复制',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: () => _copyText(_body, '已复制消息正文'),
                  ),
                  OxButton(
                    label: _showRawMarkdown ? '渲染视图' : '原始 Markdown',
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: () => setState(
                      () => _showRawMarkdown = !_showRawMarkdown,
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                padding: _showRawMarkdown
                    ? EdgeInsets.all(sp.sm)
                    : EdgeInsets.zero,
                decoration: _showRawMarkdown
                    ? BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(t.radius.sm),
                        border: Border.all(color: c.borderSubtle),
                      )
                    : null,
                child: SelectableText(
                  _body,
                  style:
                      _showRawMarkdown ? t.typography.mono : t.typography.body,
                ),
              ),
            ],
          ),
        ),
        if (msg != null &&
            (msg.toolChain.isNotEmpty || msg.attachments.isNotEmpty)) ...[
          SizedBox(height: sp.md),
          OxSectionHeader(
            title: '执行轨迹与附件',
            trailing: Text(
              msg.toolChain.isEmpty
                  ? '${msg.attachments.length} 项附件'
                  : '${msg.toolChain.length} 次调用',
              style: t.typography.label.copyWith(color: c.inkMuted),
            ),
          ),
          SizedBox(height: sp.xs),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < msg.toolChain.length; i++)
                  Builder(
                    builder: (_) {
                      final trace = msg.toolChain[i];
                      final pres = OxToolPresentation.forTrace(trace);
                      final outcome = trace.resolvedOutcome;
                      final dur = trace.durationMs > 0
                          ? ' · ${trace.durationMs}ms'
                          : '';
                      return OxListTile(
                        leading: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: c.surfaceSubtle,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: c.borderSubtle),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            pres.icon,
                            size: 16,
                            color: oxToolOutcomeColor(outcome, c),
                          ),
                        ),
                        title: '${pres.detailTitle(trace.toolName)}$dur',
                        subtitle: trace.outputSummary.isEmpty
                            ? (trace.argsSummary.isEmpty
                                ? '尚无输出摘要'
                                : '参数：${trace.argsSummary}')
                            : trace.outputSummary,
                        trailing: OxBadge(
                          label: outcome.label,
                          tone: oxToolOutcomeTone(outcome),
                        ),
                        showDivider: i < msg.toolChain.length - 1 ||
                            msg.attachments.isNotEmpty,
                      );
                    },
                  ),
                for (var i = 0; i < msg.attachments.length; i++)
                  OxListTile(
                    leading: Icon(
                      Icons.attach_file_rounded,
                      size: 18,
                      color: c.inkMuted,
                    ),
                    title: '附件：${msg.attachments[i].name}',
                    subtitle:
                        '${msg.attachments[i].kind.name} · ${msg.attachments[i].sizeLabel}',
                    showDivider: i < msg.attachments.length - 1,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
