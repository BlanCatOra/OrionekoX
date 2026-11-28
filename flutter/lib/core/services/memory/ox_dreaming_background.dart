import 'dart:convert';

import '../chat_features/ox_attachment_prompt.dart';
import '../chat_features/ox_local_compaction.dart';

import 'ox_memory_dreaming.dart';
import 'ox_memory_record.dart';

/// 只保存来源地址及选取时的原文校验值。正文从当前聊天读取。
class OxDreamingInput {
  const OxDreamingInput(this.session, this.turn, this.digest);
  static final _digestFormat = RegExp(r'^[a-f0-9]{64}$');
  final String session;
  final String turn;
  final String digest;
  static String keyOf(String session, String turn) =>
      jsonEncode([session, turn]);
  String get key => keyOf(session, turn);
  OxDreamingSource get source =>
      OxDreamingSource('', OxMemoryLayer.l0, session, turn);
  List<String> toJson() => [session, turn, digest];
  static OxDreamingInput decode(Object? raw) {
    if (raw case [String s, String t, String h]
        when s.isNotEmpty && t.isNotEmpty && _digestFormat.hasMatch(h)) {
      return OxDreamingInput(s, t, h);
    }
    throw const FormatException('后台整理来源无效。');
  }
}

/// 索引页只包含标题和原消息地址，缺少独立来源时不生成。
class OxDreamingTopic {
  const OxDreamingTopic(this.title, this.sources);
  final String title;
  final List<OxDreamingInput> sources;
  Map<String, Object?> toJson() => {
    'title': title,
    'sources': sources.map((s) => s.toJson()).toList(),
  };
  static OxDreamingTopic decode(Object? raw) {
    if (raw case {'title': String title, 'sources': List sources}
        when title.isNotEmpty) {
      return OxDreamingTopic(
        title,
        sources.map(OxDreamingInput.decode).toList(),
      );
    }
    throw const FormatException('整理索引无效。');
  }
}

class OxDreamingBatch {
  const OxDreamingBatch({
    required this.tier,
    required this.inputs,
    required this.reports,
    this.excluded = const {},
    this.groups = const [],
    this.topics = const [],
  });
  final String tier;
  final List<OxDreamingInput> inputs;
  final List<String> reports;
  final Set<String> excluded;
  final List<String> groups;
  final List<OxDreamingTopic> topics;
  int get stage => reports.length;
  OxDreamingBatch advance(
    String report, {
    Set<String>? excluded,
    List<String>? groups,
    List<OxDreamingTopic>? topics,
  }) => OxDreamingBatch(
    tier: tier,
    inputs: inputs,
    reports: [...reports, report],
    excluded: excluded ?? this.excluded,
    groups: groups ?? this.groups,
    topics: topics ?? this.topics,
  );
  Map<String, Object?> toJson() => {
    'tier': tier,
    'inputs': inputs.map((s) => s.toJson()).toList(),
    'reports': reports,
    'excluded': excluded.toList(),
    'groups': groups,
    'topics': topics.map((t) => t.toJson()).toList(),
  };
  static OxDreamingBatch decode(Object? raw) {
    if (raw
        case {
          'tier': String tier,
          'inputs': List inputs,
          'reports': List reports,
          'excluded': List excluded,
          'groups': List groups,
          'topics': List topics,
        }
        when inputs.length == 50 &&
            reports.isNotEmpty &&
            reports.length < 6 &&
            reports.every((r) => r is String) &&
            excluded.every((s) => s is String) &&
            groups.every((s) => s is String)) {
      final refs = inputs.map(OxDreamingInput.decode).toList();
      if (refs.map((ref) => ref.key).toSet().length != refs.length) {
        throw const FormatException('整理检查点包含重复的来源。');
      }
      return OxDreamingBatch(
        tier: tier,
        inputs: refs,
        reports: List<String>.from(reports),
        excluded: Set<String>.from(excluded),
        groups: List<String>.from(groups),
        topics: topics.map(OxDreamingTopic.decode).toList(),
      );
    }
    throw const FormatException('整理检查点无效。');
  }
}

