part of 'ox_memory_store.dart';

/// 一组复核过的当前原文，与打开时的记忆版本和归属绑定。
final class OxDreamingSourceRevision {
  const OxDreamingSourceRevision._(
    this._opened,
    this.original,
    this.provenance,
  );

  final OxMemoryRecord _opened;
  final String original;
  final OxDreamingProvenance provenance;

  String get body => provenance.digest == _opened.dreaming?.digest
      ? _opened.content
      : original;
}

/// 确认时的版本、更新前的版本以及当前保存的记忆。
final class OxDreamingUpdateReview {
  const OxDreamingUpdateReview._(
    this._receipt,
    this.record,
    this.applied,
    this.previous,
  );

  final OxDreamingSuggestion _receipt;
  final OxMemoryRecord record;
  final OxMemoryVersion applied;
  final OxMemoryVersion? previous;

  static OxDreamingUpdateReview? find(
    String owner,
    OxDreamingSuggestion receipt,
    Iterable<OxMemoryRecord> rows,
  ) {
    if (owner.isEmpty || receipt.update == null) return null;
    OxDreamingUpdateReview? found;
    for (final row in rows) {
      if (row.agentId != owner) continue;
      final applied = receipt.appliedVersionOf(row);
      if (applied == null) continue;
      if (found != null) return null;
      found = OxDreamingUpdateReview._(
        receipt,
        row,
        applied,
        row.history
            .where((version) => version.number == applied.number - 1)
            .singleOrNull,
      );
    }
    return found;
  }

