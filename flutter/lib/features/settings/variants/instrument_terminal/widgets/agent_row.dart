import 'package:material_ui/material_ui.dart';

class TerminalAgentData {
  const TerminalAgentData({
    required this.pid,
    required this.name,
    required this.model,
    required this.state,
    required this.isOnline,
    required this.isOverridden,
    required this.persona,
    required this.memoryScope,
  });

  final String pid;
  final String name;
  final String model;
  final String state;
  final bool isOnline;
  final bool isOverridden;
  final String persona;
  final String memoryScope;
}

class TerminalAgentRow extends StatelessWidget {
  const TerminalAgentRow({
    super.key,
    required this.agent,
    required this.onTap,
  });

  final TerminalAgentData agent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFE2E6E1) : const Color(0xFF141815);
    final accent = isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E);
    final muted = fg.withValues(alpha: 0.5);

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: fg.withValues(alpha: 0.14)),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(
                  color: agent.isOnline ? accent : muted,
                  width: 1,
                ),
              ),
              child: Text(
                agent.pid,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: agent.isOnline ? accent : muted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    agent.name,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  Text(
                    '${agent.model} · ${agent.isOverridden ? "OVERRIDE" : "INHERIT"}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              agent.state,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                color: agent.isOnline ? accent : muted,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '[→]',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
