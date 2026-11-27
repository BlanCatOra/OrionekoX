import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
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

    final customPath = config.customWallpaperPath;
    final customNotice =
        (photo == null && customPath != null && customPath.isNotEmpty)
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
          Row(
            children: [
              for (var i = 0; i < _presets.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final p = _presets[i];
                      final selected = customPath == null &&
                          _normalizePresetLabel(config.wallpaperPreset) == p;
                      final gradient = switch (p) {
                        '纸张纹理' => const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              Color(0xFFFAF8F4),
                              Color(0xFFEFEAE0),
                            ],
                          ),
                        '深色渐变' => const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              Color(0xFF1A2236),
                              Color(0xFF0A0D14),
                            ],
                          ),
                        '浅灰纹理' => const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              Color(0xFFE7EAEF),
                              Color(0xFFD5DBE3),
                            ],
                          ),
                        _ => null,
                      };
                      final labelColor = switch (p) {
                        '深色渐变' => const Color(0xFFF3F6FB),
                        '纸张纹理' || '浅灰纹理' => const Color(0xFF1F2329),
                        _ => t.colors.contentPrimary,
                      };
                      return Semantics(
                        button: true,
                        selected: selected,
                        label: p,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(
                            config.copyWith(
                              wallpaperPreset: p,
                              clearCustomWallpaperPath: true,
                              extensions: <String, dynamic>{
                                ...config.extensions,
                                'unavailableWallpaperImage': null,
                              },
                            ),
                          ),
                          child: Container(
                            height: 54,
                            decoration: BoxDecoration(
                              color: gradient == null ? t.colors.canvas : null,
                              gradient: gradient,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: selected
                                    ? t.colors.brandPrimary
                                    : t.colors.borderDefault,
                                width: selected ? 2.0 : 0.9,
                              ),
                            ),
                            padding: const EdgeInsets.all(6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Align(
                                  alignment: Alignment.topRight,
                                  child: selected
                                      ? Icon(
                                          Icons.check_circle_rounded,
                                          size: 14,
                                          color: t.colors.brandPrimary,
                                        )
                                      : const SizedBox(height: 14),
                                ),
                                Text(
                                  p,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.label.copyWith(
                                    fontSize: t.typography.sp(11.0, max: 13.5),
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: labelColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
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
