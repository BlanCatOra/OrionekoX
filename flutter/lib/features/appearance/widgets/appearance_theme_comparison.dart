import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/widgets/appearance_typography_sample.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_preview.dart';
import 'package:ox_glass/ox_glass.dart' show OxGlassScope;

class AppearanceThemeComparison extends StatelessWidget {
  const AppearanceThemeComparison({
    super.key,
    required this.savedTokens,
    required this.savedConfig,
    required this.draftTokens,
    required this.draftConfig,
    this.draftWallpaper,
  });

  final OxThemeTokens savedTokens;
  final OxAppearanceConfig savedConfig;
  final OxThemeTokens draftTokens;
  final OxAppearanceConfig draftConfig;
  final OxWallpaperPhoto? draftWallpaper;

  double _sampleHeight(OxThemeTokens tokens, TextScaler scaler) {
    double lineHeight(TextStyle style) =>
        scaler.scale(style.fontSize ?? 15) * (style.height ?? 1.3);
    return lineHeight(tokens.typography.body) +
        lineHeight(tokens.typography.mono) +
        tokens.spacing.xs +
        2 * tokens.spacing.cardPadding;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final labelRoom = scaler.scale(16) + 28;
    final height = math.max(
      148.0,
      math.max(
            _sampleHeight(savedTokens, scaler),
            _sampleHeight(draftTokens, scaler),
          ) +
          labelRoom +
          44,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('外观对比', style: t.typography.sectionTitle),
        SizedBox(height: t.spacing.xs),
        SizedBox(
          height: height,
          child: OxImageCompare(
            semanticLabel: '已保存主题与草稿对比',
            beforeLabel: '已保存',
            afterLabel: '草稿',
            borderRadius: t.radius.controlBorderRadius,
            before: _AppearanceSample(
              tokens: savedTokens,
              config: savedConfig,
              labelRoom: labelRoom,
            ),
            after: _AppearanceSample(
              tokens: draftTokens,
              config: draftConfig,
              labelRoom: labelRoom,
              photo: draftWallpaper,
            ),
          ),
        ),
      ],
    );
  }
}

class _AppearanceSample extends StatelessWidget {
  const _AppearanceSample({
    required this.tokens,
    required this.config,
    required this.labelRoom,
    this.photo,
  });

  final OxThemeTokens tokens;
  final OxAppearanceConfig config;
  final double labelRoom;
  final OxWallpaperPhoto? photo;

  Widget _image(BuildContext context) {
    final preview = WallpaperPreview.fill(
      bytes: photo?.bytes,
      path: config.customWallpaperPath,
    );
    final blur = config.wallpaperBlur.clamp(0.0, 40.0);
    if (!OxGlassScope.allowsBlur(context) || blur <= 0.5) return preview;
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: blur,
        sigmaY: blur,
        tileMode: TileMode.clamp,
      ),
      child: preview,
    );
  }

  @override
  Widget build(BuildContext context) {
    final intensity = config.backgroundIntensity.clamp(0.0, 1.0);
    final hasImage =
        intensity > 0.01 &&
        (photo != null || (config.customWallpaperPath?.isNotEmpty ?? false));
    final dim = (config.wallpaperDim * 0.72).clamp(0.0, 0.8);
    return OxThemeScope(
      tokens: tokens,
      child: OxPaperBackdrop(
        intensity: intensity,
        preset: config.wallpaperPreset,
        dimOpacity: hasImage ? 0 : config.wallpaperDim,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasImage)
              Opacity(opacity: 0.95 * intensity, child: _image(context)),
            if (hasImage && dim > 0.005)
              ColoredBox(color: Colors.black.withValues(alpha: dim)),
            Padding(
              padding: EdgeInsets.fromLTRB(14, labelRoom, 14, 28),
              child: Center(
                child: const OxCard(
                  child: SizedBox(
                    width: double.infinity,
                    child: Center(
                      child: AppearanceTypographySample(
                        body: '把灵感写下来',
                        code: 'notes.add(entry);',
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  height: 4,
                  child: ColoredBox(color: tokens.colors.brandPrimary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
