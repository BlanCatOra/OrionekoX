import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_cached_image.dart';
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
    this.skinService,
    this.filePicker,
    this.initialFontScale = 1.0,
    this.onMotionChanged,
    this.onFontScaleChanged,
  });

  final OxThemeController themeController;
  final OxThemeSkinService? skinService;
  final OxFilePickerService? filePicker;
  final double initialFontScale;
  final void Function(OxMotionConfig next)? onMotionChanged;
  final void Function(double fontScale)? onFontScaleChanged;

  @override
  State<AppearanceCenterPage> createState() => _AppearanceCenterPageState();
}

class _AppearanceCenterPageState extends State<AppearanceCenterPage> {
  final ScrollController _scrollCtrl = ScrollController();
  double _scrollProgress = 0.0;

  OxThemeSkinService? _ownedFallbackService;
  late OxSkinSavedSnapshot _savedSnapshot;
  late OxThemeVariant _draftVariant;
  late OxAppearanceConfig _draftConfig;
  late OxSkinDocument _draftDocument;
  bool _hasUnsavedDraft = false;
  String? _importNotice;
  bool _importNoticeIsWarning = false;

  OxThemeSkinService get _service =>
      widget.skinService ??
      OxThemeSkinService.ofController(widget.themeController) ??
      (_ownedFallbackService ??= OxThemeSkinService());

  @override
  void initState() {
    super.initState();
    _loadInitialState();
    _scrollCtrl.addListener(_onScroll);
  }

