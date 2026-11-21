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

  static ({String title, String tagline, String contrastTag}) _metaOf(
    OxThemeVariant v,
  ) {
    return switch (v) {
      OxThemeVariant.paperInk => (
        title: '浅色纸墨',
        tagline: '暖米棉纸 × 陶红印章 × 衬线长文阅读',
        contrastTag: 'AAA 14.2:1',
      ),
      OxThemeVariant.obsidianGlass => (
        title: '深色玻璃',
        tagline: '曜石夜空 × 霜感毛玻璃 × 钴蓝微光聚焦',
        contrastTag: 'AAA 16.4:1',
      ),
      OxThemeVariant.terminalMono => (
        title: '深色终端',
        tagline: '墨绿磷光 × 全等宽字排 × 琥珀指令标尺',
        contrastTag: 'AAA 15.1:1',
      ),
      OxThemeVariant.orreryAstral => (
        title: '星仪素纸',
        tagline: '美术馆素纸 × 碳墨衬线 × 天文仪器美学',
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
    final initialIdx = variants.indexOf(controller.value).clamp(0, variants.length - 1);

    return OxPageScaffold(
      title: '主题预设库',
      subtitle: '当前：${t.id} · 左右滑动预览全部主题标本',
      children: [
        OxScrollFocusStrip(
          itemCount: variants.length,
          initialIndex: initialIdx,
          viewportFraction: 0.80,
          minScale: 0.90,
          minOpacity: 0.80,
          height: 212,
          itemBuilder: (ctx, index, focus) {
            final v = variants[index];
            final preview = OxThemes.of(v);
            final pc = preview.colors;
            final meta = _metaOf(v);
            final active = controller.value == v;
            final isDarkPreview = preview.brightness == Brightness.dark;

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => controller.select(v),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: preview.resolvedCanvasGradient,
                    borderRadius: preview.radius.cardBorderRadius,
                    border: Border.all(
                      color: active ? pc.brandPrimary : pc.borderStrong.withValues(alpha: 0.45),
                      width: active ? 1.6 : 1.0,
                    ),
                    boxShadow: preview.resolvedCardShadows,
                  ),
                  child: ClipRRect(
                    borderRadius: preview.radius.cardBorderRadius,
                    child: Stack(
                      children: <Widget>[
                        Positioned.fill(
                          child: OxPaperNoiseOverlay(
                            opacity: isDarkPreview ? 0.025 : 0.036,
                            grainColor: pc.contentPrimary,
                            density: 110,
                          ),
                        ),
                        Padding(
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
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w700,
                                        color: pc.contentPrimary,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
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
                                        fontSize: 9.5,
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
                                  fontSize: 11.5,
                                  color: pc.contentSecondary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              // 微缩卡片标本
                              Expanded(
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: pc.surface,
                                    borderRadius: OxConcentricRadius.circular(
                                      preview.radius.lg,
                                      6,
                                    ),
                                    border: Border.all(
                                      color: pc.borderDefault,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: <Widget>[
                                      Text(
                                        '纸墨与星仪 · Typography 01',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: preview.typography.resolvedBodyReading
                                            .copyWith(
                                          fontSize: 13.0,
                                          fontWeight: FontWeight.w500,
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
                                              width: 14,
                                              height: 14,
                                              margin: const EdgeInsets.only(right: 6),
                                              decoration: BoxDecoration(
                                                color: sw,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: pc.borderStrong
                                                      .withValues(alpha: 0.45),
                                                  width: 0.8,
                                                ),
                                              ),
                                            ),
                                          Expanded(
                                            child: Text(
                                              preview.id,
                                              textAlign: TextAlign.right,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: preview.typography.mono.copyWith(
                                                fontSize: 9.5,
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
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        SizedBox(height: sp.md),
        Text(
          '全部内置预设',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
          ),
        ),
        SizedBox(height: sp.sm),
        ...variants.map((v) {
          final active = controller.value == v;
          final meta = _metaOf(v);
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              highlighted: active,
              onTap: () => controller.select(v),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(v.name, style: t.typography.cardTitle),
                        const SizedBox(height: 2),
                        Text(
                          '${meta.title} · ${meta.contrastTag}',
                          style: t.typography.bodyMuted.copyWith(
                            fontSize: 12.0,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OxBadge(
                    label: active ? '使用中' : '应用',
                    tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
