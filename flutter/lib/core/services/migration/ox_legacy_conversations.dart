import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart'
    show
        OxAttachmentKind,
        OxChatAttachment,
        OxChatSessionMeta,
        oxChatReactionChoices,
        oxLegacyChatSessionPrefix;

import '../attachments/ox_attachment_bytes.dart';
import '../chat_features/ox_reply_split.dart';

final class OxLegacyConversations {
  const OxLegacyConversations({
    required this.state,
    required this.completedSourceIds,
    required this.hasPending,
    required this.changed,
  });

  final Map<String, dynamic> state;
  final Set<String> completedSourceIds;
  final bool hasPending;
  final bool changed;
}

/// 规划普通 Agent 的会话与草稿。调用方将状态和完成记录一并保存。
/// Java 的文件只读，每个 Agent 的历史与草稿一起迁移。
Future<OxLegacyConversations> oxPlanLegacyConversations({
  required Directory files,
  required Map<String, dynamic> current,
  required Map<String, String> agentIds,
  required Set<String> completedSourceIds,
  String? sourceActiveAgentId,
  String? archiveFingerprint,
}) async {
  String sessionFor(String source) => archiveFingerprint == null
      ? _sessionId(source)
      : _sessionId('$archiveFingerprint\u0000$source');
  final completed = Set<String>.of(completedSourceIds);
  final sessions = current['chatSessions'] is List
      ? List<dynamic>.of(current['chatSessions'] as List)
      : <dynamic>[];
  final sessionCount = sessions.length;
  final byId = <String, Map>{
    for (final session in sessions.whereType<Map>())
      if (session['id'] case final String id when id.isNotEmpty) id: session,
  };
  final agents = <String, Map>{
    if (current['agents'] case final List rows)
      for (final agent in rows.whereType<Map>())
        if (agent['id'] case final String id when id.isNotEmpty) id: agent,
  };
  final messages = _mapCopy(current['chatMessages']);
  final drafts = _mapCopy(current['chatDrafts']);
  final candidates = agentIds.entries.where(
    (entry) =>
        oxLegacySafePathComponent(entry.key) &&
        agents.containsKey(entry.value) &&
        !completed.contains(entry.key),
  );
  var hasPending = false;
  var changed = false;

  if (candidates.isNotEmpty) {
    try {
      final root = await _LegacyRoot.open(
        files,
        fromArchive: archiveFingerprint != null,
      );
      final sourceIds = {...agentIds.keys, ...root.agentDirectories};
      final draftOwners = <String, String?>{};
      for (final sourceId in sourceIds) {
        final name = _draftName(sourceId);
        draftOwners[name] = draftOwners.containsKey(name) ? null : sourceId;
      }
      for (final candidate in candidates) {
        final source = candidate.key;
        final target = candidate.value;
        final sessionId = sessionFor(source);
        if (byId[sessionId] case final existing?) {
          if (existing['agentId'] == target) {
            changed = completed.add(source) || changed;
          } else {
            hasPending = true;
          }
          continue;
        }
        if (messages.containsKey(sessionId) || drafts.containsKey(sessionId)) {
          hasPending = true;
          continue;
        }
        try {
          final draftName = _draftName(source);
          final draft = draftOwners[draftName] == source
              ? await root.readDraft(draftName)
              : null;
          final rows = await _convertRows(
            root,
            source,
            await root.readChat(source),
          );
          if (rows.isEmpty && draft == null) continue;

          var latest = draft?.modifiedAt ?? 0;
          for (final row in rows) {
            final time = row['createdAtMs'] as int;
            if (time > latest) latest = time;
            if (row['replySegments'] case final List segments) {
              final last = segments.last['availableAt'] as int;
              if (last > latest) latest = last;
            }
          }
          final name = _string(agents[target]?['name']).trim();
          final session = OxChatSessionMeta(
            id: sessionId,
            agentId: target,
            title: name.isEmpty ? '旧版对话' : '$name · 旧版对话',
            updatedAt: _timeLabel(latest),
          ).toJson();
          sessions.add(session);
          byId[sessionId] = session;
          messages[sessionId] = rows;
          if (draft != null) drafts[sessionId] = draft.text;
          completed.add(source);
          changed = true;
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

  final state = <String, dynamic>{...current};
  if (sessions.length > sessionCount) {
    state['chatSessions'] = sessions;
    state['chatMessages'] = messages;
    state['chatDrafts'] = drafts;
  }

  if (!byId.containsKey(current['sessionId'])) {
    final fallback = byId[current['activeChatSessionId']];
    final selectedSource = sourceActiveAgentId?.trim();
    final source = selectedSource == null || selectedSource.isEmpty
        ? 'ox'
        : selectedSource;
    final target = agentIds[source];
    final selectedAgent = current['agentId'];
    final currentOwner = agents[selectedAgent];
    final selected = byId[sessionFor(source)];
    final canSelectMigrated =
        completed.contains(source) &&
        target != null &&
        agents[target]?['archived'] != true &&
        selected?['agentId'] == target &&
        (currentOwner == null ||
            currentOwner['archived'] == true ||
            selectedAgent == target);
    final focus = fallback ?? (canSelectMigrated ? selected : null);
    if (focus != null) {
      state['sessionId'] = focus['id'];
      state['activeChatSessionId'] = focus['id'];
      state['agentId'] = focus['agentId'];
      changed = true;
    }
  }

  return OxLegacyConversations(
    state: changed ? state : current,
    completedSourceIds: Set.unmodifiable(completed),
    hasPending: hasPending,
    changed: changed,
  );
}

Map<String, dynamic> _mapCopy(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : {};

String _string(Object? raw) => raw is String ? raw : '';
String _sha256(String value) => sha256.convert(utf8.encode(value)).toString();
String _sessionId(String source) =>
    '$oxLegacyChatSessionPrefix${_sha256(source)}';

int _integer(Object? raw) => switch (raw) {
  int value => value,
  String value => int.tryParse(value) ?? 0,
  _ => 0,
};

int oxLegacyTimestamp(Object? raw) {
  final value = _integer(raw);
  return value >= -8640000000000000 && value <= 8640000000000000 ? value : 0;
}

String _timeLabel(int ms) {
  if (ms == 0) return '旧版记录';
  final time = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

final _pathControl = RegExp(r'[\x00-\x1f\x7f/\\]');
bool oxLegacySafePathComponent(String value) =>
    value.isNotEmpty &&
    value != '.' &&
    value != '..' &&
    !_pathControl.hasMatch(value);

String _draftName(String source) {
  final name = source.length > 64 ? source.substring(0, 64) : source;
  final safe = name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  return '${safe.isEmpty ? 'default' : safe}.txt';
}

Future<Map<String, FileSystemEntity>> _readDirectory(String path) async {
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw const FormatException('旧版会话目录不可读取。');
  }
  return {
    await for (final child in Directory(path).list(followLinks: false))
      child.path.split(Platform.pathSeparator).last: child,
  };
}

Future<FileStat?> oxLegacyRegularFile(String path) async {
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.file) {
    return null;
  }
  final stat = await FileStat.stat(path);
  const posixTypeMask = 0xF000, posixRegularFile = 0x8000;
  return stat.type == FileSystemEntityType.file &&
          (Platform.isWindows ||
              (stat.mode & posixTypeMask) == posixRegularFile)
      ? stat
      : null;
}

Set<String> oxLegacyFilesAliases(Directory files, String path) {
  final aliases = {
    path,
    files.absolute.path.replaceFirst(RegExp(r'[/\\]+$'), ''),
  };
  if (Platform.isAndroid) {
    for (final alias in aliases.toList()) {
      final match = RegExp(r'^/data/(?:user/0|data)/([^/]+)/files$')
          .firstMatch(alias);
      if (match != null) {
        final package = match.group(1);
        aliases
          ..add('/data/user/0/$package/files')
          ..add('/data/data/$package/files');
      }
    }
  }
  return aliases;
}

/// 旧 Android 原件路径只用于在所选备份中定位相同的相对条目。
String? oxLegacyArchiveRelativePath(String path) =>
    RegExp(r'^/data/(?:data|user/[0-9]+)/[A-Za-z0-9_.]+/files/(.+)$')
        .firstMatch(path)
        ?.group(1);

List<Map<String, dynamic>> oxDecodeLegacyChatJournal(String snapshot) {
  final raw = jsonDecode(snapshot);
  if (raw is! List || raw.any((row) => row is! Map<String, dynamic>)) {
    throw const FormatException('旧版对话的记录格式无效。');
  }
  return raw.cast<Map<String, dynamic>>();
}

Future<List<Map<String, dynamic>>?> oxReadLegacyChatJournal(String dir) async {
  final entries = await _readDirectory(dir);
  // Android AtomicFile.openRead 优先恢复旧式 .bak，.new 仍未提交。
  final name = entries.containsKey('chat.json.bak')
      ? 'chat.json.bak'
      : 'chat.json';
  if (!entries.containsKey(name)) return null;
  final file = '$dir/$name';
  if (await oxLegacyRegularFile(file) == null ||
      await File(file).resolveSymbolicLinks() != file) {
    throw const FormatException('旧版对话文件不可读取。');
  }
  return oxDecodeLegacyChatJournal(await File(file).readAsString());
}

class _LegacyRoot {
  const _LegacyRoot(
    this.path,
    this.aliases,
    this.agents,
    this.drafts,
    this.fromArchive,
  );

  final String path;
  final Set<String> aliases;
  final Map<String, FileSystemEntity> agents, drafts;
  final bool fromArchive;

  Iterable<String> get agentDirectories => agents.entries
      .where((entry) => entry.value is Directory)
      .map((e) => e.key);

  static Future<_LegacyRoot> open(
    Directory files, {
    required bool fromArchive,
  }) async {
    final path = await files.resolveSymbolicLinks();
    final entries = await _readDirectory(path);
    return _LegacyRoot(
      path,
      oxLegacyFilesAliases(files, path),
      entries.containsKey('oxagents')
          ? await _readDirectory('$path/oxagents')
          : {},
      entries.containsKey('oxdrafts')
          ? await _readDirectory('$path/oxdrafts')
          : {},
      fromArchive,
    );
  }

  Future<({String text, int modifiedAt})?> readDraft(String name) async {
    if (!drafts.containsKey(name)) return null;
    final draft = '$path/oxdrafts/$name';
    final stat = await oxLegacyRegularFile(draft);
    if (stat == null) throw const FormatException('旧版草稿不可读取。');
    final text = await File(draft).readAsString();
    return text.trim().isEmpty
        ? null
        : (text: text, modifiedAt: stat.modified.millisecondsSinceEpoch);
  }

  Future<List<Map<String, dynamic>>> readChat(String source) async {
    if (!agents.containsKey(source)) return const [];
    return await oxReadLegacyChatJournal('$path/oxagents/$source') ?? const [];
  }

  Future<({String path, int bytes, String digest})?> verifyAttachment(
    String source,
    String storedPath,
    int expectedBytes,
    String expectedDigest,
  ) async {
    final alias = aliases
        .where((root) => storedPath.startsWith('$root/'))
        .firstOrNull;
    final relative = alias != null
        ? storedPath.substring(alias.length + 1)
        : fromArchive
        ? oxLegacyArchiveRelativePath(storedPath)
        : null;
    if (relative == null) return null;
    final parts = relative.split('/');
    if (parts.length < 4 ||
        !parts.every(oxLegacySafePathComponent) ||
        parts[1] != source) {
      return null;
    }
    final area = (parts[0], parts[2]);
    if (area != ('oxworkspace', 'attachments') &&
        area != ('oxagents', 'media')) {
      return null;
    }
    var owned = path;
    try {
      for (final part in parts.take(parts.length - 1)) {
        owned = '$owned/$part';
        if (await FileSystemEntity.type(owned, followLinks: false) !=
            FileSystemEntityType.directory) {
          return null;
        }
      }
      owned = '$owned/${parts.last}';
      final stat = await oxLegacyRegularFile(owned);
      if (stat == null ||
          stat.size <= 0 ||
          await File(owned).resolveSymbolicLinks() != owned) {
        return null;
      }
      final digest = await readAttachmentDigest(
        path: owned,
        expectedBytes: expectedBytes >= 0 ? expectedBytes : stat.size,
        checkSize: (_) {},
      );
      if ((expectedDigest.isNotEmpty && digest != expectedDigest) ||
          await File(owned).resolveSymbolicLinks() != owned) {
        return null;
      }
      return (path: owned, bytes: stat.size, digest: digest);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

Object? _decodeField(Object? raw) {
  if (raw is! String || raw.isEmpty) return raw;
  try {
    return jsonDecode(raw);
  } on FormatException {
    return null;
  }
}

Map<String, dynamic>? _objectField(Object? raw) => switch (_decodeField(raw)) {
  final Map<String, dynamic> object => object,
  _ => null,
};

final class OxLegacyChatRow {
  OxLegacyChatRow(this.raw, this.sourceId, this.id);

  final Map<String, dynamic> raw;
  final String sourceId, id;

  String get role => _string(raw['role']);
  String get text => _string(raw['content']);
  String get kind => _string(raw['kind']);
  String get turn => _string(raw['turn_id']);
  int get time => oxLegacyTimestamp(raw['ts']);
  bool get contextSkip => raw['context_skip'] == true;
  late final wire = _objectField(raw['context_message']);
  late final payload = _objectField(raw['payload']);
  bool get _hasWire =>
      raw['context_message'] != null && raw['context_message'] != '';
  bool get _hasLegacyToolPayload {
    if (role == 'user' ||
        role == 'system' ||
        isWorking ||
        kind == 'reply' ||
        kind == 'reply_segment') {
      return false;
    }
    final fields = payload;
    return fields != null &&
        (fields['harness_event'] is Map ||
            const ['t', 'b', 'e'].every(fields.containsKey));
  }

  bool get isTool =>
      role == 'tool' ||
      kind == 'tool' ||
      wire?.containsKey('tool_calls') == true ||
      const {'tool', 'harness_event'}.contains(wire?['role']) ||
      _hasLegacyToolPayload;
  bool get isWorking => kind == 'thinking' || kind == 'working';
  bool get isUser => role == 'user' && !isTool;
  bool get isSegment =>
      role == 'assistant' && kind == 'reply_segment' && !isTool;
  String? get canonicalText =>
      !isTool && wire?['role'] == role && wire?['content'] is String
      ? wire!['content'] as String
      : null;
  bool get hasPlainContext => !_hasWire || canonicalText != null;

  String get delivery => switch (raw['delivery']) {
    null || '' || 'complete' || 'sent' => 'sent',
    'failed' => 'failed',
    _ => 'interrupted',
  };
}

String oxLegacySourceMessageId(Map<String, dynamic> raw) {
  final recorded = _string(raw['id']);
  if (recorded.isNotEmpty) return recorded;
  final text = _string(raw['content']);
  final head = text.length > 64 ? text.substring(0, 64) : text;
  final role = _string(raw['role']).isEmpty ? 'user' : raw['role'];
  final key = '$role|${_integer(raw['ts'])}|$head';
  // Java 的 UTF-8 编码以问号替换第 64 个 UTF-16 码元处截断的代理项。
  final javaUtf8 = utf8.encode(
    String.fromCharCodes(
      key.runes.map((code) => code >= 0xD800 && code <= 0xDFFF ? 0x3F : code),
    ),
  );
  return sha1.convert(javaUtf8).toString().substring(0, 16);
}

String oxLegacyMessageId(
  String conversation,
  String sourceId,
  int occurrence,
) => 'legacy-msg-${_sha256(jsonEncode([conversation, sourceId, occurrence]))}';

class _LegacyTurn {
  _LegacyTurn(this.user);
  final OxLegacyChatRow? user;
  final rows = <OxLegacyChatRow>[];
}

Future<List<Map<String, dynamic>>> _convertRows(
  _LegacyRoot root,
  String source,
  List<Map<String, dynamic>> raw,
) async {
  final rows = <OxLegacyChatRow>[];
  final occurrences = <String, int>{};
  final session = _sessionId(source);
  for (final item in raw) {
    final original = oxLegacySourceMessageId(item);
    final count = occurrences.update(
      original,
      (value) => value + 1,
      ifAbsent: () => 0,
    );
    final id = oxLegacyMessageId(session, original, count);
    rows.add(OxLegacyChatRow(item, original, id));
  }

  final leading = _LegacyTurn(null);
  final userTurns = <OxLegacyChatRow, _LegacyTurn>{};
  final bySourceId = <String, _LegacyTurn?>{};
  for (final row in rows.where((row) => row.isUser)) {
    final turn = _LegacyTurn(row);
    userTurns[row] = turn;
    bySourceId[row.sourceId] = bySourceId.containsKey(row.sourceId)
        ? null
        : turn;
  }
  var latest = leading;
  for (final row in rows) {
    if (userTurns[row] case final turn?) {
      latest = turn;
    } else {
      (bySourceId[row.turn] ?? latest).rows.add(row);
    }
  }

  final result = <Map<String, dynamic>>[];
  for (final turn in [leading, ...userTurns.values]) {
    final user = turn.user;
    final userRow = user == null
        ? null
        : await _convertMessage(root, source, user, user.id);
    if (userRow != null) result.add(userRow);
    final canIncludeTurn =
        user == null || (userRow != null && userRow['historicalOnly'] != true);
    final segmentGroups = <String, List<OxLegacyChatRow>>{};
    for (final row in turn.rows) {
      if (row.isSegment && row.turn.isNotEmpty) {
        segmentGroups.putIfAbsent(row.turn, () => []).add(row);
      }
    }
    for (final row in turn.rows) {
      final parts = row.isSegment ? segmentGroups[row.turn] : null;
      if (parts != null && !identical(parts.first, row)) continue;
      final belongs = row.turn.isEmpty || identical(bySourceId[row.turn], turn);
      final projected = await _convertMessage(
        root,
        source,
        row,
        belongs ? user?.id ?? '' : '',
        historicalOnly: !canIncludeTurn || !belongs,
        split: parts ?? (row.isSegment ? [row] : null),
      );
      if (projected != null) result.add(projected);
    }
  }
  return result;
}

Future<Map<String, dynamic>?> _convertMessage(
  _LegacyRoot root,
  String source,
  OxLegacyChatRow row,
  String turn, {
  bool historicalOnly = false,
  List<OxLegacyChatRow>? split,
}) async {
  final segments = <OxReplySegment>[];
  var time = 0;
  final canonical = <String>{};
  for (final part in split ?? const <OxLegacyChatRow>[]) {
    if (part.canonicalText case final String text
        when !part.contextSkip && text.trim().isNotEmpty) {
      canonical.add(text);
    }
    if (part.text.isEmpty) continue;
    final due = oxLegacyTimestamp(part.raw['available_at']);
    final available = due > 0 ? due : part.time;
    if (available > time) time = available;
    segments.add(OxReplySegment(part.text, time));
  }
  final body = row.canonicalText;
  final textFromSource = split == null
      ? (body != null && body.trim().isNotEmpty ? body : row.text)
      : canonical.singleOrNull ??
            segments.map((segment) => segment.text).join('\n');
  final attachments = <OxChatAttachment>[];
  for (final part in split ?? [row]) {
    attachments.addAll(await _attachments(root, source, part));
  }
  final availableAttachment = attachments
      .where((item) => item.hasLocalFile)
      .firstOrNull;
  final tool = row.isTool ? oxLegacyToolTrace(row) : null;
  var text = textFromSource;
  if (text.trim().isEmpty && row.isUser && availableAttachment != null) {
    text = availableAttachment.kind == OxAttachmentKind.image
        ? '（看这张图片）'
        : '📎 ${availableAttachment.name}';
  }

  if (text.trim().isEmpty && attachments.isEmpty && tool == null) return null;
  final excerpt = _string(row.raw['reply_to_text']).trim();
  if (row.isUser && excerpt.isNotEmpty) {
    final from = _string(row.raw['reply_to_sender'])
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final quoted = excerpt.replaceAll('\r\n', '\n').replaceAll('\n', '\n> ');
    text = '> ${from.isEmpty ? '对方' : from}: $quoted\n\n$text';
  }
  final plain =
      !row.isWorking &&
      (row.isUser || (row.role == 'assistant' && !row.isTool));
  final context = split == null
      ? !row.contextSkip &&
            row.hasPlainContext &&
            (body?.trim().isNotEmpty ?? true)
      : canonical.length == 1;
  final canSend =
      plain &&
      context &&
      !historicalOnly &&
      row.delivery == 'sent' &&
      text.trim().isNotEmpty;
  final sender = _string(row.raw['sender']);
  final author = sender.isNotEmpty
      ? sender
      : row.isTool
      ? '工具'
      : row.role == 'system'
      ? '系统'
      : row.isWorking
      ? '处理记录'
      : _string(row.raw['role']);
  final reaction = row.isUser ? null : _reaction(split ?? [row]);
  return {
    'id': row.id,
    'isUser': row.isUser,
    'fromTranscript': true,
    if (!canSend) 'historicalOnly': true,
    if (sender.isNotEmpty || (!plain && author.isNotEmpty))
      'transcriptAuthor': author,
    'text': text,
    'rawMarkdown': text,
    'createdAtMs': row.time,
    'timestampLabel': _timeLabel(row.time),
    'deliveryState': row.delivery,
    if (turn.isNotEmpty) 'turnId': turn,
    if (segments.length >= 2)
      'replySegments': segments.map((part) => part.toJson()).toList(),
    if (attachments.isNotEmpty)
      'attachments': attachments.map((item) => item.toJson()).toList(),
    if (row.isUser &&
        availableAttachment != null &&
        textFromSource.trim().isEmpty)
      'attachmentCaption': false,
    if (tool != null) 'toolChain': [tool],
    if (reaction != null)
      'localReaction': {'emoji': reaction, 'digest': _sha256(text)},
  };
}

String? _reaction(List<OxLegacyChatRow> parts) {
  for (final row in parts) {
    final single = _string(row.raw['reaction']);
    if (oxChatReactionChoices.containsKey(single)) return single;
    final multiple = _decodeField(row.raw['reactions']);
    if (multiple is List) {
      for (final emoji in multiple.whereType<String>()) {
        if (oxChatReactionChoices.containsKey(emoji)) return emoji;
      }
    }
  }
  return null;
}

Map<String, dynamic> oxLegacyToolTrace(OxLegacyChatRow row) {
  final payload = row.payload;
  final calls = row.wire?['tool_calls'];
  final call = calls is List && calls.isNotEmpty ? calls.first : null;
  final function = call is Map ? call['function'] : null;
  final harness = _objectField(payload?['harness_event']);
  final name = <Object?>[
    payload?['t'],
    if (function is Map) function['name'],
    harness?['name'],
    row.wire?['name'],
  ].whereType<String>().where((value) => value.isNotEmpty).firstOrNull;
  final isResult =
      row.role == 'tool' ||
      row.wire?['role'] == 'tool' ||
      harness?['type'] == 'tool_result' ||
      payload?['result'] is Map;
  final isError = payload?['e'] == true || harness?['is_error'] == true;
  final success =
      isResult &&
      !isError &&
      (payload?['e'] == false || harness?['is_error'] == false);
  final body = <Object?>[
    payload?['b'],
    row.wire?['content'],
    if (function is Map) function['arguments'],
  ].whereType<String>().where((value) => value.isNotEmpty).firstOrNull;
  final callId = _string(
    row.wire?['tool_call_id'] ?? (call is Map ? call['id'] : null),
  );
  return {
    'id': row.id,
    'toolName': name ?? '工具记录',
    if (callId.isNotEmpty) 'callId': callId,
    (isResult ? 'outputSummary' : 'argsSummary'): ?body,
    'success': success,
    if (isError) 'isError': true,
    'outcome': isError
        ? 'failed'
        : success
        ? 'success'
        : 'unconfirmed',
  };
}

Future<List<OxChatAttachment>> _attachments(
  _LegacyRoot root,
  String source,
  OxLegacyChatRow row,
) async {
  final image = _string(row.raw['image_path']);
  final file = _string(row.raw['file_path']);
  final mime = _string(row.raw['attachment_mime']);
  final original = _string(row.raw['file_name']);
  final oldBytes = row.raw['attachment_bytes'];
  final bytes = switch (oldBytes) {
    int value when value >= 0 => value,
    String value => int.tryParse(value) ?? -1,
    _ => -1,
  };
  final digest = _string(row.raw['attachment_sha256']).toLowerCase();
  final validDigest = RegExp(r'^[0-9a-f]{64}$').hasMatch(digest);
  final result = <OxChatAttachment>[];
  for (final (path, isImage) in [
    if (image.isNotEmpty) (image, true),
    if (file.isNotEmpty && file != image) (file, false),
    if (image.isEmpty && file.isEmpty && original.trim().isNotEmpty)
      ('', row.kind == 'photo'),
  ]) {
    final label = original.trim().isEmpty
        ? path.split(RegExp(r'[/\\]')).last
        : original;
    final name = label.trim().isEmpty ? '附件' : label;
    final verified = digest.isEmpty || validDigest
        ? await root.verifyAttachment(source, path, bytes, digest)
        : null;
    final length = verified?.bytes ?? bytes;
    final attachment = OxChatAttachment.local(
      id: '${row.id}-attachment-${result.length}',
      name: name,
      path: verified?.path ?? '',
      bytes: length,
      mime: mime,
      sha256: verified?.digest ?? '',
      kind: isImage ? OxAttachmentKind.image : null,
    );
    result.add(length < 0 ? attachment.copyWith(sizeLabel: '') : attachment);
  }
  return result;
}
