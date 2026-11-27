import 'dart:io';
import 'dart:convert';

/// Markdown 文件或记忆索引的操作失败。
class OxMemoryStorageException implements Exception {
  const OxMemoryStorageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 准备写入后有另一份 Markdown 先完成了提交。
class OxMemoryFileChanged extends OxMemoryStorageException {
  const OxMemoryFileChanged() : super('记忆文件已在别处更新。请重试。');
}

/// 存放在应用状态文件旁的 Markdown 快照。
class OxMemoryMarkdownFile {
  OxMemoryMarkdownFile(String statePath)
    : _file = File('$statePath.memory${Platform.pathSeparator}memory.md');

  final File _file;

  String get path => _file.path;

  String? read() {
    try {
      if (FileSystemEntity.typeSync(_file.path) ==
          FileSystemEntityType.notFound) {
        return null;
      }
      return _file.readAsStringSync();
    } on FileSystemException {
      throw const OxMemoryStorageException('读取记忆文件失败。');
    } on FormatException {
      throw const OxMemoryStorageException('记忆文件包含无法读取的文本。');
    }
  }

  Future<List<String>> readHeader() async {
    if (!await _file.exists()) return const [];
    return _file
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .takeWhile((line) => line.isNotEmpty)
        .toList();
  }

  void write(String source, {required String? expected}) {
    Directory? staging;
    RandomAccessFile? guard;
    try {
      final directory = _file.parent..createSync(recursive: true);
      staging = directory.createTempSync('.write-');
      final temp = File('${staging.path}${Platform.pathSeparator}memory.md');
      temp.writeAsStringSync(source, flush: true);
      // 锁附在固定文件上，正文的原子替换不会更换锁的身份。
      guard = File('${_file.path}.lock').openSync(mode: FileMode.append);
      try {
        guard.lockSync(FileLock.exclusive);
      } on FileSystemException {
        throw const OxMemoryStorageException('另一处正在保存记忆，请稍后重试。');
      }
      if (read() != expected) {
        throw const OxMemoryFileChanged();
      }
      temp.renameSync(_file.path);
    } on FileSystemException {
      throw const OxMemoryStorageException('保存记忆文件失败。请检查应用存储后重试。');
    } finally {
      try {
        guard?.closeSync();
      } finally {
        try {
          staging?.deleteSync(recursive: true);
        } on FileSystemException {
          // 临时目录不会用于恢复记忆。
        }
      }
    }
  }
}
