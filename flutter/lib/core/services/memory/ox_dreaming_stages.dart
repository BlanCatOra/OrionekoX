import 'ox_dreaming_background.dart';
import 'ox_memory_dreaming.dart';
import 'ox_memory_record.dart';

/// 每一阶段都从本批的来源地址重新核对原文；只有通过的草稿才能交给工作台。
class OxDreamingStages {
  OxDreamingStages(this.batch, this.chat, this.records, String deviceTier)
    : minimal = deviceTier == 'minimal' || batch.tier == 'minimal' {
    for (final ref in batch.inputs) {
      final body = chat.verified(ref);
      if (body != null) verified[ref.key] = body;
    }
  }
  final OxDreamingBatch batch;
  final OxDreamingChatSnapshot chat;
  final List<OxMemoryRecord> records;
  final bool minimal;
  final verified = <String, String>{};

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
    for (final row in records) {
      if (row.recallPaused ||
          (row.layer != OxMemoryLayer.l0 && row.layer != OxMemoryLayer.l1)) {
        continue;
      }
      final key = OxDreamingInput.keyOf(row.sourceSession, row.sourceTurnId);
      if (verified[key] case final original? when original != row.content) {
        conflicts.add(key);
      }
    }
    return conflicts;
  }

  Map<String, List<OxDreamingInput>> _groups(Set<String> excluded) {
    final groups = <String, List<OxDreamingInput>>{};
    for (final ref in batch.inputs) {
      if (verified.containsKey(ref.key) && !excluded.contains(ref.key)) {
        (groups[ref.digest] ??= []).add(ref);
      }
    }
    return groups;
  }

  OxDreamingBatch checkSources() {
    if (minimal) return batch.advance('来源纠错 · 设备采用精简计划，跳过。');
    final conflicts = _conflicts();
    return batch.advance(
      '来源纠错 · 对照 ${verified.length} 条原文，${conflicts.length} 处来源冲突已留待人工核对。',
      excluded: conflicts,
    );
  }

  OxDreamingBatch cluster() {
    final repeats = _groups(batch.excluded).entries
        .where((e) => e.value.length >= 3);
    return batch.advance(
      '重复聚类 · 得到 ${repeats.length} 组至少三处相同的原文。',
      groups: repeats.map((e) => e.key).toList(),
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
            for (final group in _groups(batch.excluded).values)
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
    final blocked = {...batch.excluded, ..._conflicts()};
    final groups = _groups(blocked);
    final existing = <String>{};
    final pausedDuplicates = <String>{};
    for (final record in records) {
      if (record.isLongTerm) {
        (record.recallPaused ? pausedDuplicates : existing).add(record.content);
      }
    }
    final drafts = [...policy.drafts];
    final known = {
      ...saved.confirmed.map((s) => s.digest),
      ...saved.pending.map((s) => s.digest),
      ...drafts.map((s) => s.digest),
    };
    for (final digest in batch.groups) {
      final refs = groups[digest];
      if (refs == null ||
          refs.length < 3 ||
          existing.contains(verified[refs.first.key]) ||
          pausedDuplicates.contains(verified[refs.first.key]) ||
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
        : '层级评估 · 已核对 ${existing.length} 条既有长期原文。缺少使用频次和反馈，未计算升降级分数。';
    return policy.next(
      finish: true,
      drafts: drafts,
      topics: topics,
      lastReports: [...batch.reports, report],
      conflicts: batch.inputs.where((r) => blocked.contains(r.key)).toList(),
      processed: {
        ...policy.processed.where(chat.raw.containsKey),
        ...batch.inputs.map((r) => r.key),
      },
    );
  }
}
