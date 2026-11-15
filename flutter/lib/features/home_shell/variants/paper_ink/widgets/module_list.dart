import 'package:material_ui/material_ui.dart';

class PaperInkModuleItem {
  const PaperInkModuleItem({
    required this.title,
    required this.meta,
    required this.onTap,
  });

  final String title;
  final String meta;
  final VoidCallback onTap;
}

class PaperInkModuleList extends StatelessWidget {
  const PaperInkModuleList({
    super.key,
    required this.weatherText,
    required this.daysTogether,
    required this.recentTrack,
    required this.modules,
  });

  final String weatherText;
  final int daysTogether;
  final String recentTrack;
  final List<PaperInkModuleItem> modules;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 18,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              weatherText,
              style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 12,
                color: Color(0xFF9A9388),
              ),
            ),
            Text.rich(
              TextSpan(
                style: const TextStyle(
                  fontFamily: 'Lora',
                  fontSize: 15,
                  color: Color(0xFFEAE5DC),
                ),
                children: <InlineSpan>[
                  const TextSpan(text: '在一起 '),
                  TextSpan(
                    text: '$daysTogether',
                    style: const TextStyle(
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const TextSpan(text: ' 天'),
                ],
              ),
            ),
            Text(
              '在听 · $recentTrack',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 12,
                color: Color(0xFF9A9388),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(height: 1, color: const Color(0xFF2B2823)),
        for (final PaperInkModuleItem item in modules) ...<Widget>[
          GestureDetector(
            onTap: item.onTap,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFEAE5DC),
                    ),
                  ),
                  Text(
                    item.meta,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 12,
                      color: Color(0xFF9A9388),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(height: 1, color: const Color(0xFF23211D)),
        ],
      ],
    );
  }
}
