import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_preset_grid.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_preview.dart';

class WallpaperPanel extends StatefulWidget {
  const WallpaperPanel({
    super.key,
    required this.config,
    required this.onChanged,
    this.filePicker,
    this.photo,
    this.onPhoto,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;
  final OxFilePickerService? filePicker;
  final OxWallpaperPhoto? photo;
  final ValueChanged<OxWallpaperPhoto>? onPhoto;

  @override
  State<WallpaperPanel> createState() => _WallpaperPanelState();
}

class _WallpaperPanelState extends State<WallpaperPanel> {
  bool _picking = false;

  Future<void> _pickWallpaperImage() async {
    if (_picking) return;
    final draft = widget.config;
    setState(() => _picking = true);
    try {
      final picked = await OxWallpaperPhoto.pick(
        widget.filePicker ?? OxFilePickerService(),
      );
      if (!mounted || picked == null || !identical(widget.config, draft)) {
        return;
      }
      final select = widget.onPhoto;
      if (select != null) {
        select(picked);
      } else {
        widget.onChanged(
          draft.copyWith(
            wallpaperPreset: '相册自选',
            customWallpaperPath: picked.sourcePath,
          ),
        );
      }
    } on FormatException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } catch (_) {
      if (mounted) OxToast.show(context, '无法读取所选图片。');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final onChanged = widget.onChanged;
    final photo = widget.photo;
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    final customPath = config.customWallpaperPath ?? '';
    final hasCustom = customPath.isNotEmpty;
    final customNotice = (photo == null && hasCustom)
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
              Expanded(child: Text('背景与壁纸', style: t.typography.sectionTitle)),
              OxButton(
                label: '从相册选图',
                tone: OxButtonTone.ghost,
                onPressed: _picking ? null : _pickWallpaperImage,
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          WallpaperPresetGrid(
            selected: photo != null || hasCustom
                ? null
                : WallpaperPreset.fromLabel(config.wallpaperPreset),
            onSelected: (preset) => onChanged(
              config.copyWith(
                wallpaperPreset: preset.label,
                clearCustomWallpaperPath: true,
                extensions: <String, dynamic>{
                  ...config.extensions,
                  'unavailableWallpaperImage': null,
                },
              ),
            ),
          ),
          if (photo != null || customNotice?.available == true) ...[
            SizedBox(height: sp.sm),
            WallpaperPreview(bytes: photo?.bytes, path: customPath),
          ],
          if (photo != null) ...[
            SizedBox(height: sp.xs),
            Text(
              '已选图片：${photo.name}',
              key: const ValueKey('ox_wallpaper_file_status'),
              style: t.typography.topBarSubtitle,
            ),
          ] else if (customNotice != null) ...[
            SizedBox(height: sp.xs),
            Text(
              customNotice.available ? '自定义图片' : customNotice.message,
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
          SizedBox(height: sp.md),
          Text('作用范围', style: t.typography.label),
          SizedBox(height: sp.xs),
          OxSegmentedControl<String>(
            items: const <OxSegmentItem<String>>[
              OxSegmentItem(value: '全局生效', label: '全局生效'),
              OxSegmentItem(value: '仅对话页', label: '仅对话页'),
            ],
            selectedValue: config.wallpaperPageOverride == '仅对话页' ||
                    config.wallpaperPageOverride == '仅首页与对话'
                ? '仅对话页'
                : '全局生效',
            onChanged: (scope) =>
                onChanged(config.copyWith(wallpaperPageOverride: scope)),
          ),
          SizedBox(height: sp.md),
          OxParameterSlider(
            sliderKey: const ValueKey<String>('ox_slider_bg_intensity'),
            label: '背景强度',
            value: config.backgroundIntensity.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            defaultValue: 1.0,
            formatValue: (v) => '${(v * 100).round()}%',
            lowHint: '0%',
            highHint: '100%',
            onChanged: (v) =>
                onChanged(config.copyWith(backgroundIntensity: v)),
          ),
          SizedBox(height: sp.xs),
          OxParameterSlider(
            sliderKey: const ValueKey<String>('ox_slider_wallpaper_blur'),
            label: '模糊强度',
            value: config.wallpaperBlur.clamp(0.0, 40.0),
            min: 0,
            max: 40,
            defaultValue: 0.0,
            formatValue: (v) => v.round().toString(),
            lowHint: '0',
            highHint: '40',
            onChanged: (v) => onChanged(config.copyWith(wallpaperBlur: v)),
          ),
          SizedBox(height: sp.xs),
          OxParameterSlider(
            sliderKey: const ValueKey<String>('ox_slider_wallpaper_dim'),
            label: '暗化遮罩',
            value: config.wallpaperDim.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            defaultValue: 0.0,
            formatValue: (v) => '${(v * 100).round()}%',
            lowHint: '0%',
            highHint: '100%',
            onChanged: (v) => onChanged(config.copyWith(wallpaperDim: v)),
          ),
        ],
      ),
    );
  }
}
