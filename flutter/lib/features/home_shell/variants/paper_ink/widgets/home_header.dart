import 'package:material_ui/material_ui.dart';

class PaperInkHeader extends StatelessWidget {
  const PaperInkHeader({
    super.key,
    required this.dateLabel,
    required this.agentCount,
    required this.onSwitchAgent,
  });

  final String dateLabel;
  final int agentCount;
  final VoidCallback onSwitchAgent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              dateLabel,
              style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Color(0xFF9A9388),
                letterSpacing: 0.2,
              ),
            ),
            GestureDetector(
              onTap: onSwitchAgent,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Text(
                  '切换智能体 ($agentCount)',
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFFEAE5DC),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          height: 1,
          color: const Color(0xFF2B2823),
        ),
      ],
    );
  }
}
