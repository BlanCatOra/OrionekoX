import 'dart:convert';
import 'dart:math';

import '../credentials/ox_credential_vault.dart';
import '../ox_persistence_service.dart';

enum OxGroupMemberState {
  queued,
  sending,
  complete,
  failed,
  cancelled,
  interrupted;

  bool get isPending => this == queued || this == sending;
  bool get canRetry =>
      this == failed || this == cancelled || this == interrupted;
}

class OxGroupMember {
  const OxGroupMember({required this.agentId, required this.name});

  final String agentId;
  final String name;

  factory OxGroupMember._read(Map<String, dynamic> row) => OxGroupMember(
    agentId: _readId(row['agentId']),
    name: _readText(row['name']),
  );

  Map<String, dynamic> _toJson() => {'agentId': agentId, 'name': name};
}

class OxGroupDraft {
  const OxGroupDraft({this.text = '', this.attachments = const [], this.quote});

  final String text;
  final List<Map<String, dynamic>> attachments;
  final Map<String, dynamic>? quote;

  factory OxGroupDraft._read(Map<String, dynamic> row) => OxGroupDraft(
    text: _readText(row['text']),
    attachments: _readRows(row['attachments'], _freezeMap),
    quote: _optionalMap(row['quote']),
  );

  Map<String, dynamic> _toJson() => {
    'text': text,
    if (attachments.isNotEmpty) 'attachments': attachments,
    'quote': ?quote,
  };
}

class OxGroupMemberRun {
  const OxGroupMemberRun._({
    required this.id,
    required this.agentId,
    required this.name,
    this.state = OxGroupMemberState.queued,
    this.attempt = 0,
    this.error,
    this.reply,
    this.previousReplies = const [],
  });

  final String id;
  final String agentId;
  final String name;
  final OxGroupMemberState state;
  final int attempt;
  final String? error;
  final Map<String, dynamic>? reply;

  /// 已结束尝试的回复快照，保留其中的工具和流式事件。
  final List<Map<String, dynamic>> previousReplies;

  factory OxGroupMemberRun._read(Map<String, dynamic> row) {
    final state = OxGroupMemberState.values
        .where((value) => value.name == row['state'])
        .firstOrNull;
    if (state == null) throw _invalidState;
    return OxGroupMemberRun._(
      id: _readId(row['id']),
      agentId: _readId(row['agentId']),
      name: _readText(row['name']),
      state: state,
      attempt: _readInt(row['attempt']),
      error: row['error'] == null ? null : _readText(row['error']),
      reply: _optionalMap(row['reply']),
      previousReplies: _readRows(row['previousReplies'], _freezeMap),
    );
  }

  Map<String, dynamic> _toJson() => {
    'id': id,
    'agentId': agentId,
    'name': name,
    'state': state.name,
    'attempt': attempt,
    'error': ?error,
    'reply': ?reply,
    if (previousReplies.isNotEmpty) 'previousReplies': previousReplies,
  };

  OxGroupMemberRun _change(
    OxGroupMemberState state, {
    int? attempt,
    String? error,
    Map<String, dynamic>? reply,
    bool archiveReply = false,
  }) => OxGroupMemberRun._(
    id: id,
    agentId: agentId,
    name: name,
    state: state,
    attempt: attempt ?? this.attempt,
    error: error,
    reply: archiveReply ? null : reply ?? this.reply,
    previousReplies: archiveReply && this.reply != null
        ? List.unmodifiable([...previousReplies, this.reply!])
        : previousReplies,
  );
}

/// 用户消息及其有序的成员回复槽位，组成群聊中的一轮。
class OxGroupRun {
  const OxGroupRun._({
    required this.id,
    required this.text,
    required this.createdAtMs,
    required this.attachments,
    required this.quote,
    required this.members,
  });

  final String id;
  final String text;
  final int createdAtMs;
  final List<Map<String, dynamic>> attachments;
  final Map<String, dynamic>? quote;
  final List<OxGroupMemberRun> members;

  factory OxGroupRun._read(Map<String, dynamic> row) {
    final members = _readRows(row['members'], OxGroupMemberRun._read);
    _checkUnique(members.map((member) => member.id));
    _checkUnique(members.map((member) => member.agentId));
    return OxGroupRun._(
      id: _readId(row['id']),
      text: _readText(row['text']),
      createdAtMs: _readInt(row['createdAtMs']),
      attachments: _readRows(row['attachments'], _freezeMap),
      quote: _optionalMap(row['quote']),
      members: members,
    );
  }

  Map<String, dynamic> _toJson() => {
    'id': id,
    'text': text,
    'createdAtMs': createdAtMs,
    if (attachments.isNotEmpty) 'attachments': attachments,
    'quote': ?quote,
    'members': members.map((member) => member._toJson()).toList(),
  };

