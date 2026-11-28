import 'ox_dreaming_background.dart';
import 'ox_memory_dreaming.dart';
import 'ox_memory_record.dart';

/// 每一阶段从原始地址核对正文，重复聚类可使用以前批次的来源。
class OxDreamingStages {
  OxDreamingStages(
    this.batch,
    this.chat,
    this.records,
    String deviceTier, {
    required this.paused,
    required this.processedEvidence,
  }) : minimal = deviceTier == 'minimal' || batch.tier == 'minimal' {
    for (final ref in batch.inputs) {
      final body = chat.verified(ref);
      if (body != null) verified[ref.key] = body;
    }
  }
  final OxDreamingBatch batch;
  final OxDreamingChatSnapshot chat;
  final List<OxMemoryRecord> records;
  final Set<String> paused;
  final Map<String, OxDreamingInput> processedEvidence;
  final bool minimal;
  final verified = <String, String>{};
  late final _sourceConflicts = _conflicts();

  static OxDreamingBatch? select(
    OxDreamingChatSnapshot chat,
    OxBackgroundDreaming policy,
    String tier, {
    required Set<String> paused,
  }) {
    final keys = chat.pendingKeys(policy, paused: paused).toList();
    if (keys.length < 50) return null;
    return OxDreamingBatch(
      tier: tier,
      inputs: keys.map(chat.input).toList(),
      reports: ['候选选择 · 50 个新完成的独立对话轮次。'],
    );
  }

  Set<String> _conflicts() {
    final conflicts = <String>{};
    final seenL0 = <String>{};
    for (final row in records) {
      if (row.layer != OxMemoryLayer.l0 && row.layer != OxMemoryLayer.l1) {
        continue;
      }
      final key = OxDreamingInput.keyOf(row.sourceSession, row.sourceTurnId);
      final original = chat.raw[key]?.text;
      if (original == null || original.isEmpty) continue;
      final duplicate = row.layer == OxMemoryLayer.l0 && !seenL0.add(key);
      if (duplicate || !row.canRecall || original != row.content) {
        conflicts.add(key);
      }
    }
    return conflicts;
  }

  Map<String, List<OxDreamingInput>> _batchGroups(Set<String> excluded) {
    final groups = <String, List<OxDreamingInput>>{};
    for (final ref in batch.inputs) {
      if (verified.containsKey(ref.key) && !excluded.contains(ref.key)) {
        (groups[ref.digest] ??= []).add(ref);
      }
    }
    return groups;
  }

  Map<String, List<OxDreamingInput>> _repeatGroups(Set<String> blocked) {
    final current = _batchGroups(blocked);
    if (current.isEmpty || processedEvidence.isEmpty) return current;
    final historical = <String, List<OxDreamingInput>>{};
    for (final MapEntry(key: key, value: ref) in processedEvidence.entries) {
      final group = current[ref.digest];
      if (group == null ||
          blocked.contains(key) ||
          paused.contains(key) ||
          verified.containsKey(key)) {
        continue;
      }
      if (chat.verified(ref) == verified[group.first.key]) {
        (historical[ref.digest] ??= []).add(ref);
      }
    }
    return {
      for (final entry in current.entries)
        entry.key: [...?historical[entry.key], ...entry.value],
    };
  }

  OxDreamingBatch checkSources() {
    if (minimal) return batch.advance('来源纠错 · 设备采用精简计划，跳过。');
    final conflicts = verified.keys.where(_sourceConflicts.contains).toSet();
    return batch.advance(
      '来源纠错 · 对照 ${verified.length} 条原文，${conflicts.length} 处来源冲突已留待人工核对。',
      excluded: conflicts,
    );
  }

  OxDreamingBatch cluster() {
    final groups = _repeatGroups({...batch.excluded, ..._sourceConflicts});
    final count = groups.values
        .where((refs) => refs.length >= OxDreamingProvenance.minimumSourceTurns)
        .length;
    return batch.advance(
      '重复聚类 · 得到 $count 组至少三处相同的原文。',
      groups: groups.keys.toList(),
    );
  }

  OxDreamingBatch distill() {
    if (minimal) return batch.advance('主题提炼 · 设备采用精简计划，跳过。');
    final themes = <String, List<OxDreamingInput>>{};
    for (final ref in batch.inputs) {
      final body = verified[ref.key];
      if (body == null || batch.excluded.contains(ref.key)) continue;
      final prefix = body
          .replaceAll(RegExp(r'[\s\p{P}]+', unicode: true), '')
          .runes
          .take(6)
          .toList();
      if (prefix.length == 6) {
        (themes[String.fromCharCodes(prefix)] ??= []).add(ref);
      }
    }
    final topics = [
      for (final e in themes.entries)
        if (e.value.length >= 3) OxDreamingTopic(e.key, e.value),
    ];
    return batch.advance(
      '主题提炼 · 按原文相同开头整理出 ${topics.length} 个主题。',
      topics: topics,
    );
  }

  OxDreamingBatch index() {
    final topics = minimal
        ? [
            for (final group in _batchGroups(batch.excluded).values)
              if (group.length >= 3)
                OxDreamingTopic(
                  String.fromCharCodes(
                    verified[group.first.key]!.runes.take(32),
                  ),
                  group,
                ),
          ]
        : batch.topics;
    return batch.advance(
      '索引草稿 · 生成 ${topics.length} 个可回查原对话的条目。',
      topics: topics,
    );
  }

  OxBackgroundDreaming reviewLayers(OxDreamingReview saved) {
    final policy = saved.background;
    final blocked = {...batch.excluded, ..._sourceConflicts};
    final groups = _repeatGroups(blocked);
    final savedBodies = oxDreamingSavedBodies(records);
    final currentBodies = records
        .where((record) => record.isLongTerm && !record.recallPaused)
        .map((record) => record.content)
        .toSet();
    final drafts = [...policy.drafts];
    final known = {
      ...saved.confirmed.map((s) => s.digest),
      ...saved.pending.map((s) => s.digest),
      ...drafts.map((s) => s.digest),
    };
    for (final digest in batch.groups) {
      final refs = groups[digest];
      if (refs == null ||
          refs.length < OxDreamingProvenance.minimumSourceTurns ||
          savedBodies.contains(chat.raw[refs.first.key]!.text) ||
          known.contains(digest)) {
        continue;
      }
      final item = OxDreamingSuggestion(
        digest,
        refs.map((r) => r.source).toList(),
      );
      if (!item.dismissedBy(saved.dismissed)) drafts.add(item);
    }
    final topics = <OxDreamingTopic>[];
    for (final topic in batch.topics) {
      final refs = topic.sources
          .where((r) => verified.containsKey(r.key) && !blocked.contains(r.key))
          .toList();
      if (refs.length >= 3) topics.add(OxDreamingTopic(topic.title, refs));
    }
    final report = minimal
        ? '层级评估 · 设备采用精简计划，跳过。'
        : '层级评估 · 已核对 ${currentBodies.length} 条既有长期原文。缺少使用频次和反馈，未计算升降级分数。';
    final processed = {
      ...policy.processed.where(chat.raw.containsKey),
      ...batch.inputs.map((r) => r.key),
    };
    return policy.next(
      finish: true,
      drafts: drafts,
      topics: topics,
      lastReports: [...batch.reports, report],
      conflicts: batch.inputs.where((r) => blocked.contains(r.key)).toList(),
      processed: processed,
      processedEvidence: {
        for (final entry in processedEvidence.entries)
          if (processed.contains(entry.key)) entry.key: entry.value,
        for (final ref in batch.inputs)
          if (verified.containsKey(ref.key)) ref.key: ref,
      },
    );
  }
}
