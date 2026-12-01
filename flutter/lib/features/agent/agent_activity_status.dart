import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/harness/harness.dart'
    show OxGuiActivityStatus, OxGuiActivityTurn, OxGuiApprovalOrigin;
import 'package:orionekox/core/services/harness/ox_gui_activity_monitor.dart';
import 'package:orionekox/core/widgets/ox_motion.dart' show OxSkeletonShimmer;

IconData oxAgentActivityIcon(OxAgentActivityKind kind) => switch (kind) {
  OxAgentActivityKind.reading => Icons.menu_book_outlined,
  OxAgentActivityKind.publishing => Icons.insert_drive_file_outlined,
  OxAgentActivityKind.diary => Icons.edit_note_rounded,
  OxAgentActivityKind.memory => Icons.auto_awesome_outlined,
};

IconData oxAgentRequestIcon(OxAgentRequestKind kind) => switch (kind) {
  OxAgentRequestKind.answer => Icons.chat_bubble_outline_rounded,
  OxAgentRequestKind.selection => Icons.checklist_rounded,
  OxAgentRequestKind.connection => Icons.link_rounded,
  OxAgentRequestKind.credential => Icons.key_outlined,
  OxAgentRequestKind.approval => Icons.check_circle_outline_rounded,
};

String oxAgentRequestLabel(OxAgentRequest request) {
  final subject = request.subject?.trim();
  if (subject == null || subject.isEmpty) return request.kind.label;
  return switch (request.kind) {
    OxAgentRequestKind.connection ||
    OxAgentRequestKind.credential => '${request.kind.label} $subject',
    _ => '${request.kind.label} · $subject',
  };
}

IconData _stageIcon(OxAgentTaskStage? stage, IconData fallback) =>
    switch (stage) {
      OxAgentTaskStage.thinking => Icons.auto_awesome_outlined,
      OxAgentTaskStage.tool => Icons.build_outlined,
      OxAgentTaskStage.responding => Icons.short_text_rounded,
      null => fallback,
    };

IconData oxAgentRemotePhaseIcon(
  OxAgentRemotePhase phase, {
  OxAgentTaskStage? stage,
}) => switch (phase) {
  OxAgentRemotePhase.connecting => Icons.link_rounded,
  OxAgentRemotePhase.running => _stageIcon(
    stage,
    Icons.desktop_windows_outlined,
  ),
  OxAgentRemotePhase.awaitingApproval => Icons.check_circle_outline_rounded,
  OxAgentRemotePhase.reconnecting => Icons.sync_rounded,
  OxAgentRemotePhase.waitingToResume => Icons.pause_circle_outline_rounded,
};

String oxAgentConversationTaskLabel(OxAgentConversationTask task) =>
    task.stage?.label ??
    switch (task.source) {
      OxAgentConversationSource.api => '等待回复',
      OxAgentConversationSource.ubuntu => '本机正在执行',
    };

IconData oxAgentConversationSourceIcon(
  OxAgentConversationSource source, {
  OxAgentTaskStage? stage,
}) => _stageIcon(stage, switch (source) {
  OxAgentConversationSource.api => Icons.chat_bubble_outline_rounded,
  OxAgentConversationSource.ubuntu => Icons.terminal_rounded,
});

String _desktopRunningLabel(OxAgentTaskStage? stage) =>
    stage == null ? OxAgentRemotePhase.running.label : '电脑${stage.label}';

String oxAgentRemoteTaskLabel(OxAgentRemoteTask task) =>
    task.phase == OxAgentRemotePhase.running
    ? _desktopRunningLabel(task.stage)
    : task.phase.label;

(String, IconData) oxAgentSharedTaskStatus(
  OxGuiActivitySourceState state,
  OxGuiActivityTurn? turn,
) => switch (state) {
  OxGuiActivitySourceState.connecting => ('正在连接电脑', Icons.link_rounded),
  OxGuiActivitySourceState.offline => ('电脑连接中断', Icons.sync_rounded),
  OxGuiActivitySourceState.unavailable => ('共享不可用', Icons.link_off_rounded),
  OxGuiActivitySourceState.unsupported => (
    '暂不支持进度',
    Icons.desktop_windows_outlined,
  ),
  OxGuiActivitySourceState.live => switch (turn?.status) {
    null => ('电脑暂无任务', Icons.desktop_windows_outlined),
    OxGuiActivityStatus.running => (
      _desktopRunningLabel(turn?.stage),
      _stageIcon(turn?.stage, Icons.desktop_windows_outlined),
    ),
    OxGuiActivityStatus.waitingForApproval => (
      switch ((turn!.canApprove, turn.approvalOrigin)) {
        (true, _) => '等你确认',
        (false, OxGuiApprovalOrigin.phone) => '请在发起设备审批',
        _ => '请在电脑审批',
      },
      Icons.check_circle_outline_rounded,
    ),
    OxGuiActivityStatus.stopping => (
      '电脑任务停止中',
      Icons.pause_circle_outline_rounded,
    ),
    OxGuiActivityStatus.completed => ('电脑任务已完成', Icons.task_alt_rounded),
    OxGuiActivityStatus.failed => ('电脑任务失败', Icons.error_outline_rounded),
    OxGuiActivityStatus.stopped => ('电脑任务已停止', Icons.stop_circle_outlined),
  },
};

class AgentActivityStatus extends StatelessWidget {
  const AgentActivityStatus({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.running = false,
    this.fitTitle = false,
    this.compact = false,
    this.semanticLabel,
    this.foregroundColor,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool running;
  final bool fitTitle;
  final bool compact;
  final String? semanticLabel;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final ink = foregroundColor ?? tokens.colors.contentPrimary;
    final style = tokens.typography.label.copyWith(
      color: ink,
    );
    final text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final label = running
        ? OxSkeletonShimmer(
            period: const Duration(milliseconds: 1250),
            pauseBetweenSweeps: const Duration(milliseconds: 1900),
            baseColor: ink,
            highlightColor: foregroundColor == null
                ? tokens.colors.accentInk
                : Color.lerp(ink, tokens.colors.accentInk, 0.28)!,
            child: text,
          )
        : text;
    final spoken = semanticLabel ?? title;
    return Semantics(
      label: spoken,
      button: true,
      liveRegion: true,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: spoken,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: tokens.radius.controlBorderRadius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: foregroundColor ?? tokens.colors.brandPrimary,
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: fitTitle
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: label,
                            )
                          : label,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
