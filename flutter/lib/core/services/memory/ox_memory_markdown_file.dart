import 'dart:io';

/// Markdown 文件或记忆索引的操作失败。
class OxMemoryStorageException implements Exception {
  const OxMemoryStorageException(this.message);

  final String message;

  @override
  String toString() => message;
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

  void write(String source) {
    Directory? staging;
    try {
      final directory = _file.parent..createSync(recursive: true);
      staging = directory.createTempSync('.write-');
      final temp = File('${staging.path}${Platform.pathSeparator}memory.md');
      temp.writeAsStringSync(source, flush: true);
      temp.renameSync(_file.path);
    } on FileSystemException {
      throw const OxMemoryStorageException('保存记忆文件失败。请检查应用存储后重试。');
    } finally {
      try {
        staging?.deleteSync(recursive: true);
      } on FileSystemException {
        // 临时目录不会用于恢复记忆。
      }
    }
  }
}
