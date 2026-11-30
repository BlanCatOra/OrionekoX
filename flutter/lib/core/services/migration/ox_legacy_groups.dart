import 'dart:io';
import 'dart:math' show max;
import 'dart:typed_data';

import '../attachments/ox_attachment_bytes.dart';
import 'ox_legacy_conversations.dart'
    show
        OxLegacyChatRow,
        oxDecodeLegacyChatJournal,
        oxLegacyFilesAliases,
        oxLegacyMessageId,
        oxLegacyRegularFile,
        oxLegacySafePathComponent,
        oxLegacySourceMessageId,
        oxLegacyToolTrace,
        oxReadLegacyChatJournal;

const oxLegacyGroupHistoryKey = 'legacyAndroidGroups';

final class OxLegacyGroups {
  const OxLegacyGroups({
    required this.state,
    required this.completedSourceIds,
    required this.hasPending,
  });

  final Map<String, dynamic> state;
  final Set<String> completedSourceIds;
  final bool hasPending;
}

final _groupId = RegExp(r'^[1-9][0-9]{0,18}$');
final _sha256 = RegExp(r'^[0-9a-f]{64}$');
const _attachmentLimit = 64 * 1024 * 1024;

bool _validGroupId(String id) =>
    _groupId.firstMatch(id)?.end == id.length && int.tryParse(id) != null;

/// 将旧版群聊追加到只读历史。调用方将状态与群聊迁移回执一并提交。
Future<OxLegacyGroups> oxPlanLegacyGroups({
  required Directory files,
  required Map<String, dynamic> current,
  required Map<String, Object?> preferences,
  required Map<String, String> agentIds,
  required Set<String> completedSourceIds,
}) async {
  final completed = Set<String>.of(completedSourceIds);
  // OxGroupStore.chatIds() 根据成员键列出群聊，包括成员列表为空的群。
  final candidates = {
    for (final key in preferences.keys)
      if (key.startsWith('chat_'))
        if (key.substring(5) case final id when _validGroupId(id)) id,
  }..removeAll(completed);
  final rawGroups = current[oxLegacyGroupHistoryKey];
  if (rawGroups != null && rawGroups is! List) {
    return OxLegacyGroups(
      state: current,
      completedSourceIds: Set.unmodifiable(completed),
      hasPending: candidates.isNotEmpty,
    );
  }

  final groups = List<dynamic>.of(rawGroups as List? ?? const []);
  final originalCount = groups.length;
  final existingIds = groups
      .whereType<Map>()
      .map((group) => group['id'])
      .toSet();
  final existing = candidates.where(existingIds.contains).toList();
  completed.addAll(existing);
  candidates.removeAll(existing);

  final agents = <String, Map>{
    if (current['agents'] case final List rows)
      for (final agent in rows.whereType<Map>())
        if (agent['id'] case final String id) id: agent,
  };
  final liveAgentIds = {
    for (final entry in agentIds.entries)
      if (agents.containsKey(entry.value)) entry.key: entry.value,
  };
  final liveNames = {
    for (final entry in liveAgentIds.entries)
      if (_string(agents[entry.value]?['name']) case final String name)
        entry.key: name,
  };
  var hasPending = false;
  if (candidates.isNotEmpty) {
    try {
      final root = await files.resolveSymbolicLinks();
      if (!await _hasDirectory(root)) throw const FormatException();
      final aliases = oxLegacyFilesAliases(files, root);
      final ids = candidates.toList()
        ..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
      for (final id in ids) {
        try {
          final membership = preferences['chat_$id'];
          if (membership is! String) throw const FormatException();
          final members = membership
              .split(',')
              .map((part) => part.trim())
              .where((part) => part.isNotEmpty)
              .toSet();
          final source =
              await _readGroupJournal(root, id) ??
              _readPreferenceJournal(preferences['log_$id']);
          final created = preferences['created_$id'];
          groups.add(
            await _projectGroup(
              root: root,
              aliases: aliases,
              id: id,
              title: _string(preferences['name_$id']) ?? '群 $id',
              locallyCreated: created is bool ? created : null,
              members: members,
              liveAgentIds: liveAgentIds,
              liveNames: liveNames,
              source: source,
            ),
          );
          completed.add(id);
        } on FileSystemException {
          hasPending = true;
        } on FormatException {
          hasPending = true;
        }
      }
    } on FileSystemException {
      hasPending = true;
    } on FormatException {
      hasPending = true;
    }
  }

  return OxLegacyGroups(
    state: groups.length == originalCount
        ? current
        : {...current, oxLegacyGroupHistoryKey: groups},
    completedSourceIds: Set.unmodifiable(completed),
    hasPending: hasPending,
  );
}