  OxGroupRun _withMembers(List<OxGroupMemberRun> members) => OxGroupRun._(
    id: id,
    text: text,
    createdAtMs: createdAtMs,
    attachments: attachments,
    quote: quote,
    members: List.unmodifiable(members),
  );
}

class OxGroupConversation {
  const OxGroupConversation._({
    required this.id,
    required this.title,
    required this.members,
    required this.updatedAtMs,
    this.draft = const OxGroupDraft(),
    this.runs = const [],
    this.legacyGroupId,
    this.legacyMessages = const [],
  });

  final String id;
  final String title;
  final List<OxGroupMember> members;
  final int updatedAtMs;
  final OxGroupDraft draft;
  final List<OxGroupRun> runs;
  final String? legacyGroupId;
  final List<Map<String, dynamic>> legacyMessages;

  factory OxGroupConversation._read(Map<String, dynamic> row) {
    final members = _readRows(row['members'], OxGroupMember._read);
    final runs = _readRows(row['runs'], OxGroupRun._read);
    final id = _readId(row['id']);
    final legacyGroupId = row['legacyGroupId'];
    if (legacyGroupId != null && legacyGroupId != id) throw _invalidState;
    _checkUnique(members.map((member) => member.agentId));
    _checkUnique(runs.map((run) => run.id));
    return OxGroupConversation._(
      id: id,
      title: _readId(row['title']),
      members: members,
      updatedAtMs: _readInt(row['updatedAtMs']),
      draft: OxGroupDraft._read(_optionalMap(row['draft']) ?? const {}),
      runs: runs,
      legacyGroupId: legacyGroupId as String?,
      legacyMessages: _readRows(row['legacyMessages'], _freezeMap),
    );
  }

  Map<String, dynamic> _toJson() => {
    'id': id,
    'title': title,
    'members': members.map((member) => member._toJson()).toList(),
    'updatedAtMs': updatedAtMs,
    'draft': draft._toJson(),
    'runs': runs.map((run) => run._toJson()).toList(),
    'legacyGroupId': ?legacyGroupId,
    if (legacyMessages.isNotEmpty) 'legacyMessages': legacyMessages,
  };

  OxGroupConversation _copy({
    String? title,
    List<OxGroupMember>? members,
    int? updatedAtMs,
    OxGroupDraft? draft,
    List<OxGroupRun>? runs,
  }) => OxGroupConversation._(
    id: id,
    title: title ?? this.title,
    members: members ?? this.members,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    draft: draft ?? this.draft,
    runs: runs == null ? this.runs : List.unmodifiable(runs),
    legacyGroupId: legacyGroupId,
    legacyMessages: legacyMessages,
  );
}

/// 群聊记录只在原子提交成功后更新，调用方随后认领槽位并发起请求。
class OxGroupConversationStore {
  OxGroupConversationStore({this._persistence});

  final OxPersistenceService? _persistence;
  List<OxGroupConversation> _groups = const [];
  Object? _diskSnapshot;

  List<OxGroupConversation> get groups => List.unmodifiable(
    [..._groups]..sort((a, b) {
      final byTime = b.updatedAtMs.compareTo(a.updatedAtMs);
      return byTime == 0 ? a.id.compareTo(b.id) : byTime;
    }),
  );

  OxGroupConversation? byId(String groupId) =>
      _groups.where((group) => group.id == groupId).firstOrNull;

  /// 冷启动时把未完成的槽位标记为中断，等待用户重试。
  void restoreSync(Map<String, dynamic> state) {
    final raw = state[OxPersistenceService.groupConversationsKey];
    final restored = _readRows(raw, OxGroupConversation._read);
    _checkUnique(restored.map((group) => group.id));
    final recovered = restored.map(_recoverGroup).toList();
    if (restored.indexed.any((entry) => entry.$2 != recovered[entry.$1])) {
      _write(recovered, expected: raw);
      return;
    }
    _groups = restored;
    _diskSnapshot = OxStateSecretCodec.deepCopyValue(raw);
  }

  OxGroupConversation create({
    required String title,
    required List<OxGroupMember> members,
    String? legacyGroupId,
    List<Map<String, dynamic>> legacyMessages = const [],
  }) {
    if (legacyGroupId != null) {
      if (byId(legacyGroupId) case final existing?) return existing;
      final id = int.tryParse(legacyGroupId);
      if (id == null || id <= 0 || id.toString() != legacyGroupId) {
        throw StateError('旧版群聊标识无效。');
      }
    }
    final group = OxGroupConversation._(
      id: legacyGroupId ?? _newId('group'),
      title: _title(title),
      members: _memberList(members),
      updatedAtMs: _now,
      legacyGroupId: legacyGroupId,
      legacyMessages: _readRows(legacyMessages, _freezeMap),
    );
    _commit([..._groups, group]);
    return group;
  }

