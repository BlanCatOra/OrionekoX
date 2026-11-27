import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart' show sha256;

import '../ox_file_picker_service.dart';
import 'ox_image_mime.dart';

/// 从 GTK 交付的本地路径读取草稿附件。哈希和文本校验在后台进行。
Future<List<Map<String, Object>>> oxReadDesktopOpenFiles(List<String> paths) =>
    Isolate.run(() {
      final result = <Map<String, Object>>[];
      final seen = <String>{};
      for (final path in paths) {
        final file = File(path);
        final name = file.uri.pathSegments.lastOrNull ?? path;
        try {
          final resolved = file.resolveSymbolicLinksSync();
          if (!seen.add(resolved)) continue;
          final source = File(resolved);
          final before = source.statSync();
          if (before.type != FileSystemEntityType.file) {
            throw FormatException('「$name」不是普通文件。');
          }
          if (before.size > OxFilePickerService.maxAttachmentBytes) {
            throw FormatException('「$name」超过 16 MiB。');
          }
          final handle = source.openSync();
          late final List<int> bytes;
          try {
            bytes = handle.readSync(before.size + 1);
          } finally {
            handle.closeSync();
          }
          final after = source.statSync();
          if (bytes.length != before.size ||
              after.changed != before.changed ||
              after.modified != before.modified) {
            throw FormatException('「$name」已更改，请重新打开。');
          }
          var mime = oxImageMime(bytes);
          if (mime == null) {
            if (RegExp(
              r'\.(?:png|jpe?g|webp|gif)$',
              caseSensitive: false,
            ).hasMatch(name)) {
              throw FormatException('「$name」的内容与图片格式不符。');
            }
            String text;
            try {
              text = utf8.decode(bytes);
            } on FormatException {
              throw FormatException('「$name」不是 UTF-8 文本或支持的图片。');
            }
            if (text.contains(RegExp(r'[\x00-\x08\x0b\x0e-\x1f\x7f]'))) {
              throw FormatException('「$name」包含二进制数据。');
            }
            mime = name.toLowerCase().endsWith('.md')
                ? 'text/markdown'
                : 'text/plain';
          } else if (mime == 'image/bmp') {
            throw FormatException('「$name」请另存为 PNG、JPEG、GIF 或 WebP。');
          }
          result.add({
            'path': resolved,
            'name': name,
            'mime': mime,
            'bytes': bytes.length,
            'sha256': sha256.convert(bytes).toString(),
            'changed': after.changed.microsecondsSinceEpoch,
          });
        } on FileSystemException {
          throw FormatException('无法读取「$name」，请检查文件位置和读取权限。');
        }
      }
      return result;
    });