String? _string(Object? raw) => raw is String && raw.isNotEmpty ? raw : null;

Future<bool> _hasDirectory(String path) async =>
    switch (await FileSystemEntity.type(path, followLinks: false)) {
      FileSystemEntityType.directory => true,
      FileSystemEntityType.notFound => false,
      _ => throw const FormatException('旧版群聊目录不可读取。'),
    };

Future<List<Map<String, dynamic>>?> _readGroupJournal(
  String root,
  String id,
) async {
  final groupRoot = '$root/oxgroups';
  final directory = '$groupRoot/$id';
  if (!await _hasDirectory(groupRoot) || !await _hasDirectory(directory)) {
    return null;
  }
  return oxReadLegacyChatJournal(directory);
}

List<Map<String, dynamic>> _readPreferenceJournal(Object? log) => switch (log) {
  null || '' => const [],
  String snapshot => oxDecodeLegacyChatJournal(snapshot),
  _ => throw const FormatException('旧版群聊的记录格式无效。'),
};

typedef _Job = ({
  String sourceId,
  String? name,
  String? id,
  String? state,
  String? error,
});

String? _historicalState(Object? value) => switch (value) {
  'queued' || 'sending' => 'interrupted',
  _ => _string(value),
};

List<_Job> _memberJobs(OxLegacyChatRow row) {
  if (row.role != 'user' || row.kind != 'group_request') return const [];
  final members = row.payload?['members'];
  if (members is! List) return const [];
  return [
    for (final slot in members.whereType<Map>())
      if (_string(slot['agent']) case final String sourceId)
        (
          sourceId: sourceId,
          name: _string(slot['name']),
          id: _string(slot['id']),
          state: _historicalState(slot['delivery']),
          error: _string(slot['error']),
        ),
  ];
}

