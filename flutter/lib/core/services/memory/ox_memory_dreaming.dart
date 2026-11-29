import 'dart:convert';

import '../harness/harness_digest.dart';
import 'ox_memory_record.dart';
import 'ox_dreaming_background.dart';

export 'ox_memory_record.dart' show OxDreamingSource;

/// 可独立回查的原始会话和轮次。对话分支共享同一份原始发言。
typedef OxDreamingTurn = ({String session, String turn, String text});
typedef OxDreamingChatSource = OxDreamingTurn? Function(OxMemoryRecord);

enum OxDreamingPhase { ready, scanning, reviewing, finished }

typedef OxDreamingUpdate = ({String id, OxMemoryLayer layer, int version});

/// 待核对和已确认记录共用来源列表。审核者可修订存入记忆的正文。
class OxDreamingSuggestion {
  const OxDreamingSuggestion(
    this.digest,
    this.sources, {
    this.confirmedAt,
    this.editedText,
    this.update,
    this.savedId,
  });

  final String digest;
  final List<OxDreamingSource> sources;
  final String? confirmedAt;
  final String? editedText;
  final OxDreamingUpdate? update;
  final String? savedId;
  String get recordId => update?.id ?? savedId ?? 'dreaming-$digest';

  OxMemoryVersion? appliedVersionOf(OxMemoryRecord record) {
    final applied = update;
    if (applied == null || record.id != applied.id || !record.isLongTerm) {
      return null;
    }
    final version = record.version == applied.version
        ? record.currentVersion
        : record.history
              .where((item) => item.number == applied.version)
              .singleOrNull;
    return version?.dreaming == OxDreamingProvenance(digest, sources)
        ? version
        : null;
  }

  bool canUndo(OxMemoryRecord? record) =>
      update == null &&
      confirmedAt != null &&
      record != null &&
      record.id == recordId &&
      record.layer == OxMemoryLayer.l2 &&
      record.updatedAt == confirmedAt &&
      record.history.isEmpty &&
      record.sourceSession == sources.first.session &&
      record.sourceTurnId == sources.first.turn &&
      (editedText == null
          ? oxDreamingDigest(record.content) == digest
          : record.content == editedText);

  String get evidenceKey {
    final refs = sources.map((s) => jsonEncode(s.toJson())).toList()..sort();
    return oxDreamingDigest(jsonEncode([digest, refs]));
  }

  String get originKey {
    final turns =
        sources.map((s) => jsonEncode([s.session, s.turn])).toSet().toList()
          ..sort();
    return oxDreamingDigest(jsonEncode([digest, turns]));
  }

  bool dismissedBy(Set<String> ignored) =>
      ignored.contains(evidenceKey) || ignored.contains(originKey);

  Map<String, Object?> toJson() => {
    'digest': digest,
    'sources': sources.map((s) => s.toJson()).toList(),
    if (confirmedAt != null) 'confirmedAt': confirmedAt,
    if (editedText != null) 'editedText': editedText,
    if (savedId != null) 'savedId': savedId,
    if (update case final applied?)
      'update': [applied.id, applied.layer.key, applied.version],
  };

  OxDreamingSuggestion withOtherSources(OxDreamingSuggestion? other) {
    if (other == null || update != null || other.update != null) return this;
    final seen = {for (final source in sources) (source.session, source.turn)};
    return OxDreamingSuggestion(
      digest,
      [
        ...sources,
        for (final source in other.sources)
          if (seen.add((source.session, source.turn))) source,
      ],
      confirmedAt: confirmedAt,
      editedText: editedText,
      savedId: savedId,
    );
  }

  static OxDreamingSuggestion decode(Object? value) {
    if (value is Map) {
      final provenance = OxDreamingProvenance.decode(value)!;
      final confirmed = value['confirmedAt'];
      final edit = value['editedText'];
      final savedId = value['savedId'];
      final update = switch (value['update']) {
        null => null,
        [String id, String layer, int version]
            when id.isNotEmpty &&
                (layer == 'L2' || layer == 'L3') &&
                version > 1 &&
                confirmed is String =>
          (id: id, layer: OxMemoryLayer.fromKey(layer), version: version),
        _ => throw const FormatException('整理更新的目标无效。'),
      };
      if ((confirmed == null || confirmed is String) &&
          (edit == null || edit is String) &&
          (savedId == null ||
              savedId is String && savedId.isNotEmpty && confirmed != null && update == null)) {
        return OxDreamingSuggestion(
          provenance.digest,
          provenance.sources,
          confirmedAt: confirmed as String?,
          editedText: edit as String?,
          update: update,
          savedId: savedId as String?,
        );
      }
    }
    throw const FormatException('整理建议格式不完整。');
  }
}

