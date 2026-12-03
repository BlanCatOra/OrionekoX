import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_preset_grid.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_preview.dart';

class WallpaperPage extends StatefulWidget {
  const WallpaperPage({
    super.key,
    this.providers,
    this.filePicker,
  });

  /// 全局状态容器；传入后背景与各页面强度写回真实持久化状态。
  final OxAppProviders? providers;

  /// 文件选择服务；测试可注入。
  final OxFilePickerService? filePicker;

  @override
  State<WallpaperPage> createState() => _WallpaperPageState();
}

class _WallpaperPageState extends State<WallpaperPage> {
  double _localBlur = 20.0;
  double _localIntensity = 1.0;
  String _localPreset = WallpaperPreset.paper.label;
  String _localCustomPath = '';
  OxWallpaperPhoto? _pending;
  bool _picking = false;
  int _choiceRevision = 0;
  bool _saving = false;
  String? _wallpaperWriteError;
  final Map<String, double> _localPageIntensities = <String, double>{
    'chat': 1.0,
    'apps': 1.0,
    'terminal': 1.0,
    'devices': 1.0,
    'settings': 1.0,
  };

  static const List<({String key, String label})> _pageEntries =
      <({String key, String label})>[
    (key: 'chat', label: '对话页强度'),
    (key: 'apps', label: '应用页强度'),
    (key: 'terminal', label: '终端页强度'),
    (key: 'devices', label: '设备页强度'),
    (key: 'settings', label: '设置页强度'),
  ];

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  double get _intensity =>
      widget.providers?.backgroundIntensity ?? _localIntensity;

  double get _blurRadius =>
      widget.providers?.wallpaperBlurRadius ?? _localBlur;

  String get _customPath =>
      widget.providers?.customWallpaperPath ?? _localCustomPath;

  double _pageIntensity(String key) =>
      widget.providers?.pageBackgroundIntensity(key) ??
      (_localPageIntensities[key] ?? 1.0);

  bool _setPreset(String value) {
    final providers = widget.providers;
    if (providers != null) {
      final saved = providers.selectBuiltInWallpaper(value);
      setState(() => _wallpaperWriteError = saved ? null : '壁纸设置未保存，请重试。');
      return saved;
    }
    setState(() {
      _localPreset = value;
      _localCustomPath = '';
    });
    return true;
  }

