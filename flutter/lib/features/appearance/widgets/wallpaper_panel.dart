import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class WallpaperPanel extends StatelessWidget {
  const WallpaperPanel({
    super.key,
    required this.config,
    required this.onChanged,
    this.filePicker,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;
  final OxFilePickerService? filePicker;

  static const List<String> _presets = <String>['宣纸纹理', '深空极光', '墨韵云雾', '纯色无图'];

  Future<void> _pickWallpaperImage(BuildContext context) async {
    final picker = filePicker ?? OxFilePickerService(useDesktopPicker: false);
    final result = await picker.pickFiles(allowMultiple: false);
    if (!context.mounted) return;

    switch (result.outcome) {
      case OxPickOutcome.selected:
        if (result.files.isEmpty) return;
        final pickedPath = result.files.first.path;
        final check = OxSkinAssetAuditor.checkWallpaperFile(pickedPath);
        if (!check.available) {
          OxToast.show(context, check.message);
          return;
        }
        onChanged(
          config.copyWith(
            wallpaperPreset: '相册自选',
            customWallpaperPath: pickedPath,
            extensions: <String, dynamic>{
              ...config.extensions,
              'unavailableWallpaperImage': null,
            },
          ),
        );
      case OxPickOutcome.cancelled:
        if (result.message != null && result.message!.isNotEmpty) {
          OxToast.show(context, result.message!);
        }
      case OxPickOutcome.permissionDenied:
      case OxPickOutcome.overSizeLimit:
      case OxPickOutcome.error:
        OxToast.show(context, result.message ?? '选择背景图片失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    final customPath = config.customWallpaperPath;
    final customNotice = (customPath != null && customPath.isNotEmpty)
        ? OxSkinAssetAuditor.checkWallpaperFile(customPath)
        : null;
    final unavailableImportedWallpaper = config
        .extensions['unavailableWallpaperImage']
        ?.toString();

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
                onPressed: () => _pickWallpaperImage(context),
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
                tone: config.wallpaperPreset == p && customPath == null
                    ? OxButtonTone.primary
                    : OxButtonTone.secondary,
                onPressed: () => onChanged(
                  config.copyWith(
                    wallpaperPreset: p,
                    clearCustomWallpaperPath: true,
                    extensions: <String, dynamic>{
                      ...config.extensions,
                      'unavailableWallpaperImage': null,
                    },
                  ),
                ),
              );
            }).toList(),
          ),
          if (customNotice != null) ...[
            SizedBox(height: sp.xs),
            Text(
              customNotice.available
                  ? '已选图片：${customNotice.requested}'
                  : customNotice.message,
              key: const ValueKey<String>('ox_wallpaper_file_status'),
              style: t.typography.topBarSubtitle.copyWith(
                color: customNotice.available
                    ? t.colors.inkSecondary
                    : t.colors.warning,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ] else if (unavailableImportedWallpaper != null &&
              unavailableImportedWallpaper.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            Text(
              '导入壁纸不可用（$unavailableImportedWallpaper），已回退至 ${config.wallpaperPreset}',
              key: const ValueKey<String>('ox_wallpaper_fallback_status'),
              style: t.typography.topBarSubtitle.copyWith(
                color: t.colors.warning,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          SizedBox(height: sp.sm),
          Text('裁切区域', style: t.typography.label),
          SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.xs,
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
                onPressed: () =>
                    onChanged(config.copyWith(wallpaperCrop: mode)),
              );
            }).toList(),
          ),
          SizedBox(height: sp.sm),
          Text('按页面覆盖', style: t.typography.label),
          SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.xs,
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
          Text(
            '背景强度：${(config.backgroundIntensity * 100).round()}%',
            style: t.typography.label,
          ),
          Slider(
            key: const ValueKey<String>('ox_slider_bg_intensity'),
            value: config.backgroundIntensity.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            activeColor: t.colors.accent,
            onChanged: (v) =>
                onChanged(config.copyWith(backgroundIntensity: v)),
          ),
          Text(
            '模糊强度：${config.wallpaperBlur.round()}',
            style: t.typography.label,
          ),
          Slider(
            key: const ValueKey<String>('ox_slider_wallpaper_blur'),
            value: config.wallpaperBlur.clamp(0.0, 40.0),
            min: 0,
            max: 40,
            activeColor: t.colors.accent,
            onChanged: (v) => onChanged(config.copyWith(wallpaperBlur: v)),
          ),
          Text(
            '暗化遮罩：${(config.wallpaperDim * 100).round()}%',
            style: t.typography.label,
          ),
          Slider(
            key: const ValueKey<String>('ox_slider_wallpaper_dim'),
            value: config.wallpaperDim.clamp(0.0, 1.0),
            min: 0,
            max: 1.0,
            activeColor: t.colors.accent,
            onChanged: (v) => onChanged(config.copyWith(wallpaperDim: v)),
          ),
        ],
      ),
    );
  }
}
