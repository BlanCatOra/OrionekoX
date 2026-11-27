part of 'ox_memory_store.dart';

/// 进度、来源和确认的 L2 记忆在同一 Markdown 快照中提交。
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
    required bool Function() active,
  }) async {
    final saved = _checkReview(agent, opened);
    if (saved.phase != OxDreamingPhase.scanning || saved.paused || !active()) {
      return;
    }
    final suggestions = await oxFindDreamingSuggestions(
      recordsOf(agent),
      chatSource: chatSource,
      active: active,
    );
    if (suggestions == null || !active()) return;
    _checkReview(agent, saved);
    final pending = suggestions
        .where(
          (item) =>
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

  void decideDreaming(
    String agent,
    OxDreamingReview opened,
    String digest, {
    required bool accept,
    bool background = false,
    OxDreamingChatSource? chatSource,
  }) {
    final saved = _checkReview(agent, opened);
    final candidates = background ? saved.background.drafts : saved.pending;
    final item = candidates.where((i) => i.digest == digest).singleOrNull;
    if ((!background &&
            (saved.phase != OxDreamingPhase.reviewing || saved.paused)) ||
        item == null) {
      throw const OxMemoryStorageException('这条建议已处理或整理已暂停。');
    }
    final pending = candidates
        .where((entry) => entry.digest != digest)
        .toList();
    final confirmed = [...saved.confirmed];
    List<OxMemoryRecord>? next;
    if (accept) {
      final records = recordsOf(agent);
      final original = OxDreamingEvidence(
        records,
        chatSource,
      ).verifiedText(item, owner: agent);
      if (original == null) {
        throw const OxMemoryStorageException('来源已更改或删除。请重新查找。');
      }
      final content = item.editedText ?? original;
      if (records.any(
        (r) => r.id == item.recordId || (r.isLongTerm && r.content == content),
      )) {
        throw const OxMemoryStorageException('库中已有这条长期记忆，请重新查看。');
      }
      final at = DateTime.now().toUtc().toIso8601String();
      final source = item.sources.first;
      next = [
        ...records,
        OxMemoryRecord(
          id: item.recordId,
          agentId: agent,
          layer: OxMemoryLayer.l2,
          content: content,
          sourceSession: source.session,
          sourceTurnId: source.turn,
          updatedAt: at,
        ),
      ];
      confirmed.add(
        OxDreamingSuggestion(
          digest,
          item.sources,
          confirmedAt: at,
          editedText: item.editedText,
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
  }

  void undoDreaming(String agent, OxDreamingReview opened, String digest) {
    final saved = _checkReview(agent, opened);
    final item = saved.confirmed.where((v) => v.digest == digest).singleOrNull;
    final rows = recordsOf(agent);
    final record = rows.where((r) => r.id == item?.recordId).singleOrNull;
    if (item == null ||
        record == null ||
        record.layer != OxMemoryLayer.l2 ||
        record.updatedAt != item.confirmedAt ||
        record.history.isNotEmpty ||
        record.sourceSession != item.sources.first.session ||
        record.sourceTurnId != item.sources.first.turn ||
        (item.editedText == null
            ? oxDreamingDigest(record.content) != digest
            : record.content != item.editedText)) {
      throw const OxMemoryStorageException('这条记忆已修改、移动或删除，无法撤销原整理。');
    }
    _saveReview(
      agent,
      saved.next(confirmed: saved.confirmed.where((s) => s != item).toList()),
      rows: rows.where((r) => r != record).toList(),
    );
  }
}
