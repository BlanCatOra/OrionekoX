import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show min;
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart' show Digest, sha256;
import 'package:sqlite3/sqlite3.dart';

import '../attachments/ox_attachment_bytes.dart';
import '../backup/ox_java_memory_files.dart';
import '../backup/ox_java_memory_import.dart';
import '../memory/ox_memory_record.dart';
import 'ox_legacy_conversations.dart' show oxLegacyRegularFile;

const _snapshotLimit = 256 * 1024 * 1024;
const _rowLimit = 32 * 1024;
final _agentId = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,127}$');
typedef _FileStamp = ({int size, DateTime modified, DateTime changed});

class OxLegacySqliteProgress {
  OxLegacySqliteProgress(Object? json)
    : digest = json is Map && json['digest'] is String
          ? json['digest'] as String
          : null,
      agents = {
        if (json is Map && json['agents'] is Map)
          for (final entry in (json['agents'] as Map).entries)
            if (entry.key is String &&
                (entry.value == null || entry.value is int && entry.value > 0))
              entry.key as String: entry.value as int?,
      };

  OxLegacySqliteProgress._(this.digest, this.agents);

  final String? digest;
  // 已完成的 Agent 保存 null。其他值指向最后一条已暂存的旧行。
  final Map<String, int?> agents;

  bool complete(String id) => agents.containsKey(id) && agents[id] == null;

  Map<String, Object?> toJson() => {'digest': ?digest, 'agents': agents};
}

/// 按已确认的旧 Agent 路由 SQLite 中独存的长程记忆。
Future<({OxLegacySqliteProgress progress, List<OxMemoryRecord> records})>
oxPlanLegacySqliteMemory({
  required Directory files,
  required Map<String, dynamic> current,
  required Map<String, String> agentIds,
  required Set<String> textCompleted,
  required OxLegacySqliteProgress previous,
  int maxRows = 256,
}) async {
  final targets = {
    if (current['agents'] case final List rows)
      for (final row in rows.whereType<Map>()) row['id'],
  };
  final owners = {
    for (final id in (agentIds.keys.toList()..sort()))
      if (textCompleted.contains(id) && !previous.complete(id))
        id: agentIds[id]!,
  };
  if (owners.isEmpty) {
    return (progress: previous, records: const <OxMemoryRecord>[]);
  }

  final updated = Map<String, int?>.of(previous.agents);
  owners.removeWhere((source, target) {
    if (_agentId.hasMatch(source) && targets.contains(target)) return false;
    updated[source] = null;
    return true;
  });
  if (owners.isEmpty) {
    return (
      progress: OxLegacySqliteProgress._(previous.digest, updated),
      records: const <OxMemoryRecord>[],
    );
  }

  final path = files.path;
  try {
    return await Isolate.run(
      () => _readDatabase(path, owners, previous.digest, updated, maxRows),
    );
  } on FileSystemException {
    return (progress: previous, records: const <OxMemoryRecord>[]);
  } on FormatException {
    return (progress: previous, records: const <OxMemoryRecord>[]);
  } on SqliteException {
    return (progress: previous, records: const <OxMemoryRecord>[]);
  }
}

