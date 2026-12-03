import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

enum WallpaperPreset {
  paper('纸张纹理', ['', 'warmPaper', '宣纸纹理', '星仪素纸']),
  darkGradient('深色渐变', ['深空极光']),
  grayTexture('浅灰纹理', ['墨韵云雾']),
  blueFluted('蓝色棱纹'),
  solid('纯色无图', ['纯色无背景']);

  const WallpaperPreset(this.label, [this._aliases = const []]);

  final String label;
  final List<String> _aliases;

  static WallpaperPreset? fromLabel(String name) {
    final value = name.trim();
    for (final preset in values) {
      if (preset.label == value || preset._aliases.contains(value)) {
        return preset;
      }
    }
    return null;
  }

  List<Color> _sample(OxThemeTokens t) => switch (this) {
    paper =>
      t.brightness == Brightness.dark
          ? const [Color(0xFF35302B), Color(0xFF201E1B)]
          : const [Color(0xFFF6F1E6), Color(0xFFE7DEC9)],
    darkGradient => const [Color(0xFF1A2236), Color(0xFF0A0D14)],
    grayTexture =>
      t.brightness == Brightness.dark
          ? const [Color(0xFF424957), Color(0xFF2B3039)]
          : const [Color(0xFFE7EAEF), Color(0xFFD5DBE3)],
    blueFluted => const [Color(0xFF1E3A5F), Color(0xFF0F2038)],
    solid => [t.colors.canvas, t.colors.canvas],
  };
}

class WallpaperPresetGrid extends StatelessWidget {
  const WallpaperPresetGrid({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final WallpaperPreset? selected;
  final ValueChanged<WallpaperPreset> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final duration = OxMotionScope.of(context).microDuration;
    final gap = t.spacing.xs;
    final labelSize = t.typography.sp(12.5, max: 17);
    final labelWidth = MediaQuery.textScalerOf(context).scale(labelSize) * 4;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = math.max(110.0, labelWidth + 20);
        final columns = ((constraints.maxWidth + gap) / (minWidth + gap))
            .floor()
            .clamp(1, WallpaperPreset.values.length);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final preset in WallpaperPreset.values)
              SizedBox(
                width: width,
                child: _presetTile(t, preset, labelSize, duration),
              ),
          ],
        );
      },
    );
  }

  Widget _presetTile(
    OxThemeTokens t,
    WallpaperPreset preset,
    double labelSize,
    Duration duration,
  ) {
    final c = t.colors;
    final checked = selected == preset;
    final radius = t.radius.controlBorderRadius;
    void activate() => onSelected(preset);
    return Semantics(
      button: true,
      selected: checked,
      label: preset.label,
      onTap: activate,
      child: Material(
        color: c.surfaceElevated,
        animationDuration: duration,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: checked ? c.brandPrimary : c.borderDefault,
            width: checked ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          excludeFromSemantics: true,
          onTap: activate,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 28,
                    alignment: Alignment.topRight,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: preset._sample(t),
                      ),
                    ),
                    child: checked
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.accent,
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                Icons.check_rounded,
                                size: 12,
                                color: c.accentOn,
                              ),
                            ),
                          )
                        : null,
                  ),
                  SizedBox(height: t.spacing.xxs),
                  Text(
                    preset.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.label.copyWith(
                      fontSize: labelSize,
                      fontWeight: checked ? FontWeight.w600 : FontWeight.w500,
                      color: c.contentPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
