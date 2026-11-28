part of 'ox_memory_store.dart';

extension OxBackgroundDreamingStore on OxMemoryStore {
  /// 在聊天已加载的内存快照上读取开关；每轮收尾无需访问 Markdown 或扫描历史。
  String? dreamingRegistration(String owner) {
    final policy = _dreaming[owner]?.background;
    return policy?.enabled == true ? policy!.epoch : null;
  }

  bool get hasBackgroundDreamingRegistration =>
      _dreaming.values.any((job) => job.background.enabled);

  List<String> get backgroundDreamingOwners {
    _ensureLoaded();
    _refreshMarkdown();
    return _dreaming.entries
        .where((e) => e.value.background.enabled)
        .map((e) => e.key)
        .toList();
  }

  void configureBackgroundDreaming(
    String owner,
    OxDreamingReview opened, {
    required bool enabled,
  }) {
    final saved = _checkReview(owner, opened);
    final policy = saved.background;
    if (policy.enabled == enabled) return;
    _saveReview(
      owner,
      saved.next(
        background: policy.next(
          enabled: enabled,
          epoch: policy.epoch.isEmpty
              ? DateTime.now().microsecondsSinceEpoch.toString()
              : policy.epoch,
        ),
      ),
    );
  }

  void cancelBackgroundBatch(String owner, OxDreamingReview opened) {
    final saved = _checkReview(owner, opened);
    final bg = saved.background;
    final batch = bg.batch;
    if (batch == null) return;
    _saveReview(
      owner,
      saved.next(
        background: bg.next(
          finish: true,
          processed: {...bg.processed, ...batch.inputs.map((v) => v.key)},
          lastReports: [...batch.reports, '已取消本批整理。'],
        ),
      ),
    );
  }

  /// 一次至多提交一个阶段。每个阶段重读进度和原聊天；工作进程退出时沿用上个完整检查点。
  Future<bool> advanceBackgroundDreaming(
    String owner, {
    required String tier,
    required Map<String, dynamic> Function() readChat,
    required Future<bool> Function() allowed,
  }) async {
    if (!await allowed()) return false;
    final saved = dreamingReview(owner);
    final policy = saved.background;
    if (!policy.enabled) return false;
    final records = _byAgent[owner] ?? const <OxMemoryRecord>[];
    final chat = OxDreamingChatSnapshot(
      readChat(),
      owner,
      policy.epoch,
      restoredEpochs: policy.restoredEpochs,
    );
    if (!chat.activeOwner) return false;
    final paused = chat.pausedInputKeys(records, saved.confirmed);
    final current = policy.batch;
    late OxBackgroundDreaming next;
    if (current == null ||
        current.inputs.any((ref) => paused.contains(ref.key))) {
      // 检查点可能已按暂停的来源生成分组，重新选满一批后再继续。
      final batch = OxDreamingStages.select(
        chat,
        policy,
        current?.tier ?? tier,
        paused: paused,
      );
      if (current == null && batch == null) return false;
      next = policy.next(batch: batch, finish: batch == null);
    } else {
      final stages = OxDreamingStages(
        current,
        chat,
        records,
        tier,
        paused: paused,
        processedEvidence: policy.processedEvidence,
      );
      next = switch (current.stage) {
        1 => policy.next(batch: stages.checkSources()),
        2 => policy.next(batch: stages.cluster()),
        3 => policy.next(batch: stages.distill()),
        4 => policy.next(batch: stages.index()),
        5 => stages.reviewLayers(saved),
        _ => throw const OxMemoryStorageException('整理阶段无效。'),
      };
    }
    if (!await allowed()) return false;
    _checkReview(owner, saved);
    final latest = _byAgent[owner] ?? const <OxMemoryRecord>[];
    if (!identical(records, latest) &&
        (records.length != latest.length ||
            latest.indexed.any(
              (entry) =>
                  !OxMemoryStore._sameRecord(records[entry.$1], entry.$2),
            ))) {
      throw const OxMemoryFileChanged();
    }
    _saveReview(owner, saved.next(background: next));
    return true;
  }

  bool _usesPausedBackgroundInput(
    OxDreamingReview review,
    List<OxMemoryRecord> records,
    OxDreamingSuggestion item,
  ) {
    if (!records.any((r) => r.recallPaused)) return false;
    final chat = OxDreamingChatSnapshot(
      _readState?.call() ?? const {},
      review.owner,
      review.background.epoch,
      restoredEpochs: review.background.restoredEpochs,
    );
    final paused = chat.pausedInputKeys(records, review.confirmed);
    return item.sources.any(
      (ref) => paused.contains(OxDreamingInput.keyOf(ref.session, ref.turn)),
    );
  }

  void editBackgroundDraft(
    String owner,
    OxDreamingReview opened,
    String digest,
    String body,
  ) {
    final saved = _checkReview(owner, opened);
    final text = body.trim();
    if (text.isEmpty) throw const OxMemoryStorageException('草稿正文不能为空。');
    final bg = saved.background;
    if (!bg.drafts.any((s) => s.digest == digest)) {
      throw const OxMemoryStorageException('这条草稿已处理。');
    }
    _saveReview(
      owner,
      saved.next(
        background: bg.next(
          drafts: [
            for (final s in bg.drafts)
              if (s.digest == digest)
                OxDreamingSuggestion(digest, s.sources, editedText: text)
              else
                s,
          ],
        ),
      ),
    );
  }
}