class OxDreamingReview {
  const OxDreamingReview({
    required this.owner,
    this.revision = 0,
    this.phase = OxDreamingPhase.ready,
    this.paused = false,
    this.pending = const [],
    this.confirmed = const [],
    this.dismissed = const {},
    this.background = const OxBackgroundDreaming(),
  });

  final String owner;
  final OxBackgroundDreaming background;
  final Set<String> dismissed;
  final int revision;
  final OxDreamingPhase phase;
  final bool paused;
  final List<OxDreamingSuggestion> pending;
  final List<OxDreamingSuggestion> confirmed;

  OxDreamingReview next({
    OxDreamingPhase? phase,
    bool? paused,
    List<OxDreamingSuggestion>? pending,
    List<OxDreamingSuggestion>? confirmed,
    Set<String>? dismissed,
    OxBackgroundDreaming? background,
  }) => OxDreamingReview(
    owner: owner,
    background: background ?? this.background,
    dismissed: dismissed ?? this.dismissed,
    revision: revision + 1,
    phase: phase ?? this.phase,
    paused: paused ?? this.paused,
    pending: pending ?? this.pending,
    confirmed: confirmed ?? this.confirmed,
  );

  Map<String, Object?> toJson() => {
    'dismissed': dismissed.toList(),
    if (background.epoch.isNotEmpty) 'background': background.toJson(),
    'revision': revision,
    'phase': phase.name,
    'paused': paused,
    'pending': pending.map((s) => s.toJson()).toList(),
    'confirmed': confirmed.map((s) => s.toJson()).toList(),
  };

  /// 同一条记忆使用备份里的来源，同时保留本机新增的候选、来源和忽略记录。
  OxDreamingReview mergedWithLocal(OxDreamingReview? local) {
    if (local == null) return this;
    final ignored = {...local.dismissed, ...dismissed};
    final pendingByText = <String, OxDreamingSuggestion>{};
    for (final item in [...local.pending, ...pending]) {
      if (!item.dismissedBy(ignored)) {
        pendingByText[item.digest] = item.withOtherSources(
          pendingByText[item.digest],
        );
      }
    }
    final confirmedByText = <String, OxDreamingSuggestion>{};
    for (final item in [...local.confirmed, ...confirmed]) {
      confirmedByText[item.digest] = item
          .withOtherSources(confirmedByText[item.digest])
          .withOtherSources(pendingByText.remove(item.digest));
    }
    var mergedPhase = phase;
    if (pendingByText.isNotEmpty) {
      mergedPhase = OxDreamingPhase.reviewing;
    } else if (pendingByText.isEmpty && phase == OxDreamingPhase.reviewing) {
      mergedPhase = OxDreamingPhase.finished;
    }
    final merged = OxDreamingReview(
      owner: owner,
      revision: local.revision,
      background: local.background.mergeBackup(
        background,
        reviewed: {...pendingByText.keys, ...confirmedByText.keys},
        dismissed: ignored,
        incomingIsNewer: revision > local.revision,
      ),
      phase: mergedPhase,
      paused:
          (paused || (local.paused && local.phase == mergedPhase)) &&
          (mergedPhase == OxDreamingPhase.scanning ||
              mergedPhase == OxDreamingPhase.reviewing),
      pending: pendingByText.values.toList(),
      confirmed: confirmedByText.values.toList(),
      dismissed: ignored,
    );
    if (jsonEncode(merged.toJson()) == jsonEncode(local.toJson())) return local;
    return merged.next();
  }

  static OxDreamingReview decode(String owner, Object? data) {
    if (data
        case {
          'revision': int revision,
          'phase': String phase,
          'paused': bool paused,
          'pending': List pending,
          'confirmed': List confirmed,
          'dismissed': List dismissed,
        }
        when revision > 0) {
      final stage = OxDreamingPhase.values
          .where((v) => v.name == phase)
          .firstOrNull;
      if (stage != null && dismissed.every((id) => id is String)) {
        return OxDreamingReview(
          owner: owner,
          revision: revision,
          background: OxBackgroundDreaming.decode((data as Map)['background']),
          phase: stage,
          paused: paused,
          dismissed: Set<String>.from(dismissed),
          pending: pending.map(OxDreamingSuggestion.decode).toList(),
          confirmed: confirmed.map(OxDreamingSuggestion.decode).toList(),
        );
      }
    }
    throw const FormatException('记忆整理进度无效。');
  }
}