class OxBackgroundDreaming {
  const OxBackgroundDreaming({
    this.enabled = false,
    this.epoch = '',
    this.processed = const {},
    this.processedEvidence = const {},
    this.restoredEpochs = const {},
    this.batch,
    this.lastReports = const [],
    this.conflicts = const [],
    this.topics = const [],
    this.drafts = const [],
  });
  final bool enabled;
  final String epoch;
  final Set<String> processed;

  /// 已处理的原始轮次各保留一份校验值，键与 processed 一致。
  final Map<String, OxDreamingInput> processedEvidence;
  final Set<String> restoredEpochs;
  final OxDreamingBatch? batch;
  final List<String> lastReports;
  final List<OxDreamingInput> conflicts;
  final List<OxDreamingTopic> topics;
  final List<OxDreamingSuggestion> drafts;

  OxBackgroundDreaming next({
    bool? enabled,
    String? epoch,
    Set<String>? processed,
    Map<String, OxDreamingInput>? processedEvidence,
    OxDreamingBatch? batch,
    bool finish = false,
    List<String>? lastReports,
    List<OxDreamingInput>? conflicts,
    List<OxDreamingTopic>? topics,
    List<OxDreamingSuggestion>? drafts,
  }) => OxBackgroundDreaming(
    enabled: enabled ?? this.enabled,
    epoch: epoch ?? this.epoch,
    processed: processed ?? this.processed,
    processedEvidence: processedEvidence ?? this.processedEvidence,
    restoredEpochs: restoredEpochs,
    batch: finish ? null : batch ?? this.batch,
    lastReports: lastReports ?? this.lastReports,
    conflicts: conflicts ?? this.conflicts,
    topics: topics ?? this.topics,
    drafts: drafts ?? this.drafts,
  );
  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'epoch': epoch,
    'processed': processed.toList(),
    if (processedEvidence.isNotEmpty)
      'processedEvidence': processedEvidence.values
          .map((r) => r.toJson())
          .toList(),
    if (restoredEpochs.isNotEmpty) 'restoredEpochs': restoredEpochs.toList(),
    if (batch != null) 'batch': batch!.toJson(),
    'lastReports': lastReports,
    'conflicts': conflicts.map((r) => r.toJson()).toList(),
    'topics': topics.map((t) => t.toJson()).toList(),
    'drafts': drafts.map((s) => s.toJson()).toList(),
  };

  /// 合并已处理轮次和原始登记，保留本机开关。相同输入采用进度较深的检查点。
  OxBackgroundDreaming mergeBackup(
    OxBackgroundDreaming incoming, {
    required Set<String> reviewed,
    required Set<String> dismissed,
    required bool incomingIsNewer,
  }) {
    if (incoming.epoch.isEmpty && epoch.isEmpty) return this;
    final primaryEpoch = epoch.isEmpty ? incoming.epoch : epoch;
    final processedKeys = {...processed, ...incoming.processed};
    final enrollments =
        {epoch, ...restoredEpochs, incoming.epoch, ...incoming.restoredEpochs}
          ..remove('')
          ..remove(primaryEpoch);
    OxDreamingBatch? nextBatch;
    for (final candidate in [batch, incoming.batch].nonNulls) {
      if (candidate.inputs.any((ref) => processedKeys.contains(ref.key))) {
        continue;
      }
      final current = nextBatch;
      if (current == null) {
        nextBatch = candidate;
      } else if (candidate.stage > current.stage &&
          candidate.tier == current.tier &&
          jsonEncode(candidate.inputs.map((i) => i.toJson()).toList()) ==
              jsonEncode(current.inputs.map((i) => i.toJson()).toList())) {
        nextBatch = candidate;
      }
    }
    final byDigest = <String, OxDreamingSuggestion>{};
    for (final draft in [...drafts, ...incoming.drafts]) {
      if (reviewed.contains(draft.digest) || draft.dismissedBy(dismissed)) {
        continue;
      }
      final saved = byDigest[draft.digest];
      byDigest[draft.digest] = saved?.editedText != null
          ? saved!.withOtherSources(draft)
          : draft.withOtherSources(saved);
    }
    return OxBackgroundDreaming(
      enabled: epoch.isEmpty ? incoming.enabled : enabled,
      epoch: primaryEpoch,
      restoredEpochs: enrollments,
      processed: processedKeys,
      processedEvidence: {
        ...processedEvidence,
        for (final entry in incoming.processedEvidence.entries)
          if (!processedEvidence.containsKey(entry.key)) entry.key: entry.value,
      },
      batch: nextBatch,
      lastReports:
          lastReports.isEmpty ||
              (incomingIsNewer &&
                  epoch == incoming.epoch &&
                  incoming.lastReports.isNotEmpty)
          ? incoming.lastReports
          : lastReports,
      conflicts: {
        for (final ref in [...conflicts, ...incoming.conflicts]) ref.key: ref,
      }.values.toList(),
      topics: {
        for (final topic in [...topics, ...incoming.topics])
          jsonEncode(topic.toJson()): topic,
      }.values.toList(),
      drafts: byDigest.values.toList(),
    );
  }

  static OxBackgroundDreaming decode(Object? data) {
    if (data == null) return const OxBackgroundDreaming();
    if (data
        case {
          'enabled': bool enabled,
          'epoch': String epoch,
          'processed': List processed,
          'lastReports': List reports,
          'topics': List topics,
          'drafts': List drafts,
        }
        when epoch.isNotEmpty &&
            processed.every((k) => k is String) &&
            reports.every((r) => r is String)) {
      final batch = (data as Map)['batch'];
      final epochs = data['restoredEpochs'] ?? const [];
      final conflicts = data['conflicts'] ?? const [];
      final evidence = data['processedEvidence'] ?? const [];
      if (epochs is! List ||
          !epochs.every((e) => e is String && e.isNotEmpty) ||
          conflicts is! List ||
          evidence is! List) {
        throw const FormatException('后台整理备份的数据格式无效。');
      }
      final processedKeys = Set<String>.from(processed);
      final sources = <String, OxDreamingInput>{};
      for (final item in evidence) {
        final ref = OxDreamingInput.decode(item);
        final key = ref.key;
        if (!processedKeys.contains(key) || sources.containsKey(key)) {
          throw const FormatException('已整理的来源地址无效。');
        }
        sources[key] = ref;
      }
      return OxBackgroundDreaming(
        enabled: enabled,
        epoch: epoch,
        processed: processedKeys,
        processedEvidence: sources,
        restoredEpochs: Set<String>.from(epochs)..remove(epoch),
        batch: batch == null ? null : OxDreamingBatch.decode(batch),
        lastReports: List<String>.from(reports),
        conflicts: conflicts.map(OxDreamingInput.decode).toList(),
        topics: topics.map(OxDreamingTopic.decode).toList(),
        drafts: drafts.map(OxDreamingSuggestion.decode).toList(),
      );
    }
    throw const FormatException('后台整理设置无效。');
  }
}

