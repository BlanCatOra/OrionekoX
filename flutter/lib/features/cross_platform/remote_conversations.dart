import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';

import 'remote_gui_handoff_sheet.dart';
import 'remote_watch_sheet.dart';
import 'terminal_conversation_sheet.dart';
import 'terminal_reconnect_sheet.dart';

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
    this.onOpenSession,
    this.providers,
  });

  final OxChatRuntimeController? runtime;
  final OxAppProviders? providers;
  final ValueChanged<OxChatTaskRef>? onOpen;
  final ValueChanged<String>? onOpenSession;

  @override
  State<OxRemoteConversations> createState() => _OxRemoteConversationsState();
}

class _OxRemoteConversationsState extends State<OxRemoteConversations> {
  int _limit = 24;
  bool _openingGui = false;

  @override
  void initState() {
    super.initState();
    widget.runtime?.recoverRemoteOrigins();
  }

  @override
  void didUpdateWidget(covariant OxRemoteConversations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime != widget.runtime) {
      widget.runtime?.recoverRemoteOrigins();
    }
  }

  Future<void> _connectTerminal(
    OxAppProviders providers,
    OxChatRuntimeController runtime,
  ) async {
    final id = await showTerminalConversation(context, providers, runtime);
    if (!mounted || id == null || ModalRoute.isCurrentOf(context) == false ||
        widget.runtime != runtime || !runtime.sessions.any((s) => s.id == id)) {
      return;
    }
    widget.onOpenSession?.call(id);
  }

  Future<void> _continueFromDesktop(OxAppProviders providers) async {
    if (_openingGui) return;
    _openingGui = true;
    try {
      await OxRemoteGuiHandoffSheet.show(context, providers);
    } finally {
      _openingGui = false;
    }
  }

  Future<void> _reconnectTerminal(
    OxAppProviders providers,
    OxChatRuntimeController runtime,
    OxChatSessionMeta session,
  ) async {
    final connected = await showTerminalReconnect(context, providers, runtime, session);
    if (!mounted || connected != true || ModalRoute.isCurrentOf(context) == false ||
        widget.runtime != runtime || !runtime.sessions.contains(session)) {
      return;
    }
    widget.onOpenSession?.call(session.id);
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final tokens = OxThemeScope.of(context);
    final empty = Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.spacing.lg),
      child: Text('暂无远程会话', style: tokens.typography.bodyMuted),
    );
    if (runtime == null) return empty;
    return ListenableBuilder(
      listenable: Listenable.merge([runtime, widget.providers]),
      builder: (context, child) {
        final conversations = runtime.remoteConversations;
        final shown = {
          for (final e in conversations) (e.session.id, e.reply.id),
        };
        final olderCodes = runtime.issuedWatchReplies.where(
          (key) => !shown.contains(key),
        );
        final providers = widget.providers;
        final represented = {for (final entry in conversations) entry.session.id};
        final sessions = <({OxChatSessionMeta session, OxChatMessage? reply})>[
          ...conversations,
          for (final session in runtime.sessions)
            if (session.usesDesktopSettings && session.desktopHarness.isNotEmpty &&
                !session.usesUbuntuNativeSession &&
                !represented.contains(session.id) &&
                (providers == null || providers.activeAgentById(session.agentId) != null))
              (session: session, reply: null),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (providers != null) ...[
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    OxListTile(
                      title: '从电脑聊天继续',
                      leading: const Icon(Icons.chat_bubble_outline),
                      showChevron: true,
                      onTap: () => _continueFromDesktop(providers),
                    ),
                    if (widget.onOpenSession != null)
                      OxListTile(
                        title: '从电脑终端接入',
                        leading: const Icon(Icons.terminal_rounded),
                        showChevron: true,
                        onTap: () => _connectTerminal(providers, runtime),
                      ),
                    OxListTile(
                      title: '输入观看码',
                      leading: const Icon(Icons.visibility_outlined),
                      showChevron: true,
                      showDivider: false,
                      onTap: () => OxRemoteWatchSheet.show(context, providers),
                    ),
                  ],
                ),
              ),
              SizedBox(height: tokens.spacing.md),
            ],
            if (sessions.isEmpty) empty,
            for (final (session, reply) in olderCodes)
              OxListTile(
                title:
                    '已分享 · ${runtime.sessions.firstWhere((s) => s.id == session).title}',
                subtitle: '查看或撤回本轮观看码',
                onTap: () =>
                    showTurnWatchCode(context, runtime, session, reply),
              ),
            for (final entry in sessions.take(_limit)) ...[
              if (entry.reply case final reply?)
                _conversation(entry.session, reply)
              else
                OxListTile(
                  key: ValueKey(entry.session.id),
                  title: entry.session.title,
                  subtitle: [oxHarnessLabel(entry.session.desktopHarness), entry.session.desktopDirectory]
                      .where((label) => label.isNotEmpty).join(' · '),
                  trailing: const OxBadge(label: '已接入', tone: OxBadgeTone.neutral),
                  showChevron: widget.onOpenSession != null,
                  onTap: widget.onOpenSession == null ? null : () => widget.onOpenSession!(entry.session.id),
                ),
              if (providers != null && runtime.terminalReconnectTarget(entry.session.id) != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: OxButton(
                    label: '更换电脑连接',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.ghost,
                    onPressed: () => _reconnectTerminal(providers, runtime, entry.session),
                  ),
                ),
              SizedBox(height: tokens.spacing.sm),
            ],
            if (sessions.length > _limit)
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxListTile(
            title: session.title,
            subtitle: [
              oxHarnessLabel(reply.backend),
              if (reply.remoteOrigin.isNotEmpty)
                Uri.parse(reply.remoteOrigin).authority,
            ].join(' · '),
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
          if (widget.runtime case final runtime?)
            if (runtime.canIssueWatch(session.id, reply.id) ||
                runtime.issuedWatchCode(session.id, reply.id) != null)
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: OxButton(
                    label: '本轮观看码',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: () => showTurnWatchCode(
                      context,
                      runtime,
                      session.id,
                      reply.id,
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