String oxDreamingDigest(String text) => OxHarnessDigest.sha256Hex(text);

/// 已有的长期正文和历史正文都已由记忆库保管。
Set<String> oxDreamingSavedBodies(Iterable<OxMemoryRecord> records) => {
  for (final row in records)
    if (row.isLongTerm) ...[row.content, ...row.history.map((v) => v.content)],
};

/// 只处理可回查的确切原文。来源地址用于去重，正文中的否定、空格和标点均保留。
class OxDreamingEvidence {
  OxDreamingEvidence(Iterable<OxMemoryRecord> records, this.chatSource) {
    for (final r in records) {
      _byKey[(r.agentId, r.id, r.layer)] = r;
      if (r.isLongTerm ||
          r.sourceSession.isEmpty ||
          r.sourceTurnId.isEmpty) {
        continue;
      }
      final key = (r.agentId, r.sourceSession, r.sourceTurnId);
      if (!r.canRecall) {
        _unavailableTurns.add(key);
        if (chatSource?.call(r) case final original?) {
          _unavailableTurns.add((r.agentId, original.session, original.turn));
        }
      }
      if (r.layer != OxMemoryLayer.l0) continue;
      _turns[key] = _turns.containsKey(key) ? null : r.content;
    }
  }

  final OxDreamingChatSource? chatSource;
  final _byKey = <(String, String, OxMemoryLayer), OxMemoryRecord>{};
  final _turns = <(String, String, String), String?>{};
  final _unavailableTurns = <(String, String, String)>{};

  /// 每次召回从当前快照核对已审核版本的原始证据。
  static bool Function(OxMemoryRecord) recallCheck(
    Iterable<OxMemoryRecord> records, {
    OxDreamingChatSource? chatSource,
  }) {
    late final evidence = OxDreamingEvidence(records, chatSource);
    return (record) =>
        !record.requiresSourceReview || evidence.verifiesRecord(record);
  }

  bool verifiesRecord(OxMemoryRecord record) =>
      !record.requiresSourceReview ||
      record.isLongTerm &&
          verifiesVersion(record.currentVersion, owner: record.agentId);

  bool verifiesVersion(OxMemoryVersion version, {required String owner}) {
    final digest = version.sourceMessageDigest;
    if (digest.isNotEmpty) {
      final source = chatSource?.call(
        OxMemoryRecord(
          id: version.sourceTurnId,
          layer: OxMemoryLayer.l2,
          agentId: owner,
          content: '',
          sourceSession: version.sourceSession,
          sourceTurnId: version.sourceTurnId,
          sourceMessageDigest: digest,
        ),
      );
      if (source == null ||
          source.session != version.sourceSession ||
          source.turn != version.sourceTurnId ||
          OxMemoryRecord.digestSourceMessage(source.text) != digest) {
        return false;
      }
    }
    final provenance = version.dreaming;
    if (provenance == null) return true;
    final primary = provenance.sources.firstOrNull;
    return primary?.session == version.sourceSession &&
        primary?.turn == version.sourceTurnId &&
        verifiedProvenance(provenance, owner: owner, reviewed: provenance) !=
            null;
  }

  bool _matches((String, String, String) key, String text) =>
      !_unavailableTurns.contains(key) &&
      (!_turns.containsKey(key) || _turns[key] == text);

  OxDreamingTurn? sourceOf(OxMemoryRecord r, {bool fromChat = false}) {
    if (!r.canRecall || r.sourceSession.isEmpty || r.sourceTurnId.isEmpty) {
      return null;
    }
    if (r.layer != OxMemoryLayer.l0 && r.layer != OxMemoryLayer.l1) return null;
    final key = (r.agentId, r.sourceSession, r.sourceTurnId);
    if (!_matches(key, r.content)) return null;
    final chat = chatSource?.call(r);
    if (chat != null) {
      return chat.text == r.content &&
              _matches((r.agentId, chat.session, chat.turn), chat.text)
          ? chat
          : null;
    }
    if (!fromChat && _turns[key] == r.content) {
      return (session: key.$2, turn: key.$3, text: r.content);
    }
    return null;
  }

  /// 已审核的 L0 记录缺失时，按原消息的地址与校验值回查。
  OxDreamingTurn? sourceFor(
    OxDreamingSource ref, {
    required String owner,
    String? reviewedDigest,
  }) {
    final record = _byKey[(owner, ref.id, ref.layer)];
    final actual = switch ((ref.fromChat, record)) {
      (true, _) => chatSource?.call(ref.chatRecord(owner)),
      (false, final OxMemoryRecord saved) => sourceOf(saved),
      (false, null) => _reviewedOriginal(ref, owner, reviewedDigest),
    };
    if (actual == null ||
        actual.session != ref.session ||
        actual.turn != ref.turn ||
        !_matches((owner, ref.session, ref.turn), actual.text)) {
      return null;
    }
    return actual;
  }

