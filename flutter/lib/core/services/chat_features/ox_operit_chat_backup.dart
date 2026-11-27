part of 'ox_chat_transcript_import.dart';

const _operit2DatabasePath = 'runtime/data/database/operit2.sqlite';

List<OxImportedTranscript> _readDatabaseBackup(
  RandomAccessFile input,
  int length,
  bool archive,
) {
  const limit = OxImportedTranscript.maxBackupBytes;
  if (length > limit) throw const FormatException('聊天备份超过 64 MiB。');
  final stage = Directory.systemTemp.createTempSync('ox-chat-backup-');
  try {
    final database = File('${stage.path}/chat.sqlite');
    final copy = archive ? File('${stage.path}/archive.zip') : database;
    final out = copy.openSync(mode: FileMode.write);
    try {
      var left = length;
      while (left > 0) {
        final bytes = input.readSync(left.clamp(0, 64 * 1024));
        if (bytes.isEmpty) throw const FormatException('文件在读取时发生变化。');
        out.writeFromSync(bytes);
        left -= bytes.length;
      }
      if (input.lengthSync() != length) {
        throw const FormatException('文件在读取时发生变化。');
      }
    } finally {
      out.closeSync();
    }
    if (archive) {
      final markdown = _unpackOperitBackup(copy, database);
      if (markdown != null) return markdown;
    }
    return _readOperitDatabase(database);
  } on zip.ArchiveException {
    throw const FormatException('无法校验聊天备份 ZIP 的内容。');
  } on SqliteException {
    throw const FormatException('无法读取 Operit 聊天数据库，请重新导出完整备份。');
  } finally {
    stage.deleteSync(recursive: true);
  }
}

List<OxImportedTranscript>? _unpackOperitBackup(File source, File database) {
  const room = 'app_database';
  const modern = 'payload/$_operit2DatabasePath';
  const relevant = {'manifest.json', room, '$room-wal', modern, '$modern-wal'};
  final stream = zip.InputFileStream(source.path);
  try {
    final entries = <String, zip.ZipFileHeader>{};
    final names = <String>{};
    final markdown = <zip.ZipFileHeader>[];
    final directory = zip.ZipDirectory();
    for (final header in directory.headers(stream, verify: true)) {
      final name = header.filename;
      final components = name.split('/');
      if (names.length >= 4096) throw const FormatException('聊天 ZIP 包含过多条目。');
      if (!names.add(name) ||
          name.startsWith('/') ||
          name.contains('\\') ||
          name.contains('\u0000') ||
          components.any((p) => p == '..' || p == '.') ||
          RegExp(r'^[A-Za-z]:').hasMatch(name)) {
        throw const FormatException('聊天 ZIP 包含重复或无效路径。');
      }
      if (relevant.contains(name)) entries[name] = header;
      if (!name.contains('/') && name.toLowerCase().endsWith('.md')) {
        markdown.add(header);
      }
    }
    if (directory.filePosition < 0) throw const FormatException('聊天 ZIP 不完整。');
    if (markdown.isNotEmpty && markdown.length == names.length) {
      return _unpackMarkdown(markdown, source, database.parent);
    }
    final manifest = entries['manifest.json'];
    if (manifest != null && entries.containsKey(room)) {
      throw const FormatException('ZIP 同时包含不同的备份布局，请选择单份原始备份。');
    }
    final key = manifest == null ? room : modern;
    final db = entries[key];
    if (db == null) throw const FormatException('ZIP 中没有已支持的 Operit 聊天数据库。');
    final wal = entries['$key-wal'];
    if (db.uncompressedSize + (wal?.uncompressedSize ?? 0) >
        OxImportedTranscript.maxBackupBytes) {
      throw const FormatException('聊天数据库和 WAL 展开合计超过 64 MiB。');
    }
    Map<String, ({int bytes, String sha})>? files;
    if (manifest != null) {
      final json = File('${database.parent.path}/manifest.json');
      _unpackFile(manifest, json, OxImportedTranscript.maxBytes);
      final bytes = json.readAsBytesSync();
      OxImportedTranscript._checkStructure(bytes);
      files = _chatManifest(
        utf8.decoder.fuse(const JsonDecoder()).convert(bytes),
      );
      if (files.containsKey('$_operit2DatabasePath-wal') != (wal != null)) {
        throw const FormatException('备份清单与数据库 WAL 不一致。');
      }
    }
    for (final suffix in ['', if (wal != null) '-wal']) {
      final header = entries['$key$suffix']!;
      final target = File('${database.path}$suffix');
      final expected = files?['$_operit2DatabasePath$suffix'];
      if (files != null &&
          (expected == null || expected.bytes != header.uncompressedSize)) {
        throw const FormatException('备份清单与聊天数据库长度不一致。');
      }
      _unpackFile(header, target, OxImportedTranscript.maxBackupBytes);
      if (expected != null && _fileDigest(target) != expected.sha) {
        throw const FormatException('聊天数据库的 SHA-256 与备份清单不一致。');
      }
    }
    return null;
  } finally {
    stream.closeSync();
  }
}

Map<String, ({int bytes, String sha})> _chatManifest(Object? manifest) {
  if (manifest case {
    'format': 'operit.data-rescue',
    'version': 1,
    'layout': 'operit.runtime.v1',
    'files': List rows,
  }) {
    if (rows.length > 4096) throw const FormatException('备份清单的条目过多。');
    final selected = <String, ({int bytes, String sha})>{};
    for (final row in rows) {
      if (row is! Map) throw const FormatException('Operit2 备份清单无效。');
      final path = row['path'];
      if (path != _operit2DatabasePath && path != '$_operit2DatabasePath-wal') {
        continue;
      }
      if (row case {'byteLength': int size, 'sha256': String hash}
          when size >= 0 &&
              RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) &&
              !selected.containsKey(path)) {
        selected[path as String] = (bytes: size, sha: hash);
      } else {
        throw const FormatException('聊天数据库的备份清单记录无效。');
      }
    }
    return selected;
  }
  throw const FormatException('请选择 Operit2 原生运行时快照 ZIP。');
}

void _unpackFile(zip.ZipFileHeader entry, File destination, int limit) {
  final file = entry.file;
  if (file == null ||
      entry.uncompressedSize < 0 ||
      entry.uncompressedSize > limit ||
      file.uncompressedSize != entry.uncompressedSize ||
      (entry.generalPurposeBitFlag & 1) != 0 ||
      !const {0, 8}.contains(entry.compressionMethod) ||
      (entry.externalFileAttributes >> 16 & 0xf000) == 0xa000) {
    throw const FormatException('聊天备份条目的类型或长度无效。');
  }
  file.throwOnError = true;
  final output = zip.OutputFileStream(destination.path);
  try {
    // ZipFile.decompress 对实际输出应用 uncompressedSize 上限，并在 verify 模式核验 CRC。
    file.decompress(output);
  } finally {
    output.closeSync();
  }
  if (destination.lengthSync() != entry.uncompressedSize) {
    throw const FormatException('聊天备份条目不完整。');
  }
}

class _DigestResult implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

String _fileDigest(File file) {
  final result = _DigestResult();
  final digest = sha256.startChunkedConversion(result);
  final input = file.openSync();
  try {
    while (true) {
      final bytes = input.readSync(64 * 1024);
      if (bytes.isEmpty) break;
      digest.add(bytes);
    }
    digest.close();
    return result.value.toString();
  } finally {
    input.closeSync();
  }
}
