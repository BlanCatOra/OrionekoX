import 'dart:convert';

import '../memory/ox_memory_dreaming.dart';
import '../memory/ox_dreaming_background.dart';
import '../memory/ox_memory_record.dart';

typedef _VersionKey = (String, String, String, int, String, String);

/// 在备份副本中同步原消息地址、版本及引用该版本的回执。
class OxBackupMemorySources {
  OxBackupMemorySources(this._session);

  final String Function(String owner, String session) _session;
  final _ids = <(String, String), String>{};
  final _versions = <_VersionKey, ({String id, String source})?>{};

  static bool hasMemory(Object? value) =>
      value is Map &&
      ((value['agents'] is Map &&
              (value['agents'] as Map).values.whereType<List>().any(
                (rows) => rows.isNotEmpty,
              )) ||
          (value['dreaming'] is Map && (value['dreaming'] as Map).isNotEmpty));

  Map<String, dynamic> relocate(Map snapshot, Object? local) {
    final localReviews = local is Map ? local['dreaming'] : null;
    final agents = snapshot['agents'];
    final copied = <String, List<OxMemoryRecord>>{};
    if (agents is Map) {
      for (final entry in agents.entries) {
        final owner = entry.key;
        final rows = entry.value;
        if (owner is! String || rows is! List) {
          throw const FormatException('备份中的记忆归属格式有误。');
        }
        final records = rows.map((row) {
          if (row is! Map<String, dynamic>) {
            throw const FormatException('备份中的记忆格式有误。');
          }
          return OxMemoryRecord.fromJson(row).copyWith(agentId: owner);
        }).toList();
        _planRecordIds(owner, records);
        copied[owner] = records.map(_record).toList();
      }
    }
    final reviews = snapshot['dreaming'];
    return {
      ...Map<String, dynamic>.from(snapshot),
      if (agents is Map)
        'agents': copied.map(
          (owner, rows) =>
              MapEntry(owner, rows.map((row) => row.toJson()).toList()),
        ),
      if (reviews is Map)
        'dreaming': <String, dynamic>{
          for (final entry in reviews.entries)
            entry.key as String: _review(
              OxDreamingReview.decode(entry.key as String, entry.value),
              localReviews is Map ? localReviews[entry.key] : null,
            ),
        },
    };
  }

  void _planRecordIds(String owner, List<OxMemoryRecord> records) {
    final relocations = <String, Set<String>>{};
    for (final record in records) {
      for (final version in [record.currentVersion, ...record.history]) {
        for (final session in [
          version.sourceSession,
          ...?version.dreaming?.sources.map((source) => source.session),
        ]) {
          final copied = _session(owner, session);
          if (copied != session) (relocations[record.id] ??= {}).add(copied);
        }
      }
    }
    for (final entry in relocations.entries) {
      final hash = OxMemoryRecord.digestSourceMessage(
        jsonEncode([owner, entry.key, entry.value.toList()..sort()]),
      );
      _ids[(owner, entry.key)] = 'mem_backup_$hash';
    }
  }

  String _id(String owner, String id) => _ids[(owner, id)] ?? id;

  List<OxDreamingSource> _sources(
    String owner,
    List<OxDreamingSource> sources,
  ) => [
    for (final ref in sources)
      OxDreamingSource(
        _id(owner, ref.id),
        ref.layer,
        _session(owner, ref.session),
        ref.turn,
      ),
  ];

  OxMemoryVersion _version(String owner, OxMemoryVersion version) => (
    number: version.number,
    content: version.content,
    sourceSession: _session(owner, version.sourceSession),
    sourceTurnId: version.sourceTurnId,
    sourceMessageDigest: version.sourceMessageDigest,
    updatedAt: version.updatedAt,
    dreaming: switch (version.dreaming) {
      final source? => OxDreamingProvenance(
        source.digest,
        _sources(owner, source.sources),
      ),
      null => null,
    },
  );

  OxMemoryRecord _record(OxMemoryRecord record) {
    final owner = record.agentId;
    final id = _id(owner, record.id);
    final current = _version(owner, record.currentVersion);
    final history = record.history.map((row) => _version(owner, row)).toList();
    final relocatedSources = <(int, String), String>{};
    final aliases = <OxMemoryLineageAlias>{};
    final versions = [record.currentVersion, ...record.history];
    for (final (index, old) in versions.indexed) {
      final next = index == 0 ? current : history[index - 1];
      final previousSource = old.sourceFingerprint;
      final newSource = next.sourceFingerprint;
      relocatedSources[(old.number, previousSource)] = newSource;
      if (id != record.id || previousSource != newSource) {
        aliases.addAll(record.aliasesForRevision(old, next));
      } else if (record.lineageAliases.isNotEmpty) {
        final version = record.versionFingerprint(old);
        aliases.addAll(
          record.lineageAliases.where(
            (alias) => alias.versionFingerprint == version,
          ),
        );
      }
      for (final layer in OxMemoryLayer.values.where(
        (layer) => record.heldVersion(layer, old),
      )) {
        final key = (
          owner,
          record.id,
          layer.key,
          old.number,
          OxMemoryRecord.digestSourceMessage(old.content),
          previousSource,
        );
        final value = (id: id, source: newSource);
        _versions[key] = !_versions.containsKey(key) || _versions[key] == value
            ? value
            : null;
      }
    }
    return record.copyWith(
      id: id,
      sourceSession: current.sourceSession,
      sourceMessageDigest: current.sourceMessageDigest,
      dreaming: current.dreaming,
      history: history,
      lineageAliases: aliases.toList(),
      layerChanges: [
        for (final move in record.layerChanges)
          (
            from: move.from,
            previousVersion: move.previousVersion,
            nextVersion: move.nextVersion,
            sourceDigest:
                relocatedSources[(move.previousVersion, move.sourceDigest)] ??
                move.sourceDigest,
          ),
      ],
    );
  }

