import 'package:material_ui/material_ui.dart';

class LiquidGlassModuleEntry {
  const LiquidGlassModuleEntry({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

class LiquidGlassModuleList extends StatelessWidget {
  const LiquidGlassModuleList({
    super.key,
    required this.entries,
    required this.recentTrack,
  });

  final List<LiquidGlassModuleEntry> entries;
  final String recentTrack;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF151D24),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF222E38),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (int i = 0; i < entries.length; i++) ...<Widget>[
            GestureDetector(
              onTap: entries[i].onTap,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      entries[i].title,
                      style: const TextStyle(
                        fontFamily: 'IBM Plex Sans',
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFFEAF1F5),
                      ),
                    ),
                    Text(
                      entries[i].subtitle,
                      style: const TextStyle(
                        fontFamily: 'IBM Plex Sans',
                        fontSize: 12,
                        color: Color(0xFF8FA1AE),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < entries.length - 1)
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 18),
                color: const Color(0xFF1F2A33),
              ),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            decoration: const BoxDecoration(
              color: Color(0xFF121920),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
            ),
            child: Text(
              '最近在听 · $recentTrack',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'IBM Plex Sans',
                fontSize: 12,
                color: Color(0xFF8FA1AE),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
