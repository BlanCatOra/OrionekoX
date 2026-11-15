import 'package:material_ui/material_ui.dart';

class PaperInkAgentData {
  const PaperInkAgentData({
    required this.id,
    required this.name,
    required this.initials,
    required this.model,
    required this.statusLabel,
    required this.isActive,
    required this.inheritsGlobalModel,
    required this.persona,
    required this.tools,
    required this.memoryScope,
  });

  final String id;
  final String name;
  final String initials;
  final String model;
  final String statusLabel;
  final bool isActive;
  final bool inheritsGlobalModel;
  final String persona;
  final List<String> tools;
  final String memoryScope;
}

class PaperInkAgentRow extends StatelessWidget {
  const PaperInkAgentRow({
    super.key,
    required this.agent,
    required this.onTap,
  });

  final PaperInkAgentData agent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? const Color(0xFFEBE6DC) : const Color(0xFF1C1B18);
    final muted = ink.withValues(alpha: 0.6);

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: ink.withValues(alpha: 0.14)),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ink, width: 1.2),
              ),
              child: Text(
                agent.initials,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    agent.name,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${agent.model} · ${agent.inheritsGlobalModel ? "继承全局" : "独立覆盖"}',
                    style: TextStyle(fontSize: 12.5, color: muted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                border: Border.all(
                  color: agent.isActive ? ink : muted,
                  width: 0.9,
                ),
              ),
              child: Text(
                agent.statusLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  color: agent.isActive ? ink : muted,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text('›', style: TextStyle(fontSize: 20, color: muted)),
          ],
        ),
      ),
    );
  }
}
