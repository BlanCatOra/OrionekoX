import 'package:material_ui/material_ui.dart';

class RisographHeader extends StatelessWidget {
  const RisographHeader({
    super.key,
    required this.weatherText,
    required this.agentCount,
    required this.onSwitchAgent,
  });

  final String weatherText;
  final int agentCount;
  final VoidCallback onSwitchAgent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          '11.14  /  $weatherText',
          style: const TextStyle(
            fontFamily: 'IBM Plex Sans',
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF9EA4B8),
          ),
        ),
        GestureDetector(
          onTap: onSwitchAgent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF1D202B),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFF33384A),
                width: 1,
              ),
            ),
            child: Text(
              '$agentCount 个智能体',
              style: const TextStyle(
                fontFamily: 'IBM Plex Sans',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFFF2EFE9),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
