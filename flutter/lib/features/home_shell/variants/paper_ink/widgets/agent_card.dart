import 'package:material_ui/material_ui.dart';

class PaperInkAgentCard extends StatelessWidget {
  const PaperInkAgentCard({
    super.key,
    required this.agentName,
    required this.roleSummary,
    required this.lastExcerpt,
    required this.messageCount,
    required this.memoryCount,
    required this.onOpenSession,
  });

  final String agentName;
  final String roleSummary;
  final String lastExcerpt;
  final int messageCount;
  final int memoryCount;
  final VoidCallback onOpenSession;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpenSession,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        decoration: BoxDecoration(
          color: const Color(0xFF1F1D1A),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFF2E2B26),
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFFD97757),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  roleSummary,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF9A9388),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              agentName,
              style: const TextStyle(
                fontFamily: 'Lora',
                fontSize: 26,
                fontWeight: FontWeight.w500,
                color: Color(0xFFEAE5DC),
                height: 1.2,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              lastExcerpt,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Lora',
                fontSize: 15,
                color: Color(0xFFC5BEB2),
                height: 1.55,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              '$messageCount 条消息 · $memoryCount 条记忆',
              style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Color(0xFF9A9388),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