Future<({OxLegacySqliteProgress progress, List<OxMemoryRecord> records})>
_readDatabase(
  String files,
  Map<String, String> owners,
  String? lastDigest,
  Map<String, int?> offsets,
  int maxRows,
) async {
  final root = await Directory(files).resolveSymbolicLinks();
  final databases = _join(Directory(root).parent.path, 'databases');
  final type = await FileSystemEntity.type(databases, followLinks: false);
  if (type != FileSystemEntityType.notFound &&
      (type != FileSystemEntityType.directory ||
          await Directory(databases).resolveSymbolicLinks() != databases)) {
    throw const FormatException('旧版记忆数据库目录无效。');
  }
  final source = _join(databases, OxJavaMemorySource.sqliteFile);
  final stamps = await _databaseStamps(source);
  if (!stamps.containsKey('')) {
    if (stamps.isNotEmpty) throw const FormatException('旧版记忆数据库缺少主文件。');
    return (
      progress: OxLegacySqliteProgress._(lastDigest, {
        ...offsets,
        for (final id in owners.keys) id: null,
      }),
      records: const <OxMemoryRecord>[],
    );
  }
  if (stamps.values.fold(0, (size, part) => size + part.size) >
      _snapshotLimit) {
    throw const FormatException('旧版记忆数据库超过读取上限。');
  }
  final staging = await Directory(root).createTemp('.ox-memory-snapshot-');
  try {
    final copy = _join(staging.path, OxJavaMemorySource.sqliteFile);
    final parts = <String, String>{};
    for (final part in stamps.entries) {
      parts[part.key] = await _copyPart(
        File('$source${part.key}'),
        File('$copy${part.key}'),
        part.value.size,
      );
    }
    final after = await _databaseStamps(source);
    if (stamps.length != after.length ||
        stamps.entries.any((entry) => entry.value != after[entry.key])) {
      throw const FormatException('快照期间旧版记忆数据库发生变化。');
    }
    final digest = OxMemoryRecord.digestSourceMessage(jsonEncode(parts));
    if (digest != lastDigest) {
      offsets.removeWhere((_, offset) => offset != null);
    }
    final db = sqlite3.open(copy, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA query_only = ON');
      db.execute('PRAGMA trusted_schema = OFF');
      db.execute('BEGIN');
      final schema = db.select(
        "SELECT type, sql FROM sqlite_schema WHERE name = 'memories'",
      );
      final table = schema.singleOrNull;
      final ddl = table?['sql'];
      if (table?['type'] != 'table' ||
          ddl is! String ||
          !ddl.toUpperCase().startsWith('CREATE TABLE ')) {
        throw const FormatException('旧版记忆数据表无效。');
      }
      final columns = db.select('PRAGMA table_info(memories)');
      final names = columns.map((row) => row['name']).toSet();
      if (!names.containsAll({
            'id',
            'agent_id',
            'kind',
            'role',
            'text',
            'created_at',
            'source',
            'hash',
          }) ||
          !columns.any(
            (row) =>
                row['name'] == 'id' &&
                row['pk'] == 1 &&
                row['type'] == 'INTEGER',
          )) {
        throw const FormatException('旧版记忆字段不完整。');
      }
      final records = <OxMemoryRecord>[];
      var room = maxRows;
      for (final owner in owners.entries) {
        if (room <= 0) break;
        try {
          final anchors = await _canonicalAnchors(root, owner.key);
          final page = min(room, 128);
          final rows = db.select(
            '''
            SELECT id, agent_id, kind, created_at,
              CASE WHEN length(CAST(role AS BLOB)) <= 1024 THEN role END AS role,
              CASE WHEN length(CAST(source AS BLOB)) <= 1024 THEN source END AS source,
              CASE WHEN length(hash) <= 128 THEN hash END AS hash,
              CASE WHEN length(CAST(text AS BLOB)) <= $_rowLimit THEN text END AS text,
              ${names.contains('public_id') ? 'substr(public_id, 1, 129)' : 'NULL'} AS public_id,
              ${names.contains('supersedes') ? 'substr(supersedes, 1, 129)' : 'NULL'} AS supersedes
            FROM memories
            WHERE agent_id = ? COLLATE BINARY AND id > ? AND kind IN ('fact','note')
              ${names.contains('invalid_at') ? 'AND invalid_at = 0' : ''}
              ${names.contains('status') ? "AND status = 'active'" : ''}
            ORDER BY id LIMIT ?
          ''',
            [owner.key, offsets[owner.key] ?? 0, page + 1],
          );
          final batch = rows.take(page).toList();
          final selected = <OxMemoryRecord>[];
          for (final row in batch) {
            final record = _memoryRecord(owner.key, owner.value, row);
            if (!anchors.matches(record)) selected.add(record);
          }
          records.addAll(selected);
          room -= batch.length;
          offsets[owner.key] = rows.length <= page
              ? null
              : batch.last['id'] as int;
        } on FileSystemException {
          // 该 Agent 的 canonical 来源可读取时接续。
        } on FormatException {
          // 源记录修复后从本次游标继续。
        }
      }
      return (
        progress: OxLegacySqliteProgress._(digest, offsets),
        records: records,
      );
    } finally {
      db.close();
    }
  } finally {
    await staging.delete(recursive: true);
  }
}

Future<String> _copyPart(File source, File destination, int length) async {
  late Digest digest;
  final hashing = sha256.startChunkedConversion(
    ChunkedConversionSink<Digest>.withCallback(
      (values) => digest = values.single,
    ),
  );
  var copied = 0;
  final output = destination.openWrite();
  try {
    await output.addStream(
      source.openRead(0, length).map((bytes) {
        copied += bytes.length;
        hashing.add(bytes);
        return bytes;
      }),
    );
  } finally {
    hashing.close();
    await output.close();
  }
  if (copied != length) {
    throw const FormatException('旧版记忆数据库快照读取不完整。');
  }
  return digest.toString();
}

