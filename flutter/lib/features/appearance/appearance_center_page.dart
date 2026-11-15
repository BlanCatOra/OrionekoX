import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/preset_manager_panel.dart';
import 'package:orionekox/features/appearance/widgets/shader_backdrop_panel.dart';
import 'package:orionekox/features/appearance/widgets/theme_editor_panel.dart';
import 'package:orionekox/features/appearance/widgets/typography_motion_panel.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';

class AppearanceCenterPage extends StatefulWidget {
  const AppearanceCenterPage({
    super.key,
    required this.themeController,
    this.initialFontScale = 1.0,
    this.onMotionChanged,
    this.onFontScaleChanged,
  });

  final OxThemeController themeController;
  final double initialFontScale;
  final void Function(OxMotionConfig next)? onMotionChanged;
  final void Function(double fontScale)? onFontScaleChanged;

  @override
  State<AppearanceCenterPage> createState() => _AppearanceCenterPageState();
}

class _AppearanceCenterPageState extends State<AppearanceCenterPage> {
  final ScrollController _scrollCtrl = ScrollController();
  double _scrollProgress = 0.0;
  late OxAppearanceConfig _savedConfig;
  late OxAppearanceConfig _draftConfig;
  bool _hasUnsavedDraft = false;

  final List<OxAppearancePreset> _customPresets = <OxAppearancePreset>[
    const OxAppearancePreset(
      id: 'custom_1',
      name: '深夜阅读 · 柔焦',
      isBuiltin: false,
      config: OxAppearanceConfig(
        customRadius: 16.0,
        accentHex: 0xFF6BA6FF,
        surfaceHex: 0xFF161922,
        wallpaperPreset: '深空极光',
        wallpaperDim: 0.45,
      ),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _savedConfig = OxAppearanceConfig(fontScale: widget.initialFontScale);
    _draftConfig = _savedConfig;
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final next = (_scrollCtrl.offset / 120.0).clamp(0.0, 1.0);
    if ((next - _scrollProgress).abs() > 0.02) {
      setState(() => _scrollProgress = next);
    }
  }

  void _updateDraft(OxAppearanceConfig next) {
    setState(() {
      _draftConfig = next;
      _hasUnsavedDraft = true;
    });
    widget.onMotionChanged?.call(
      OxMotionConfig(
        enabled: next.motionEnabled,
        durationScale: next.motionScale,
        reduceMotion: next.reduceMotion,
      ),
    );
    widget.onFontScaleChanged?.call(next.fontScale);
  }

  void _commitSave() {
    setState(() {
      _savedConfig = _draftConfig;
      _hasUnsavedDraft = false;
    });
    widget.onFontScaleChanged?.call(_savedConfig.fontScale);
    OxToast.show(context, '已保存外观方案与字号设置（${(_savedConfig.fontScale * 14).round()}sp 基准）');
  }

  void _cancelDraft() {
    setState(() {
      _draftConfig = _savedConfig;
      _hasUnsavedDraft = false;
    });
    widget.onFontScaleChanged?.call(_savedConfig.fontScale);
  }

  void _resetInherited() {
    const base = OxAppearanceConfig();
    setState(() {
      _draftConfig = base;
      _savedConfig = base;
      _hasUnsavedDraft = false;
    });
    widget.onFontScaleChanged?.call(base.fontScale);
    widget.onMotionChanged?.call(const OxMotionConfig());
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final accent = Color(_draftConfig.accentHex);

    return Scaffold(
      backgroundColor: t.colors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                controller: _scrollCtrl,
                slivers: [
                  SliverAppBar(
                    pinned: true,
                    expandedHeight: 132,
                    backgroundColor: Color.lerp(
                      t.colors.canvas,
                      t.colors.surface,
                      _scrollProgress,
                    ),
                    elevation: 0,
                    title: Text(
                      '外观中心',
                      style: t.typography.topBarTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    flexibleSpace: FlexibleSpaceBar(
                      background: Padding(
                        padding: EdgeInsets.fromLTRB(
                          sp.pageHorizontal,
                          56,
                          sp.pageHorizontal,
                          sp.sm,
                        ),
                        child: Container(
                          padding: EdgeInsets.all(sp.md),
                          decoration: BoxDecoration(
                            color: Color(_draftConfig.surfaceHex),
                            borderRadius: BorderRadius.all(
                              Radius.circular(_draftConfig.customRadius),
                            ),
                            border: Border.all(
                              color: accent.withValues(
                                alpha: 0.4 + 0.6 * _scrollProgress,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _hasUnsavedDraft
                                          ? '草稿预览 · ${t.id}'
                                          : '已生效方案 · ${t.id}',
                                      style: t.typography.cardTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '字号 ${_draftConfig.fontScale.toStringAsFixed(2)}x · 着色器 ${_draftConfig.shaderMaterial.name}',
                                      style: t.typography.topBarSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              OxBadge(
                                label: '${(_draftConfig.glassStrength * 100).round()}% 玻璃',
                                tone: OxBadgeTone.accent,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.all(sp.pageHorizontal),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate(<Widget>[
                        PresetManagerPanel(
                          themeController: widget.themeController,
                          customPresets: _customPresets,
                          currentConfig: _draftConfig,
                          onApplyCustomPreset: (p) => _updateDraft(p.config),
                          onSaveAsCustomPreset: (name) {
                            if (name.isEmpty) return;
                            setState(() {
                              _customPresets.add(
                                OxAppearancePreset(
                                  id: 'cp_${DateTime.now().millisecondsSinceEpoch}',
                                  name: name,
                                  isBuiltin: false,
                                  config: _draftConfig,
                                ),
                              );
                            });
                          },
                          onDeleteCustomPreset: (id) {
                            setState(() => _customPresets.removeWhere((p) => p.id == id));
                          },
                          onImportJson: (jsonText) {
                            if (jsonText.contains('16')) {
                              _updateDraft(_draftConfig.copyWith(customRadius: 16.0));
                            }
                          },
                        ),
                        SizedBox(height: sp.md),
                        ThemeEditorPanel(config: _draftConfig, onChanged: _updateDraft),
                        SizedBox(height: sp.md),
                        WallpaperPanel(config: _draftConfig, onChanged: _updateDraft),
                        SizedBox(height: sp.md),
                        TypographyMotionPanel(
                          config: _draftConfig,
                          onChanged: _updateDraft,
                        ),
                        SizedBox(height: sp.md),
                        ShaderBackdropPanel(
                          config: _draftConfig,
                          onChanged: _updateDraft,
                        ),
                        SizedBox(height: sp.xl),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: sp.pageHorizontal,
                vertical: sp.sm,
              ),
              decoration: BoxDecoration(
                color: t.colors.surface,
                border: Border(top: BorderSide(color: t.colors.border)),
              ),
              child: Row(
                children: [
                  OxButton(
                    label: '恢复继承',
                    tone: OxButtonTone.ghost,
                    onPressed: _resetInherited,
                  ),
                  const Spacer(),
                  if (_hasUnsavedDraft) ...[
                    OxButton(
                      label: '取消',
                      tone: OxButtonTone.secondary,
                      onPressed: _cancelDraft,
                    ),
                    SizedBox(width: sp.sm),
                  ],
                  OxButton(
                    label: _hasUnsavedDraft ? '保存方案' : '已保存',
                    tone: OxButtonTone.tintedCapsule,
                    onPressed: _hasUnsavedDraft ? _commitSave : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
