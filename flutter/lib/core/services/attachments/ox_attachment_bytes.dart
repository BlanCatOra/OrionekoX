import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;

/// 校验与接收方消费同一批文件字节。只取摘要时不在内存保留原件。
Future<String> readAttachmentDigest({
  required String path,
  required int expectedBytes,
  required void Function(int size) checkSize,
  void Function(List<int>)? onChunk,
  bool Function()? active,
}) async {
  if (path.isEmpty || path.contains('\u0000')) {
    throw const FormatException('本机找不到原件，请重新选择。');
  }
  final file = File(path);
  const changed = FormatException('本机文件已更改，请重新选择。');
  final before = await file.stat();
  if (before.type != FileSystemEntityType.file) {
    throw const FormatException('本机找不到原件，请重新选择。');
  }
  if (expectedBytes >= 0 && expectedBytes != before.size) throw changed;
  checkSize(before.size);
  int read = 0;
  final chunks = file.openRead(0, before.size).map((chunk) {
    if (active?.call() == false) throw const FormatException('读取已取消。');
    read += chunk.length;
    if (read > before.size) throw changed;
    onChunk?.call(chunk);
    return chunk;
  });
  final digest = (await sha256.bind(chunks).single).toString();
  final after = await file.stat();
  if (read != before.size ||
      after.type != before.type ||
      after.size != before.size ||
      after.modified != before.modified ||
      after.changed != before.changed) {
    throw changed;
  }
  return digest;
}