Future<Map<String, _FileStamp>> _databaseStamps(String base) async {
  final found = <String, _FileStamp>{};
  for (final suffix in ['', '-wal', '-journal']) {
    final path = '$base$suffix';
    if (await FileSystemEntity.type(path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      continue;
    }
    final stat = await oxLegacyRegularFile(path);
    if (stat == null || await File(path).resolveSymbolicLinks() != path) {
      throw const FormatException('旧版记忆数据库文件类型无效。');
    }
    found[suffix] = (
      size: stat.size,
      modified: stat.modified,
      changed: stat.changed,
    );
  }
  return found;
}

OxMemoryRecord _memoryRecord(String owner, String target, Row row) {
  if (row['agent_id'] != owner ||
      row['id'] is! int ||
      row['text'] is! String ||
      row['created_at'] is! int ||
      row['hash'] is! String) {
    throw const FormatException('旧版记忆数据行无效。');
  }
  final rowId = row['id'] as int;
  final text = (row['text'] as String).trim();
  final hash = row['hash'] as String;
  final created = row['created_at'] as int;
  final original = row['public_id'];
  if (text.isEmpty ||
      hash.length > 128 ||
      created < 0 ||
      created > 8640000000000000 ||
      original != null &&
          (original is! String ||
              original.isNotEmpty && !_agentId.hasMatch(original))) {
    throw const FormatException('旧版记忆正文或标识无效。');
  }
  final id = original is String && original.isNotEmpty
      ? original
      : 'legacy-sqlite-${OxMemoryRecord.digestSourceMessage(jsonEncode([owner, rowId, hash]))}';
  return OxMemoryRecord(
    id: id,
    agentId: target,
    layer: OxMemoryLayer.l2,
    content: text,
    updatedAt: created == 0
        ? ''
        : DateTime.fromMillisecondsSinceEpoch(
            created,
            isUtc: true,
          ).toIso8601String(),
    javaSource: OxJavaMemorySource(owner, OxJavaMemorySource.sqliteFile, {
      'id': id,
      'row_id': rowId,
      'kind': row['kind'],
      if (row['role'] case final String role) 'role': role,
      if (row['source'] case final String source) 'source': source,
      if (row['supersedes'] case final String parent
          when _agentId.hasMatch(parent))
        'supersedes': parent,
      'hash': hash,
      'created': created,
    }),
  );
}

class _CanonicalAnchors {
  final ids = <String>{};
  final hashes = <String>{};
  final bodies = <String>{};

  bool matches(OxMemoryRecord row) =>
      ids.contains(row.id) ||
      hashes.contains(row.javaSource!.metadata['hash']) ||
      bodies.contains(OxJavaMemorySource.comparableFact(row.content));
}

Future<_CanonicalAnchors> _canonicalAnchors(String files, String owner) async {
  final path = _join(_join(_join(files, 'oxagents'), owner), 'memory.md');
  final anchors = _CanonicalAnchors();
  if (await FileSystemEntity.type(path, followLinks: false) ==
      FileSystemEntityType.notFound) {
    return anchors;
  }
  final stat = await oxLegacyRegularFile(path);
  if (stat == null || await File(path).resolveSymbolicLinks() != path) {
    throw const FormatException('旧版记忆正文路径无效。');
  }
  final bytes = BytesBuilder(copy: false);
  await readAttachmentDigest(
    path: path,
    expectedBytes: stat.size,
    checkSize: (size) {
      if (size > OxJavaMemoryFiles.fileLimit) {
        throw const FormatException('旧版记忆正文超过读取上限。');
      }
    },
    onChunk: bytes.add,
  );
  if (await File(path).resolveSymbolicLinks() != path) {
    throw const FormatException('旧版记忆正文已变化。');
  }
  final text = utf8
      .decode(bytes.takeBytes())
      .replaceFirst(RegExp(r'^\uFEFF'), '')
      .replaceAll('\r\n', '\n');
  OxJavaMemoryImport.parse([(agent: owner, file: 'memory.md', text: text)]);
  final block = <String>[];
  void finish() {
    if (block.isNotEmpty) {
      anchors.bodies.add(OxJavaMemorySource.comparableFact(block.join('\n')));
    }
    block.clear();
  }

  for (final line in text.split('\n')) {
    if (!line.startsWith(OxJavaMemoryImport.sentinel)) {
      block.add(line);
      continue;
    }
    finish();
    final meta =
        jsonDecode(line.substring(OxJavaMemoryImport.sentinel.length)) as Map;
    anchors.ids.add(meta['id'] as String);
    if (meta['supersedes'] case final String id when id.isNotEmpty) {
      anchors.ids.add(id);
    }
    if (meta['hash'] case final String hash when hash.isNotEmpty) {
      anchors.hashes.add(hash);
    }
    if (meta['history'] case final List history) {
      for (final item in history.whereType<Map>()) {
        if (item['text'] case final String body) {
          anchors.bodies.add(OxJavaMemorySource.comparableFact(body));
        }
      }
    }
  }
  finish();
  return anchors;
}

String _join(String root, String child) =>
    '$root${Platform.pathSeparator}$child';