  void _setBlurRadius(double value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateWallpaperBlurRadius(value);
      return;
    }
    setState(() => _localBlur = value);
  }

  void _setGlobalIntensity(double value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateBackgroundIntensity(value);
      return;
    }
    setState(() => _localIntensity = value);
  }

  void _setPageIntensity(String key, double value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updatePageBackgroundIntensity(key, value);
      return;
    }
    setState(() => _localPageIntensities[key] = value.clamp(0.0, 1.0));
  }

  bool _setCustomPath(String path) {
    final providers = widget.providers;
    if (providers != null) {
      final saved = providers.updateCustomWallpaperPath(path);
      setState(() => _wallpaperWriteError = saved ? null : '壁纸设置未保存，请重试。');
      return saved;
    }
    setState(() => _localCustomPath = path);
    return true;
  }

  void _discardPending() {
    setState(() {
      _choiceRevision++;
      _wallpaperWriteError = null;
      _pending = null;
    });
  }

  Future<void> _pickWallpaperImage() async {
    if (_picking) return;
    final revision = _choiceRevision;
    setState(() => _picking = true);
    try {
      final next = await OxWallpaperPhoto.pick(
        widget.filePicker ?? OxFilePickerService(),
      );
      if (mounted && next != null && revision == _choiceRevision) {
        setState(() {
          _pending = next;
          _wallpaperWriteError = null;
        });
      }
    } on FormatException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } catch (_) {
      if (mounted) OxToast.show(context, '无法读取所选图片。');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _applyImage() async {
    final photo = _pending;
    final providers = widget.providers;
    if (photo == null || _saving) return;
    setState(() => _saving = true);
    try {
      await photo.apply(
        providers?.persistence?.filePath,
        () =>
            mounted &&
            identical(widget.providers, providers) &&
            identical(_pending, photo),
        (path) {
          if (!_setCustomPath(path)) return false;
          setState(() => _pending = null);
          OxToast.show(context, '已应用自定义壁纸');
          return true;
        },
      );
    } catch (_) {
      if (mounted) setState(() => _wallpaperWriteError = '壁纸图片保存失败，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final hasCustom = _customPath.isNotEmpty;
    final preset = WallpaperPreset.fromLabel(
      widget.providers?.wallpaperPreset ?? _localPreset,
    );
    final source = switch (preset) {
      _ when hasCustom => '自定义图片',
      final current? => '当前使用内置预设：${current.label}',
      null => '使用主题背景',
    };
    final sectionStyle = t.typography.label.copyWith(
      fontSize: t.typography.sp(12.5, max: 17.2),
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '壁纸与背景',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.wallpaper_outlined,
                      size: 20,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('全局壁纸来源', style: t.typography.cardTitle),
                        SizedBox(height: sp.xxs),
                        Text(
                          _pending?.name ?? source,
                          style: t.typography.bodyMuted,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_pending != null || hasCustom) ...[
                SizedBox(height: sp.sm),
                WallpaperPreview(bytes: _pending?.bytes, path: _customPath),
              ],
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: [
                  OxButton(
                    label: '选择壁纸图片',
                    icon: Icons.image_outlined,
                    size: OxButtonSize.compact,
                    onPressed: _picking || _saving ? null : _pickWallpaperImage,
                  ),
                  if (_pending != null) ...[
                    OxButton(
                      label: '应用',
                      size: OxButtonSize.compact,
                      onPressed: _saving || _picking ? null : _applyImage,
                    ),
                    OxButton(
                      label: '取消',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: _discardPending,
                    ),
                  ] else if (hasCustom)
                    OxButton(
                      label: '清除自定义图',
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: () {
                        if (_setCustomPath('')) _discardPending();
                      },
                    ),
                ],
              ),
              if (_wallpaperWriteError case final String message) ...[
                SizedBox(height: sp.xs),
                Semantics(liveRegion: true, child: Text(message, style: t.typography.bodyMuted.copyWith(color: c.statusError))),
              ],
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Text('内置材质预设', style: sectionStyle),
        SizedBox(height: sp.xs),
        WallpaperPresetGrid(
          selected: hasCustom ? null : preset,
          onSelected: (next) {
            if (_setPreset(next.label)) _discardPending();
          },
        ),
        SizedBox(height: sp.md),
        Text('全局设置', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxParameterSlider(
                label: '全局背景强度',
                value: _intensity.clamp(0.0, 1.0),
                min: 0,
                max: 1.0,
                defaultValue: 1.0,
                formatValue: (v) => '${(v * 100).round()}%',
                onChanged: _setGlobalIntensity,
              ),
              SizedBox(height: sp.sm),
              OxParameterSlider(
                label: '模糊强度',
                value: _blurRadius.clamp(0.0, 40.0),
                min: 0,
                max: 40,
                defaultValue: 0,
                formatValue: (v) => '${v.round()}px',
                onChanged: _setBlurRadius,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '分页面强度',
                      style: t.typography.cardTitle,
                    ),
                  ),
                  OxButton(
                    label: '重置',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: () {
                      final providers = widget.providers;
                      if (providers != null) {
                        providers.resetPageBackgroundIntensities();
                      } else {
                        setState(() {
                          for (final e in _pageEntries) {
                            _localPageIntensities[e.key] = 1.0;
                          }
                        });
                      }
                    },
                  ),
                ],
              ),
              SizedBox(height: sp.xs),
              for (final entry in _pageEntries) ...[
                OxParameterSlider(
                  label: entry.label,
                  value: _pageIntensity(entry.key).clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  defaultValue: 1.0,
                  formatValue: (v) => '${(v * 100).round()}%',
                  onChanged: (v) => _setPageIntensity(entry.key, v),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