  String? revertBlocker(OxDreamingEvidence evidence) {
    final primary = _receipt.sources.first;
    final edited = _receipt.editedText;
    if (record.version != applied.number ||
        record.layer != _receipt.update!.layer ||
        record.sourceDeleted ||
        applied.updatedAt.isEmpty ||
        applied.updatedAt != _receipt.confirmedAt ||
        applied.sourceSession != primary.session ||
        applied.sourceTurnId != primary.turn ||
        (edited == null
            ? oxDreamingDigest(applied.content) != _receipt.digest
            : applied.content != edited)) {
      return '保存后记忆已更改，可查看版本和来源。';
    }
    final before = previous;
    if (before == null) return '上一版当前不可用。';
    if (!evidence.verifiesVersion(before, owner: record.agentId)) {
      return before.dreaming != null
          ? '上一版的整理来源当前不可用。请核对来源。'
          : '上一版的来源消息当前无法核对。';
    }
    return null;
  }
}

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

  /// 补齐原有出处，或按指定原文核对同一 Agent 中正文一致的独立轮次。
  List<OxDreamingSourceRevision> previewDreamingSourceRevisions(
    OxMemoryRecord opened, {
    OxDreamingChatSource? chatSource,
    Iterable<OxMemoryRecord> conversationRecords = const [],
    String? replacementText,
  }) {
    final owner = opened.agentId;
    final rows = readCurrentRecords(owner);
    final evidence = _revisionEvidence(opened, rows, chatSource);
    final previous = opened.dreaming!;
    final groups = <String, Map<(String, String), OxDreamingSource>>{};

    void add(OxDreamingTurn turn, OxDreamingSource ref) {
      if (turn.text.trim().isEmpty ||
          (replacementText != null && turn.text != replacementText)) {
        return;
      }
      groups.putIfAbsent(turn.text, () => {}).putIfAbsent((
        turn.session,
        turn.turn,
      ), () => ref);
    }

    for (final ref in previous.sources) {
      if (evidence.sourceFor(
        ref,
        owner: owner,
        reviewedDigest: previous.digest,
      ) case final turn?) {
        add(turn, ref);
      }
    }
    var findPreviousText =
        replacementText == null &&
        !groups.keys.any((text) => oxDreamingDigest(text) == previous.digest);
    for (final (index, row) in rows.followedBy(conversationRecords).indexed) {
      if (row.agentId != owner || row.isLongTerm || !row.canRecall) continue;
      final matchesGroup =
          row.content == replacementText || groups.containsKey(row.content);
      if (!matchesGroup &&
          (!findPreviousText ||
              oxDreamingDigest(row.content) != previous.digest)) {
        continue;
      }
      final projected = index >= rows.length;
      final turn = evidence.sourceOf(row, fromChat: projected);
      if (turn == null) continue;
      add(
        turn,
        OxDreamingSource(
          projected ? '' : row.id,
          row.layer,
          turn.session,
          turn.turn,
        ),
      );
      if (!matchesGroup) findPreviousText = false;
    }

    final revisions = <OxDreamingSourceRevision>[];
    for (final entry in groups.entries) {
      if (entry.value.length < OxDreamingProvenance.minimumSourceTurns) {
        continue;
      }
      final provenance = OxDreamingProvenance(
        oxDreamingDigest(entry.key),
        entry.value.values,
      );
      final text = evidence.verifiedProvenance(
        provenance,
        owner: owner,
        reviewed: previous,
      );
      if (text != null) {
        revisions.add(OxDreamingSourceRevision._(opened, text, provenance));
      }
    }
    return List.unmodifiable(revisions);
  }

  OxDreamingEvidence _revisionEvidence(
    OxMemoryRecord opened,
    List<OxMemoryRecord> rows,
    OxDreamingChatSource? chatSource,
  ) {
    final saved = rows
        .where((row) => row.id == opened.id && row.layer == opened.layer)
        .singleOrNull;
    OxMemoryStore._verifyOpenedRecord(saved, opened);
    if (opened.agentId.isEmpty ||
        !_canUpdateNote(opened) ||
        opened.dreaming == null) {
      throw const OxMemoryStorageException('此记忆当前无法修订整理来源。');
    }
    final evidence = OxDreamingEvidence(rows, chatSource);
    if (evidence.verifiesRecord(opened)) {
      throw const OxMemoryStorageException('已审核的来源当前可用。');
    }
    return evidence;
  }

  OxMemorySaveResult saveDreamingSourceRevision(
    OxDreamingSourceRevision revision, {
    required String content,
    OxDreamingChatSource? chatSource,
  }) {
    if (content.trim().isEmpty) {
      throw const OxMemoryStorageException('请填写记忆内容。');
    }
    _beforeWrite();
    final opened = revision._opened;
    final owner = opened.agentId;
    final rows = recordsOf(owner).toList();
    final evidence = _revisionEvidence(opened, rows, chatSource);
    if (opened.layer == OxMemoryLayer.l3 &&
        OxCoreMemory.estimateTokens(content.trim()) > OxCoreMemory.maxTokens) {
      throw const OxMemoryStorageException('正文超过 L3 常驻预算。请缩短正文或在编辑记忆时调整层级。');
    }
    final provenance = revision.provenance;
    final original = evidence.verifiedProvenance(
      provenance,
      owner: owner,
      reviewed: opened.dreaming,
    );
    if (original != revision.original) {
      throw const OxMemoryStorageException('选中的来源已变化。请重新核对。');
    }
    final index = rows.indexWhere(
      (row) => row.id == opened.id && row.layer == opened.layer,
    );
    final primary = provenance.sources.first;
    rows[index] = opened.copyWith(
      content: content,
      sourceSession: primary.session,
      sourceTurnId: primary.turn,
      sourceMessageDigest: '',
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      history: [...opened.history, opened.currentVersion],
      dreaming: provenance,
    );
    final moved = opened.layer == OxMemoryLayer.l3
        ? OxMemoryStore._fitCoreBudget(rows, index, previous: opened)
        : const <OxMemoryRecord>[];
    _setAgentRecords(
      owner,
      rows,
      opened: opened,
      updateIndex: () => _fts.replaceAgentRecords(owner, rows),
    );
    return (saved: rows[index], movedToLongTerm: moved);
  }

  ({String original, String body, List<OxMemoryRecord> targets})
  previewDreamingUpdate(
    String agent,
    OxDreamingReview opened,
    String digest, {
    bool background = false,
    OxDreamingChatSource? chatSource,
  }) {
    final (review: saved, :item) = _checkReviewCandidate(
      agent,
      opened,
      digest,
      background: background,
    );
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

  ({OxDreamingReview review, OxDreamingSuggestion item}) _checkReviewCandidate(
    String agent,
    OxDreamingReview opened,
    String digest, {
    required bool background,
  }) {
    if (background) return _checkBackgroundDraft(agent, opened, digest);
    final saved = _checkReview(agent, opened);
    final item = saved.pending.where((i) => i.digest == digest).singleOrNull;
    if (saved.phase != OxDreamingPhase.reviewing ||
        saved.paused ||
        item == null) {
      throw const OxMemoryStorageException('这条建议已处理或整理已暂停。');
    }
    return (review: saved, item: item);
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
    final (review: saved, :item) = _checkReviewCandidate(
      agent,
      opened,
      digest,
      background: background,
    );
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
            sourceMessageDigest: '',
            updatedAt: at,
            dreaming: provenance,
          ),
        );
        moved = previous.layer == OxMemoryLayer.l3
            ? OxMemoryStore._fitCoreBudget(next, index, previous: records[index])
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

  OxDreamingUpdateReview? reviewDreamingUpdate(
    String owner,
    OxDreamingSuggestion receipt,
  ) {
    dreamingReview(owner);
    return _confirmedDreamingUpdate(owner, receipt);
  }

  OxDreamingUpdateReview? _confirmedDreamingUpdate(
    String owner,
    OxDreamingSuggestion receipt,
  ) {
    final saved = _dreaming[owner]?.confirmed
        .where(
          (item) =>
              item.digest == receipt.digest && item.update == receipt.update,
        )
        .singleOrNull;
    return saved == null
        ? null
        : OxDreamingUpdateReview.find(owner, saved, recordsOf(owner));
  }

  /// 将更新前的正文和来源保存为新版本，沿用当前记忆的归属与召回状态。
  OxMemorySaveResult revertDreamingUpdate(
    OxDreamingUpdateReview opened, {
    OxDreamingChatSource? chatSource,
  }) {
    _beforeWrite();
    final owner = opened.record.agentId;
    final current = _confirmedDreamingUpdate(owner, opened._receipt);
    OxMemoryStore._verifyOpenedRecord(current?.record, opened.record);
    final blocker = current!.revertBlocker(
      OxDreamingEvidence(recordsOf(owner), chatSource),
    );
    if (blocker != null) throw OxMemoryStorageException(blocker);
    return _restoreVersion(current.record, current.previous!);
  }
}