Future<Map<String, dynamic>> _projectGroup({
  required String root,
  required Set<String> aliases,
  required String id,
  required String title,
  required bool? locallyCreated,
  required Set<String> members,
  required Map<String, String> liveAgentIds,
  required Map<String, String> liveNames,
  required List<Map<String, dynamic>> source,
}) async {
  final occurrences = <String, int>{};
  final rows = <OxLegacyChatRow>[];
  final bySourceId = <String, OxLegacyChatRow>{};
  final jobsById = <String, _Job?>{};
  final rowJobs = <OxLegacyChatRow, List<_Job>>{};
  final names = {...liveNames};
  for (final item in source) {
    final sourceId = oxLegacySourceMessageId(item);
    final count = occurrences.update(sourceId, (n) => n + 1, ifAbsent: () => 1);
    final row = OxLegacyChatRow(
      item,
      sourceId,
      oxLegacyMessageId('group:$id', sourceId, count - 1),
    );
    rows.add(row);
    if (count == 1) bySourceId[sourceId] = row;
    final jobs = _memberJobs(row);
    if (jobs.isNotEmpty) rowJobs[row] = jobs;
    for (final job in jobs) {
      if (job.id case final String jobId) {
        jobsById[jobId] = jobsById.containsKey(jobId) ? null : job;
      }
      if (job.name case final String name) names[job.sourceId] = name;
    }
    if (row.role == 'assistant' || row.isTool || row.isWorking) {
      if (_string(item['owner_id']) case final String owner) {
        if (_string(item['sender']) case final String name) names[owner] = name;
      }
    }
  }

  final knownIds = {...members, ...names.keys};
  final authors = {
    for (final row in rows)
      row: _sender(row, jobsById[row.turn], names, knownIds),
  };
  final messages = <Map<String, dynamic>>[];
  var updatedAt = 0;
  for (final row in rows) {
    updatedAt = max(updatedAt, row.time);
    final author = authors[row]!;
    final role = _role(row);
    final quoteId = _string(row.raw['reply_to_id']);
    final quote = occurrences[quoteId] == 1 ? bySourceId[quoteId] : null;
    final quoteSender = _string(row.raw['reply_to_sender']);
    final quoteText = _string(row.raw['reply_to_text']);
    final jobs = rowJobs[row];
    final attachment = await _projectAttachment(root, aliases, id, row);
    messages.add({
      'id': row.id,
      'role': role,
      'sender': author.name,
      'senderSourceId': ?author.sourceId,
      'text': row.raw['content'] is String ? row.text : row.canonicalText ?? '',
      'createdAtMs': row.time,
      'kind': ?_string(row.raw['kind']),
      'state': ?_historicalState(row.raw['delivery']),
      'stateDetail': ?_string(row.raw['delivery_error']),
      if (quoteId != null || quoteText != null || quoteSender != null)
        'reply': {
          'id': ?quote?.id,
          if (quoteId != null && quote == null) 'sourceId': quoteId,
          'sender':
              ?(quoteSender == null ||
                  (quoteSender == authors[quote]?.sourceId &&
                      quoteSender == quote?.raw['sender'])
              ? authors[quote]?.name
              : quoteSender),
          'text': ?(quoteText ?? (quote == null ? null : _string(quote.text))),
        },
      if (jobs != null)
        'memberStates': [
          for (final job in jobs)
            {
              'sourceId': job.sourceId,
              'name': job.name ?? names[job.sourceId] ?? job.sourceId,
              'state': ?job.state,
              'error': ?job.error,
            },
        ],
      if (role == 'tool') 'tool': _tool(row),
      'attachment': ?attachment,
    });
  }

  return {
    'id': id,
    'title': title,
    'locallyCreated': ?locallyCreated,
    'members': [
      for (final member in members)
        {
          'sourceId': member,
          'name': names[member] ?? member,
          'agentId': ?liveAgentIds[member],
        },
    ],
    'updatedAtMs': updatedAt,
    'messages': messages,
  };
}

String _role(OxLegacyChatRow row) => switch (row.role) {
  '' || 'user' => 'user',
  'system' => 'system',
  _ => row.isTool ? 'tool' : row.role,
};

({String name, String? sourceId}) _sender(
  OxLegacyChatRow row,
  _Job? job,
  Map<String, String> names,
  Set<String> knownIds,
) {
  final recorded = _string(row.raw['sender']);
  final role = _role(row);
  if (role == 'user' || role == 'system') {
    return (name: recorded ?? (role == 'user' ? '我' : '系统'), sourceId: null);
  }
  final recordedOwner = _string(row.raw['owner_id']);
  final owner = recordedOwner ?? job?.sourceId;
  if (owner != null) {
    final jobName = job?.sourceId == owner ? job?.name : null;
    return (
      name:
          (recordedOwner == null && recorded == owner ? null : recorded) ??
          jobName ??
          names[owner] ??
          owner,
      sourceId: owner,
    );
  }
  if (recorded != null) {
    if (knownIds.contains(recorded)) {
      return (name: names[recorded] ?? recorded, sourceId: recorded);
    }
    return (name: recorded, sourceId: null);
  }
  final fallback = role == 'tool' ? '工具' : (row.isWorking ? '处理记录' : 'Agent');
  return (name: fallback, sourceId: null);
}

Map<String, dynamic> _tool(OxLegacyChatRow row) {
  final trace = oxLegacyToolTrace(row);
  return {
    'name': trace['toolName'],
    'state': trace['outcome'],
    'text': ?(trace['outputSummary'] ?? trace['argsSummary']),
    'callId': ?trace['callId'],
  };
}

