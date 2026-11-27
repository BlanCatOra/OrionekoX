import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';

import '../ox_persistence_service.dart';
import 'ox_java_memory_import.dart';

typedef OxJavaLocalMemory = ({String path, String name, bool directory});

class OxJavaMemoryFiles {
  static const _channel = MethodChannel('orionekox/file_picker');
  static const fileLimit = 16 * 1024 * 1024, totalLimit = 64 * 1024 * 1024;
  static final _zipName = RegExp(
    r'^files/oxagents/([^/\\]+)/((?:memory|core)\.md)$',
  );

  static Future<List<OxJavaLocalMemory>> installed() async {
    if (!Platform.isAndroid) return const [];
    final filesDir = await OxPersistenceService.queryNativeFilesDir();
    if (filesDir == null) return const [];
    try {
      return await Isolate.run(() => installedAt(filesDir));
    } on FileSystemException {
      throw const FormatException('无法查看本机旧版记忆。');
    }
  }

  static List<OxJavaLocalMemory> installedAt(String filesDir) {
    final root = Directory('$filesDir/oxagents');
    final backups = Directory('$filesDir/backups');
    final sources = <OxJavaLocalMemory>[];
    if (_directory(root.path) &&
        root
            .listSync(followLinks: false)
            .whereType<Directory>()
            .any(_agentFiles)) {
      sources.add((path: root.path, name: '本机旧版记忆', directory: true));
    }
    if (_directory(backups.path)) {
      final stamp = RegExp(r'^[0-9]{8}-[0-9]{6}\.zip$');
      final archives = <OxJavaLocalMemory>[];
      for (final file
          in backups.listSync(followLinks: false).whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (stamp.hasMatch(name)) {
          archives.add((path: file.path, name: name, directory: false));
        }
      }
      archives.sort((a, b) => b.name.compareTo(a.name));
      sources.addAll(archives);
    }
    return sources;
  }

  static bool _regular(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.file;
  static bool _directory(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.directory;
  static bool _agentFiles(Directory dir) =>
      _regular('${dir.path}/memory.md') || _regular('${dir.path}/core.md');

  static Future<OxJavaMemoryImport> readInstalled(OxJavaLocalMemory source) =>
      Isolate.run(() {
        if (source.directory) return readDirectory(source.path);
        if (!_regular(source.path)) {
          throw const FormatException('所选本机备份已移动或删除。');
        }
        return readZip(source.path);
      });

  static Future<OxJavaMemoryImport?> pick(bool directory) async {
    if (Platform.isLinux) {
      final choice = await Process.run('zenity', [
        '--file-selection',
        if (directory) '--directory' else '--file-filter=ZIP | *.zip',
        '--title=选择旧版记忆',
      ]);
      if (choice.exitCode == 1) return null;
      if (choice.exitCode != 0) throw const FormatException('无法打开系统文件选择器。');
      final path = choice.stdout.toString().trimRight();
      if (path.isEmpty) return null;
      return Isolate.run(() => directory ? readDirectory(path) : readZip(path));
    }
    if (directory) {
      final raw = await _channel.invokeListMethod<Object?>(
        'pickJavaMemoryDirectory',
      );
      if (raw == null) return null;
      return Isolate.run(
        () => OxJavaMemoryImport.parse([
          for (final item in raw)
            if (item is Map)
              (
                agent: item['agent'] as String,
                file: item['file'] as String,
                text: item['text'] as String,
              ),
        ]),
      );
    }
    final path = await _channel.invokeMethod<String>('pickJavaMemoryBackup');
    if (path == null) return null;
    try {
      return await Isolate.run(() => readZip(path));
    } finally {
      try {
        await File(path).delete();
      } on FileSystemException {
        /* 缓存目录由系统回收。 */
      }
    }
  }

  static void _limit(int file, int total) {
    if (file < 0 || file > fileLimit || total > totalLimit) {
      throw const FormatException('旧版记忆文件超过读取上限（单个 16 MB，合计 64 MB）。');
    }
  }

  static OxJavaMemoryImport readZip(String path) {
    final stream = InputFileStream(path);
    try {
      final docs = <OxJavaMemoryDocument>[];
      var total = 0;
      final directory = ZipDirectory();
      for (final header in directory.headers(stream, verify: true)) {
        final match = _zipName.firstMatch(header.filename);
        if (match == null) continue;
        final owner = match[1]!;
        if (owner == '.' || owner == '..' || owner.trim().isEmpty) {
          throw const FormatException('归档中的 Agent 目录名无效。');
        }
        final kind = (header.externalFileAttributes >> 16) & 0xf000;
        if (kind != 0 && kind != 0x8000) {
          throw const FormatException('归档的记忆文件类型无效。');
        }
        _limit(header.uncompressedSize, total + header.uncompressedSize);
        final file = header.file;
        if (file == null) throw const FormatException('归档缺少记忆正文。');
        _limit(file.uncompressedSize, total + file.uncompressedSize);
        file.throwOnError = true;
        final bytes = file.getStream().toUint8List();
        total += bytes.length;
        docs.add((agent: owner, file: match[2]!, text: utf8.decode(bytes)));
      }
      if (directory.filePosition < 0) throw const FormatException('ZIP 归档不完整。');
      return OxJavaMemoryImport.parse(docs);
    } on ArchiveException {
      throw const FormatException('无法读取旧版 ZIP，请检查归档是否完整。');
    } finally {
      stream.closeSync();
    }
  }

  static OxJavaMemoryImport readDirectory(String path) {
    var root = Directory(path);
    if (!_directory(root.path)) throw const FormatException('请选择旧版 Agent 目录。');
    if (!_agentFiles(root)) {
      if (_directory('${root.path}/oxagents')) {
        root = Directory('${root.path}/oxagents');
      } else if (_directory('${root.path}/files') &&
          _directory('${root.path}/files/oxagents')) {
        root = Directory('${root.path}/files/oxagents');
      }
    }
    final agents = _agentFiles(root)
        ? [root]
        : root
              .listSync(followLinks: false)
              .whereType<Directory>()
              .where(_agentFiles);
    final docs = <OxJavaMemoryDocument>[];
    var total = 0;
    for (final agent in agents) {
      final id = agent.path
          .split(Platform.pathSeparator)
          .where((s) => s.isNotEmpty)
          .last;
      for (final name in ['memory.md', 'core.md']) {
        final file = File('${agent.path}/$name');
        if (!_regular(file.path)) continue;
        final length = file.lengthSync();
        total += length;
        _limit(length, total);
        final handle = file.openSync();
        try {
          final bytes = handle.readSync(length + 1);
          if (bytes.length != length) {
            throw const FormatException('读取期间记忆文件发生了变化，请重新选择。');
          }
          docs.add((agent: id, file: name, text: utf8.decode(bytes)));
        } finally {
          handle.closeSync();
        }
      }
    }
    return OxJavaMemoryImport.parse(docs);
  }
}
