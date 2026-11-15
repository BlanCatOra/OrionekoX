import 'package:material_ui/material_ui.dart';

class LiquidGlassHeader extends StatelessWidget {
  const LiquidGlassHeader({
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
          '11月14日 · $weatherText',
          style: const TextStyle(
            fontFamily: 'IBM Plex Sans',
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Color(0xFFA8BAC6),
          ),
        ),
        GestureDetector(
          onTap: onSwitchAgent,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Text(
              '切换 ($agentCount)',
              style: const TextStyle(
                fontFamily: 'IBM Plex Sans',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF8AD1E6),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