  /// 版本校验值仅在归属、层级、版号、正文和原来源均匹配时更新。
  Object? receipt(Object? raw, {String ownerKey = 'owner'}) {
    if (raw case {'records': List records} when raw[ownerKey] is String) {
      final owner = raw[ownerKey] as String;
      return {
        ...raw,
        'records': [for (final row in records) _receiptRef(owner, row)],
      };
    }
    return raw;
  }

  Object? _receiptRef(String owner, Object? raw) {
    if (raw is! Map || raw['id'] is! String) return raw;
    final id = raw['id'] as String;
    if (raw case {
      'layer': String layer,
      'version': int version,
      'sha256': String body,
      'sourceSha256': String source,
    }) {
      if (_versions[(owner, id, layer, version, body, source)]
          case final next?) {
        return {...raw, 'id': next.id, 'sourceSha256': next.source};
      }
    }
    return {...raw, 'id': _id(owner, id)};
  }

  void registerSummary(String owner, String session, String turn, String body) {
    final address = _session(owner, session);
    if (address == session || body.trim().isEmpty) return;
    String id(String session) =>
        'chat:${Uri.encodeComponent(session)}:${Uri.encodeComponent(turn)}';
    final saved = OxMemoryRecord(
      agentId: owner,
      id: id(session),
      layer: OxMemoryLayer.l1,
      content: body,
      sourceSession: session,
      sourceTurnId: turn,
    );
    final key = (
      owner,
      saved.id,
      saved.layer.key,
      saved.version,
      OxMemoryRecord.digestSourceMessage(body),
      saved.currentVersion.sourceFingerprint,
    );
    final next = saved.copyWith(id: id(address), sourceSession: address);
    _versions.putIfAbsent(
      key,
      () => (id: next.id, source: next.currentVersion.sourceFingerprint),
    );
  }

  OxDreamingSuggestion _suggestion(String owner, OxDreamingSuggestion saved) {
    final update = saved.update;
    final id = _id(owner, saved.recordId);
    return OxDreamingSuggestion(
      saved.digest,
      _sources(owner, saved.sources),
      confirmedAt: saved.confirmedAt,
      editedText: saved.editedText,
      savedId: update == null && id != 'dreaming-${saved.digest}' ? id : null,
      update: update == null
          ? null
          : (id: id, layer: update.layer, version: update.version),
    );
  }

  Map<String, Object?> _review(OxDreamingReview review, Object? local) {
    final owner = review.owner;
    final background = review.background;
    final pending = review.pending
        .map((item) => _suggestion(owner, item))
        .toList();
    final confirmed = review.confirmed
        .map((item) => _suggestion(owner, item))
        .toList();
    final drafts = background.drafts
        .map((item) => _suggestion(owner, item))
        .toList();
    if (local != null) {
      final localReview = OxDreamingReview.decode(owner, local);
      final saved = {
        for (final item in localReview.confirmed) item.digest: item.recordId,
      };
      if (confirmed.any(
        (item) =>
            saved.containsKey(item.digest) &&
            saved[item.digest] != item.recordId,
      )) {
        throw const FormatException('两份整理记录已分别保存同一原文，请核对记忆后再合并备份。');
      }
    }
    final ignored = <String, String>{};
    final originals = [
      ...review.pending,
      ...review.confirmed,
      ...background.drafts,
    ];
    final relocated = [...pending, ...confirmed, ...drafts];
    for (final (index, item) in originals.indexed) {
      ignored[item.evidenceKey] = relocated[index].evidenceKey;
      ignored[item.originKey] = relocated[index].originKey;
    }
    return OxDreamingReview(
      owner: owner,
      revision: review.revision,
      phase: review.phase,
      paused: review.paused,
      pending: pending,
      confirmed: confirmed,
      dismissed: {for (final key in review.dismissed) ignored[key] ?? key},
      background: _background(owner, background, drafts),
    ).toJson();
  }

  OxBackgroundDreaming _background(
    String owner,
    OxBackgroundDreaming state,
    List<OxDreamingSuggestion> drafts,
  ) {
    if (state.epoch.isEmpty) return state;
    OxDreamingInput input(OxDreamingInput ref) =>
        OxDreamingInput(_session(owner, ref.session), ref.turn, ref.digest);
    OxDreamingTopic topic(OxDreamingTopic item) =>
        OxDreamingTopic(item.title, item.sources.map(input).toList());
    String moveKey(String key) {
      try {
        if (jsonDecode(key) case [String session, String turn]) {
          return OxDreamingInput.keyOf(_session(owner, session), turn);
        }
      } on FormatException {
        return key;
      }
      return key;
    }

    final batch = state.batch;
    return OxBackgroundDreaming(
      enabled: state.enabled,
      epoch: state.epoch,
      restoredEpochs: state.restoredEpochs,
      processed: state.processed.map(moveKey).toSet(),
      processedEvidence: {
        for (final ref in state.processedEvidence.values.map(input))
          ref.key: ref,
      },
      batch: batch == null
          ? null
          : OxDreamingBatch(
              tier: batch.tier,
              inputs: batch.inputs.map(input).toList(),
              reports: batch.reports,
              excluded: batch.excluded.map(moveKey).toSet(),
              groups: batch.groups,
              topics: batch.topics.map(topic).toList(),
            ),
      lastReports: state.lastReports,
      conflicts: state.conflicts.map(input).toList(),
      topics: state.topics.map(topic).toList(),
      drafts: drafts,
    );
  }
}
