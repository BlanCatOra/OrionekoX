import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

ImageProvider<Object> oxLocalImageProvider(String path) => FileImage(File(path));

/// 懒加载与降采样图片组件：列表缩略图默认限制解码宽度以减少主线程阻塞，
/// 点击放大预览时再切换为原图分辨率。
class OxCachedImage extends StatelessWidget {
  const OxCachedImage({
    super.key,
    required this.source,
    this.thumbnail = true,
    this.cacheWidth = 480,
    this.height = 140,
    this.fit = BoxFit.cover,
  });

  final String source;
  final bool thumbnail;
  final int cacheWidth;
  final double height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final decodeWidth = thumbnail ? cacheWidth : null;

    Widget child;
    if (source.startsWith('http://') || source.startsWith('https://')) {
      child = CachedNetworkImage(
        imageUrl: source,
        memCacheWidth: decodeWidth,
        height: height,
        width: double.infinity,
        fit: fit,
        placeholder: (_, _) => Container(
          height: height,
          color: t.colors.surfaceSubtle,
        ),
        errorWidget: (_, _, _) => _errorBox(t.colors.surfaceSubtle, t.colors.inkMuted),
      );
    } else {
      final file = File(source);
      if (!file.existsSync()) {
        child = _errorBox(t.colors.surfaceSubtle, t.colors.inkMuted);
      } else {
        child = Image.file(
          file,
          cacheWidth: decodeWidth,
          gaplessPlayback: true,
          height: height,
          width: double.infinity,
          fit: fit,
        );
      }
    }

    return ClipRRect(
      borderRadius: t.radius.controlBorderRadius,
      child: child,
    );
  }

  Widget _errorBox(Color bg, Color fg) {
    return Container(
      height: height,
      width: double.infinity,
      alignment: Alignment.center,
      color: bg,
      child: Icon(Icons.broken_image_outlined, size: 22, color: fg),
    );
  }
}
