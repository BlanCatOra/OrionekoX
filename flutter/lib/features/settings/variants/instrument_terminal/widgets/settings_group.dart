import 'package:material_ui/material_ui.dart';
import 'settings_row.dart';

class TerminalSettingsGroup extends StatelessWidget {
  const TerminalSettingsGroup({
    super.key,
    required this.channel,
    required this.title,
    this.description,
    required this.items,
  });

  final String channel;
  final String title;
  final String? description;
  final List<TerminalSettingItem> items;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFE2E6E1) : const Color(0xFF141815);
    final line = fg.withValues(alpha: 0.18);

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 4),
      decoration: BoxDecoration(
        border: Border.all(color: line, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: fg.withValues(alpha: 0.05),
              border: Border(bottom: BorderSide(color: line, width: 1)),
            ),
            child: Row(
              children: [
                Text(
                  '[$channel]',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: fg.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                if (description != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      description!,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: fg.withValues(alpha: 0.52),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ...items.map((item) => TerminalSettingsRow(item: item)),
        ],
      ),
    );
  }
}
