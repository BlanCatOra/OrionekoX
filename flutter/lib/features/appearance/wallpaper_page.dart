import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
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
  String _localPreset = '纸张纹理';
  String _localCustomPath = '';
  OxWallpaperPhoto? _pending;
  bool _picking = false;
  int _choiceRevision = 0;
  bool _saving = false;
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

  static const List<({String name, List<Color> gradient})>
      _presetCards = <({String name, List<Color> gradient})>[
    (
      name: '纸张纹理',
      gradient: <Color>[Color(0xFFF6F1E6), Color(0xFFE7DEC9)],
    ),
    (
      name: '深色渐变',
      gradient: <Color>[Color(0xFF1A202C), Color(0xFF0E1117)],
    ),
    (
      name: '蓝色棱纹',
      gradient: <Color>[Color(0xFF1E3A5F), Color(0xFF0F2038)],
    ),
    (
      name: '纯色无背景',
      gradient: <Color>[Color(0xFFEDE8DC), Color(0xFFEDE8DC)],
    ),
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

  String get _presetName {
    final raw = widget.providers?.wallpaperPreset ?? _localPreset;
    return switch (raw) {
      'warmPaper' || '宣纸纹理' => '纸张纹理',
      '深空极光' => '深色渐变',
      _ => raw,
    };
  }

  double get _blurRadius =>
      widget.providers?.wallpaperBlurRadius ?? _localBlur;

  String get _customPath =>
      widget.providers?.customWallpaperPath ?? _localCustomPath;

  double _pageIntensity(String key) =>
      widget.providers?.pageBackgroundIntensity(key) ??
      (_localPageIntensities[key] ?? 1.0);

  void _setPreset(String value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateWallpaperPreset(value);
      return;
    }
    setState(() => _localPreset = value);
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

  void _setCustomPath(String path) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateCustomWallpaperPath(path);
      return;
    }
    setState(() => _localCustomPath = path);
  }

  void _discardPending() {
    setState(() {
      _choiceRevision++;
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
        setState(() => _pending = next);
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
          _setCustomPath(path);
          setState(() => _pending = null);
          OxToast.show(context, '已应用自定义壁纸');
          return true;
        },
      );
    } catch (_) {
      if (mounted) OxToast.show(context, '壁纸图片保存失败，请重试。');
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
                          _pending?.name ??
                              (hasCustom ? '自定义图片' : '当前使用内置预设：$_presetName'),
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
                        _discardPending();
                        _setCustomPath('');
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Text('内置材质预设', style: sectionStyle),
        SizedBox(height: sp.xs),
        _buildPresetGrid(t, hasCustom),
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

  Widget _buildPresetGrid(OxThemeTokens t, bool hasCustom) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final itemWidth = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: _presetCards.map((preset) {
            final selected = !hasCustom && _presetName == preset.name;
            return SizedBox(
              width: itemWidth,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _discardPending();
                  if (hasCustom) _setCustomPath('');
                  _setPreset(preset.name);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: selected
                        ? c.accentSoft.withValues(alpha: isDark ? 0.38 : 0.65)
                        : c.surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected ? c.accent : c.borderDefault,
                      width: selected ? 1.5 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 44,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: preset.gradient,
                          ),
                          border: Border.all(
                            color: c.borderStrong.withValues(alpha: 0.25),
                          ),
                        ),
                        alignment: Alignment.topRight,
                        padding: const EdgeInsets.all(6),
                        child: selected
                            ? Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: c.accent,
                                ),
                                child: Icon(
                                  Icons.check_rounded,
                                  size: 12,
                                  color: c.accentOn,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        preset.name,
                        style: t.typography.cardTitle.copyWith(fontSize: t.typography.sp(13.5, max: 18.6)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