Future<Map<String, dynamic>?> _projectAttachment(
  String root,
  Set<String> aliases,
  String id,
  OxLegacyChatRow row,
) async {
  final image = _string(row.raw['image_path']);
  final file = _string(row.raw['file_path']);
  final storedPath = image ?? file;
  final label = _string(row.raw['file_name']);
  if (storedPath == null && label == null) return null;

  final pathName = storedPath?.split(RegExp(r'[/\\]')).last;
  final name = label ?? _string(pathName) ?? '附件';
  final mime =
      _string(row.raw['attachment_mime']) ??
      (image == null ? null : _imageMime(name));
  final recordedBytes = row.raw['attachment_bytes'];
  final bytes = switch (recordedBytes) {
    int value => value,
    String value => int.tryParse(value),
    _ => null,
  };
  final recordedDigest = row.raw['attachment_sha256'];
  final digest = _string(recordedDigest)?.toLowerCase();
  final validDigest = digest != null && _sha256.hasMatch(digest);

  // 文件名来自原记录的精确所属路径，显示名只用于呈现。
  final owned =
      pathName != null &&
      (image == null || file == null || image == file) &&
      aliases.any(
        (alias) => storedPath == '$alias/oxgroups/$id/attachments/$pathName',
      );
  final verified =
      owned &&
          (recordedBytes == null || (bytes != null && bytes >= -1)) &&
          (recordedDigest == null || recordedDigest == '' || validDigest)
      ? await _verifyAttachment(root, id, pathName, bytes ?? -1, digest)
      : null;
  return {
    'name': name,
    if (verified != null) 'fileName': pathName,
    'bytes': ?(verified?.bytes ?? (bytes != null && bytes >= 0 ? bytes : null)),
    'sha256': ?(verified?.digest ?? (validDigest ? digest : null)),
    'mime': ?mime,
  };
}

String _imageMime(String name) => switch (name.toLowerCase().split('.').last) {
  'png' => 'image/png',
  'gif' => 'image/gif',
  'webp' => 'image/webp',
  _ => 'image/jpeg',
};

Future<({int bytes, String digest})?> _verifyAttachment(
  String root,
  String groupId,
  String name,
  int expectedBytes,
  String? expectedDigest, {
  void Function(List<int>)? onChunk,
}) async {
  if (!oxLegacySafePathComponent(name)) return null;
  final path = '$root/oxgroups/$groupId/attachments/$name';
  try {
    final stat = await oxLegacyRegularFile(path);
    final file = File(path);
    if (stat == null ||
        stat.size <= 0 ||
        stat.size > _attachmentLimit ||
        (expectedBytes >= 0 && stat.size != expectedBytes) ||
        await file.resolveSymbolicLinks() != path) {
      return null;
    }
    final digest = await readAttachmentDigest(
      path: path,
      expectedBytes: stat.size,
      checkSize: (_) {},
      onChunk: onChunk,
    );
    if ((expectedDigest != null && expectedDigest != digest) ||
        await file.resolveSymbolicLinks() != path) {
      return null;
    }
    return (bytes: stat.size, digest: digest);
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// 返回与迁移回执中的长度和摘要一致的原件字节。附件失效时返回 null。
Future<Uint8List?> oxReadLegacyGroupAttachment({
  required Directory files,
  required String groupId,
  required Map<String, dynamic> attachment,
}) async {
  final name = _string(attachment['fileName']);
  final bytes = attachment['bytes'];
  final digest = _string(attachment['sha256']);
  if (!_validGroupId(groupId) ||
      name == null ||
      bytes is! int ||
      bytes <= 0 ||
      bytes > _attachmentLimit ||
      digest == null ||
      !_sha256.hasMatch(digest)) {
    return null;
  }
  try {
    final root = await files.resolveSymbolicLinks();
    final data = BytesBuilder(copy: false);
    final verified = await _verifyAttachment(
      root,
      groupId,
      name,
      bytes,
      digest,
      onChunk: data.add,
    );
    return verified == null ? null : data.takeBytes();
  } on FileSystemException {
    return null;
  }
}