  void _loadInitialState() {
    final svc = _service;
    if (svc.hasSavedCustomSkin && svc.savedSnapshot != null) {
      _savedSnapshot = svc.savedSnapshot!;
    } else if (widget.themeController.hasCommittedSkin &&
        widget.themeController.committedConfig != null) {
      final v = widget.themeController.value;
      final cfg = widget.themeController.committedConfig!;
      final doc =
          widget.themeController.committedDocument ??
          OxSkinProjection.syncConfigToDocument(cfg, baseVariant: v);
      _savedSnapshot = OxSkinSavedSnapshot(
        baseVariant: v,
        config: cfg,
        document: doc,
        revision: svc.revision,
        isCustomized: true,
      );
    } else {
      _savedSnapshot = svc.effectiveSaved(
        fallbackVariant: widget.themeController.value,
        fallbackFontScale: widget.initialFontScale,
      );
    }

    _draftVariant = _savedSnapshot.baseVariant;
    _draftConfig = _savedSnapshot.config;
    _draftDocument = _savedSnapshot.document.copy();
    _hasUnsavedDraft = false;

    if (svc.lastRestoreWarning != null &&
        svc.lastRestoreWarning!.trim().isNotEmpty) {
      _importNotice = svc.lastRestoreWarning;
      _importNoticeIsWarning = true;
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _ownedFallbackService?.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final next = (_scrollCtrl.offset / 120.0).clamp(0.0, 1.0);
    if ((next - _scrollProgress).abs() > 0.02) {
      setState(() => _scrollProgress = next);
    }
  }

  void _selectDraftVariant(OxThemeVariant nextVariant) {
    final nextConfig = OxAppearanceConfig.forVariant(
      nextVariant,
      fontScale: _draftConfig.fontScale,
    ).copyWith(extensions: _draftConfig.extensions);
    final nextDoc = OxSkinProjection.syncConfigToDocument(
      nextConfig,
      baseVariant: nextVariant,
      baseDocument: _draftDocument,
    );
    setState(() {
      _draftVariant = nextVariant;
      _draftConfig = nextConfig;
      _draftDocument = nextDoc;
      _hasUnsavedDraft = true;
    });
  }

  void _updateDraft(OxAppearanceConfig next) {
    final nextDoc = OxSkinProjection.syncConfigToDocument(
      next,
      baseVariant: _draftVariant,
      baseDocument: _draftDocument,
    );
    setState(() {
      _draftConfig = next;
      _draftDocument = nextDoc;
      _hasUnsavedDraft = true;
    });
  }

  void _applyCustomPreset(OxAppearancePreset preset) {
    final nextVariant = preset.baseVariant;
    final nextDoc =
        preset.document?.copy() ??
        OxSkinProjection.syncConfigToDocument(
          preset.config,
          baseVariant: nextVariant,
        );
    setState(() {
      _draftVariant = nextVariant;
      _draftConfig = preset.config;
      _draftDocument = nextDoc;
      _hasUnsavedDraft = true;
      _importNotice = '已载入预设「${preset.name}」至预览草稿，点击保存方案生效';
      _importNoticeIsWarning = false;
    });
  }

  void _saveAsCustomPreset(String name) {
    final saved = _service.saveRevisionAsPreset(
      name: name,
      variant: _draftVariant,
      config: _draftConfig,
      document: _draftDocument,
    );
    if (saved == null) {
      OxToast.show(context, '保存预设失败');
      return;
    }
    setState(() {
      _importNotice = '已将当前改版存为预设「${saved.name}」';
      _importNoticeIsWarning = false;
    });
    OxToast.show(context, '已保存预设「${saved.name}」');
  }

  void _deleteCustomPreset(String id) {
    _service.deletePreset(id);
    setState(() {});
  }

  String? _handleImportJson(String rawJson) {
    try {
      final previewDraft = _service.importForPreview(
        rawJson,
        fallbackVariant: _draftVariant,
      );
      final importRes = previewDraft.importResult;
      final isWarn =
          (importRes != null &&
          (importRes.unavailableAssets.isNotEmpty ||
              (importRes.exactCount == 0 && importRes.approxCount == 0)));
      setState(() {
        _draftVariant = previewDraft.baseVariant;
        _draftConfig = previewDraft.config;
        _draftDocument = previewDraft.document;
        _hasUnsavedDraft = true;
        _importNotice = importRes?.summaryMessage;
        _importNoticeIsWarning = isWarn;
      });
      return null;
    } on OxSkinImportException catch (e) {
      setState(() {
        _importNotice = e.message;
        _importNoticeIsWarning = true;
      });
      return e.message;
    }
  }

  String _exportCurrentDraftJson() {
    return _service.exportSkinJson(
      variant: _draftVariant,
      config: _draftConfig,
      document: _draftDocument,
      pretty: true,
    );
  }

  void _commitSave() {
    final res = _service.saveCommitted(
      variant: _draftVariant,
      config: _draftConfig,
      document: _draftDocument,
      controller: widget.themeController,
    );
    if (!res.ok || res.snapshot == null) {
      final err = res.error ?? '保存失败';
      setState(() {
        _importNotice = err;
        _importNoticeIsWarning = true;
      });
      OxToast.show(context, err);
      return;
    }
    final committed = res.snapshot!;
    setState(() {
      _savedSnapshot = committed;
      _draftVariant = committed.baseVariant;
      _draftConfig = committed.config;
      _draftDocument = committed.document.copy();
      _hasUnsavedDraft = false;
    });
    widget.onFontScaleChanged?.call(committed.config.fontScale);
    widget.onMotionChanged?.call(
      OxMotionConfig(
        enabled: committed.config.motionEnabled,
        durationScale: committed.config.motionScale,
        reduceMotion: committed.config.reduceMotion,
      ),
    );
    OxToast.show(
      context,
      '已保存外观方案与字号设置（${(committed.config.fontScale * 15).round()}sp 基准）',
    );
  }

  void _cancelDraft() {
    setState(() {
      _draftVariant = _savedSnapshot.baseVariant;
      _draftConfig = _savedSnapshot.config;
      _draftDocument = _savedSnapshot.document.copy();
      _hasUnsavedDraft = false;
      _importNotice = null;
      _importNoticeIsWarning = false;
    });
  }

  Future<void> _confirmAndResetInherited() async {
    final confirmed = await OxDialog.confirm(
      context,
      title: '恢复主题默认外观',
      message: '将清除当前自定义配色、字号、壁纸与动效微调，恢复为基础主题默认样式。',
      confirmLabel: '恢复默认',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    _resetInherited();
    OxToast.show(context, '已恢复默认外观方案', tone: OxToastTone.success);
  }

  void _resetInherited() {
    final targetVariant = _savedSnapshot.baseVariant;
    final ok = _service.resetToInherited(
      variant: targetVariant,
      controller: widget.themeController,
    );
    if (!ok) {
      OxToast.show(context, '重置失败');
      return;
    }
    final fresh = _service.effectiveSaved(fallbackVariant: targetVariant);
    setState(() {
      _savedSnapshot = fresh;
      _draftVariant = fresh.baseVariant;
      _draftConfig = fresh.config;
      _draftDocument = fresh.document.copy();
      _hasUnsavedDraft = false;
      _importNotice = null;
      _importNoticeIsWarning = false;
    });
    widget.onFontScaleChanged?.call(fresh.config.fontScale);
    widget.onMotionChanged?.call(const OxMotionConfig());
  }

  String _themeIdLabel(String id) {
    return switch (id) {
      'paper_ink' => '浅色纸墨',
      'obsidian_glass' => '深色玻璃',
      'terminal_mono' => '深色终端',
      _ => id,
    };
  }

  Widget _buildLivePreviewBanner(OxThemeTokens t) {
    final sp = t.spacing;
    final wallpaperPath = _draftConfig.customWallpaperPath;
    final hasValidWallpaperFile =
        wallpaperPath != null &&
        wallpaperPath.isNotEmpty &&
        OxSkinAssetAuditor.checkWallpaperFile(wallpaperPath).available;

    final (boxFit, alignment) = switch (_draftConfig.wallpaperCrop) {
      OxWallpaperCropMode.center => (BoxFit.cover, Alignment.center),
      OxWallpaperCropMode.topFocus => (BoxFit.cover, Alignment.topCenter),
      OxWallpaperCropMode.fullFit => (BoxFit.contain, Alignment.center),
    };

    Widget backdropContent = Padding(
      padding: EdgeInsets.all(sp.md),
      child: Container(
        key: const ValueKey<String>('ox_skin_preview_card'),
        padding: EdgeInsets.all(sp.md),
        decoration: BoxDecoration(
          color: t.colors.surface,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(
            color: t.colors.accent.withValues(
              alpha: (0.45 + 0.45 * _scrollProgress).clamp(0.0, 1.0),
            ),
            width: t.components.buttonMinHeight > 0 ? 1.0 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _hasUnsavedDraft
                        ? '草稿预览 · ${_themeIdLabel(t.id)}'
                        : '当前主题 · ${_themeIdLabel(t.id)}',
                    key: const ValueKey<String>('ox_skin_preview_title'),
                    style: t.typography.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(width: sp.xs),
                OxBadge(
                  label:
                      '${(_draftConfig.backgroundIntensity * 100).round()}% 背景',
                  tone: OxBadgeTone.accent,
                ),
              ],
            ),
            SizedBox(height: sp.xs),
            Text(
              '正文与色彩令牌实时预览 · ${_draftConfig.wallpaperPreset}',
              key: const ValueKey<String>('ox_skin_preview_body'),
              style: t.typography.body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: sp.xs),
            Container(
              key: const ValueKey<String>('ox_skin_preview_reading_surface'),
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: sp.xs),
              decoration: BoxDecoration(
                color: t.colors.readingSurface,
                borderRadius: t.radius.controlBorderRadius,
                border: Border.all(color: t.colors.border),
              ),
              child: Text(
                '字号 ${_draftConfig.fontScale.toStringAsFixed(2)}x · 行高 ${_draftConfig.lineHeight.toStringAsFixed(2)} · 圆角 ${_draftConfig.customRadius.round()}dp',
                key: const ValueKey<String>('ox_skin_preview_mono'),
                style: t.typography.mono,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );

    if (_draftConfig.wallpaperBlur > 0.5 && hasValidWallpaperFile) {
      backdropContent = ClipRRect(
        borderRadius: t.radius.cardBorderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: _draftConfig.wallpaperBlur * 0.35,
            sigmaY: _draftConfig.wallpaperBlur * 0.35,
          ),
          child: backdropContent,
        ),
      );
    }

    return ClipRRect(
      borderRadius: t.radius.cardBorderRadius,
      child: DecoratedBox(
        key: const ValueKey<String>('ox_skin_preview_backdrop'),
        decoration: BoxDecoration(
          gradient: t.resolvedCanvasGradient,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(color: t.colors.border),
        ),
        child: Stack(
          children: [
            if (hasValidWallpaperFile)
              Positioned.fill(
                child: Opacity(
                  opacity: _draftConfig.backgroundIntensity.clamp(0.0, 1.0),
                  child: Image(
                    image: oxLocalImageProvider(wallpaperPath),
                    key: const ValueKey<String>(
                      'ox_skin_preview_wallpaper_img',
                    ),
                    fit: boxFit,
                    alignment: alignment,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            if (_draftConfig.wallpaperDim > 0.005)
              Positioned.fill(
                child: ColoredBox(
                  key: const ValueKey<String>('ox_skin_preview_dim_scrim'),
                  color: Color.fromRGBO(
                    0,
                    0,
                    0,
                    (_draftConfig.wallpaperDim * 0.65).clamp(0.0, 0.75),
                  ),
                ),
              ),
            backdropContent,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewTokens = _service.previewTokens(
      _draftConfig,
      baseVariant: _draftVariant,
      draftDocument: _draftDocument,
    );
    final previewMotion = OxMotionConfig(
      enabled: _draftConfig.motionEnabled,
      durationScale: _draftConfig.motionScale,
      reduceMotion: _draftConfig.reduceMotion,
    );

    final overlayStyle = previewTokens.brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: OxMotionScope(
        config: previewMotion,
        child: Theme(
          data: OxThemes.toMaterialTheme(previewTokens),
          child: OxThemeScope(
            tokens: previewTokens,
            child: OxUnsavedChangesGuard(
              hasUnsavedChanges: _hasUnsavedDraft,
              title: '放弃未保存的外观草稿？',
              message: '当前外观微调尚未保存，直接离开将丢弃草稿并保留上次保存的方案。',
              onDiscard: _cancelDraft,
              child: Builder(
                builder: (previewContext) {
              final t = OxThemeScope.of(previewContext);
              final sp = t.spacing;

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
                              leading: OxTopBarBackAction.maybeLeading(
                                previewContext,
                              ),
                              backgroundColor: Color.alphaBlend(
                                t.colors.surface.withValues(
                                  alpha: (0.85 * _scrollProgress).clamp(0.0, 1.0),
                                ),
                                t.colors.canvas,
                              ),
                              surfaceTintColor: Colors.transparent,
                              elevation: 0,
                              scrolledUnderElevation: 0,
                              bottom: PreferredSize(
                                preferredSize: const Size.fromHeight(0.8),
                                child: ColoredBox(
                                  color: t.colors.border.withValues(
                                    alpha: (0.28 + 0.50 * _scrollProgress)
                                        .clamp(0.0, 1.0),
                                  ),
                                  child: const SizedBox(
                                    height: 0.8,
                                    width: double.infinity,
                                  ),
                                ),
                              ),
                              title: Text(
                                '外观中心',
                                style: t.typography.topBarTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              actions: [
                                Padding(
                                  padding: EdgeInsets.only(
                                    right: sp.pageHorizontal,
                                  ),
                                  child: Center(
                                    child: OxBadge(
                                      label: _hasUnsavedDraft ? '未保存草稿' : '已同步',
                                      tone: _hasUnsavedDraft
                                          ? OxBadgeTone.warning
                                          : OxBadgeTone.accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            SliverPadding(
                              padding: EdgeInsets.all(sp.pageHorizontal),
                              sliver: SliverList(
                                delegate: SliverChildListDelegate(<Widget>[
                                  _buildLivePreviewBanner(t),
                                  SizedBox(height: sp.md),
                                  PresetManagerPanel(
                                    themeController: widget.themeController,
                                    activeVariant: _draftVariant,
                                    onSelectVariant: _selectDraftVariant,
                                    customPresets: _service.presets,
                                    currentConfig: _draftConfig,
                                    exportJsonBuilder: _exportCurrentDraftJson,
                                    importNotice: _importNotice,
                                    importNoticeIsWarning:
                                        _importNoticeIsWarning,
                                    onApplyCustomPreset: _applyCustomPreset,
                                    onSaveAsCustomPreset: _saveAsCustomPreset,
                                    onDeleteCustomPreset: _deleteCustomPreset,
                                    onImportJson: _handleImportJson,
                                  ),
                                  SizedBox(height: sp.md),
                                  ThemeEditorPanel(
                                    config: _draftConfig,
                                    onChanged: _updateDraft,
                                  ),
                                  SizedBox(height: sp.md),
                                  WallpaperPanel(
                                    config: _draftConfig,
                                    filePicker: widget.filePicker,
                                    onChanged: _updateDraft,
                                  ),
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
                          border: Border(
                            top: BorderSide(color: t.colors.border),
                          ),
                        ),
                        child: Row(
                          children: [
                            Flexible(
                              child: OxButton(
                                label: '恢复继承',
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: _confirmAndResetInherited,
                              ),
                            ),
                            const Spacer(),
                            if (_hasUnsavedDraft) ...[
                              Flexible(
                                child: OxButton(
                                  label: '取消',
                                  tone: OxButtonTone.secondary,
                                  size: OxButtonSize.compact,
                                  onPressed: _cancelDraft,
                                ),
                              ),
                              SizedBox(width: sp.xs),
                            ],
                            Flexible(
                              child: OxButton(
                                label: _hasUnsavedDraft ? '保存方案' : '已保存',
                                tone: OxButtonTone.tintedCapsule,
                                size: OxButtonSize.compact,
                                onPressed: _hasUnsavedDraft
                                    ? _commitSave
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
            ),
          ),
        ),
      ),
    );
  }
}
