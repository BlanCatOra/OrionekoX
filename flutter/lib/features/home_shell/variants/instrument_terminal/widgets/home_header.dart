import 'package:material_ui/material_ui.dart';
import 'home_background.dart';

class InstrumentHeader extends StatelessWidget {
  const InstrumentHeader({
    super.key,
    required this.agentCount,
    required this.onSwitchAgent,
  });

  final int agentCount;
  final VoidCallback onSwitchAgent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: InstrumentBackground.hairline, width: 1),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Expanded(
            child: Text(
            'ORIONEK0X // $agentCount AGENTS',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'IBM Plex Mono',
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: Color(0xFF7D8590),
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
            ),
          ),
          GestureDetector(
            onTap: onSwitchAgent,
            behavior: HitTestBehavior.opaque,
            child: const Text(
              '[SWITCH]',
              style: TextStyle(
                fontFamily: 'IBM Plex Mono',
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Color(0xFF56B6C2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
