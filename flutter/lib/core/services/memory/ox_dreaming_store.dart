part of 'ox_memory_store.dart';

/// 整理进度、来源与已确认的记忆在同一 Markdown 快照中提交。
extension OxDreamingStore on OxMemoryStore {
  OxDreamingReview dreamingReview(String agent) {
    _ensureLoaded();
    _refreshMarkdown();
    return _dreaming[agent] ?? OxDreamingReview(owner: agent);
  }

  OxDreamingReview _checkReview(String agent, OxDreamingReview opened) {
    _beforeWrite();
    final saved = _dreaming[agent] ?? OxDreamingReview(owner: agent);
    if (opened.owner != agent ||
        saved.revision != opened.revision ||
        agent.isEmpty) {
      throw const OxMemoryStorageException('整理进度已改变，请重新查看。');
    }
    return saved;
  }

  void _saveReview(
    String agent,
    OxDreamingReview next, {
    List<OxMemoryRecord>? rows,
  }) {
    final all = rows == null ? _byAgent : {..._byAgent, agent: rows};
    _commit(
      all,
      reviews: {..._dreaming, agent: next},
      updateIndex: () {
        if (rows != null) _fts.replaceAgentRecords(agent, rows);
      },
    );
  }

  OxDreamingReview startDreaming(String agent, OxDreamingReview opened) {
    final saved = _checkReview(agent, opened);
    if (saved.phase != OxDreamingPhase.ready &&
        saved.phase != OxDreamingPhase.finished) {
      throw const OxMemoryStorageException('请先完成或取消当前整理。');
    }
    final next = saved.next(
      phase: OxDreamingPhase.scanning,
      pending: [],
      paused: false,
    );
    _saveReview(agent, next);
    return next;
  }

  Future<void> scanDreaming(
    String agent,
    OxDreamingReview opened, {
    OxDreamingChatSource? chatSource,
    Iterable<OxMemoryRecord> conversationRecords = const [],
    required bool Function() active,
  }) async {
    final saved = _checkReview(agent, opened);
    if (saved.phase != OxDreamingPhase.scanning || saved.paused || !active()) {
      return;
    }
    final suggestions = await oxFindDreamingSuggestions(
      recordsOf(agent),
      conversationRecords: conversationRecords.where((row) => row.agentId == agent),
      chatSource: chatSource,
      active: active,
    );
    if (suggestions == null || !active()) return;
    _checkReview(agent, saved);
    final evidence = OxDreamingEvidence(recordsOf(agent), chatSource);
    final pending = suggestions
        .where(
          (item) =>
              evidence.verifiedText(item, owner: agent) != null &&
              !item.dismissedBy(saved.dismissed) &&
              !saved.background.drafts.any(
                (entry) => entry.digest == item.digest,
              ) &&
              !saved.confirmed.any((entry) => entry.digest == item.digest),
        )
        .toList();
    _saveReview(
      agent,
      saved.next(
        pending: pending,
        phase: pending.isEmpty
            ? OxDreamingPhase.finished
            : OxDreamingPhase.reviewing,
      ),
    );
  }

  void pauseDreaming(
    String agent,
    OxDreamingReview opened, {
    required bool paused,
  }) {
    final saved = _checkReview(agent, opened);
    if (saved.phase != OxDreamingPhase.scanning &&
        saved.phase != OxDreamingPhase.reviewing) {
      return;
    }
    _saveReview(agent, saved.next(paused: paused));
  }

  void cancelDreaming(String agent, OxDreamingReview opened) {
    final saved = _checkReview(agent, opened);
    _saveReview(
      agent,
      saved.next(phase: OxDreamingPhase.ready, paused: false, pending: []),
    );
  }

  static bool _canUpdateNote(OxMemoryRecord record) =>
      record.isLongTerm &&
      !record.sourceDeleted &&
      record.content.trim().isNotEmpty;

  bool hasDreamingUpdateTargets(String agent) =>
      recordsOf(agent).any(_canUpdateNote);

  ({String original, String body, List<OxMemoryRecord> targets})
  previewDreamingUpdate(
    String agent,
    OxDreamingReview opened,
    String digest, {
    bool background = false,
    OxDreamingChatSource? chatSource,
  }) {
    final saved = _checkReview(agent, opened);
    final item = _reviewCandidate(saved, digest, background);
    final records = recordsOf(agent);
    final original = _verifiedDreamingText(
      saved,
      item,
      records,
      background,
      chatSource,
    );
    final targets = OxMemoryRecord.newestFirst(records.where(_canUpdateNote));
    if (targets.isEmpty) {
      throw const OxMemoryStorageException('当前 Agent 没有可更新的长期记忆。');
    }
    return (
      original: original,
      body: item.editedText ?? original,
      targets: targets,
    );
  }

  OxDreamingSuggestion _reviewCandidate(
    OxDreamingReview saved,
    String digest,
    bool background,
  ) {
    final candidates = background ? saved.background.drafts : saved.pending;
    final item = candidates.where((i) => i.digest == digest).singleOrNull;
    if ((!background &&
            (saved.phase != OxDreamingPhase.reviewing || saved.paused)) ||
        item == null) {
      throw const OxMemoryStorageException('这条建议已处理或整理已暂停。');
    }
    return item;
  }

