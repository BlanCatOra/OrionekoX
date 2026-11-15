import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class WallpaperPanel extends StatelessWidget {
  const WallpaperPanel({
    super.key,
    required this.config,
    required this.onChanged,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;

  static const List<String> _presets = <String>[
    '宣纸纹理',
    '深空极光',
    '墨韵云雾',
    '纯色无图',
  ];

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('壁纸与裁切', style: t.typography.sectionTitle)),
              OxButton(
                label: '从相册选图',
                tone: OxButtonTone.ghost,
                onPressed: () => onChanged(
                  config.copyWith(
                    wallpaperPreset: '相册自选',
                    customWallpaperPath: '/storage/DCIM/custom_bg.jpg',
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: _presets.map((p) {
              return OxButton(
                label: p,
                tone: config.wallpaperPreset == p
                    ? OxButtonTone.primary
                    : OxButtonTone.secondary,
                onPressed: () => onChanged(config.copyWith(wallpaperPreset: p)),
              );
            }).toList(),
          ),
          if (config.customWallpaperPath != null) ...[
            SizedBox(height: sp.xs),
            Text(
              '已选图片：${config.customWallpaperPath}',
              style: t.typography.topBarSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          SizedBox(height: sp.sm),
          Text('裁切区域', style: t.typography.label),
          SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.sm,
            children: OxWallpaperCropMode.values.map((mode) {
              final label = switch (mode) {
                OxWallpaperCropMode.center => '居中裁切',
                OxWallpaperCropMode.topFocus => '顶部对齐',
                OxWallpaperCropMode.fullFit => '完整适应',
              };
              return OxButton(
                label: label,
                tone: config.wallpaperCrop == mode
                    ? OxButtonTone.primary
                    : OxButtonTone.ghost,
                onPressed: () => onChanged(config.copyWith(wallpaperCrop: mode)),
              );
            }).toList(),
          ),
          SizedBox(height: sp.sm),
          Text('按页面覆盖', style: t.typography.label),
          SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.sm,
            children: <String>['全局生效', '仅首页与对话', '按页面独立'].map((scope) {
              return OxButton(
                label: scope,
                tone: config.wallpaperPageOverride == scope
                    ? OxButtonTone.primary
                    : OxButtonTone.ghost,
                onPressed: () =>
                    onChanged(config.copyWith(wallpaperPageOverride: scope)),
              );
            }).toList(),
          ),
          SizedBox(height: sp.sm),
          Text('模糊强度：${config.wallpaperBlur.round()}', style: t.typography.label),
          Slider(
            value: config.wallpaperBlur,
            min: 0,
            max: 40,
            activeColor: t.colors.accent,
            onChanged: (v) => onChanged(config.copyWith(wallpaperBlur: v)),
          ),
          Text('暗化遮罩：${(config.wallpaperDim * 100).round()}%',
              style: t.typography.label),
          Slider(
            value: config.wallpaperDim,
            min: 0,
            max: 0.8,
            activeColor: t.colors.accent,
            onChanged: (v) => onChanged(config.copyWith(wallpaperDim: v)),
          ),
        ],
      ),
    );
  }
}
