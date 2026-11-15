import 'package:material_ui/material_ui.dart';
import 'home_background.dart';

class InstrumentModuleRow {
  const InstrumentModuleRow({
    required this.label,
    required this.value,
    required this.active,
    required this.onTap,
  });

  final String label;
  final String value;
  final bool active;
  final VoidCallback onTap;
}

class InstrumentModuleList extends StatelessWidget {
  const InstrumentModuleList({
    super.key,
    required this.rows,
    required this.weatherText,
    required this.recentTrack,
  });

  final List<InstrumentModuleRow> rows;
  final String weatherText;
  final String recentTrack;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final InstrumentModuleRow row in rows)
          GestureDetector(
            onTap: row.onTap,
            behavior: HitTestBehavior.opaque,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: InstrumentBackground.hairline, width: 1),
                ),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: row.active
                          ? const Color(0xFF56B6C2)
                          : const Color(0xFF4B525E),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      row.label,
                      style: const TextStyle(
                        fontFamily: 'IBM Plex Sans',
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFFE4E7EC),
                      ),
                    ),
                  ),
                  Text(
                    row.value,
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
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'ENV  $weatherText',
                style: const TextStyle(
                  fontFamily: 'IBM Plex Mono',
                  fontSize: 11,
                  color: Color(0xFF7D8590),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'AUD  $recentTrack',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'IBM Plex Mono',
                  fontSize: 11,
                  color: Color(0xFF7D8590),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
