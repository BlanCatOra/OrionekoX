import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';

IconData oxAgentActivityIcon(OxAgentActivityKind kind) => switch (kind) {
  OxAgentActivityKind.reading => Icons.menu_book_outlined,
  OxAgentActivityKind.publishing => Icons.insert_drive_file_outlined,
  OxAgentActivityKind.diary => Icons.edit_note_rounded,
  OxAgentActivityKind.memory => Icons.auto_awesome_outlined,
};

IconData oxAgentRequestIcon(OxAgentRequestKind kind) => switch (kind) {
  OxAgentRequestKind.answer => Icons.chat_bubble_outline_rounded,
  OxAgentRequestKind.connection => Icons.link_rounded,
  OxAgentRequestKind.credential => Icons.key_outlined,
  OxAgentRequestKind.approval => Icons.check_circle_outline_rounded,
};

IconData oxAgentRemotePhaseIcon(OxAgentRemotePhase phase) => switch (phase) {
  OxAgentRemotePhase.connecting => Icons.link_rounded,
  OxAgentRemotePhase.running => Icons.desktop_windows_outlined,
  OxAgentRemotePhase.awaitingApproval => Icons.check_circle_outline_rounded,
  OxAgentRemotePhase.reconnecting => Icons.sync_rounded,
  OxAgentRemotePhase.waitingToResume => Icons.pause_circle_outline_rounded,
};

class AgentActivityStatus extends StatelessWidget {
  const AgentActivityStatus({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final style = tokens.typography.label.copyWith(
      color: tokens.colors.contentPrimary,
    );
    return Semantics(
      label: title,
      button: true,
      liveRegion: true,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: title,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: tokens.radius.controlBorderRadius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: tokens.colors.brandPrimary),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
