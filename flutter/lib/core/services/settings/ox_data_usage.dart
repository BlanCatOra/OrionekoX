import 'dart:io';

/// 本地数据占用统计。
///
/// 只统计能从真实来源读到的量：状态文件字节数、会话数、记忆条数、
/// 附件条数。读不到的量返回 -1，由界面显示「未知」，不猜测。
class OxDataUsage {
  const OxDataUsage({
    this.stateFileBytes = -1,
    this.sessionCount = -1,
    this.memoryCount = -1,
    this.attachmentCount = -1,
  });

  /// 状态文件字节数；-1 表示未知。
  final int stateFileBytes;

  /// 会话数；-1 表示未知。
  final int sessionCount;

  /// 记忆条数；-1 表示未知。
  final int memoryCount;

  /// 附件条数；-1 表示未知。
  final int attachmentCount;

  /// 是否读到任何真实数据。
  ///
  /// 只有状态文件真实存在才算有数据：会话、记忆、附件为 0 是合法结果，
  /// 但状态文件读不到时说明本地还没有可统计的存储。
  bool get hasData => stateFileBytes >= 0;

  /// 可读的字节文本；未知时返回「未知」。
  String get stateFileLabel =>
      stateFileBytes < 0 ? '未知' : formatBytes(stateFileBytes);
}

/// 把字节数格式化成可读文本。
///
/// 小于 1 KB 显示 B，小于 1 MB 显示 KB，其余显示 MB，保留一位小数。
String formatBytes(int bytes) {
  if (bytes < 0) return '未知';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(1)} MB';
}

/// 读取状态文件大小；文件不存在或不可读时返回 -1。
Future<int> readStateFileBytes(String path) async {
  if (path.trim().isEmpty) return -1;
  try {
    final file = File(path);
    if (!await file.exists()) return -1;
    return await file.length();
  } on FileSystemException {
    return -1;
  }
}
