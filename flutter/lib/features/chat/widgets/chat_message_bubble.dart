import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/chat_thinking_block.dart';
import 'package:orionekox/features/chat/widgets/chat_tool_chain_card.dart';

class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
    required this.agentLabel,
    required this.thinkingExpanded,
    required this.multiSelect,
    required this.selected,
    required this.onToggleThinking,
    required this.onToggleSelect,
    required this.onApprove,
    required this.onReject,
    required this.onSwitchBranch,
    required this.onDelete,
    required this.onQuote,
    this.onInspectTools,
  });

  final OxChatMessage message;
  final String agentLabel;
  final bool thinkingExpanded;
  final bool multiSelect;
  final bool selected;
  final VoidCallback onToggleThinking;
  final VoidCallback onToggleSelect;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onSwitchBranch;
  final VoidCallback onDelete;
  final VoidCallback onQuote;
  final VoidCallback? onInspectTools;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxCard(
      highlighted: selected || !message.isUser,
      onTap: multiSelect ? onToggleSelect : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  message.isUser ? '你' : agentLabel,
                  style: t.typography.label.copyWith(color: t.colors.accent),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (message.branches.length > 1)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onSwitchBranch,
                  child: OxBadge(
                    label:
                        '分支 ${message.branchIndex + 1}/${message.branches.length}',
                    tone: OxBadgeTone.neutral,
                  ),
                ),
            ],
          ),
          if (message.thinkingText.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            ChatThinkingBlock(
              text: message.thinkingText,
              expanded: thinkingExpanded,
              onToggle: onToggleThinking,
            ),
          ],
          SizedBox(height: sp.xs),
          Text(
            message.text.isEmpty ? '…' : message.text,
            style: t.typography.body,
          ),
          if (message.toolChain.isNotEmpty) ...[
            SizedBox(height: sp.sm),
            ChatToolChainCard(
              traces: message.toolChain,
              onInspect: onInspectTools,
            ),
          ],
          if (message.approvalStatus == OxApprovalStatus.pending) ...[
            SizedBox(height: sp.sm),
            Wrap(
              spacing: sp.sm,
              children: [
                OxButton(label: '批准', onPressed: onApprove),
                OxButton(
                  label: '拒绝',
                  tone: OxButtonTone.danger,
                  onPressed: onReject,
                ),
              ],
            ),
          ] else if (message.approvalStatus != null) ...[
            SizedBox(height: sp.xs),
            OxBadge(
              label: '审批: ${message.approvalStatus!.name}',
              tone: message.approvalStatus == OxApprovalStatus.approved
                  ? OxBadgeTone.success
                  : OxBadgeTone.warning,
            ),
          ],
          SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.sm,
            children: [
              OxButton(
                label: '引用',
                tone: OxButtonTone.ghost,
                onPressed: onQuote,
              ),
              OxButton(
                label: '删除',
                tone: OxButtonTone.ghost,
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
