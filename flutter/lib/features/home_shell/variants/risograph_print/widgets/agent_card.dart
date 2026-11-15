import 'package:material_ui/material_ui.dart';

class RisographAgentCard extends StatelessWidget {
  const RisographAgentCard({
    super.key,
    required this.agentName,
    required this.daysTogether,
    required this.messageCount,
    required this.memoryCount,
    required this.onOpenSession,
  });

  final String agentName;
  final int daysTogether;
  final int messageCount;
  final int memoryCount;
  final VoidCallback onOpenSession;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpenSession,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            top: 5,
            left: 5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B5B),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 5, bottom: 5),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF1D202B),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFF2EFE9),
                  width: 1.5,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF5CE0B8),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '在一起 $daysTogether 天',
                      style: const TextStyle(
                        fontFamily: 'IBM Plex Sans',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF14161E),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    agentName,
                    style: const TextStyle(
                      fontFamily: 'IBM Plex Sans',
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: Color(0xFFF2EFE9),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$messageCount 条消息  ·  $memoryCount 条记忆',
                    style: const TextStyle(
                      fontFamily: 'IBM Plex Sans',
                      fontSize: 12,
                      color: Color(0xFFB5BACB),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