/// 从一次已持久化的聊天快照读取当前 Agent 的原发言。继承的分支不占新名额。
class OxDreamingChatSnapshot {
  OxDreamingChatSnapshot(
    Map<String, dynamic> state,
    this._agent,
    String epoch, {
    Set<String> restoredEpochs = const {},
  }) {
    final agents = state['agents'];
    activeOwner =
        agents is List &&
        agents.whereType<Map>().any(
          (a) => a['id'] == _agent && a['archived'] != true,
        );
    final sessions = state['chatSessions'];
    final messages = state['chatMessages'];
    if (!activeOwner || sessions is! List || messages is! Map) return;
    final owners = <String, String?>{};
    for (final entry in sessions.whereType<Map>()) {
      final session = entry['id'];
      final owner = entry['agentId'];
      if (session is String && session.isNotEmpty) {
        owners[session] = owners.containsKey(session) || owner is! String
            ? null
            : owner;
      }
    }
    for (final MapEntry(key: session, value: owner) in owners.entries) {
      final rows = messages[session];
      if (owner != _agent || rows is! List) continue;
      final byId = <String, Map?>{};
      void add(Map row) {
        final id = row['id'];
        if (id is String && id.isNotEmpty) {
          byId[id] = byId.containsKey(id) ? null : row;
        }
      }

      for (final row in rows.whereType<Map>()) {
        add(row);
        if (row.containsKey(OxLocalCompaction.key) &&
            row['activitySource'] == null) {
          final archive = OxLocalCompaction.read(
            row,
            session: session,
            agent: _agent,
          );
          archive?.messages.forEach(add);
        }
      }
      _ownedMessages[session] = byId;
      for (final MapEntry(key: id, value: row) in byId.entries) {
        if (row == null) continue;
        final body = row['text'];
        final attachments = row['attachments'];
        final hasAttachments = attachments is List && attachments.isNotEmpty;
        if (row['isUser'] != true ||
            row['activitySource'] != null ||
            body is! String ||
            (body.trim().isEmpty && !hasAttachments)) {
          continue;
        }
        if (row['dreamingCompletion'] case [final owner, final registration]
            when owner == _agent &&
                (registration == epoch ||
                    restoredEpochs.contains(registration))) {
          final key = OxDreamingInput.keyOf(session, id);
          final supplied = row['attachmentCaption'];
          final authored = oxHasAuthoredPrompt(
            body,
            hasAttachments: hasAttachments,
            suppliedCaption: supplied is bool ? supplied : null,
          );
          raw[key] = (session: session, turn: id, text: authored ? body : '');
        }
      }
    }
  }
  final String _agent;
  final _ownedMessages = <String, Map<String, Map?>>{};
  late final bool activeOwner;
  final raw = <String, OxDreamingTurn>{};

