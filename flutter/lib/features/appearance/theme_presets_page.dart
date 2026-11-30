import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 主题预设库（滚动聚焦标本画廊 + 一键应用列表）。
///
/// 顶部以 [OxScrollFocusStrip] 横向轮播展示全部内置主题的真实令牌微缩标本，
/// 居中项自动平滑放大聚焦；下方保留完整索引列表便于快速对比与一键切换。
class ThemePresetsPage extends StatelessWidget {
  const ThemePresetsPage({super.key, required this.controller});

  final OxThemeController controller;

  static ({String title, String tagline, String sampleLine, String contrastTag})
      _metaOf(OxThemeVariant v) {
    return switch (v) {
      OxThemeVariant.paperInk => (
        title: v.label,
        tagline: '暖纸色与陶土橙',
        sampleLine: '纸页留白间，保持克制清晰的阅读秩序。',
        contrastTag: 'AAA 14.2:1',
      ),
      OxThemeVariant.obsidianGlass => (
        title: v.label,
        tagline: '蓝灰色毛玻璃',
        sampleLine: '低眩光深空层次，让夜间思考与终端协作更专注。',
        contrastTag: 'AAA 16.4:1',
      ),
      OxThemeVariant.terminalMono => (
        title: v.label,
        tagline: '等宽字与琥珀色',
        sampleLine: '所有数字、路径与命令严格按等宽字符网格对齐。',
        contrastTag: 'AAA 15.1:1',
      ),
      OxThemeVariant.orreryAstral => (
        title: v.label,
        tagline: '灰白底色与衬线字',
        sampleLine: '灰白画布与细分隔线。',
        contrastTag: 'AAA 16.8:1',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final c = t.colors;
    const variants = OxThemeVariant.values;
    final initialIdx =
        variants.indexOf(controller.value).clamp(0, variants.length - 1);

    return OxPageScaffold(
      title: '主题预设库',
      subtitle: '当前：${_metaOf(controller.value).title} · 左右滑动预览全部主题标本',
      children: [
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: <Color>[
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: <double>[0.0, 0.85, 0.99],
          ).createShader(bounds),
          child: OxScrollFocusStrip(
            itemCount: variants.length,
            initialIndex: initialIdx,
            viewportFraction: 0.90,
            padEnds: false,
            minScale: 0.94,
            minOpacity: 0.80,
            height: 188 +
                ((MediaQuery.textScalerOf(context).scale(1.0) *
                                t.typography.scaleFactor) -
                            1.0)
                        .clamp(0.0, 0.8) *
                    78.0,
            itemBuilder: (ctx, index, focus) {
            final v = variants[index];
            final preview = OxThemes.of(
              v,
              dark: t.brightness == Brightness.dark,
            );
            final pc = preview.colors;
            final meta = _metaOf(v);
            final active = controller.value == v;
            final isDarkPreview = preview.brightness == Brightness.dark;
            final parallaxShift = Offset(
              (1.0 - focus) * (index.isEven ? 0.55 : -0.55),
              0.0,
            );

            return Padding(
              padding: EdgeInsets.only(
                right: index == variants.length - 1 ? 0 : 12,
                top: 2,
                bottom: 4,
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => controller.select(v),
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
                  child: OxLayeredParallax(
                    interactive: false,
                    externalOffset: parallaxShift,
                    maxShift: 8.0,
                    borderRadius: preview.radius.cardBorderRadius,
                    backLayer: SizedBox.expand(
                      child: OxPaperNoiseOverlay(
                        opacity: isDarkPreview ? 0.024 : 0.034,
                        grainColor: pc.contentPrimary,
                        density: 110,
                      ),
                    ),
                    midLayer: const SizedBox.expand(),
                    frontLayer: Padding(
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
                                      style: preview.typography.cardTitle
                                          .copyWith(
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
                                      active ? '当前使用' : meta.contrastTag,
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
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: pc.surface,
                                    borderRadius: OxConcentricRadius.circular(
                                      preview.radius.lg,
                                      6,
                                    ),
                                    border: Border.all(
                                      color: pc.borderDefault,
                                      width: 0.85,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: <Widget>[
                                      Text(
                                        meta.sampleLine,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: preview
                                            .typography.resolvedBodyReading
                                            .copyWith(
                                          fontSize: 12.5,
                                          height: 1.48,
                                          fontWeight: FontWeight.w400,
                                          color: pc.contentSecondary,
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
                                              preview.id,
                                              textAlign: TextAlign.right,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: preview.typography.mono
                                                  .copyWith(
                                                fontSize: t.typography.sp(10.0, max: 13.8),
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
        ),
        SizedBox(height: sp.lg),
        Text(
          '全部内置预设',
          style: t.typography.label.copyWith(
            fontSize: t.typography.sp(12.5, max: 17.2),
            fontWeight: FontWeight.w600,
            letterSpacing: 0.35,
            color: c.contentSecondary,
          ),
        ),
        SizedBox(height: sp.sm),
        ...variants.map((v) {
          final active = controller.value == v;
          final meta = _metaOf(v);
          final preview = OxThemes.of(
            v,
            dark: t.brightness == Brightness.dark,
          );
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OxPressScale(
              pressedScale: 0.99,
              onTap: () => controller.select(v),
              child: Container(
                padding: EdgeInsets.all(sp.cardPadding),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: t.radius.cardBorderRadius,
                  border: Border.all(
                    color: c.borderDefault,
                    width: 0.9,
                  ),
                  boxShadow: t.resolvedCardShadows,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: preview.colors.canvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: c.borderStrong.withValues(alpha: 0.48),
                          width: 1.1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: preview.colors.brandPrimary,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: preview.brightness == Brightness.dark
                                ? const Color(0x66FFFFFF)
                                : const Color(0x44000000),
                            width: 1.0,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  meta.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.cardTitle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  v.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.mono.copyWith(
                                    fontSize: t.typography.sp(11.0, max: 15.2),
                                    color: c.contentPrimary.withValues(
                                      alpha: t.brightness == Brightness.dark
                                          ? 0.78
                                          : 0.72,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: <Widget>[
                              Flexible(
                                flex: 0,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5.0,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.surfaceMuted,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: c.borderStrong
                                          .withValues(alpha: 0.34),
                                      width: 0.75,
                                    ),
                                  ),
                                  child: Text(
                                    meta.contrastTag,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.typography.mono.copyWith(
                                      fontSize: t.typography.sp(10.2, max: 13.5),
                                      fontWeight: FontWeight.w600,
                                      color: c.contentPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  meta.tagline.split(' × ').take(2).join(' × '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.bodyMuted.copyWith(
                                    fontSize: t.typography.sp(12.0, max: 15.5),
                                    color: c.contentPrimary.withValues(
                                      alpha: t.brightness == Brightness.dark
                                          ? 0.78
                                          : 0.74,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 64),
                      child: active
                          ? Container(
                              constraints: const BoxConstraints(minHeight: 28),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: c.surfaceTinted,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: c.brandPrimary.withValues(alpha: 0.34),
                                  width: 0.9,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.check_rounded,
                                    size: 13,
                                    color: c.accentInk,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '当前',
                                    style: t.typography.label.copyWith(
                                      fontSize: t.typography.sp(11.5, max: 15.9),
                                      fontWeight: FontWeight.w600,
                                      color: c.accentInk,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Container(
                              height: 28,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: c.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: c.borderStrong.withValues(alpha: 0.76),
                                  width: 1.0,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '应用',
                                style: t.typography.label.copyWith(
                                  fontSize: t.typography.sp(12.0, max: 16.6),
                                  fontWeight: FontWeight.w600,
                                  color: c.contentPrimary,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 6),
        OxCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.tune_rounded,
                size: 18,
                color: c.contentSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '共 ${variants.length} 套内置主题预设 · 返回外观中心可调整圆角、间距密度与 JSON 导入导出。',
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: t.typography.sp(12.5, max: 17.2),
                    height: 1.5,
                    color: c.contentSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
