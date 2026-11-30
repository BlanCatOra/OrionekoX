import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder;

import '../attachments/ox_attachment_bytes.dart';
import '../backup/ox_java_memory_files.dart';
import '../backup/ox_java_memory_import.dart';
import '../memory/ox_memory_store.dart';
import 'ox_legacy_conversations.dart' show oxLegacyRegularFile;

final _sourceId = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,127}$');

/// 逐 Agent 读取旧记忆。有效批次与收据由启动迁移统一提交。
Future<({Set<String> completed, List<OxMemoryRecord> records})>
oxPlanLegacyMemory({
  required Directory files,
  required Map<String, dynamic> current,
  required Map<String, String> agentIds,
  required Set<String> completedSourceIds,
}) async {
  final completed = {...completedSourceIds};
  final records = <OxMemoryRecord>[];
  final targets = {
    if (current['agents'] case final List agents)
      for (final row in agents.whereType<Map>()) row['id'],
  };
  late final String root;
  try {
    root =
        '${await files.resolveSymbolicLinks()}${Platform.pathSeparator}oxagents';
    final type = await FileSystemEntity.type(root, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      return (completed: {...completed, ...agentIds.keys}, records: records);
    }
    if (type != FileSystemEntityType.directory) {
      return (completed: completed, records: records);
    }
  } on FileSystemException {
    return (completed: completed, records: records);
  }

  var room = OxJavaMemoryFiles.totalLimit;
  final pending = agentIds.keys.where((id) => !completed.contains(id)).toList()
    ..sort();
  for (final source in pending) {
    final target = agentIds[source]!;
    if (!_sourceId.hasMatch(source) || !targets.contains(target)) {
      completed.add(source);
      continue;
    }
    try {
      final path = '$root${Platform.pathSeparator}$source';
      final (documents, bytes) = await _readAgent(path, source, room);
      if (documents.isNotEmpty) {
        final parsed = await Isolate.run(
          () =>
              OxJavaMemoryImport.parse(documents, includePinnedSections: true),
        );
        records.addAll(
          parsed.records.map((note) => note.copyWith(agentId: target)),
        );
        room -= bytes;
      }
      completed.add(source);
    } on FormatException {
      // 正文和常驻镜像按同一份来源核对，修复原件后继续。
    } on FileSystemException {
      // 单个 Agent 的读取中断不影响其余 Agent。
    }
  }
  return (completed: completed, records: records);
}

Future<(List<OxJavaMemoryDocument>, int)> _readAgent(
  String path,
  String source,
  int limit,
) async {
  final documents = <OxJavaMemoryDocument>[];
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return (documents, 0);
  if (type != FileSystemEntityType.directory ||
      await Directory(path).resolveSymbolicLinks() != path) {
    throw const FormatException('旧版记忆的 Agent 目录无效。');
  }
  var bytes = 0;
  // memory.txt.migrated 是 Java 成功合并后留下的归档。
  for (final name in ['memory.md', 'core.md', 'memory.txt']) {
    final file = File('$path${Platform.pathSeparator}$name');
    final kind = await FileSystemEntity.type(file.path, followLinks: false);
    if (kind == FileSystemEntityType.notFound) continue;
    final stat = await oxLegacyRegularFile(file.path);
    if (stat == null || await file.resolveSymbolicLinks() != file.path) {
      throw const FormatException('旧版记忆文件类型无效。');
    }
    final data = BytesBuilder(copy: false);
    await readAttachmentDigest(
      path: file.path,
      expectedBytes: stat.size,
      checkSize: (length) {
        if (length > OxJavaMemoryFiles.fileLimit || length + bytes > limit) {
          throw const FormatException('旧版记忆文件超过读取上限。');
        }
      },
      onChunk: data.add,
    );
    if (await file.resolveSymbolicLinks() != file.path) {
      throw const FormatException('读取期间记忆文件已更改。');
    }
    bytes += data.length;
    documents.add((
      agent: source,
      file: name,
      text: utf8.decode(data.takeBytes()),
    ));
  }
  return (documents, bytes);
}