  /// 用已保存的会话、消息和分支地址定位定时整理登记的原始提问。
  Set<String> pausedInputKeys(
    Iterable<OxMemoryRecord> records,
    Iterable<OxDreamingSuggestion> confirmed,
  ) {
    final paused = records.where(
      (r) => r.agentId == _agent && r.recallPaused && !r.hasImportedSource,
    );
    final pausedL2 = {
      for (final r in paused)
        if (r.layer == OxMemoryLayer.l2) r.id: r,
    };
    final sources = <(String, String)>{
      for (final r in paused)
        if (r.sourceSession.isNotEmpty && r.sourceTurnId.isNotEmpty)
          (r.sourceSession, r.sourceTurnId),
      for (final r in paused)
        if (r.dreaming case final provenance?)
          for (final ref in provenance.sources) (ref.session, ref.turn),
      for (final item in confirmed)
        if (item.canUndo(pausedL2[item.recordId]))
          for (final ref in item.sources) (ref.session, ref.turn),
    };
    Map? message((String, String) address) =>
        _ownedMessages[address.$1]?[address.$2];
    (String, String) original((String, String) address) =>
        switch (message(address)?['activitySource']) {
          [String session, String id] => (session, id),
          _ => address,
        };

    String inputKey((String, String) address) {
      final key = OxDreamingInput.keyOf(address.$1, address.$2);
      if (raw.containsKey(key)) return key;
      final origin = original(address);
      final originalRow = message(origin);
      final row = originalRow ?? message(address);
      final turn = row?['turnId'];
      final (
        session,
        question,
      ) = row?['isUser'] == false && turn is String && turn.isNotEmpty
          ? original((originalRow == null ? address.$1 : origin.$1, turn))
          : origin;
      return OxDreamingInput.keyOf(session, question);
    }

    return {for (final address in sources) inputKey(address)};
  }

  Iterable<String> pendingKeys(
    OxBackgroundDreaming policy, {
    Set<String> paused = const {},
  }) => raw.keys
      .where((key) => !policy.processed.contains(key) && !paused.contains(key))
      .take(50);

  OxDreamingInput input(String key) {
    final row = raw[key]!;
    return OxDreamingInput(row.session, row.turn, oxDreamingDigest(row.text));
  }

  String? verified(OxDreamingInput ref) {
    final body = raw[ref.key]?.text;
    return body != null &&
            body.isNotEmpty &&
            oxDreamingDigest(body) == ref.digest
        ? body
        : null;
  }
}
