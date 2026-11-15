import 'package:material_ui/material_ui.dart';
import 'settings_row.dart';

class PaperInkSettingsGroup extends StatelessWidget {
  const PaperInkSettingsGroup({
    super.key,
    required this.indexLabel,
    required this.title,
    this.subtitle,
    required this.items,
  });

  final String indexLabel;
  final String title;
  final String? subtitle;
  final List<PaperInkSettingItem> items;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? const Color(0xFFEBE6DC) : const Color(0xFF1C1B18);
    final muted = ink.withValues(alpha: 0.6);

    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      indexLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: muted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                ],
                const SizedBox(height: 10),
                Container(height: 1.5, color: ink),
              ],
            ),
          ),
          ...items.map((e) => PaperInkSettingsRow(item: e)),
        ],
      ),
    );
  }
}
