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

  static const List<String> _presets = <String>[
    '纸张纹理',
    '深色渐变',
    '浅灰纹理',
    '纯色无图',
  ];

  static String _normalizePresetLabel(String raw) {
    return switch (raw) {
      'warmPaper' || '宣纸纹理' => '纸张纹理',
      '深空极光' => '深色渐变',
      '墨韵云雾' => '浅灰纹理',
      _ => raw,
    };
  }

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
              Expanded(child: Text('背景与壁纸', style: t.typography.sectionTitle)),
              OxButton(
                label: '从相册选图',
                tone: OxButtonTone.ghost,
                onPressed: () => _pickWallpaperImage(context),
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          OxChoiceChipGroup<String>(
            items: _presets
                .map((p) => OxSegmentItem<String>(value: p, label: p))
                .toList(),
            selectedValue: customPath == null
                ? _normalizePresetLabel(config.wallpaperPreset)
                : '',
            onChanged: (p) => onChanged(
              config.copyWith(
                wallpaperPreset: p,
                clearCustomWallpaperPath: true,
                extensions: <String, dynamic>{
                  ...config.extensions,
                  'unavailableWallpaperImage': null,
                },
              ),
            ),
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
            valueLabel: '${(config.backgroundIntensity * 100).round()}%',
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
            valueLabel: '${config.wallpaperBlur.round()}',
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
            valueLabel: '${(config.wallpaperDim * 100).round()}%',
            lowHint: '0%',
            highHint: '100%',
            onChanged: (v) => onChanged(config.copyWith(wallpaperDim: v)),
          ),
        ],
      ),
    );
  }
}