  OxGroupConversation update(
    String groupId, {
    required String title,
    required List<OxGroupMember> members,
  }) {
    final group = _requireGroup(groupId);
    final next = group._copy(
      title: _title(title),
      members: _memberList(members),
      updatedAtMs: _now,
    );
    _replace(next);
    return next;
  }

  bool remove(String groupId) {
    if (byId(groupId) == null) return false;
    _commit([
      for (final group in _groups)
        if (group.id != groupId) group,
    ]);
    return true;
  }

  void saveDraft(String groupId, OxGroupDraft draft) {
    final group = _requireGroup(groupId);
    final record = draft._toJson();
    if (OxStateSecretCodec.deepEquals(group.draft._toJson(), record)) return;
    _replace(group._copy(draft: OxGroupDraft._read(record)));
  }

  /// 用户消息、可用成员快照和草稿清理在同一次写入内提交。
  OxGroupRun enqueue(
    String groupId, {
    required String text,
    List<Map<String, dynamic>> attachments = const [],
    Map<String, dynamic>? quote,
    required bool Function(String agentId) isEligible,
  }) {
    final group = _requireGroup(groupId);
    final content = text.trim();
    if (content.isEmpty && attachments.isEmpty) {
      throw StateError('请输入群聊消息或添加附件。');
    }
    final members = [
      for (final member in group.members)
        if (isEligible(member.agentId))
          OxGroupMemberRun._(
            id: _newId('group_member'),
            agentId: member.agentId,
            name: member.name,
          ),
    ];
    if (members.isEmpty) throw StateError('群聊中没有可用成员。');
    final now = _now;
    final run = OxGroupRun._(
      id: _newId('group_turn'),
      text: content,
      createdAtMs: now,
      attachments: _readRows(attachments, _freezeMap),
      quote: _optionalMap(quote),
      members: List.unmodifiable(members),
    );
    _replace(
      group._copy(
        draft: const OxGroupDraft(),
        runs: [...group.runs, run],
        updatedAtMs: now,
      ),
    );
    return run;
  }

  /// 先持久化发送状态与尝试编号，再返回本次认领。
  OxGroupMemberRun? startMember(
    String groupId,
    String runId,
    String memberRunId, {
    bool Function(String agentId)? isEligible,
  }) {
    OxGroupMemberRun? claimed;
    _updateMembers(groupId, runId, (group, member) {
      if (member.id != memberRunId ||
          member.state != OxGroupMemberState.queued ||
          !_isMember(group, member) ||
          isEligible?.call(member.agentId) == false) {
        return member;
      }
      return claimed = member._change(
        OxGroupMemberState.sending,
        attempt: member.attempt + 1,
      );
    });
    return claimed;
  }

  bool checkpointMember(
    String groupId,
    String runId,
    String memberRunId, {
    required int attempt,
    required Map<String, dynamic> reply,
  }) => _updateMembers(groupId, runId, (_, member) {
    if (!_matchesAttempt(member, memberRunId, attempt) ||
        OxStateSecretCodec.deepEquals(member.reply, reply)) {
      return member;
    }
    return member._change(OxGroupMemberState.sending, reply: _freezeMap(reply));
  });

  bool finishMember(
    String groupId,
    String runId,
    String memberRunId, {
    required int attempt,
    required OxGroupMemberState state,
    Map<String, dynamic>? reply,
    String? error,
  }) {
    if (state.isPending) throw StateError('群成员的结束状态无效。');
    return _updateMembers(groupId, runId, (_, member) {
      if (!_matchesAttempt(member, memberRunId, attempt)) return member;
      return member._change(state, reply: _optionalMap(reply), error: error);
    });
  }

  bool cancel(
    String groupId,
    String runId, {
    String? memberRunId,
    ({String id, int attempt, Map<String, dynamic> reply})? checkpoint,
  }) => _updateMembers(groupId, runId, (_, member) {
    if (!member.state.isPending ||
        (memberRunId != null && member.id != memberRunId)) {
      return member;
    }
    final reply =
        checkpoint != null &&
            _matchesAttempt(member, checkpoint.id, checkpoint.attempt)
        ? _freezeMap(checkpoint.reply)
        : null;
    return member._change(OxGroupMemberState.cancelled, reply: reply);
  });

  /// 重试沿用原槽位，保留已完成成员及前一次尝试的回复快照。
  List<OxGroupMemberRun> retry(
    String groupId,
    String runId, {
    String? memberRunId,
    required bool Function(String agentId) isEligible,
  }) {
    final queued = <OxGroupMemberRun>[];
    _updateMembers(groupId, runId, (group, member) {
      if (!member.state.canRetry ||
          (memberRunId != null && member.id != memberRunId) ||
          !_isMember(group, member) ||
          !isEligible(member.agentId)) {
        return member;
      }
      final next = member._change(
        OxGroupMemberState.queued,
        archiveReply: true,
      );
      queued.add(next);
      return next;
    });
    return List.unmodifiable(queued);
  }

