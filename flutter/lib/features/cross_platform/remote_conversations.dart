import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';

import 'remote_gui_handoff_sheet.dart';
import 'remote_harness_agents.dart';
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
    if (!mounted ||
        id == null ||
        ModalRoute.isCurrentOf(context) == false ||
        widget.runtime != runtime ||
        !runtime.sessions.any((s) => s.id == id)) {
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
    final connected = await showTerminalReconnect(
      context,
      providers,
      runtime,
      session,
    );
    if (!mounted ||
        connected != true ||
        ModalRoute.isCurrentOf(context) == false ||
        widget.runtime != runtime ||
        !runtime.sessions.contains(session)) {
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
        final represented = {
          for (final entry in conversations) entry.session.id,
        };
        final sessions = <({OxChatSessionMeta session, OxChatMessage? reply})>[
          ...conversations,
          for (final session in runtime.sessions)
            if (session.usesDesktopSettings &&
                session.desktopHarness.isNotEmpty &&
                !session.usesUbuntuNativeSession &&
                !represented.contains(session.id) &&
                (providers == null ||
                    providers.activeAgentById(session.agentId) != null))
              (session: session, reply: null),
        ];
        final projectDirectories = oxProjectDirectoryLabels(
          sessions.map((entry) => entry.session.desktopDirectory),
        );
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
              _conversation(
                runtime,
                entry.session,
                entry.reply,
                projectDirectories,
                reconnect:
                    providers != null &&
                        runtime.terminalReconnectTarget(entry.session.id) !=
                            null
                    ? () =>
                          _reconnectTerminal(providers, runtime, entry.session)
                    : null,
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

  String _terminalSubtitle(
    OxChatSessionMeta session,
    Map<String, String> projectDirectories,
  ) {
    final directory = session.desktopDirectory.trim();
    final project = projectDirectories[directory] ?? directory;
    final model = session.desktopModel.isEmpty
        ? 'CLI 默认模型'
        : session.desktopModel;
    return [
      if (project.isNotEmpty) project,
      '${oxHarnessLabel(session.desktopHarness)} · $model',
    ].join('\n');
  }

  Widget _conversation(
    OxChatRuntimeController runtime,
    OxChatSessionMeta session,
    OxChatMessage? reply,
    Map<String, String> projectDirectories, {
    required VoidCallback? reconnect,
  }) {
    final t = OxThemeScope.of(context);
    final (label, tone) = switch (reply?.deliveryState) {
      null => ('已接入', OxBadgeTone.neutral),
      'streaming' when reply?.approvalStatus == OxApprovalStatus.pending => (
        '等待审批',
        OxBadgeTone.warning,
      ),
      'streaming' => ('进行中', OxBadgeTone.accent),
      'interrupted'
          when reply != null &&
              runtime.terminalReplyNeedsResume(session, reply) =>
        ('待续收', OxBadgeTone.warning),
      'interrupted' => ('已中断', OxBadgeTone.warning),
      'failed' => ('失败', OxBadgeTone.danger),
      'sent' => ('已完成', OxBadgeTone.success),
      _ => ('已记录', OxBadgeTone.neutral),
    };
    final terminal = session.desktopHarness.isNotEmpty;
    final bodySize = t.typography.body.fontSize ?? 16.0;
    final stackStatus =
        terminal &&
        MediaQuery.textScalerOf(context).scale(bodySize) > bodySize * 1.4;
    final badge = OxBadge(label: label, tone: tone);
    final authority = Uri.tryParse(reply?.remoteOrigin ?? '')?.authority ?? '';
    final address = terminal && authority.isNotEmpty
        ? '${reply?.remoteReceivedViaBackup == true ? '备用接收地址' : '接收地址'} $authority'
        : null;
    final openReply = widget.onOpen;
    final openSession = widget.onOpenSession;
    final onTap = openReply != null && reply != null
        ? () => openReply((
            session: session.id,
            agent: session.agentId,
            message: reply.id,
            turn: reply.turnId,
          ))
        : openSession == null
        ? null
        : () => openSession(session.id);
    final actions = [
      if (reply != null &&
          (runtime.canIssueWatch(session.id, reply.id) ||
              runtime.issuedWatchCode(session.id, reply.id) != null))
        OxButton(
          label: '本轮观看码',
          size: OxButtonSize.compact,
          tone: OxButtonTone.ghost,
          onPressed: () =>
              showTurnWatchCode(context, runtime, session.id, reply.id),
        ),
      if (reconnect != null)
        OxButton(
          label: '更换电脑连接',
          size: OxButtonSize.compact,
          tone: OxButtonTone.ghost,
          onPressed: reconnect,
        ),
    ];
    return OxCard(
      key: ValueKey(session.id),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxListTile(
            title: session.title,
            wrapTitle: terminal,
            subtitle: terminal
                ? _terminalSubtitle(session, projectDirectories)
                : [
                    if (reply != null) oxHarnessLabel(reply.backend),
                    if (authority.isNotEmpty) authority,
                  ].join(' · '),
            fullWidthSubtitle: terminal,
            subtitleMaxLines: terminal ? null : 3,
            trailing: stackStatus ? null : badge,
            showDivider: false,
            showChevron: onTap != null,
            onTap: onTap,
          ),
          if (stackStatus || address != null || actions.isNotEmpty)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                16,
                0,
                t.spacing.sm,
                t.spacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (stackStatus) ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: badge,
                    ),
                    SizedBox(height: t.spacing.xs),
                  ],
                  if (address != null)
                    Tooltip(
                      message: address,
                      child: Text(
                        address,
                        style: t.typography.bodyMuted,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (actions.isNotEmpty)
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: t.spacing.xs,
                      children: actions,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
