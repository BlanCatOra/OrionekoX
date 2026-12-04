import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_chat_style_settings.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/services/settings/ox_legacy_theme_archive.dart';
import 'package:orionekox/core/services/settings/ox_skin_fonts.dart';
import 'package:orionekox/core/services/settings/ox_skin_transfer.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/appearance_theme_comparison.dart';
import 'package:orionekox/features/appearance/widgets/chat_style_panel.dart';
import 'package:orionekox/features/appearance/widgets/preset_manager_panel.dart';
import 'package:orionekox/features/appearance/widgets/shader_backdrop_panel.dart';
import 'package:orionekox/features/appearance/widgets/theme_editor_panel.dart';
import 'package:orionekox/features/appearance/widgets/typography_motion_panel.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';

class AppearanceCenterPage extends StatefulWidget {
  const AppearanceCenterPage({
    super.key,
    required this.themeController,
    this.providers,
    this.skinService,
    this.filePicker,
    this.initialFontScale = 1.0,
    this.preferredRefreshRate = 0,
    this.onMotionChanged,
    this.onFontScaleChanged,
    this.onRefreshRateChanged,
    this.onConfigCommitted,
  });

  final OxThemeController themeController;
  final OxAppProviders? providers;
  final OxThemeSkinService? skinService;
  final OxFilePickerService? filePicker;
  final double initialFontScale;
  final int preferredRefreshRate;
  final void Function(OxMotionConfig next)? onMotionChanged;
  final void Function(double fontScale)? onFontScaleChanged;
  final ValueChanged<int>? onRefreshRateChanged;
  final ValueChanged<OxAppearanceConfig>? onConfigCommitted;

  @override
  State<AppearanceCenterPage> createState() => _AppearanceCenterPageState();
}

class _AppearanceCenterPageState extends State<AppearanceCenterPage> {
  final ScrollController _scrollCtrl = ScrollController();
  final OxRadialThemeRevealController _revealCtrl =
      OxRadialThemeRevealController();
  GlobalKey _themeComparisonKey = GlobalKey();
  Offset _lastPresetTapGlobal = const Offset(200, 320);
  double _scrollProgress = 0.0;