  static OxGroupConversation _recoverGroup(OxGroupConversation group) {
    if (!group.runs.any(
      (run) => run.members.any((member) => member.state.isPending),
    )) {
      return group;
    }
    return group._copy(
      runs: [
        for (final run in group.runs)
          run._withMembers([
            for (final member in run.members)
              member.state.isPending
                  ? member._change(
                      OxGroupMemberState.interrupted,
                      error: '发送中断，请重试。',
                    )
                  : member,
          ]),
      ],
    );
  }

  bool _updateMembers(
    String groupId,
    String runId,
    OxGroupMemberRun Function(OxGroupConversation, OxGroupMemberRun) update,
  ) {
    final group = byId(groupId);
    final run = group?.runs.where((run) => run.id == runId).firstOrNull;
    if (group == null || run == null) return false;
    final members = [for (final member in run.members) update(group, member)];
    if (members.indexed.every((entry) => entry.$2 == run.members[entry.$1])) {
      return false;
    }
    _replace(
      group._copy(
        runs: [
          for (final item in group.runs)
            if (item == run) run._withMembers(members) else item,
        ],
      ),
    );
    return true;
  }

  void _replace(OxGroupConversation next) => _commit([
    for (final group in _groups)
      if (group.id == next.id) next else group,
  ]);

  void _commit(List<OxGroupConversation> next) =>
      _write(next, expected: _diskSnapshot);

  void _write(List<OxGroupConversation> next, {required Object? expected}) {
    final snapshot = next.map((group) => group._toJson()).toList();
    _persistence?.saveGroupConversationsSync(snapshot, expected: expected);
    _groups = List.unmodifiable(next);
    _diskSnapshot = snapshot;
  }

  OxGroupConversation _requireGroup(String groupId) =>
      byId(groupId) ?? (throw StateError('群聊已不存在。'));

  static bool _isMember(OxGroupConversation group, OxGroupMemberRun member) =>
      group.members.any((current) => current.agentId == member.agentId);

  static bool _matchesAttempt(
    OxGroupMemberRun member,
    String id,
    int attempt,
  ) =>
      member.id == id &&
      member.attempt == attempt &&
      member.state == OxGroupMemberState.sending;

  static List<OxGroupMember> _memberList(List<OxGroupMember> members) {
    final seen = <String>{};
    return List.unmodifiable([
      for (final member in members)
        if (member.agentId.trim().isNotEmpty && seen.add(member.agentId))
          OxGroupMember(
            agentId: member.agentId,
            name: member.name.trim().isEmpty ? member.agentId : member.name,
          ),
    ]);
  }

  static String _title(String title) {
    final text = title.trim();
    if (text.isEmpty) throw StateError('请输入群聊名称。');
    return text;
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch;

  static String _newId(String prefix) =>
      '${prefix}_${base64Url.encode(List.generate(18, (_) => _random.nextInt(256)))}';

  static final _random = Random.secure();
}

const _invalidState = FormatException('群聊记录的格式有误。');

String _readText(Object? raw) => switch (raw) {
  final String text => text,
  null => '',
  _ => throw _invalidState,
};

String _readId(Object? raw) {
  final text = _readText(raw);
  if (text.trim().isEmpty) throw _invalidState;
  return text;
}

int _readInt(Object? raw) => switch (raw) {
  final int number when number >= 0 => number,
  null => 0,
  _ => throw _invalidState,
};

void _checkUnique(Iterable<String> ids) {
  final seen = <String>{};
  if (ids.any((id) => !seen.add(id))) throw _invalidState;
}

List<T> _readRows<T>(Object? raw, T Function(Map<String, dynamic>) read) {
  if (raw == null) return List<T>.empty(growable: false);
  if (raw is! List) throw _invalidState;
  return List.unmodifiable([
    for (final row in raw)
      if (row is Map<String, dynamic>) read(row) else throw _invalidState,
  ]);
}

Map<String, dynamic>? _optionalMap(Object? raw) => switch (raw) {
  final Map<String, dynamic> map => _freezeMap(map),
  null => null,
  _ => throw _invalidState,
};

Map<String, dynamic> _freezeMap(Map<String, dynamic> raw) => Map.unmodifiable(
  raw.map((key, value) => MapEntry(key, _freezeJson(value))),
);

Object? _freezeJson(Object? raw) => switch (raw) {
  final Map<String, dynamic> map => _freezeMap(map),
  final List values => List.unmodifiable(values.map(_freezeJson)),
  String() || num() || bool() || null => raw,
  _ => throw _invalidState,
};
