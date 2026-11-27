import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../ox_file_picker_service.dart';

/// 每次粘贴拥有独立的私有目录。草稿确认之前，仅创建者可以回收它。
class OxClipboardImage {
  const OxClipboardImage(this.file, this.digest, this.bytes);

  final File file;
  final String digest;
  final int bytes;

  static Future<OxClipboardImage> stage(Uint8List png, String? statePath) {
    if (statePath == null || statePath.isEmpty) {
      throw const FormatException('无法打开聊天附件目录。');
    }
    if (png.length > OxFilePickerService.maxAttachmentBytes) {
      throw const FormatException('剪贴板图片超过附件大小上限。');
    }
    const header = [
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
      0,
      0,
      0,
      13,
      73,
      72,
      68,
      82,
    ];
    if (png.length < 33 ||
        header.indexed.any((item) => png[item.$1] != item.$2)) {
      throw const FormatException('剪贴板中的 PNG 图片无法读取。');
    }
    final data = TransferableTypedData.fromList([png]);
    return Isolate.run(() {
      final content = data.materialize().asUint8List();
      final root = Directory('$statePath.clipboard')
        ..createSync(recursive: true);
      final directory = root.createTempSync('image-');
      try {
        final file = File('${directory.path}/截图.png')
          ..writeAsBytesSync(content, flush: true);
        return OxClipboardImage(
          file,
          sha256.convert(content).toString(),
          content.length,
        );
      } catch (_) {
        directory.deleteSync(recursive: true);
        rethrow;
      }
    });
  }

  Future<void> discard() async {
    try {
      await file.parent.delete(recursive: true);
    } on PathNotFoundException {
      // 目录已被移除时，回收完成。
    }
  }
}
