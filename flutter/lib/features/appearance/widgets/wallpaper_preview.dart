import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

class WallpaperPreview extends StatelessWidget {
  const WallpaperPreview({super.key, this.bytes, this.path});

  final Uint8List? bytes;
  final String? path;

  @override
  Widget build(BuildContext context) {
    final ImageProvider source = bytes == null
        ? FileImage(File(path!))
        : MemoryImage(bytes!);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 112,
        width: double.infinity,
        child: Image(
          image: ResizeImage(
            source,
            width: 850,
            height: 320,
            policy: ResizeImagePolicy.fit,
          ),
          fit: BoxFit.cover,
          semanticLabel: '壁纸预览',
          errorBuilder: (_, _, _) => const Center(child: Text('无法显示壁纸预览')),
        ),
      ),
    );
  }
}
