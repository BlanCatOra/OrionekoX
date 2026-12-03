import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_attachment_image.dart';
import 'package:orionekox/core/widgets/ox_cached_image.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_image_tint.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_skeleton.dart';

/// 6. 原位全屏展开图片缩略图组件。
///
/// 点击后从缩略图在屏幕中的真实位置与尺寸连续扩张铺满全屏，支持双指缩放与下拉关闭；
/// 关闭时缩回原位；若原缩略图已滚出可视区域则退化为柔和淡出。
class OxExpandableImage extends StatelessWidget {
  const OxExpandableImage({
    super.key,
    required this.title,
    this.imagePath,
    this.expectedSha256 = '',
    this.expectedBytes = -1,
    this.imageProvider,
    this.fullscreenImageProvider,
    this.subtitle,
    this.thumbnailBuilder,
    this.width = 136.0,
    this.height = 96.0,
    this.borderRadius,
    this.insetFullscreenImage = false,
  });

  final String title;
  final String? imagePath;
  final String expectedSha256;
  final int expectedBytes;

  /// 调用方提供的预览图，可指定解码尺寸。
  final ImageProvider<Object>? imageProvider;

  /// 全屏按需加载的清晰版本，加载时继续显示已有预览。
  final ImageProvider<Object>? fullscreenImageProvider;
  final String? subtitle;
  final WidgetBuilder? thumbnailBuilder;
  final double width;
  final double height;
  final BorderRadius? borderRadius;

  /// 在预览控件之间完整显示截图。
  final bool insetFullscreenImage;

  bool get _hasRealFile =>
      imagePath != null &&
      imagePath!.trim().isNotEmpty &&
      File(imagePath!.trim()).existsSync();

  OxAttachmentImage? _attachment({bool full = false}) =>
      expectedSha256.isEmpty
          ? null
          : OxAttachmentImage(
              imagePath ?? '',
              expectedSha256,
              expectedBytes,
              full: full,
            );

  ImageProvider<Object>? get _previewSource =>
      _attachment() ??
      imageProvider ??
      (_hasRealFile ? oxLocalImageProvider(imagePath!.trim()) : null);

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final radius = borderRadius ?? t.radius.controlBorderRadius;

    return OxInPlaceExpandable(
      sourceBorderRadius: radius,
      scrimColor: c.surfaceOverlay,
      semanticLabel: '展开查看图片：$title',
      thumbnailBuilder:
          thumbnailBuilder ??
          (ctx) {
            return Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: radius,
                border: Border.all(
                  color: c.borderDefault,
                  width: t.components.borderThin,
                ),
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: _buildPreviewVisual(ctx, fullscreen: false),
              ),
            );
          },
      fullscreenBuilder: (ctx, close) => OxImageTint(
        image: _previewSource ?? fullscreenImageProvider,
        child: Builder(builder: (context) => _buildFullscreen(context, close)),
      ),
    );
  }

  Widget _buildFullscreen(BuildContext ctx, VoidCallback close) {
    final fullTokens = OxThemeScope.of(ctx);
    final fc = fullTokens.colors;
    final topPad = MediaQuery.paddingOf(ctx).top;
    final bottomPad = MediaQuery.paddingOf(ctx).bottom;
    final transition = OxMotionScope.of(ctx).microDuration;
    final chrome = OxImageTint.surface(
      ctx,
      fc.surfaceElevated,
      ink: fc.contentPrimary,
      strength: 0.18,
      opacity: 0.84,
    );

    return Material(
      color: fc.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Padding(
            padding: insetFullscreenImage
                ? EdgeInsets.fromLTRB(14, topPad + 68, 14, bottomPad + 64)
                : EdgeInsets.zero,
            child: InteractiveViewer(
              minScale: 0.85,
              maxScale: 4.0,
              child: Center(child: _buildPreviewVisual(ctx, fullscreen: true)),
            ),
          ),
          Positioned(
            top: topPad + 10,
            left: 14,
            right: 14,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: AnimatedContainer(
                    duration: transition,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: chrome.withValues(alpha: 0.92),
                      borderRadius: fullTokens.radius.capsuleBorderRadius,
                      border: Border.all(color: fc.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: fullTokens.typography.body.copyWith(
                            fontSize: fullTokens.typography.sp(13.5, max: 18.6),
                            fontWeight: FontWeight.w600,
                            color: fc.contentPrimary,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: fullTokens.typography.topBarSubtitle,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Semantics(
                  container: true,
                  button: true,
                  label: '关闭全屏预览',
                  onTap: close,
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: close,
                    child: AnimatedContainer(
                      duration: transition,
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: chrome.withValues(alpha: 0.92),
                        border: Border.all(color: fc.borderSubtle),
                      ),
                      alignment: Alignment.center,
                      child: OxIcon(
                        OxIconGlyph.close,
                        size: 18,
                        color: fc.contentPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomPad + 14,
            child: IgnorePointer(
              child: Center(
                child: AnimatedContainer(
                  duration: transition,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: chrome.withValues(alpha: 0.84),
                    borderRadius: fullTokens.radius.capsuleBorderRadius,
                    border: Border.all(color: fc.borderSubtle),
                  ),
                  child: Text(
                    '双指缩放 · 下拉或点关闭缩回原位',
                    style: fullTokens.typography.topBarSubtitle,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewVisual(BuildContext context, {required bool fullscreen}) {
    final t = OxThemeScope.of(context);
    final source = _previewSource;
    final preview = source == null
        ? _buildFallbackCanvas(t, fullscreen)
        : Image(
            key: ValueKey(source),
            image: source,
            fit: fullscreen ? BoxFit.contain : BoxFit.cover,
            frameBuilder: fullscreen
                ? null
                : (_, child, frame, cached) => OxImageReveal(
                    frame: frame,
                    wasSynchronouslyLoaded: cached,
                    placeholder: const OxImageSkeleton(),
                    child: child,
                  ),
            errorBuilder: (_, error, _) => source is! OxAttachmentImage
                ? _buildFallbackCanvas(t, fullscreen)
                : _attachmentError(t, error, fullscreen),
          );
    final detail = fullscreen
        ? _attachment(full: true) ?? fullscreenImageProvider
        : null;
    if (detail == null) return preview;
    return Image(
      image: detail,
      fit: BoxFit.contain,
      frameBuilder: (_, child, frame, _) => frame == null ? preview : child,
      errorBuilder: (_, error, _) => detail is! OxAttachmentImage
          ? preview
          : _attachmentError(t, error, true),
    );
  }

  Widget _attachmentError(OxThemeTokens t, Object error, bool fullscreen) {
    final label = error is OxImageReadError ? error.label : '无法读取原图';
    return Center(
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: fullscreen ? t.typography.body : t.typography.topBarSubtitle,
      ),
    );
  }

  Widget _buildFallbackCanvas(OxThemeTokens t, bool fullscreen) {
    final c = t.colors;
    return Container(
      width: fullscreen ? 320 : double.infinity,
      height: fullscreen ? 240 : double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[c.surfaceTinted, c.surfaceSubtle],
        ),
        borderRadius: fullscreen ? t.radius.cardBorderRadius : null,
        border: fullscreen ? Border.all(color: c.borderDefault) : null,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            Icons.image_outlined,
            size: fullscreen ? 38 : 22,
            color: c.accentInk,
          ),
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: fullscreen ? 2 : 1,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: fullscreen
                ? t.typography.body
                : t.typography.topBarSubtitle.copyWith(color: c.contentPrimary),
          ),
          if (fullscreen && subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: t.typography.topBarSubtitle,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
