import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class OxRemoteConversations extends StatefulWidget {
  const OxRemoteConversations({
    super.key,
    required this.runtime,
    required this.onOpen,
  });

  final OxChatRuntimeController? runtime;
  final ValueChanged<OxChatTaskRef>? onOpen;

  @override
  State<OxRemoteConversations> createState() => _OxRemoteConversationsState();
}

class _OxRemoteConversationsState extends State<OxRemoteConversations> {
  int _limit = 24;

  @override
  void initState() {
    super.initState();
    widget.runtime?.recoverRemoteOrigins();
  }

  @override
  void didUpdateWidget(covariant OxRemoteConversations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime != widget.runtime) widget.runtime?.recoverRemoteOrigins();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final tokens = OxThemeScope.of(context);
    final empty = Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.spacing.lg),
      child: Text('还没有通过远端主机发起的对话', style: tokens.typography.bodyMuted),
    );
    if (runtime == null) return empty;
    return ListenableBuilder(
      listenable: runtime,
      builder: (context, child) {
        final conversations = runtime.remoteConversations;
        if (conversations.isEmpty) return empty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final entry in conversations.take(_limit)) ...[
              _conversation(entry.session, entry.reply),
              SizedBox(height: tokens.spacing.sm),
            ],
            if (conversations.length > _limit)
              OxButton(
                label: '显示更多',
                tone: OxButtonTone.ghost,
                onPressed: () => setState(() => _limit += 24),
              ),
          ],
        );
      },
    );
  }

  Widget _conversation(OxChatSessionMeta session, OxChatMessage reply) {
    final (label, tone) = switch (reply.deliveryState) {
      'streaming' when reply.approvalStatus == OxApprovalStatus.pending => (
        '等待审批',
        OxBadgeTone.warning,
      ),
      'streaming' => ('进行中', OxBadgeTone.accent),
      'interrupted' => ('已中断', OxBadgeTone.warning),
      'failed' => ('失败', OxBadgeTone.danger),
      'sent' => ('已完成', OxBadgeTone.success),
      _ => ('已记录', OxBadgeTone.neutral),
    };
    final open = widget.onOpen;
    return OxCard(
      key: ValueKey(session.id),
      padding: EdgeInsets.zero,
      child: OxListTile(
        title: session.title,
        subtitle:
            '${oxHarnessLabel(reply.backend)} · ${Uri.parse(reply.remoteOrigin).authority}',
        trailing: OxBadge(label: label, tone: tone),
        showDivider: false,
        showChevron: open != null,
        onTap: open == null
            ? null
            : () => open((
                session: session.id,
                agent: session.agentId,
                message: reply.id,
                turn: reply.turnId,
              )),
      ),
    );
  }
}
