import 'package:material_ui/material_ui.dart';

class RisographModuleEntry {
  const RisographModuleEntry({
    required this.title,
    required this.meta,
    required this.onTap,
  });

  final String title;
  final String meta;
  final VoidCallback onTap;
}

class RisographModuleList extends StatelessWidget {
  const RisographModuleList({
    super.key,
    required this.recentTrack,
    required this.terminalStatus,
    required this.entries,
  });

  final String recentTrack;
  final String terminalStatus;
  final List<RisographModuleEntry> entries;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            _InkChip(
              text: '在听 · $recentTrack',
              accentColor: const Color(0xFF5CE0B8),
            ),
            _InkChip(
              text: '终端 · $terminalStatus',
              accentColor: const Color(0xFFFF6B5B),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Text(
          '工作台索引',
          style: TextStyle(
            fontFamily: 'IBM Plex Sans',
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Color(0xFFF2EFE9),
          ),
        ),
        const SizedBox(height: 10),
        for (final RisographModuleEntry item in entries)
          GestureDetector(
            onTap: item.onTap,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: Color(0xFF262A38), width: 1),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontFamily: 'IBM Plex Sans',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFF2EFE9),
                    ),
                  ),
                  Text(
                    item.meta,
                    style: const TextStyle(
                      fontFamily: 'IBM Plex Sans',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF9EA4B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _InkChip extends StatelessWidget {
  const _InkChip({
    required this.text,
    required this.accentColor,
  });

  final String text;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1D202B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accentColor, width: 1),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: 'IBM Plex Sans',
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: Color(0xFFF2EFE9),
        ),
      ),
    );
  }
}
