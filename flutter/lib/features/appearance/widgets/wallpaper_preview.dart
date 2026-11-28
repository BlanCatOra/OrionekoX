import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

class WallpaperPreview extends StatelessWidget {
  const WallpaperPreview({super.key, this.bytes, this.path}) : _fill = false;

  const WallpaperPreview.fill({super.key, this.bytes, this.path})
    : _fill = true;

  final Uint8List? bytes;
  final String? path;
  final bool _fill;

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    if (viewport.isEmpty) return const SizedBox.shrink();
    final ImageProvider source = bytes == null
        ? FileImage(File(path!))
        : MemoryImage(bytes!);
    final landscape = viewport.width >= viewport.height;
    final image = Image(
      image: ResizeImage(
        source,
        width: landscape ? 850 : 320,
        height: landscape ? 320 : 850,
        policy: ResizeImagePolicy.fit,
      ),
      fit: BoxFit.cover,
      excludeFromSemantics: _fill,
      semanticLabel: _fill ? null : '壁纸预览',
      errorBuilder: (_, _, _) => _fill
          ? const SizedBox.shrink()
          : const Center(child: Text('无法显示壁纸预览')),
    );
    if (_fill) return image;

    // 壁纸铺满整个窗口，缩略图使用相同的取景范围。
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (viewport.height / 4).clamp(112.0, 192.0),
        ),
        child: AspectRatio(
          aspectRatio: viewport.aspectRatio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: image,
          ),
        ),
      ),
    );
  }
}
