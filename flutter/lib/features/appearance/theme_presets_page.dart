import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 主题预设库（滚动聚焦标本画廊 + 一键应用列表）。
///
/// 顶部以 [OxScrollFocusStrip] 横向轮播展示全部内置主题的真实令牌微缩标本，
/// 居中项自动平滑放大聚焦；下方保留完整索引列表便于快速对比与一键切换。
class ThemePresetsPage extends StatefulWidget {
  const ThemePresetsPage({super.key, required this.controller, this.providers});

  final OxThemeController controller;
  final OxAppProviders? providers;

  @override
  State<ThemePresetsPage> createState() => _ThemePresetsPageState();
}

class _ThemePresetsPageState extends State<ThemePresetsPage> {
  late final PageController _pages;
  late final ValueNotifier<int> _visiblePage;
  bool _details = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.controller.value.index;
    _visiblePage = ValueNotifier(initial);
    _pages = PageController(initialPage: initial, viewportFraction: .86);
  }

  bool _isActive(OxThemeVariant variant) =>
      !widget.controller.hasCommittedSkin && widget.controller.value == variant;

  void _select(OxThemeVariant variant) {
    final providers = widget.providers;
    if (!_isActive(variant)) {
      if (providers == null) {
        widget.controller.select(variant);
      } else if (!providers.applyThemePreset(variant)) {
        OxToast.show(context, '主题切换失败，请重试。', tone: OxToastTone.error);
        return;
      }
      setState(() {});
    }
    _focusPreset(variant);
  }

  void _restoreCustom() {
    if (widget.providers?.applyThemePreset(null) != true) {
      OxToast.show(context, '自定义主题切换失败，请重试。', tone: OxToastTone.error);
      return;
    }
    setState(() {});
    _focusPreset(widget.controller.value);
  }

  void _focusPreset(OxThemeVariant v) {
    if (!_pages.hasClients || _pages.page == v.index.toDouble()) return;
    final motion = OxMotionScope.of(context);
    if (motion.isReduced || MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(v.index);
    } else {
      _pages.animateToPage(
        v.index,
        duration: motion.expandDuration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _visiblePage.dispose();
    super.dispose();
  }

  static ({String title, String tagline}) _metaOf(OxThemeVariant v) {
    return switch (v) {
      OxThemeVariant.paperInk => (title: v.label, tagline: '陶土橙与衬线字'),
      OxThemeVariant.obsidianGlass => (title: v.label, tagline: '蓝灰色毛玻璃'),
      OxThemeVariant.terminalMono => (title: v.label, tagline: '等宽字与琥珀色'),
      OxThemeVariant.orreryAstral => (title: v.label, tagline: '灰阶底色与细分隔线'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final c = t.colors;
    const variants = OxThemeVariant.values;

    return OxPageScaffold(
      title: '主题预设库',
      children: [
        OxScrollFocusStrip(
          itemCount: variants.length,
          controller: _pages,
          onSelectedChanged: (page) => _visiblePage.value = page,
          padEnds: false,
          minScale: 0.94,
          minOpacity: 0.80,
          height:
              196 +
              ((MediaQuery.textScalerOf(context).scale(1.0) *
                              t.typography.scaleFactor) -
                          1.0)
                      .clamp(0.0, 0.8) *
                  88.0,
          listenableItemBuilder: (_, index, focus) {
            final v = variants[index];
            final preview = OxThemes.of(
              v,
              dark: t.brightness == Brightness.dark,
            );
            final pc = preview.colors;
            final meta = _metaOf(v);
            final active = _isActive(v);
            final isDarkPreview = preview.brightness == Brightness.dark;
            final grain = SizedBox.expand(
              child: OxPaperNoiseOverlay(
                opacity: isDarkPreview ? 0.024 : 0.034,
                grainColor: pc.contentPrimary,
                density: 110,
              ),
            );
            Widget specimen(Widget content) => v == OxThemeVariant.obsidianGlass
                ? _GlassPresetSpecimen(tokens: preview, child: content)
                : Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: pc.surface,
                      borderRadius: OxConcentricRadius.circular(
                        preview.radius.lg,
                        6,
                      ),
                      border: Border.all(color: pc.borderDefault, width: 0.85),
                    ),
                    child: content,
                  );

            return Padding(
              padding: EdgeInsets.only(
                right: index == variants.length - 1 ? 0 : 12,
                top: 2,
                bottom: 4,
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _select(v),
                child: Container(
                  decoration: BoxDecoration(
                    color: pc.canvas,
                    gradient: preview.canvasGradient,
                    borderRadius: preview.radius.cardBorderRadius,
                    border: Border.all(
                      color: active
                          ? pc.brandPrimary
                          : pc.borderStrong.withValues(alpha: 0.45),
                      width: active ? 1.5 : 1.0,
                    ),
                    boxShadow: preview.resolvedCardShadows,
                  ),
                  child: AnimatedBuilder(
                    animation: focus,
                    builder: (context, specimen) => OxLayeredParallax(
                      interactive: false,
                      externalOffset: Offset(
                        (1.0 - focus.value) * (index.isEven ? 0.55 : -0.55),
                        0.0,
                      ),
                      maxShift: 8.0,
                      borderRadius: preview.radius.cardBorderRadius,
                      backLayer: grain,
                      midLayer: const SizedBox.expand(),
                      frontLayer: specimen!,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  meta.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: preview.typography.cardTitle.copyWith(
                                    fontSize: t.typography.sp(17.5, max: 24.1),
                                    fontWeight: FontWeight.w700,
                                    color: pc.contentPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? pc.brandPrimary
                                      : pc.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(999),
                                  border: active
                                      ? null
                                      : Border.all(
                                          color: pc.borderDefault,
                                          width: 0.8,
                                        ),
                                ),
                                child: Text(
                                  active ? '当前' : _inkContrast(preview),
                                  style: preview.typography.mono.copyWith(
                                    fontSize: t.typography.sp(10.0, max: 13.8),
                                    fontWeight: FontWeight.w600,
                                    color: active
                                        ? pc.accentOn
                                        : pc.contentSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            meta.tagline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: preview.typography.bodyMuted.copyWith(
                              fontSize: t.typography.sp(12.0, max: 16.6),
                              color: pc.contentSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          // 微缩卡片标本
                          Expanded(
                            child: specimen(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: <Widget>[
                                  Text(
                                    '周五，下午 3:30 见。',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: preview
                                        .typography
                                        .resolvedBodyReading
                                        .copyWith(
                                          fontSize: 12.5,
                                          height: 1.48,
                                          fontWeight: FontWeight.w400,
                                          color: pc.contentPrimary,
                                        ),
                                  ),
                                  Row(
                                    children: <Widget>[
                                      for (final sw in <Color>[
                                        pc.canvas,
                                        pc.surface,
                                        pc.brandPrimary,
                                        pc.contentPrimary,
                                      ])
                                        Container(
                                          width: 15,
                                          height: 15,
                                          margin: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: sw,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: isDarkPreview
                                                  ? const Color(0x73FFFFFF)
                                                  : const Color(0x42000000),
                                              width: 1.0,
                                            ),
                                          ),
                                        ),
                                      Expanded(
                                        child: Text(
                                          'Aa · 0123',
                                          textAlign: TextAlign.right,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: preview.typography.mono
                                              .copyWith(
                                                fontSize: t.typography.sp(
                                                  10.0,
                                                  max: 13.8,
                                                ),
                                                fontWeight: FontWeight.w500,
                                                color: pc.contentSecondary,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        SizedBox(height: sp.lg),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: OxButton(
                  label: _details ? '收起参数' : '主题参数',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () => setState(() => _details = !_details),
                ),
              ),
            ),
            ValueListenableBuilder<int>(
              valueListenable: _visiblePage,
              builder: (context, page, _) => Text(
                '${page + 1} / ${variants.length}',
                semanticsLabel: '预览第 ${page + 1} 款，共 ${variants.length} 款',
                style: t.typography.mono.copyWith(color: c.contentSecondary),
              ),
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        if (widget.providers?.themeSkinService.hasSavedCustomSkin == true) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: widget.controller.hasCommittedSkin
                ? Text('当前为自定义主题', style: t.typography.bodyMuted)
                : OxButton(
                    label: '切回自定义主题',
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: _restoreCustom,
                  ),
          ),
          SizedBox(height: sp.sm),
        ],
        ...variants.map((v) {
          final active = _isActive(v);
          final meta = _metaOf(v);
          final preview = OxThemes.of(v, dark: t.brightness == Brightness.dark);
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: _PresetRow(
              variant: v,
              description: meta.tagline,
              preview: preview,
              active: active,
              details: _details,
              onSelect: () => _select(v),
            ),
          );
        }),
      ],
    );
  }
}

String _inkContrast(OxThemeTokens t) =>
    '${OxContrastAudit.contrastRatio(t.colors.contentPrimary, t.colors.surface).toStringAsFixed(1)}:1';

class _GlassPresetSpecimen extends StatelessWidget {
  const _GlassPresetSpecimen({required this.tokens, required this.child});

  final OxThemeTokens tokens;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = tokens.colors;
    final dark = tokens.brightness == Brightness.dark;
    final translucent = OxGlassScope.of(context) != OxBackdropMode.opaque;
    final clip = OxConcentricRadius.circular(tokens.radius.lg, 6);
    final plateRadius = OxConcentricRadius.circular(tokens.radius.lg, 8);
    Color tint(double amount) => Color.lerp(c.canvas, c.brandPrimary, amount)!;

    // 滤镜在标本内部合成，采样同一张标本的底色和后片。
    return RepaintBoundary(
      key: const ValueKey('glass-preset-specimen'),
      child: ClipRRect(
        borderRadius: clip,
        clipBehavior: translucent
            ? Clip.antiAliasWithSaveLayer
            : Clip.antiAlias,
        child: ColoredBox(
          color: tint(0.09),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: AlignmentDirectional.topEnd,
                child: FractionallySizedBox(
                  widthFactor: 0.56,
                  heightFactor: 0.77,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(top: 3, end: 4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: plateRadius,
                        border: Border.all(color: tint(0.72)),
                        gradient: LinearGradient(
                          begin: AlignmentDirectional.topEnd,
                          end: AlignmentDirectional.bottomStart,
                          colors: [tint(0.65), tint(0.35)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 12, end: 17),
                child: OxGlassSurface(
                  tier: OxGlassBlurTier.staticBlur,
                  blurSigma: 2.8,
                  borderRadius: plateRadius,
                  tintColor: c.glassFallback.withValues(
                    alpha: dark ? 0.72 : 0.64,
                  ),
                  fallbackColor: c.glassFallback.withAlpha(255),
                  borderColor: c.glassBorder.withValues(
                    alpha: dark ? 0.52 : 0.92,
                  ),
                  innerHighlightColor: c.glassHighlight.withValues(
                    alpha: dark ? 0.48 : 0.95,
                  ),
                  padding: const EdgeInsets.all(12),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetRow extends StatelessWidget {
  const _PresetRow({
    required this.variant,
    required this.description,
    required this.preview,
    required this.active,
    required this.details,
    required this.onSelect,
  });

  final OxThemeVariant variant;
  final String description;
  final OxThemeTokens preview;
  final bool active;
  final bool details;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final ratio = _inkContrast(preview);
    final title = Text(variant.label, style: t.typography.cardTitle);
    final detail = Text(description, style: t.typography.bodyMuted);
    final stats = Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          variant.name,
          style: t.typography.mono.copyWith(
            color: c.contentSecondary,
            fontSize: t.typography.sp(11, max: 15.2),
          ),
        ),
        Text(
          '正文对比度 $ratio',
          style: t.typography.mono.copyWith(
            color: c.contentSecondary,
            fontSize: t.typography.sp(11, max: 15.2),
          ),
        ),
      ],
    );
    final swatch = Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: preview.colors.canvas,
        border: Border.all(color: c.borderStrong),
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 13,
        height: 13,
        decoration: BoxDecoration(
          color: preview.colors.brandPrimary,
          shape: BoxShape.circle,
        ),
      ),
    );
    final action = DecoratedBox(
      decoration: BoxDecoration(
        color: active ? c.surfaceTinted : c.surfaceElevated,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: active ? c.accentInk : c.borderDefault),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (active) ...[
              Icon(Icons.check_rounded, size: 14, color: c.accentInk),
              const SizedBox(width: 4),
            ],
            Text(
              active ? '当前' : '应用',
              style: t.typography.label.copyWith(
                color: active ? c.accentInk : c.contentPrimary,
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      label: details
          ? '${variant.label}，$description，${variant.name}，正文对比度 $ratio'
          : '${variant.label}，$description',
      selected: active,
      button: true,
      onTap: onSelect,
      excludeSemantics: true,
      child: OxKeyboardAction(
        surfaceColor: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        onActivate: onSelect,
        child: OxPressScale(
          pressedScale: 0.99,
          onTap: onSelect,
          child: Container(
            key: ValueKey('preset-row-${variant.name}'),
            padding: EdgeInsets.all(t.spacing.cardPadding),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: t.radius.cardBorderRadius,
              border: Border.all(color: active ? c.accentInk : c.borderDefault),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final em = MediaQuery.textScalerOf(context)
                    .scale(t.typography.label.fontSize ?? 12);
                final compact = box.maxWidth < 16 * em + 64;
                final summary = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (compact) ...[
                      Row(
                        children: [
                          swatch,
                          const SizedBox(width: 10),
                          Expanded(child: title),
                          const SizedBox(width: 4),
                          action,
                        ],
                      ),
                      const SizedBox(height: 6),
                      detail,
                    ] else
                      Row(
                        children: [
                          swatch,
                          const SizedBox(width: 12),
                          Expanded(
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [title, detail],
                            ),
                          ),
                          const SizedBox(width: 10),
                          action,
                        ],
                      ),
                    if (details) ...[const SizedBox(height: 8), stats],
                  ],
                );
                return summary;
              },
            ),
          ),
        ),
      ),
    );
  }
}
