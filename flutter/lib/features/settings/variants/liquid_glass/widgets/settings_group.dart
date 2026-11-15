import 'package:material_ui/material_ui.dart';
import 'settings_row.dart';
import 'package:ox_glass/ox_glass.dart';

class GlassSettingsGroup extends StatelessWidget {
  const GlassSettingsGroup({
    super.key,
    required this.title,
    this.subtitle,
    required this.items,
  });

  final String title;
  final String? subtitle;
  final List<GlassSettingItem> items;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : const Color(0xFF10141A);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: fg.withValues(alpha: 0.62),
                    ),
                  ),
              ],
            ),
          ),
          OxGlassSurface(
            blurSigma: 22,
            saturation: 1.35,
            borderRadius: BorderRadius.circular(20),
            tintColor: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.55),
            fallbackColor: isDark
                ? const Color(0xFF1E2430)
                : const Color(0xFFEAF0F6),
            borderColor: fg.withValues(alpha: 0.16),
            borderWidth: 1,
            innerHighlightColor: Colors.white.withValues(alpha: 0.28),
            tier: OxGlassBlurTier.staticBlur,
            child: Column(
              children: [
                for (int i = 0; i < items.length; i++) ...[
                  GlassSettingsRow(item: items[i]),
                  if (i < items.length - 1)
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: fg.withValues(alpha: 0.1),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
