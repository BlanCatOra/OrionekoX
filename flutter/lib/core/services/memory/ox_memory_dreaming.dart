import 'dart:convert';

import '../harness/harness_digest.dart';
import 'ox_memory_record.dart';

/// 可独立回查的原始会话和轮次。对话分支共享同一份原始发言。
typedef OxDreamingTurn = ({String session, String turn, String text});
typedef OxDreamingChatSource = OxDreamingTurn? Function(OxMemoryRecord);

enum OxDreamingPhase { ready, scanning, reviewing, finished }

class OxDreamingSource {
  const OxDreamingSource(this.id, this.layer, this.session, this.turn);

  final String id;
  final OxMemoryLayer layer;
  final String session;
  final String turn;

  List<String> toJson() => [id, layer.key, session, turn];

  static OxDreamingSource decode(Object? value) {
    if (value case [String id, String layer, String session, String turn]
        when id.isNotEmpty &&
            (layer == 'L0' || layer == 'L1') &&
            session.isNotEmpty &&
            turn.isNotEmpty) {
      return OxDreamingSource(id, OxMemoryLayer.fromKey(layer), session, turn);
    }
    throw const FormatException('整理来源无效。');
  }
}

/// 待核对和已确认记录共用来源列表。正文始终取自记忆原文。
class OxDreamingSuggestion {
  const OxDreamingSuggestion(this.digest, this.sources, {this.confirmedAt});

  final String digest;
  final List<OxDreamingSource> sources;
  final String? confirmedAt;
  String get recordId => 'dreaming-$digest';
  String get evidenceKey {
    final refs = sources.map((s) => jsonEncode(s.toJson())).toList()..sort();
    return oxDreamingDigest(jsonEncode([digest, refs]));
  }

  Map<String, Object?> toJson() => {
    'digest': digest,
    'sources': sources.map((s) => s.toJson()).toList(),
    if (confirmedAt != null) 'confirmedAt': confirmedAt,
  };

  OxDreamingSuggestion withOtherSources(OxDreamingSuggestion? other) {
    if (other == null) return this;
    final seen = {for (final source in sources) (source.session, source.turn)};
    return OxDreamingSuggestion(digest, [
      ...sources,
      for (final source in other.sources)
        if (seen.add((source.session, source.turn))) source,
    ], confirmedAt: confirmedAt);
  }

  static OxDreamingSuggestion decode(Object? value) {
    if (value case {'digest': String digest, 'sources': List raw}
        when RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      final sources = raw.map(OxDreamingSource.decode).toList();
      if (sources.map((s) => (s.session, s.turn)).toSet().length >= 3) {
        final confirmed = (value as Map)['confirmedAt'];
        if (confirmed == null || confirmed is String) {
          return OxDreamingSuggestion(
            digest,
            sources,
            confirmedAt: confirmed as String?,
          );
        }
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
  });

  final String owner;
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
  }) => OxDreamingReview(
    owner: owner,
    dismissed: dismissed ?? this.dismissed,
    revision: revision + 1,
    phase: phase ?? this.phase,
    paused: paused ?? this.paused,
    pending: pending ?? this.pending,
    confirmed: confirmed ?? this.confirmed,
  );

  Map<String, Object?> toJson() => {
    'dismissed': dismissed.toList(),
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
      if (!ignored.contains(item.evidenceKey)) {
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

/// 只处理可回查的确切原文。来源地址用于去重，正文中的否定、空格和标点均保留。
class OxDreamingEvidence {
  OxDreamingEvidence(List<OxMemoryRecord> records, this.chatSource) {
    for (final r in records) {
      byKey[(r.id, r.layer)] = r;
      if (r.layer != OxMemoryLayer.l0 ||
          r.sourceSession.isEmpty ||
          r.sourceTurnId.isEmpty) {
        continue;
      }
      final key = (r.sourceSession, r.sourceTurnId);
      if (turns.containsKey(key)) {
        turns[key] = null;
      } else {
        turns[key] = r.content;
      }
    }
  }

  final OxDreamingChatSource? chatSource;
  final byKey = <(String, OxMemoryLayer), OxMemoryRecord>{};
  final turns = <(String, String), String?>{};

  OxDreamingTurn? sourceOf(OxMemoryRecord r) {
    if (r.sourceSession.isEmpty || r.sourceTurnId.isEmpty) return null;
    if (r.layer != OxMemoryLayer.l0 && r.layer != OxMemoryLayer.l1) return null;
    final key = (r.sourceSession, r.sourceTurnId);
    if (turns.containsKey(key) && turns[key] != r.content) return null;
    final chat = chatSource?.call(r);
    if (chat != null) return chat.text == r.content ? chat : null;
    if (turns[key] == r.content) {
      return (session: key.$1, turn: key.$2, text: r.content);
    }
    return null;
  }

  /// 确认时再次核对显示过的每个来源，保护被编辑、移走或重绑的原文。
  String? verifiedText(OxDreamingSuggestion suggestion) {
    String? text;
    for (final ref in suggestion.sources) {
      final record = byKey[(ref.id, ref.layer)];
      if (record == null) return null;
      final actual = sourceOf(record);
      if (actual == null ||
          actual.session != ref.session ||
          actual.turn != ref.turn ||
          (text != null && actual.text != text)) {
        return null;
      }
      text = actual.text;
    }
    return text != null && oxDreamingDigest(text) == suggestion.digest
        ? text
        : null;
  }
}

/// 在扫描停顿点检查取消；重新打开时可从事实源安全重算尚未生成的候选。
Future<List<OxDreamingSuggestion>?> oxFindDreamingSuggestions(
  List<OxMemoryRecord> records, {
  required OxDreamingChatSource? chatSource,
  required bool Function() active,
}) async {
  final evidence = OxDreamingEvidence(records, chatSource);
  final groups = <String, Map<(String, String), OxDreamingSource>>{};
  final alreadySaved = <String>{};
  for (var i = 0; i < records.length; i++) {
    if (i % 96 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) return null;
    }
    final record = records[i];
    if (record.isLongTerm) {
      alreadySaved.add(record.content);
      continue;
    }
    final turn = evidence.sourceOf(record);
    if (turn == null || turn.text.trim().isEmpty) continue;
    final group = groups.putIfAbsent(turn.text, () => {});
    group.putIfAbsent(
      (turn.session, turn.turn),
      () => OxDreamingSource(record.id, record.layer, turn.session, turn.turn),
    );
  }
  return [
    for (final entry in groups.entries)
      if (entry.value.length >= 3 && !alreadySaved.contains(entry.key))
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
  return value.map(
    (agent, job) => MapEntry(agent, OxDreamingReview.decode(agent, job)),
  );
}