  String _verifiedDreamingText(
    OxDreamingReview review,
    OxDreamingSuggestion item,
    List<OxMemoryRecord> records,
    bool background,
    OxDreamingChatSource? chatSource,
  ) {
    final original = OxDreamingEvidence(
      records,
      chatSource,
    ).verifiedText(item, owner: review.owner);
    if (original == null ||
        background && _usesPausedBackgroundInput(review, records, item)) {
      throw const OxMemoryStorageException('来源已更改、删除或暂停召回。请重新查找。');
    }
    return original;
  }

  OxMemorySaveResult? decideDreaming(
    String agent,
    OxDreamingReview opened,
    String digest, {
    required bool accept,
    bool background = false,
    OxDreamingChatSource? chatSource,
    OxMemoryRecord? replacing,
  }) {
    final saved = _checkReview(agent, opened);
    final item = _reviewCandidate(saved, digest, background);
    final candidates = background ? saved.background.drafts : saved.pending;
    final pending = candidates
        .where((entry) => entry.digest != digest)
        .toList();
    final confirmed = [...saved.confirmed];
    List<OxMemoryRecord>? next;
    OxMemorySaveResult? result;
    if (accept) {
      final records = recordsOf(agent);
      final index = replacing == null
          ? -1
          : records.indexed
                    .where(
                      (entry) =>
                          entry.$2.id == replacing.id &&
                          entry.$2.layer == replacing.layer,
                    )
                    .singleOrNull
                    ?.$1 ??
                -1;
      if (replacing != null) {
        OxMemoryStore._verifyOpenedRecord(
          index < 0 ? null : records[index],
          replacing,
        );
        if (!_canUpdateNote(replacing)) {
          throw const OxMemoryStorageException('请选择当前 Agent 的可用长期记忆。');
        }
      }
      final original = _verifiedDreamingText(
        saved,
        item,
        records,
        background,
        chatSource,
      );
      final content = item.editedText ?? original;
      if (oxDreamingSavedBodies(records).contains(content) ||
          replacing == null && records.any((row) => row.id == item.recordId)) {
        throw const OxMemoryStorageException('当前记忆或历史版本中已有这段正文。');
      }
      final at = DateTime.now().toUtc().toIso8601String();
      final source = item.sources.first;
      final provenance = OxDreamingProvenance(item.digest, item.sources);
      next = [...records];
      final List<OxMemoryRecord> moved;
      final OxMemoryRecord changed;
      if (replacing == null) {
        changed = OxMemoryRecord(
          id: item.recordId,
          agentId: agent,
          layer: OxMemoryLayer.l2,
          content: content,
          sourceSession: source.session,
          sourceTurnId: source.turn,
          updatedAt: at,
          dreaming: provenance,
        );
        next.add(changed);
        moved = const [];
      } else {
        var previous = records[index];
        // 早期整理只将完整来源保存在审核结果中。
        if (previous.dreaming == null) {
          final origin = saved.confirmed
              .where((entry) => entry.canUndo(previous))
              .singleOrNull;
          if (origin != null) {
            previous = previous.copyWith(
              dreaming: OxDreamingProvenance(origin.digest, origin.sources),
            );
          }
        }
        next[index] = OxMemoryStore._recordAfterEdit(
          previous,
          previous.copyWith(
            content: content,
            sourceSession: source.session,
            sourceTurnId: source.turn,
            updatedAt: at,
            dreaming: provenance,
          ),
        );
        moved = previous.layer == OxMemoryLayer.l3
            ? OxMemoryStore._fitCoreBudget(next, index)
            : const [];
        changed = next[index];
      }
      result = (saved: changed, movedToLongTerm: moved);
      confirmed.add(
        OxDreamingSuggestion(
          digest,
          item.sources,
          confirmedAt: at,
          editedText: item.editedText,
          update: replacing == null
              ? null
              : (
                  id: changed.id,
                  layer: changed.layer,
                  version: changed.version,
                ),
        ),
      );
    }
    _saveReview(
      agent,
      saved.next(
        background: background ? saved.background.next(drafts: pending) : null,
        pending: background ? null : pending,
        confirmed: confirmed,
        dismissed: accept ? null : {...saved.dismissed, item.evidenceKey, item.originKey},
        phase: background
            ? saved.phase
            : pending.isEmpty
            ? OxDreamingPhase.finished
            : OxDreamingPhase.reviewing,
      ),
      rows: next,
    );
    return result;
  }

  void undoDreaming(String agent, OxDreamingReview opened, String digest) {
    final saved = _checkReview(agent, opened);
    final item = saved.confirmed.where((v) => v.digest == digest).singleOrNull;
    final rows = recordsOf(agent);
    final record = rows
        .where((r) => r.id == item?.recordId && r.layer == OxMemoryLayer.l2)
        .singleOrNull;
    if (item == null || !item.canUndo(record)) {
      throw const OxMemoryStorageException('这条记忆已修改、移动或删除，无法撤销原整理。');
    }
    _saveReview(
      agent,
      saved.next(confirmed: saved.confirmed.where((s) => s != item).toList()),
      rows: rows.where((r) => r != record).toList(),
    );
  }
}