  OxThemeSkinService? _ownedFallbackService;
  late OxSkinSavedSnapshot _savedSnapshot;
  late OxThemeVariant _draftVariant;
  late OxAppearanceConfig _draftConfig;
  late OxSkinDocument _draftDocument;
  late OxChatStyleSettings _savedChatStyle;
  late OxChatStyleSettings _draftChatStyle;
  bool _hasUnsavedDraft = false;
  OxWallpaperPhoto? _pendingWallpaper;
  OxSkinFonts? _pendingFonts;
  bool _savingAssets = false;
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
        fallbackMotion: widget.providers?.motion ?? const OxMotionConfig(),
      );
    }

    final providers = widget.providers;
    if (providers != null) {
      final saved = _savedSnapshot;
      final config = providers.withActiveWallpaper(saved.config);
      _savedSnapshot = OxSkinSavedSnapshot(
        baseVariant: saved.baseVariant,
        config: config,
        document: OxSkinProjection.syncConfigToDocument(
          config,
          baseVariant: saved.baseVariant,
          baseDocument: saved.document,
        ),
        revision: saved.revision,
        isCustomized: saved.isCustomized,
        chatStyle: saved.chatStyle,
      );
    }

    _draftVariant = _savedSnapshot.baseVariant;
    _draftConfig = _savedSnapshot.config;
    _draftDocument = _savedSnapshot.document.copy();
    _savedChatStyle = widget.providers?.chatStyleSettings ?? const OxChatStyleSettings();
    _draftChatStyle = _savedChatStyle;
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

  void _selectDraftVariantWithReveal(OxThemeVariant nextVariant) {
    if (nextVariant == _draftVariant) return;
    _revealCtrl.revealFrom(
      _lastPresetTapGlobal,
      () => _selectDraftVariant(nextVariant),
    );
  }

  void _selectDraftVariant(OxThemeVariant nextVariant) {
    _pendingWallpaper = null;
    _pendingFonts = null;
    final nextConfig = OxAppearanceConfig.forVariant(
      nextVariant,
      fontScale: _draftConfig.fontScale,
      dark: widget.themeController.isDarkActive(),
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

  void _selectWallpaper(OxWallpaperPhoto photo) {
    _pendingWallpaper = photo;
    _updateDraft(
      _draftConfig.copyWith(
        wallpaperPreset: '相册自选',
        customWallpaperPath: photo.sourcePath,
        extensions: {
          ..._draftConfig.extensions,
          'unavailableWallpaperImage': null,
        },
      ),
    );
  }

  void _updateDraft(OxAppearanceConfig next) {
    if (next.customWallpaperPath != _pendingWallpaper?.sourcePath) {
      _pendingWallpaper = null;
    }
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

  void _updateChatStyleDraft(OxChatStyleSettings next) {
    if (next == _draftChatStyle) return;
    setState(() {
      _draftChatStyle = next;
      _hasUnsavedDraft = true;
    });
  }

  void _applyCustomPreset(OxAppearancePreset preset) {
    _pendingWallpaper = null;
    _pendingFonts = null;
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
    unawaited(_service.activateFonts(preset.config).then((changed) {
      if (changed && mounted && identical(_draftConfig, preset.config)) {
        setState(() {});
      }
    }));
  }

  void _discardPendingFont(OxSkinAssetKind role) {
    final pending = _pendingFonts;
    if (pending == null) return;
    final chat = role == OxSkinAssetKind.font ? null : pending.chat;
    final code = role == OxSkinAssetKind.codeFont ? null : pending.code;
    _pendingFonts = chat == null && code == null ? null : (chat: chat, code: code);
  }

  Future<void> _withAssets(bool Function(OxAppearanceConfig) save) async {
    final photo = _pendingWallpaper;
    final fonts = _pendingFonts;
    final draft = _draftConfig;
    final style = _draftChatStyle;
    if (_savingAssets) return;
    if (photo == null && fonts == null) {
      save(draft);
      return;
    }
    setState(() => _savingAssets = true);
    try {
      await _service.publishDraftAssets(
        draft,
        fonts: fonts,
        wallpaper: photo,
        current: () =>
            mounted &&
            identical(_pendingWallpaper, photo) &&
            identical(_pendingFonts, fonts) &&
            identical(_draftConfig, draft) &&
            identical(_draftChatStyle, style),
        publish: save,
      );
    } catch (_) {
      if (mounted) OxToast.show(context, '主题资源保存失败，请重试。');
    } finally {
      if (mounted) setState(() => _savingAssets = false);
    }
  }

  Future<void> _saveAsCustomPreset(String name) => _withAssets((config) {
    final saved = _service.saveRevisionAsPreset(
      name: name,
      variant: _draftVariant,
      config: config,
      document: _draftDocument,
    );
    if (saved == null) {
      OxToast.show(context, '保存预设失败');
      return false;
    }
    setState(() {
      _importNotice = '已将当前改版存为预设「${saved.name}」';
      _importNoticeIsWarning = false;
      if (_pendingWallpaper != null || _pendingFonts != null) {
        _pendingWallpaper = null;
        _pendingFonts = null;
        _draftConfig = config;
        _draftDocument = OxSkinProjection.syncConfigToDocument(
          config,
          baseVariant: _draftVariant,
          baseDocument: _draftDocument,
        );
      }
    });
    OxToast.show(context, '已保存预设「${saved.name}」');
    return true;
  });

  void _deleteCustomPreset(String id) {
    _service.deletePreset(id);
    setState(() {});
  }

  Future<String?> _handleImportJson(
    String rawJson,
    bool Function() current, {
    OxLegacyThemeArchive? package,
  }) async {
    final draft = _draftConfig;
    try {
      final previewDraft = await _service.importForPreview(
        rawJson,
        fallbackVariant: _draftVariant,
        baseDocument: _draftDocument,
        package: package,
      );
      if (!mounted || !current() || !identical(draft, _draftConfig)) {
        return null;
      }
      final photo = previewDraft.wallpaper;
      _pendingWallpaper = photo;
      _pendingFonts = previewDraft.fonts;
      final importRes = previewDraft.importResult;
      final isWarn =
          (importRes != null &&
          (importRes.unavailableAssets.isNotEmpty ||
              (importRes.exactCount == 0 && importRes.approxCount == 0)));
      final comparisonKey = GlobalKey();
      setState(() {
        _themeComparisonKey = comparisonKey;
        _draftVariant = previewDraft.baseVariant;
        _draftConfig = photo == null
            ? previewDraft.config
            : previewDraft.config.copyWith(
                customWallpaperPath: photo.sourcePath,
                wallpaperPreset: '相册自选',
              );
        _draftDocument = previewDraft.document;
        _hasUnsavedDraft = true;
        _importNotice = [
          if (importRes != null) importRes.summaryMessage,
          if (package != null && photo != null) '含壁纸',
          if (previewDraft.fonts?.chat != null) '含聊天字体',
          if (previewDraft.fonts?.code != null) '含代码字体',
        ].join(' · ');
        _importNoticeIsWarning = isWarn;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final comparison = comparisonKey.currentContext;
        if (comparison != null) {
          unawaited(Scrollable.ensureVisible(comparison, alignment: 0.5));
        }
      });
      return null;
    } on OxSkinImportException catch (e) {
      if (!mounted || !current()) return null;
      setState(() {
        _importNotice = e.message;
        _importNoticeIsWarning = true;
      });
      return e.message;
    }
  }

  Future<OxSkinExport> _exportCurrentDraftJson() {
    return _service.exportTheme(
      wallpaper: _pendingWallpaper,
      variant: _draftVariant,
      config: _draftConfig,
      document: _draftDocument,
      pretty: true,
    );
  }

  Future<void> _commitSave(BuildContext toastContext) async {
    OxSkinSavedSnapshot? saved;
    final style = _draftChatStyle;
    await _withAssets((config) {
      final res = _service.saveCommitted(
        variant: _draftVariant,
        config: config,
        document: _draftDocument,
        controller: widget.themeController,
        chatStyle: style == _savedChatStyle ? null : style,
      );
      if (!res.ok || res.snapshot == null) {
        final err = res.error ?? '保存失败';
        setState(() {
          _importNotice = err;
          _importNoticeIsWarning = true;
        });
        OxToast.show(toastContext, err);
        return false;
      }
      saved = res.snapshot;
      return true;
    });
    final committed = saved;
    if (!mounted || committed == null) return;
    setState(() {
      _pendingWallpaper = null;
      _pendingFonts = null;
      _savedSnapshot = committed;
      _draftVariant = committed.baseVariant;
      _draftConfig = committed.config;
      _draftDocument = committed.document.copy();
      _savedChatStyle = style;
      _draftChatStyle = style;
      _hasUnsavedDraft = false;
    });
    widget.onFontScaleChanged?.call(committed.config.fontScale);
    widget.onConfigCommitted?.call(committed.config);
    widget.onMotionChanged?.call(_motionFor(committed.config));
    if (toastContext.mounted) OxToast.show(toastContext, '外观方案已生效');
  }

  void _cancelDraft() {
    _pendingWallpaper = null;
    _pendingFonts = null;
    setState(() {
      _draftVariant = _savedSnapshot.baseVariant;
      _draftConfig = _savedSnapshot.config;
      _draftDocument = _savedSnapshot.document.copy();
      _draftChatStyle = _savedChatStyle;
      _hasUnsavedDraft = false;
      _importNotice = null;
      _importNoticeIsWarning = false;
    });
  }

  Future<void> _confirmAndResetInherited(BuildContext previewContext) async {
    if (_savingAssets) return;
    final base = _savedSnapshot.baseVariant.label;
    final draftNotice = _hasUnsavedDraft ? '当前草稿也会清除。' : '';
    var failed = false;
    final applied = await OxSheet.show<bool>(
      previewContext,
      title: '恢复默认外观',
      bodyHandlesScroll: true,
      child: StatefulBuilder(
        builder: (sheetContext, update) {
          final t = OxThemeScope.of(sheetContext);
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (failed)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '无法清除本地外观方案。当前设置已保留。',
                      style: t.typography.body.copyWith(
                        color: t.colors.statusError,
                      ),
                    ),
                  )
                else
                  Text(
                    '清除自定义配色、字号、壁纸和动效，恢复${base}默认外观。$draftNotice',
                    style: t.typography.bodyMuted,
                  ),
                SizedBox(height: t.spacing.lg),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    spacing: t.spacing.sm,
                    runSpacing: t.spacing.sm,
                    children: [
                      OxButton(
                        label: '取消',
                        tone: OxButtonTone.secondary,
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                      OxButton(
                        label: failed ? '重试' : '恢复默认',
                        tone: OxButtonTone.danger,
                        onPressed: () {
                          if (!mounted ||
                              ModalRoute.isCurrentOf(sheetContext) != true) {
                            return;
                          }
                          if (_resetInherited()) {
                            Navigator.of(sheetContext).pop(true);
                          } else {
                            update(() => failed = true);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (applied == true && mounted && previewContext.mounted) {
      OxToast.show(previewContext, '已恢复默认外观', tone: OxToastTone.success);
    }
  }

  bool _resetInherited() {
    final targetVariant = _savedSnapshot.baseVariant;
    final ok = _service.resetToInherited(
      variant: targetVariant,
      controller: widget.themeController,
    );
    if (!ok) return false;
    final fresh = _service.effectiveSaved(fallbackVariant: targetVariant);
    setState(() {
      _pendingWallpaper = null;
      _pendingFonts = null;
      _savedSnapshot = fresh;
      _draftVariant = fresh.baseVariant;
      _draftConfig = fresh.config;
      _draftDocument = fresh.document.copy();
      _draftChatStyle = _savedChatStyle;
      _hasUnsavedDraft = false;
      _importNotice = null;
      _importNoticeIsWarning = false;
    });
    widget.onFontScaleChanged?.call(fresh.config.fontScale);
    widget.onConfigCommitted?.call(fresh.config);
    widget.onMotionChanged?.call(_motionFor(fresh.config));
    return true;
  }

  OxMotionConfig _motionFor(OxAppearanceConfig config) => config.motionConfig(
    hapticsEnabled: widget.providers?.motion.hapticsEnabled ?? true,
  );

  @override
  Widget build(BuildContext context) {
    final activeTokens = OxThemeScope.maybeOf(context);
    final dark = widget.themeController.isDarkActive(
      platformBrightness: MediaQuery.maybePlatformBrightnessOf(context),
    );
    final canvasHex = _draftConfig.canvasHex;
    final customCanvasBrightness = canvasHex != null &&
            OxSkinProjection.hasCustomCanvas(_draftConfig, _draftVariant)
        ? OxSkinProjection.canvasBrightness(Color(canvasHex))
        : null;
    final previewTokens = _service.previewTokens(
      _draftConfig,
      baseVariant: _draftVariant,
      draftDocument: _draftDocument,
      fonts: _pendingFonts,
      dark: customCanvasBrightness != null
          ? customCanvasBrightness == Brightness.dark
          : dark,
    );
    final previewMotion = _motionFor(_draftConfig);
    Widget? themeComparison;
    if (_hasUnsavedDraft) {
      final savedTokens = activeTokens ??
          _service.previewTokens(
            _savedSnapshot.config,
            baseVariant: _savedSnapshot.baseVariant,
            draftDocument: _savedSnapshot.document,
            dark: dark,
          );
      themeComparison = OxMotionScope(
        config: previewMotion.copyWith(
          reduceMotion: previewMotion.reduceMotion ||
              _motionFor(_savedSnapshot.config).isReduced ||
              OxMotionScope.of(context).isReduced,
        ),
        child: AppearanceThemeComparison(
          key: _themeComparisonKey,
          savedTokens: savedTokens,
          savedConfig: _savedSnapshot.config,
          draftTokens: previewTokens,
          draftConfig: _draftConfig,
          draftWallpaper: _pendingWallpaper,
        ),
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: OxThemes.systemOverlayStyle(previewTokens),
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

              final isDark = t.brightness == Brightness.dark;
              return OxRadialThemeReveal(
                controller: _revealCtrl,
                child: Scaffold(
                  backgroundColor: t.colors.canvas,
                body: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.colors.canvas,
                    gradient: t.canvasGradient,
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Stack(
                          children: [
                            CustomScrollView(
                              controller: _scrollCtrl,
                              slivers: [
                                SliverAppBar(
                                  pinned: true,
                                  primary: true,
                                  leadingWidth: sp.pageHorizontal + 28,
                                  titleSpacing: 4,
                                  leading: Padding(
                                    padding: EdgeInsets.only(
                                      left: sp.pageHorizontal - 12,
                                    ),
                                    child: OxTopBarBackAction.maybeLeading(
                                      previewContext,
                                      color: t.colors.contentOnCanvas,
                                    ),
                                  ),
                                  backgroundColor: t.colors.canvas,
                                  systemOverlayStyle: OxThemes.systemOverlayStyle(t),
                                  surfaceTintColor: Colors.transparent,
                                  elevation: 0,
                                  scrolledUnderElevation: 0,
                                  bottom: PreferredSize(
                                    preferredSize: const Size.fromHeight(1.0),
                                    child: ColoredBox(
                                      color: t.colors.border.withValues(
                                        alpha: (0.45 + 0.45 * _scrollProgress)
                                            .clamp(0.0, 1.0),
                                      ),
                                      child: const SizedBox(
                                        height: 1.0,
                                        width: double.infinity,
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    '外观中心',
                                    style: t.typography.topBarTitle.copyWith(
                                      color: t.colors.contentOnCanvas,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                    actions: [
                                      Padding(
                                        padding: EdgeInsets.only(
                                          right: sp.pageHorizontal,
                                        ),
                                        child: Center(
                                          child: _hasUnsavedDraft
                                              ? Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 9,
                                                    vertical: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        t.colors.surfaceMuted,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            999),
                                                    border: Border.all(
                                                      color: t
                                                          .colors.borderDefault,
                                                      width: 0.8,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Container(
                                                        width: 6,
                                                        height: 6,
                                                        decoration:
                                                            BoxDecoration(
                                                          shape:
                                                              BoxShape.circle,
                                                          color: t.colors
                                                              .statusWarning,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Text(
                                                        '未保存草稿',
                                                        style: t
                                                            .typography.label
                                                            .copyWith(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: t.colors
                                                              .contentPrimary,
                                                          height: 1.2,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                )
                                              : Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: isDark
                                                        ? t.colors.surfaceElevated
                                                        : t.colors.surfaceMuted,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            999),
                                                    border: Border.all(
                                                      color: t
                                                          .colors.borderDefault,
                                                      width: 0.8,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Container(
                                                        width: 6,
                                                        height: 6,
                                                        decoration:
                                                            BoxDecoration(
                                                          shape:
                                                              BoxShape.circle,
                                                          color: t.colors
                                                              .statusSuccess,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Text(
                                                        '当前生效',
                                                        style: t
                                                            .typography.label
                                                            .copyWith(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: t.colors
                                                              .contentPrimary,
                                                          height: 1.2,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  SliverPadding(
                                    padding: EdgeInsets.all(sp.pageHorizontal),
                                    sliver: SliverList(
                                      delegate: SliverChildListDelegate(
                                        <Widget>[
                                          Listener(
                                            onPointerDown: (e) {
                                              _lastPresetTapGlobal = e.position;
                                            },
                                            child: PresetManagerPanel(
                                              themeController:
                                                  widget.themeController,
                                              activeVariant: _draftVariant,
                                              onSelectVariant:
                                                  _selectDraftVariantWithReveal,
                                              customPresets: _service.presets,
                                              currentConfig: _draftConfig,
                                              exportJsonBuilder:
                                                  _exportCurrentDraftJson,
                                              importNotice: _importNotice,
                                              importNoticeIsWarning:
                                                  _importNoticeIsWarning,
                                              themeComparison: themeComparison,
                                              onApplyCustomPreset:
                                                  _applyCustomPreset,
                                              onSaveAsCustomPreset:
                                                  _saveAsCustomPreset,
                                              onDeleteCustomPreset:
                                                  _deleteCustomPreset,
                                              onImportJson: _handleImportJson,
                                              onImportFile: (file, current) => _handleImportJson(
                                                file.json,
                                                current,
                                                package: file.package,
                                              ),
                                              onPickImportFile: () => _service.pickImportFile(
                                                widget.filePicker,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 16),
                                          ThemeEditorPanel(
                                            config: _draftConfig,
                                            customCanvasBrightness:
                                                customCanvasBrightness,
                                            onChanged: _updateDraft,
                                          ),
                                          const SizedBox(height: 16),
                                          WallpaperPanel(
                                            config: _draftConfig,
                                            photo: _pendingWallpaper,
                                            onPhoto: _selectWallpaper,
                                            filePicker: widget.filePicker,
                                            onChanged: _updateDraft,
                                          ),
                                          const SizedBox(height: 16),
                                          TypographyMotionPanel(
                                            config: _draftConfig,
                                            onChanged: _updateDraft,
                                            onSelectFont: _discardPendingFont,
                                            fontScaleOverride:
                                                widget.providers?.fontScaleOverride,
                                            bodyLineHeightOverride:
                                                widget.providers?.bodyLineHeightOverride,
                                          ),
                                          if (widget.providers != null) ...[
                                            const SizedBox(height: 16),
                                            ChatStylePanel(
                                              providers: widget.providers!,
                                              draft: _draftConfig,
                                              document: _draftDocument,
                                              styleDraft: _draftChatStyle,
                                              onStyleChanged: _updateChatStyleDraft,
                                            ),
                                          ],
                                          const SizedBox(height: 16),
                                          ShaderBackdropPanel(
                                            config: _draftConfig,
                                            preferredRefreshRate:
                                                widget.preferredRefreshRate,
                                            onRefreshRateChanged:
                                                widget.onRefreshRateChanged,
                                            onChanged: _updateDraft,
                                          ),
                                          const SizedBox(height: 56),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                height: 18,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: <Color>[
                                          t.colors.canvas.withValues(alpha: 0.0),
                                          t.colors.canvas.withValues(alpha: 0.92),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: EdgeInsets.fromLTRB(
                            sp.pageHorizontal,
                            10,
                            sp.pageHorizontal,
                            10 + MediaQuery.viewPaddingOf(previewContext).bottom,
                          ),
                          decoration: BoxDecoration(
                            color: t.colors.surface,
                            border: Border(
                              top: BorderSide(color: t.colors.borderDefault),
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: isDark
                                    ? const Color(0x33000000)
                                    : const Color(0x0F1E1914),
                                blurRadius: 8,
                                offset: const Offset(0, -1),
                              ),
                            ],
                          ),
                          child: OverflowBar(
                            alignment: MainAxisAlignment.spaceBetween,
                            spacing: sp.sm,
                            overflowSpacing: sp.xs,
                            overflowAlignment: OverflowBarAlignment.end,
                            children: [
                              Semantics(
                                container: true,
                                button: true,
                                enabled: !_savingAssets,
                                child: InkWell(
                                  borderRadius: t.radius.controlBorderRadius,
                                  onTap: _savingAssets
                                      ? null
                                      : () => _confirmAndResetInherited(
                                            previewContext,
                                          ),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minWidth: t.components.buttonMinHeight,
                                      minHeight: t.components.buttonMinHeight,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.restart_alt_rounded,
                                            size: 16,
                                            color: t.colors.contentPrimary,
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              '恢复继承',
                                              semanticsLabel: '恢复默认外观',
                                              style: t.typography.bodyMuted
                                                  .copyWith(
                                                    fontWeight: FontWeight.w500,
                                                    color:
                                                        t.colors.contentPrimary,
                                                  ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_hasUnsavedDraft)
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 10,
                                  runSpacing: sp.xs,
                                  children: [
                                    OxButton(
                                      label: '取消',
                                      tone: OxButtonTone.secondary,
                                      size: OxButtonSize.compact,
                                      onPressed: _cancelDraft,
                                    ),
                                    OxButton(
                                      label: '保存方案',
                                      tone: OxButtonTone.primary,
                                      size: OxButtonSize.compact,
                                      onPressed: _savingAssets
                                          ? null
                                          : () => _commitSave(previewContext),
                                    ),
                                  ],
                                )
                              else
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 15,
                                      color: t.colors.statusSuccess,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        '已保存',
                                        style: t.typography.label.copyWith(
                                          fontWeight: FontWeight.w500,
                                          color: t.colors.contentSecondary,
                                          height: 1.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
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
          ),
        ),
      ),
    );
  }
}
