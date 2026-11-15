import 'package:material_ui/material_ui.dart';
import 'home_background.dart';

class InstrumentAgentFocus extends StatelessWidget {
  const InstrumentAgentFocus({
    super.key,
    required this.agentName,
    required this.runtimeTag,
    required this.messageCount,
    required this.memoryCount,
    required this.daysTogether,
    required this.onOpenSession,
  });

  final String agentName;
  final String runtimeTag;
  final int messageCount;
  final int memoryCount;
  final int daysTogether;
  final VoidCallback onOpenSession;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpenSession,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: InstrumentBackground.hairline, width: 1),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 10,
                  height: 2,
                  color: const Color(0xFF56B6C2),
                ),
                const SizedBox(width: 8),
                Text(
                  runtimeTag,
                  style: const TextStyle(
                    fontFamily: 'IBM Plex Mono',
                    fontSize: 11,
                    color: Color(0xFF56B6C2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              agentName,
              style: const TextStyle(
                fontFamily: 'IBM Plex Sans',
                fontSize: 24,
                fontWeight: FontWeight.w600,
                color: Color(0xFFE4E7EC),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'MSG $messageCount  /  MEM $memoryCount  /  UP ${daysTogether}D',
              style: const TextStyle(
                fontFamily: 'IBM Plex Mono',
                fontSize: 11,
                color: Color(0xFF7D8590),
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