  OxDreamingTurn? _reviewedOriginal(
    OxDreamingSource ref,
    String owner,
    String? digest,
  ) {
    final lookup = chatSource;
    if (ref.layer != OxMemoryLayer.l0 || digest == null || lookup == null) {
      return null;
    }
    // 带校验值的请求只解析唯一的原会话消息。旧消息的正文可能存于 Markdown 字段。
    final address = ref.chatRecord(owner);
    final exact = lookup(address.copyWith(sourceMessageDigest: digest));
    if (exact == null || (exact.session, exact.turn) != (ref.session, ref.turn)) {
      return null;
    }
    final original = exact.text.isEmpty ? lookup(address) : exact;
    return original != null && oxDreamingDigest(original.text) == digest
        ? original
        : null;
  }

  /// 确认时再次核对显示过的每个来源，保护被编辑、移走或重绑的原文。
  String? verifiedText(OxDreamingSuggestion suggestion, {required String owner}) =>
      _verifiedText(suggestion.sources, suggestion.digest, owner);

  String? verifiedProvenance(
    OxDreamingProvenance provenance, {
    required String owner,
    OxDreamingProvenance? reviewed,
  }) => _verifiedText(
    provenance.sources,
    provenance.digest,
    owner,
    reviewed: reviewed,
  );

  String? _verifiedText(
    List<OxDreamingSource> sources,
    String digest,
    String owner, {
    OxDreamingProvenance? reviewed,
  }) {
    final reviewedSources = reviewed?.digest == digest
        ? reviewed!.sources.toSet()
        : const <OxDreamingSource>{};
    final turns = <(String, String)>{};
    String? text;
    for (final ref in sources) {
      final actual = sourceFor(
        ref,
        owner: owner,
        reviewedDigest: reviewedSources.contains(ref) ? digest : null,
      );
      if (actual == null || (text != null && actual.text != text)) {
        return null;
      }
      text = actual.text;
      turns.add((actual.session, actual.turn));
    }
    return turns.length >= OxDreamingProvenance.minimumSourceTurns &&
            text != null &&
            oxDreamingDigest(text) == digest
        ? text
        : null;
  }
}

/// 在扫描停顿点检查取消；重新打开时可从事实源安全重算尚未生成的候选。
Future<List<OxDreamingSuggestion>?> oxFindDreamingSuggestions(
  List<OxMemoryRecord> records, {
  required Iterable<OxMemoryRecord> conversationRecords,
  required OxDreamingChatSource? chatSource,
  required bool Function() active,
}) async {
  final evidence = OxDreamingEvidence(records, chatSource);
  final groups = <String, Map<(String, String), OxDreamingSource>>{};
  final alreadySaved = oxDreamingSavedBodies(records);
  for (final (i, record) in records.followedBy(conversationRecords).indexed) {
    if (i % 96 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) return null;
    }
    if (record.isLongTerm) continue;
    final projected = i >= records.length;
    final turn = evidence.sourceOf(record, fromChat: projected);
    if (turn == null || turn.text.trim().isEmpty) continue;
    final group = groups.putIfAbsent(turn.text, () => {});
    group.putIfAbsent(
      (turn.session, turn.turn),
      () => OxDreamingSource(
        projected ? '' : record.id,
        record.layer,
        turn.session,
        turn.turn,
      ),
    );
  }
  return [
    for (final entry in groups.entries)
      if (entry.value.length >= OxDreamingProvenance.minimumSourceTurns &&
          !alreadySaved.contains(entry.key))
        OxDreamingSuggestion(
          oxDreamingDigest(entry.key),
          entry.value.values.toList(),
        ),
  ];
}

String oxEncodeDreaming(Map<String, OxDreamingReview> reviews) =>
    base64Url.encode(
      utf8.encode(
        jsonEncode(reviews.map((agent, job) => MapEntry(agent, job.toJson()))),
      ),
    );

Map<String, OxDreamingReview> oxDecodeDreaming(String data) {
  final value = jsonDecode(utf8.decode(base64Url.decode(data)));
  if (value is! Map<String, dynamic>) throw const FormatException('整理进度无效。');
  try {
    return value.map(
      (agent, job) => MapEntry(agent, OxDreamingReview.decode(agent, job)),
    );
  } on TypeError {
    throw const FormatException('整理进度含有无效字段。');
  }
}
