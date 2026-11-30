import 'dart:convert';
import 'dart:io' show File;
import 'dart:math';

import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:sqlite3/sqlite3.dart';

import '../backup/ox_java_memory_import.dart';
import 'ox_core_memory.dart';
import 'ox_memory_dreaming.dart';
import 'ox_dreaming_background.dart';
import 'ox_dreaming_stages.dart';
import 'ox_memory_deleted_lineages.dart';
import 'ox_memory_markdown_codec.dart';
import 'ox_memory_markdown_file.dart';
import 'ox_memory_record.dart';
import 'ox_memory_recall.dart';

export 'ox_memory_markdown_file.dart' show OxMemoryStorageException;
export 'ox_memory_record.dart';
export 'ox_memory_dreaming.dart';
export 'ox_dreaming_background.dart';

part 'ox_dreaming_store.dart';
part 'ox_background_dreaming_store.dart';

typedef _MemoryRecords = Map<String, List<OxMemoryRecord>>;
typedef _Reviews = Map<String, OxDreamingReview>;
typedef _MemorySnapshot = ({
  _MemoryRecords records,
  _Reviews reviews,
  OxDeletedMemoryLineages deleted,
  bool complete,
});
typedef _PendingImport = ({
  String id,
  _MemorySnapshot memory,
  bool legacyAndroid,
});

/// 编辑时打开的记录已改变。原 Agent 和层级中已找不到时，[current] 为空。
class OxMemoryEditConflict extends OxMemoryStorageException {
  const OxMemoryEditConflict(this.current) : super('原记忆已更改或删除。请重新打开记忆。');

  final OxMemoryRecord? current;
}

class OxMemoryDeletionPlan {
  OxMemoryDeletionPlan._(this.target, Iterable<OxMemoryRecord> related)
    : related = List.unmodifiable(related);

  final OxMemoryRecord target;
  final List<OxMemoryRecord> related;
}

typedef OxMemorySaveResult = ({
  OxMemoryRecord saved,
  List<OxMemoryRecord> movedToLongTerm,
});

/// 应用私有 Markdown 存放正文，SQLite 索引可从正文重建。
class OxMemoryStore {
  OxMemoryStore({OxMemoryFtsService? fts}) : this._(fts);

  OxMemoryStore.withStateFile(
    String statePath,
    Map<String, dynamic> Function() readState, {
    OxMemoryFtsService? fts,
  }) : this._(
         fts,
         source: OxMemoryMarkdownFile(statePath),
         readState: readState,
       );

  OxMemoryStore._(OxMemoryFtsService? fts, {this._source, this._readState})
    : _fts = fts ?? OxMemoryFtsService();

  static const backupKey = 'memoryStore';
  static const _formatKey = 'memoryStoreFormat';
  static const _format = 'markdown-v1';
  static const _importKey = 'memoryImportPending';
  static const _legacyAndroid = 'legacyAndroid';
  static const _recordKeys = {
    'id',
    'layer',
    'content',
    'sourceSession',
    'sourceTurnId',
    'sourceMessageDigest',
    'agentId',
    'updatedAt',
    'recallPaused',
    'section',
    'history',
    'layerChanges',
    'javaSource',
    'dreaming',
    'lineageAliases',
  };

  final OxMemoryFtsService _fts;
  final _recall = OxMemoryRecall();
  final OxMemoryMarkdownFile? _source;
  final Map<String, dynamic> Function()? _readState;
  _MemoryRecords _byAgent = {};
  Map<String, OxDreamingReview> _dreaming = {};
  OxDeletedMemoryLineages _deleted = const OxDeletedMemoryLineages.empty();
  int _revision = 0;
  int get revision => _revision;

  bool _loaded = false;
  bool _indexDirty = false;
  bool _expectsMarkdown = false;
  bool _keepLegacy = false;
  String? _sourceText;
  String? _appliedImportId;
  Object? _pendingImport;
  String? _storageError;

  String? get markdownPath => _source?.path;
  String? get storageError => _storageError;

  /// 启动时按磁盘事实源恢复记录；未迁移的旧 JSON 继续可读。
  void loadFromDisk({Map<String, dynamic>? state, bool migrate = true}) {
    if (_source == null) return;
    final local = state ?? _readState!();
    final legacy = _decodeJson(local[backupKey], preserveUnknown: true);
    _expectsMarkdown = local[_formatKey] == _format;
    _keepLegacy = !legacy.complete;
    if (!_loaded) {
      _loaded = true;
      _byAgent = legacy.records;
      _dreaming = legacy.reviews;
      _deleted = legacy.deleted;
      _indexDirty = _byAgent.isNotEmpty;
    }
    _pendingImport = local[_importKey];
    try {
      _refreshMarkdown();
      if (migrate) {
        _applyPendingImport(state: local);
        if (_sourceText == null && local.containsKey(backupKey)) {
          _commit(_byAgent);
        }
      }
      _storageError = null;
    } on OxMemoryStorageException catch (error) {
      _storageError = error.message;
    }
  }

  void _ensureLoaded() {
    if (!_loaded) loadFromDisk(migrate: false);
  }

  void _refreshMarkdown() {
    final text = _source?.read();
    if (text == null) {
      if (_sourceText != null || _expectsMarkdown) {
        throw const OxMemoryStorageException('找不到已保存的记忆文件。');
      }
      return;
    }
    if (text == _sourceText) return;
    try {
      final snapshot = OxMemoryMarkdownCodec.decodeLibrary(text);
      final records = <String, List<OxMemoryRecord>>{};
      for (final record in snapshot.records) {
        (records[record.agentId] ??= []).add(record);
      }
      _sourceText = text;
      _appliedImportId = snapshot.appliedImportId;
      _dreaming = snapshot.reviews;
      _deleted = snapshot.deleted;
      _updateRecords(records, committed: true);
    } on FormatException {
      throw const OxMemoryStorageException('记忆文件格式不完整，无法读取。');
    }
  }

  List<OxMemoryRecord> recordsOf(String agentId) {
    _ensureLoaded();
    return List.unmodifiable(_byAgent[agentId] ?? const []);
  }

  /// 带层级的引用定位一条记录；旧链接可能在多个层级使用同一标识。
  Iterable<OxMemoryRecord> recordsForLink(
    String agentId, {
    String? id,
    String? layer,
  }) {
    final records = recordsOf(agentId);
    if (id == null || id.isEmpty) return records.take(1);
    return records.where(
      (r) => r.id == id && (layer == null || r.layer.key == layer),
    );
  }

  /// 从事实源刷新给当前 Agent 的手动查看记录。
  List<OxMemoryRecord> readCurrentRecords(String agentId) {
    _ensureLoaded();
    _refreshMarkdown();
    return recordsOf(agentId);
  }

  /// 模型可使用的记录须保持当前 Agent 的归属与召回状态。
  List<OxMemoryRecord> recordsForSharing(String agentId) => List.unmodifiable(
    readCurrentRecords(agentId).where((record) => record.canRecall),
  );

  List<OxMemoryRecord> get allRecords {
    _ensureLoaded();
    return List.unmodifiable(_byAgent.values.expand((records) => records));
  }

  /// 编辑时用 [replacing] 指定打开的记录，层级与正文在同一份快照中提交。
  void upsert(
    OxMemoryRecord record, {
    OxMemoryRecord? replacing,
    bool createOnly = false,
  }) {
    if (record.id.isEmpty || record.content.trim().isEmpty) return;
    _beforeWrite();
    _writeRecordFromSnapshot(
      record,
      replacing: replacing,
      createOnly: createOnly,
    );
  }

  /// 保存同一条笔记并应用常驻层预算。被撤出的笔记回到 L2。
  OxMemorySaveResult saveNote(
    OxMemoryRecord record, {
    OxMemoryRecord? replacing,
    bool createOnly = false,
  }) {
    if (record.id.isEmpty || record.content.trim().isEmpty) {
      throw const OxMemoryStorageException('请填写记忆内容。');
    }
    _beforeWrite();
    return _writeRecordFromSnapshot(
      record,
      replacing: replacing,
      createOnly: createOnly,
      applyCoreBudget: true,
    );
  }

  OxMemorySaveResult _writeRecordFromSnapshot(
    OxMemoryRecord record, {
    required OxMemoryRecord? replacing,
    required bool createOnly,
    bool applyCoreBudget = false,
  }) {
    final records = List<OxMemoryRecord>.of(
      _byAgent[record.agentId] ?? const [],
    );
    if (createOnly && records.any((r) => r.id == record.id)) {
      throw const OxMemoryStorageException('这条记忆已保存。请重新打开以编辑现有内容。');
    }
    final previousLayer = replacing?.layer ?? record.layer;
    final index = records.indexWhere(
      (r) => r.id == record.id && r.layer == previousLayer,
    );
    final previous = index < 0 ? null : records[index];
    if (replacing != null) {
      _verifyOpenedRecord(previous, replacing);
    }
    final moving = previousLayer != record.layer;
    if (moving &&
        records.any((r) => r.id == record.id && r.layer == record.layer)) {
      throw OxMemoryStorageException('${record.layer.key} 已有同一标识的记忆。请选择其他层级。');
    }
    if (previous != null) {
      record = _recordAfterEdit(previous, record);
      records[index] = record;
    } else {
      records.add(
        record.copyWith(
          history: const [],
          layerChanges: const [],
          lineageAliases: const [],
        ),
      );
    }
    final position = index >= 0 ? index : records.length - 1;
    final movedToLongTerm = applyCoreBudget && record.layer == OxMemoryLayer.l3
        ? _fitCoreBudget(records, position, previous: previous)
        : const <OxMemoryRecord>[];
    var saved = records[position];
    if (previous != null &&
        previous.layer != saved.layer &&
        !movedToLongTerm.contains(saved)) {
      saved = records[position] = _recordAfterMove(previous, saved);
    }
    _setAgentRecords(
      record.agentId,
      records,
      opened: replacing,
      updateIndex: moving || movedToLongTerm.isNotEmpty
          ? () => _fts.replaceAgentRecords(record.agentId, records)
          : () => _indexRecord(saved),
    );
    return (saved: saved, movedToLongTerm: movedToLongTerm);
  }

  static OxMemoryRecord _recordAfterEdit(
    OxMemoryRecord previous,
    OxMemoryRecord draft,
  ) {
    final keepVersion =
        (previous.isLongTerm || draft.isLongTerm) &&
        !previous.currentVersion.sameBodyAndReviewedSource(
          draft.currentVersion,
        );
    final edited = draft.copyWith(
      javaSource: previous.javaSource,
      section: draft.section ?? previous.section,
      recallPaused: previous.recallPaused,
      history: [...previous.history, if (keepVersion) previous.currentVersion],
      layerChanges: previous.layerChanges,
      lineageAliases: previous.lineageAliases,
    );
    final before = previous.currentVersion;
    final after = edited.currentVersion;
    if (previous.isLongTerm &&
        edited.isLongTerm &&
        !keepVersion &&
        before.sourceFingerprint != after.sourceFingerprint) {
      return edited.copyWith(
        lineageAliases: {
          ...previous.lineageAliases,
          ...previous.aliasesForRevision(before, after),
        }.toList(),
      );
    }
    return edited;
  }

  static OxMemoryRecord _recordAfterMove(
    OxMemoryRecord? previous,
    OxMemoryRecord moved,
  ) {
    if (previous == null || previous.layer == moved.layer) return moved;
    return moved.copyWith(
      layerChanges: [
        if (previous.isLongTerm && moved.isLongTerm) ...[
          ...previous.layerChanges,
          (
            from: previous.layer,
            previousVersion: previous.version,
            nextVersion: moved.version,
            sourceDigest: previous.currentVersion.sourceFingerprint,
          ),
        ],
      ],
    );
  }

  static List<OxMemoryRecord> _fitCoreBudget(
    List<OxMemoryRecord> records,
    int updated, {
    required OxMemoryRecord? previous,
  }) {
    final core = <(int, int)>[
      for (final (index, row) in records.indexed)
        if (row.layer == OxMemoryLayer.l3 && !row.sourceDeleted)
          (index, OxCoreMemory.estimateTokens(row.content.trim())),
    ];
    var count = core.length;
    var tokens = core.fold<int>(0, (total, row) => total + row.$2);
    final updatedTokens = OxCoreMemory.estimateTokens(records[updated].content.trim());
    int priority(int index) =>
        index == updated ? (updatedTokens > OxCoreMemory.maxTokens ? -1 : 1) : 0;
    core.sort((first, second) {
      final protect = priority(first.$1).compareTo(priority(second.$1));
      if (protect != 0) return protect;
      final a = records[first.$1], b = records[second.$1];
      final confidence = a.promotionConfidence.compareTo(b.promotionConfidence);
      if (confidence != 0) return confidence;
      final byDate = a.updatedAt.compareTo(b.updatedAt);
      return byDate != 0 ? byDate : first.$1.compareTo(second.$1);
    });
    final demoted = <OxMemoryRecord>[];
    final longTermIds = {
      for (final row in records)
        if (row.layer == OxMemoryLayer.l2) row.id,
    };
    for (final (index, cost) in core) {
      if (count <= OxCoreMemory.maxEntries && tokens <= OxCoreMemory.maxTokens) {
        break;
      }
      final note = records[index];
      if (!longTermIds.add(note.id)) continue;
      final longTerm = _recordAfterMove(
        index == updated ? previous : note,
        note.copyWith(layer: OxMemoryLayer.l2),
      );
      records[index] = longTerm;
      demoted.add(longTerm);
      count--;
      tokens -= cost;
    }
    if (count > OxCoreMemory.maxEntries || tokens > OxCoreMemory.maxTokens) {
      throw const OxMemoryStorageException('常驻层预算已满。请先核对已有条目。');
    }
    return List.unmodifiable(demoted);
  }

  OxMemoryRecord setRecallPaused(
    OxMemoryRecord opened, {
    required bool paused,
  }) {
    _beforeWrite();
    final records = List<OxMemoryRecord>.of(
      _byAgent[opened.agentId] ?? const [],
    );
    final index = records.indexWhere(
      (r) => r.id == opened.id && r.layer == opened.layer,
    );
    _verifyOpenedRecord(index < 0 ? null : records[index], opened);
    if (opened.recallPaused == paused) return records[index];
    final next = records[index].copyWith(recallPaused: paused);
    records[index] = next;
    _setAgentRecords(
      opened.agentId,
      records,
      opened: opened,
      updateIndex: () => _indexRecord(next),
    );
    return next;
  }

  /// 以新版本恢复旧正文。已核对原文的版本随正文恢复其来源。
  void restoreVersion(OxMemoryRecord opened, int number) {
    final chosen = opened.history.where((v) => v.number == number).singleOrNull;
    if (chosen == null || !opened.isLongTerm) {
      throw const OxMemoryStorageException('该历史版本当前不可恢复。');
    }
    _beforeWrite();
    _restoreVersion(opened, chosen);
  }

  OxMemorySaveResult _restoreVersion(
    OxMemoryRecord opened,
    OxMemoryVersion chosen,
  ) {
    if (opened.id.isEmpty || chosen.content.trim().isEmpty) {
      throw const OxMemoryStorageException('请填写记忆内容。');
    }
    final restoreProvenance =
        chosen.dreaming != null ||
        chosen.sourceMessageDigest.isNotEmpty ||
        opened.requiresSourceReview;
    final changed = !chosen.sameBodyAndReviewedSource(opened.currentVersion);
    return _writeRecordFromSnapshot(
      opened.copyWith(
        content: chosen.content,
        sourceSession: restoreProvenance ? chosen.sourceSession : null,
        sourceTurnId: restoreProvenance ? chosen.sourceTurnId : null,
        sourceMessageDigest: restoreProvenance
            ? chosen.sourceMessageDigest
            : null,
        dreaming: chosen.dreaming,
        clearDreaming: restoreProvenance && chosen.dreaming == null,
        updatedAt: changed
            ? DateTime.now().toIso8601String()
            : opened.updatedAt,
      ),
      replacing: opened,
      createOnly: false,
      applyCoreBudget: true,
    );
  }

  /// 追加 L0 原始对话，同一轮次重试时返回已有原文。
  OxMemoryRecord appendL0({
    required String agentId,
    required String turnId,
    required String content,
    String sourceSession = '',
    String updatedAt = '',
  }) {
    _beforeWrite();
    final records = _byAgent[agentId] ?? const <OxMemoryRecord>[];
    final legacyId = 'l0_$turnId';
    final ids = <String>{};
    for (final record in records) {
      if (record.layer != OxMemoryLayer.l0) continue;
      ids.add(record.id);
      if (record.sourceSession == sourceSession &&
          (record.sourceTurnId == turnId ||
              (record.sourceTurnId.isEmpty && record.id == legacyId))) {
        return record;
      }
    }
    var id = legacyId;
    if (ids.contains(id)) {
      final base =
          'l0:${Uri.encodeComponent(sourceSession)}:${Uri.encodeComponent(turnId)}';
      id = base;
      for (var n = 1; ids.contains(id); n++) {
        id = '$base:$n';
      }
    }
    final record = OxMemoryRecord(
      id: id,
      layer: OxMemoryLayer.l0,
      content: content,
      sourceSession: sourceSession,
      sourceTurnId: turnId,
      agentId: agentId,
      updatedAt: updatedAt,
    );
    _setAgentRecords(agentId, [
      ...records,
      record,
    ], updateIndex: () => _indexRecord(record));
    return record;
  }

  void _beforeWrite() {
    _ensureLoaded();
    _refreshMarkdown();
    _applyPendingImport();
  }

  void _indexRecord(OxMemoryRecord record) {
    _fts.upsertRecord(
      agentId: record.agentId,
      id: record.id,
      layer: record.layer.key,
      content: record.content,
      sourceSession: record.sourceSession,
      recallPaused: record.recallPaused,
      sourceDeleted: record.sourceDeleted,
    );
  }

  /// 没有会话标识的旧引用仅在轮次唯一时回查。
  OxMemoryRecord? findL0(
    String agentId,
    String turnId, {
    String? sourceSession,
  }) {
    return recordsOf(agentId)
        .where(
          (record) =>
              record.layer == OxMemoryLayer.l0 &&
              record.sourceTurnId == turnId &&
              (sourceSession == null || record.sourceSession == sourceSession),
        )
        .singleOrNull;
  }

  /// 回查派生记忆的来源。只带会话标识的旧记录需要唯一的 L0 来源。
  OxMemoryRecord? sourceOf(String agentId, OxMemoryRecord record) {
    _ensureLoaded();
    if (record.agentId != agentId || record.hasImportedSource) return null;
    if (record.sourceTurnId.isNotEmpty) {
      return findL0(
        agentId,
        record.sourceTurnId,
        sourceSession: record.sourceSession.isEmpty
            ? null
            : record.sourceSession,
      );
    }
    if (record.sourceSession.isEmpty) return null;
    OxMemoryRecord? match;
    for (final source in _byAgent[agentId] ?? const <OxMemoryRecord>[]) {
      if (source.layer == OxMemoryLayer.l0 &&
          source.sourceSession == record.sourceSession) {
        if (match != null) return null;
        match = source;
      }
    }
    return match;
  }

  /// 接纳另一处的版本前，再按原 Agent、标识和层级核对这份快照。
  void verifyEditSnapshot(OxMemoryRecord opened) {
    _ensureLoaded();
    _refreshMarkdown();
    final current = recordsForLink(
      opened.agentId,
      id: opened.id,
      layer: opened.layer.key,
    ).singleOrNull;
    _verifyOpenedRecord(current, opened);
  }

  static void _verifyOpenedRecord(
    OxMemoryRecord? saved,
    OxMemoryRecord opened,
  ) {
    if (saved == null ||
        saved.agentId != opened.agentId ||
        saved.id != opened.id ||
        saved.layer != opened.layer) {
      throw const OxMemoryEditConflict(null);
    }
    if (!_sameRecord(saved, opened)) {
      throw OxMemoryEditConflict(saved);
    }
  }

  static bool _sameRecord(OxMemoryRecord first, OxMemoryRecord second) =>
      first.agentId == second.agentId &&
      first.id == second.id &&
      first.layer == second.layer &&
      first.content == second.content &&
      first.sourceSession == second.sourceSession &&
      first.sourceTurnId == second.sourceTurnId &&
      first.sourceMessageDigest == second.sourceMessageDigest &&
      first.updatedAt == second.updatedAt &&
      first.recallPaused == second.recallPaused &&
      first.section == second.section &&
      first.dreaming == second.dreaming &&
      first.version == second.version &&
      (first.javaSource == null
          ? second.javaSource == null
          : first.javaSource!.sameSource(second.javaSource)) &&
      _sameList(first.history, second.history) &&
      _sameList(first.layerChanges, second.layerChanges) &&
      _sameList(first.lineageAliases, second.lineageAliases);

  static bool _sameList<T>(
    List<T> first,
    List<T> second, {
    bool allowSuffix = false,
  }) {
    if (identical(first, second)) return true;
    if (first.length < second.length ||
        (!allowSuffix && first.length != second.length)) {
      return false;
    }
    for (var i = 0; i < second.length; i++) {
      if (first[i] != second[i]) return false;
    }
    return true;
  }

  OxMemoryDeletionPlan previewDeletion(OxMemoryRecord opened) {
    _ensureLoaded();
    _refreshMarkdown();
    return _deletionPlan(opened);
  }

  OxMemoryDeletionPlan _deletionPlan(OxMemoryRecord opened) {
    final records = _byAgent[opened.agentId] ?? const <OxMemoryRecord>[];
    final target = records
        .where((r) => r.id == opened.id && r.layer == opened.layer)
        .singleOrNull;
    _verifyOpenedRecord(target, opened);
    if (target!.layer != OxMemoryLayer.l0 ||
        target.javaSource != null ||
        target.agentId.isEmpty ||
        target.sourceSession.isEmpty ||
        target.sourceTurnId.isEmpty) {
      return OxMemoryDeletionPlan._(target, const []);
    }

    // 删除范围只依据明确的来源地址。会话唯一回退仅用于阅读来源。
    final sameTurn = records.where(
      (r) =>
          r.agentId == target.agentId &&
          r.sourceSession == target.sourceSession &&
          r.sourceTurnId == target.sourceTurnId,
    );
    if (sameTurn.where((r) => r.layer == OxMemoryLayer.l0).singleOrNull !=
        target) {
      return OxMemoryDeletionPlan._(target, const []);
    }
    return OxMemoryDeletionPlan._(
      target,
      sameTurn.where(
        (r) => r.layer != OxMemoryLayer.l0 && r.javaSource == null,
      ),
    );
  }

  /// 依据已核对的范围写入一份正文快照，索引随该 Agent 的记录更新。
  void deleteReviewed(
    OxMemoryDeletionPlan reviewed, {
    required bool includeRelated,
  }) {
    _beforeWrite();
    final current = _deletionPlan(reviewed.target);
    if (current.related.length != reviewed.related.length ||
        current.related.indexed.any(
          (entry) => !_sameRecord(entry.$2, reviewed.related[entry.$1]),
        )) {
      throw const OxMemoryStorageException('关联记忆已更改。请重新核对删除范围。');
    }
    final removed = {current.target, if (includeRelated) ...current.related};
    final agent = current.target.agentId;
    final next = _byAgent[agent]!
        .where((record) => !removed.contains(record))
        .toList();
    _setAgentRecords(
      agent,
      next,
      opened: reviewed.target,
      deleted: _deleted.addRecords(removed),
      updateIndex: () => _fts.removeRecords(
        agent,
        removed.map((record) => (id: record.id, layer: record.layer.key)),
      ),
    );
  }

  void remove(
    String agentId,
    String id,
    OxMemoryLayer layer, {
    OxMemoryRecord? opened,
  }) {
    _beforeWrite();
    final records = _byAgent[agentId] ?? const <OxMemoryRecord>[];
    final index = records.indexWhere((r) => r.id == id && r.layer == layer);
    if (opened != null) {
      _verifyOpenedRecord(index < 0 ? null : records[index], opened);
    }
    if (index < 0) return;
    final next = List<OxMemoryRecord>.of(records)..removeAt(index);
    _setAgentRecords(
      agentId,
      next,
      opened: opened,
      deleted: _deleted.addRecords([records[index]]),
      updateIndex: () => _fts.removeRecord(agentId, id, layer.key),
    );
  }

  /// 从 Markdown 替换指定 Agent 的记录，返回恢复条数。
  int rebuildFromMarkdown(String agentId, String markdown) {
    _beforeWrite();
    late final List<OxMemoryRecord> records;
    try {
      records = OxMemoryMarkdownCodec.decode(agentId, markdown);
    } on FormatException {
      throw const OxMemoryStorageException('Markdown 中的记忆版本记录格式不完整。');
    }
    if (_source != null && markdown.trim().isNotEmpty && records.isEmpty) {
      throw const OxMemoryStorageException('Markdown 中没有可导入的记忆记录。');
    }
    _setAgentRecords(
      agentId,
      records,
      updateIndex: () => _fts.replaceAgentRecords(agentId, records),
    );
    return records.length;
  }

  void _setAgentRecords(
    String agentId,
    List<OxMemoryRecord> records, {
    OxMemoryRecord? opened,
    OxDeletedMemoryLineages? deleted,
    required void Function() updateIndex,
  }) {
    final next = Map.of(_byAgent);
    if (records.isEmpty) {
      next.remove(agentId);
    } else {
      next[agentId] = records;
    }
    try {
      _commit(next, deleted: deleted, updateIndex: updateIndex);
    } on OxMemoryFileChanged {
      if (opened != null) verifyEditSnapshot(opened);
      rethrow;
    }
  }

  void _commit(
    _MemoryRecords records, {
    void Function()? updateIndex,
    String? importId,
    Map<String, OxDreamingReview>? reviews,
    OxDeletedMemoryLineages? deleted,
  }) {
    final source = _source;
    if (source == null) {
      _updateRecords(records, updateIndex: updateIndex);
      if (reviews != null) _dreaming = reviews;
      if (deleted != null) _deleted = deleted;
      return;
    }
    final appliedId = importId ?? _appliedImportId;
    final markdown = OxMemoryMarkdownCodec.encodeLibrary(
      records.values.expand((rows) => rows),
      appliedImportId: appliedId,
      reviews: reviews ?? _dreaming,
      deleted: deleted ?? _deleted,
    );
    if (markdown != _sourceText) source.write(markdown, expected: _sourceText);
    _sourceText = markdown;
    _appliedImportId = appliedId;
    if (reviews != null) _dreaming = reviews;
    if (deleted != null) _deleted = deleted;
    _storageError = null;
    _updateRecords(records, committed: true, updateIndex: updateIndex);
  }

  void _updateRecords(
    _MemoryRecords records, {
    bool committed = false,
    void Function()? updateIndex,
  }) {
    if (committed) _byAgent = records;
    try {
      if (_indexDirty || updateIndex == null) {
        _fts.replaceAll(records);
      } else {
        updateIndex();
      }
      _indexDirty = false;
    } on SqliteException {
      if (!committed) rethrow;
      _indexDirty = true;
    }
    if (!committed) _byAgent = records;
    _revision++;
  }

  void rebuildIndex(String agentId) {
    _ensureLoaded();
    try {
      _refreshMarkdown();
      if (_indexDirty) {
        _repairIndex();
      } else {
        _fts.replaceAgentRecords(agentId, _byAgent[agentId] ?? const []);
      }
      if (_pendingImport == null) _storageError = null;
    } on SqliteException {
      _indexDirty = true;
      throw const OxMemoryStorageException('重建记忆索引失败。请重试。');
    } on OxMemoryStorageException catch (error) {
      _storageError = error.message;
      rethrow;
    }
  }

  void _repairIndex() {
    _updateRecords(_byAgent, committed: true);
    if (_indexDirty) {
      throw const OxMemoryStorageException('重建记忆索引失败。请重试。');
    }
  }

  List<OxMemoryFtsHit> search(
    String agentId,
    String keyword, {
    int limit = 20,
    bool includePaused = true,
    bool Function(String id, String layer)? includeRecord,
  }) {
    _ensureLoaded();
    _refreshMarkdown();
    if (!_byAgent.containsKey(agentId)) return const [];
    if (_indexDirty) _repairIndex();
    try {
      return _fts.query(
        keyword,
        agentId: agentId,
        limit: limit,
        includePaused: includePaused,
        includeRecord: includeRecord,
      );
    } on SqliteException {
      _indexDirty = true;
      throw const OxMemoryStorageException('读取记忆索引失败。请重试。');
    }
  }

  Future<OxMemoryRecallResult> recall(
    String agentId,
    String query, {
    required String model,
    int limit = 20,
    bool rebuild = false,
    bool literalFallback = false,
    bool compareBge = false,
    OxMemoryRecallPurpose purpose = OxMemoryRecallPurpose.interactive,
    OxMemoryRecallJob? job,
    Map<(String, String), String>? recordDigests,
    Map<(String, String), OxMemoryVersion> verifiedVersions = const {},
    Iterable<OxMemoryRecord> sessionSummaries = const [],
  }) async {
    final path = _source?.path;
    // 尚未打开的 Markdown 也由后台读取。只有旧 JSON 需要沿用迁移入口。
    if (!_loaded && path != null && (_expectsMarkdown || await File(path).exists())) {
      _expectsMarkdown = true;
    } else {
      _ensureLoaded();
    }
    late OxMemoryRecallResult result;
    late int before;
    do {
      before = _revision;
      result = await _recall.search(
        agent: agentId,
        model: model,
        query: query.trim(),
        limit: limit,
        path: path,
        expectFile: _sourceText != null || _expectsMarkdown,
        fallback: _byAgent[agentId] ?? const [],
        sessionSummaries: sessionSummaries,
        rebuild: rebuild,
        literalFallback: literalFallback,
        compareBge: compareBge,
        purpose: purpose,
        job: job,
        recordDigests: recordDigests,
        verifiedVersions: verifiedVersions,
      );
    } while (before != _revision);
    return result;
  }

  OxMemoryRecord? resolveRecallHit(String agentId, OxMemoryFtsHit hit) =>
      readCurrentRecords(agentId)
          .where((record) => record.id == hit.id && record.layer.key == hit.layer)
          .singleOrNull;

  String exportMarkdown(String agentId) {
    _ensureLoaded();
    _refreshMarkdown();
    return OxMemoryMarkdownCodec.encode(_byAgent[agentId] ?? const []);
  }

  OxJavaMemoryPlan previewJavaImport(
    OxJavaMemoryImport source,
    Map<String, String> targets, {
    bool keepCopies = false,
  }) {
    _ensureLoaded();
    _refreshMarkdown();
    return source.plan(
      targets,
      _byAgent.values.expand((rows) => rows),
      keepCopies: keepCopies,
    );
  }

  int applyJavaImport(OxJavaMemoryPlan opened) {
    _beforeWrite();
    final current = previewJavaImport(
      opened.source,
      opened.targets,
      keepCopies: opened.keepCopies,
    );
    if (current.signature != opened.signature) {
      throw const OxMemoryStorageException('本地记忆已变化，请重新预览导入内容。');
    }
    final changes = current.entries.where((row) => row.writes).toList();
    if (changes.isEmpty) return 0;
    final next = Map<String, List<OxMemoryRecord>>.of(_byAgent);
    final changedAgents = <String>{};
    for (final entry in changes) {
      final agent = entry.record.agentId;
      if (changedAgents.add(agent)) {
        next[agent] = List.of(_byAgent[agent] ?? const []);
      }
      next[agent]!.add(entry.record);
    }
    _commit(next);
    return changes.length;
  }

  Map<String, dynamic> toJson() {
    _ensureLoaded();
    return _encodeJson(_byAgent, _dreaming, _deleted);
  }

  void restore(Map<String, dynamic> json) {
    _beforeWrite();
    final snapshot = _decodeJson(json);
    final deleted = _deleted.merge(snapshot.deleted);
    final records = <String, List<OxMemoryRecord>>{};
    for (final entry in snapshot.records.entries) {
      final live = entry.value.where((row) => !deleted.contains(row)).toList();
      if (live.isNotEmpty) records[entry.key] = live;
    }
    _commit(
      records,
      deleted: deleted,
      reviews: _restoreReviews(snapshot.reviews),
    );
  }

  void mergeBackupSnapshot(Map<String, dynamic> json) {
    _beforeWrite();
    _mergeBackup(_decodeJson(json));
  }

  /// 将实时记忆投影为兼容旧版的备份结构。
  Map<String, dynamic> backupSnapshot() {
    _ensureLoaded();
    _refreshMarkdown();
    return toJson();
  }

  static void removeInternalStateFromBackup(Map<String, dynamic> state) {
    state
      ..remove(_formatKey)
      ..remove(_importKey)
      ..remove(backupKey);
  }

  /// JSON 只保留尚未迁移的旧数据及尚未应用的导入记录。
  void updateStateReferences(Map<String, dynamic> state) {
    _ensureLoaded();
    if (_source == null) {
      state[backupKey] = toJson();
      return;
    }
    if (_sourceText != null) {
      state[_formatKey] = _format;
      if (!_keepLegacy) state.remove(backupKey);
    }
    final pending = state[_importKey];
    if (pending is Map && hasAppliedImport(pending['id'])) {
      state.remove(_importKey);
    }
  }

  /// 将待应用的备份记录和设置一起落盘。正文提交后可安全重试同一笔导入。
  String? stageBackupImport(
    Map<String, dynamic> state, {
    required Map<String, dynamic> currentState,
    required Map<String, dynamic>? incomingMemory,
    void Function()? reviewAtStage,
  }) {
    _ensureLoaded();
    if (_pendingImport != null) _beforeWrite();
    state.remove(backupKey);
    state.remove(_formatKey);
    state.remove(_importKey);
    for (final key in [backupKey, _formatKey, _importKey]) {
      if (currentState.containsKey(key)) state[key] = currentState[key];
    }
    updateStateReferences(state);

    final snapshot = _decodeJson(incomingMemory);
    if (snapshot.records.isEmpty &&
        snapshot.reviews.isEmpty &&
        snapshot.deleted.isEmpty) {
      return null;
    }
    _refreshMarkdown();
    reviewAtStage?.call();
    return _stageImport(state, snapshot);
  }

  /// 和升级收据一起暂存。其他仍待恢复的记忆导入完成后再接续。
  static bool stageLegacyAndroidImport(
    Map<String, dynamic> state, {
    required String statePath,
    required List<OxMemoryRecord> records,
  }) {
    if (records.isEmpty) return true;
    final previous = state[_importKey];
    if (previous != null) {
      if (previous is! Map || previous['id'] is! String) return false;
      try {
        final text = OxMemoryMarkdownFile(statePath).read();
        if (text == null ||
            OxMemoryMarkdownCodec.decodeLibrary(text).appliedImportId !=
                previous['id']) {
          return false;
        }
      } on FormatException {
        return false;
      } on OxMemoryStorageException {
        return false;
      }
    }
    final byAgent = <String, List<OxMemoryRecord>>{};
    for (final record in records) {
      (byAgent[record.agentId] ??= []).add(record);
    }
    _stageImport(state, (
      records: byAgent,
      reviews: const {},
      deleted: const OxDeletedMemoryLineages.empty(),
      complete: true,
    ), legacyAndroid: true);
    return true;
  }

  static String _stageImport(
    Map<String, dynamic> state,
    _MemorySnapshot snapshot, {
    bool legacyAndroid = false,
  }) {
    final random = Random.secure();
    final id = base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
    state[_importKey] = {
      'id': id,
      if (legacyAndroid) 'mode': _legacyAndroid,
      backupKey: _encodeJson(
        snapshot.records,
        snapshot.reviews,
        snapshot.deleted,
      ),
    };
    return id;
  }

  bool hasAppliedImport(Object? id) => id != null && id == _appliedImportId;

  void _applyPendingImport({Map<String, dynamic>? state}) {
    final pending = _decodePending(_pendingImport);
    if (pending == null) return;
    if (!hasAppliedImport(pending.id)) {
      if (pending.legacyAndroid) {
        _mergeLegacyAndroid(pending, state ?? _readState!());
      } else {
        _mergeBackup(pending.memory, importId: pending.id);
      }
    }
    _pendingImport = null;
  }

  void _mergeLegacyAndroid(_PendingImport pending, Map<String, dynamic> state) {
    final agents = {
      if (state['agents'] case final List rows)
        for (final row in rows.whereType<Map>()) row['id'],
    };
    final next = Map.of(_byAgent);
    for (final entry in pending.memory.records.entries) {
      if (!agents.contains(entry.key)) continue;
      final rows = List<OxMemoryRecord>.of(next[entry.key] ?? const []);
      final known = rows.where((row) => row.isLongTerm);
      final ids = known.map((row) => row.id).toSet();
      final origins = {
        for (final row in known)
          if (row.javaSource case final source?)
            (source.agent, source.publicId),
      };
      final bodies = known.map((row) => row.content.trim()).toSet();
      final sqliteBodies = bodies
          .map(OxJavaMemorySource.comparableFact)
          .toSet();
      final javaHashes = {
        for (final row in known)
          if (row.javaSource case final source?)
            if (source.metadata['hash'] case final String hash
                when hash.isNotEmpty)
              (source.agent, hash),
      };
      for (final row in entry.value) {
        final source = row.javaSource;
        if (!row.isLongTerm ||
            source == null ||
            ids.contains(row.id) ||
            origins.contains((source.agent, source.publicId)) ||
            _deleted.contains(row, includeHistory: true) ||
            source.file == OxJavaMemorySource.sqliteFile &&
                (_deleted.containsId(row.agentId, row.id) ||
                    javaHashes.contains((
                      source.agent,
                      source.metadata['hash'],
                    )) ||
                    sqliteBodies.contains(
                      OxJavaMemorySource.comparableFact(row.content),
                    )) ||
            source.file == 'memory.txt' &&
                (bodies.contains(row.content) ||
                    bodies.contains('用户：${row.content}'))) {
          continue;
        }
        rows.add(row);
        ids.add(row.id);
        origins.add((source.agent, source.publicId));
        bodies.add(row.content);
        sqliteBodies.add(OxJavaMemorySource.comparableFact(row.content));
        if (source.metadata['hash'] case final String hash
            when hash.isNotEmpty) {
          javaHashes.add((source.agent, hash));
        }
      }
      if (rows.isNotEmpty) next[entry.key] = rows;
    }
    _commit(next, importId: pending.id);
  }

  void _mergeBackup(_MemorySnapshot incoming, {String? importId}) {
    final deleted = _deleted.merge(incoming.deleted);
    final next = Map.of(_byAgent);
    for (final owner in {
      ...incoming.records.keys,
      ...incoming.deleted.owners,
    }) {
      final localRecords = {
        for (final row in _byAgent[owner] ?? const <OxMemoryRecord>[])
          if (!incoming.deleted.contains(row)) (row.id, row.layer): row,
      };
      final records = Map.of(localRecords);
      final longTermIds = <String>{};
      for (final row in incoming.records[owner] ?? const <OxMemoryRecord>[]) {
        if (deleted.contains(row)) continue;
        final key = (row.id, row.layer);
        final local = localRecords[key];
        if (row.isLongTerm) {
          longTermIds.add(row.id);
          final existing = records[key];
          if (existing != null && _continuesBackupHistory(existing, row)) {
            records[key] = _mergeBackupAliases(existing, row);
            continue;
          }
        }
        records[key] = _withLocalRecall(row, local);
      }
      // 先合并同层记录，再根据保留下来的历史核对跨层移动。
      for (final id in longTermIds) {
        final l2 = records[(id, OxMemoryLayer.l2)];
        final l3 = records[(id, OxMemoryLayer.l3)];
        if (l2 == null || l3 == null) continue;
        if (_continuesBackupHistory(l3, l2)) {
          records[(id, OxMemoryLayer.l3)] = _mergeBackupLayers(
            l3,
            l2,
            localRecords,
          );
          records.remove((id, OxMemoryLayer.l2));
        } else if (_continuesBackupHistory(l2, l3)) {
          records[(id, OxMemoryLayer.l2)] = _mergeBackupLayers(
            l2,
            l3,
            localRecords,
          );
          records.remove((id, OxMemoryLayer.l3));
        }
      }
      if (records.isEmpty) {
        next.remove(owner);
      } else {
        next[owner] = records.values.toList();
      }
    }
    _commit(
      next,
      importId: importId,
      reviews: _restoreReviews(incoming.reviews),
      deleted: deleted,
    );
  }

  static OxMemoryRecord _mergeBackupLayers(
    OxMemoryRecord newer,
    OxMemoryRecord older,
    Map<(String, OxMemoryLayer), OxMemoryRecord> local,
  ) {
    final merged = _mergeBackupAliases(newer, older);
    final withPrevious = _withLocalRecall(
      merged,
      local[(older.id, older.layer)],
    );
    return _withLocalRecall(withPrevious, local[(newer.id, newer.layer)]);
  }

  static OxMemoryRecord _withLocalRecall(
    OxMemoryRecord chosen,
    OxMemoryRecord? local,
  ) {
    if (local == null) return chosen;
    if (!_sameBackupVersion(chosen, local) &&
        !_continuesBackupHistory(chosen, local)) {
      return chosen;
    }
    return _mergeBackupAliases(
      chosen.copyWith(recallPaused: local.recallPaused),
      local,
    );
  }

  static bool _sameBackupVersion(OxMemoryRecord first, OxMemoryRecord second) {
    if (first.layer != second.layer || first.version != second.version) {
      return false;
    }
    final a = first.currentVersion;
    final b = second.currentVersion;
    if (first.versionFingerprint(a) == second.versionFingerprint(b)) {
      return true;
    }
    if (first.lineageAliases.isEmpty && second.lineageAliases.isEmpty) {
      return false;
    }
    final identities = first.lineageFingerprints(a).toSet();
    return second.lineageFingerprints(b).any(identities.contains);
  }

  static OxMemoryRecord _mergeBackupAliases(
    OxMemoryRecord chosen,
    OxMemoryRecord other,
  ) {
    if (other.lineageAliases.isEmpty) return chosen;
    return chosen.copyWith(
      lineageAliases: {
        ...chosen.lineageAliases,
        ...other.lineageAliases,
      }.toList(),
    );
  }

  /// 在同一 Agent 的同标识记录中，根据版本与层级变更核对延续关系。
  static bool _continuesBackupHistory(OxMemoryRecord newer, OxMemoryRecord older) {
    final earlier = older.currentVersion;
    final versionNumber = newer.version;
    if (versionNumber < earlier.number ||
        (versionNumber == earlier.number &&
            newer.layerChanges.length == older.layerChanges.length) ||
        !_sameList(newer.history, older.history, allowSuffix: true) ||
        !_sameList(newer.layerChanges, older.layerChanges, allowSuffix: true) ||
        (older.javaSource == null
            ? newer.javaSource != null
            : !older.javaSource!.sameSource(newer.javaSource))) {
      return false;
    }
    final move = newer.layerChanges.elementAtOrNull(older.layerChanges.length);
    if (move == null) {
      if (newer.layer != older.layer) return false;
    } else if (move.from != older.layer ||
        move.previousVersion < earlier.number ||
        (move.previousVersion == earlier.number &&
            move.sourceDigest != earlier.sourceFingerprint)) {
      return false;
    }
    final version = versionNumber == earlier.number
        ? newer.currentVersion
        : newer.history.elementAtOrNull(older.history.length);
    return version != null &&
        version.number == earlier.number &&
        version.content == earlier.content &&
        version.sourceFingerprint == earlier.sourceFingerprint;
  }

  static _PendingImport? _decodePending(Object? raw) {
    if (raw == null) return null;
    if (raw is Map && raw['id'] is String && raw[backupKey] is Map) {
      final id = raw['id'] as String;
      final mode = raw['mode'];
      if ((mode == null || mode == _legacyAndroid) &&
          RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
        final parsed = _decodeJson(raw[backupKey]);
        if (parsed.complete) {
          return (
            id: id,
            memory: parsed,
            legacyAndroid: mode == _legacyAndroid,
          );
        }
      }
    }
    throw const OxMemoryStorageException('待恢复的记忆导入记录格式不完整。');
  }

  _Reviews _restoreReviews(_Reviews incoming) => {
    ..._dreaming,
    for (final entry in incoming.entries)
      entry.key: entry.value.mergedWithLocal(_dreaming[entry.key]),
  };

  static Map<String, dynamic> _encodeJson(
    _MemoryRecords records,
    _Reviews reviews,
    OxDeletedMemoryLineages deleted,
  ) => {
    if (!deleted.isEmpty) OxDeletedMemoryLineages.key: deleted.toJson(),
    if (reviews.isNotEmpty)
      'dreaming': {for (final entry in reviews.entries) entry.key: entry.value.toJson()},
    'agents': records.map(
      (agent, rows) =>
          MapEntry(agent, rows.map((record) => record.toJson()).toList()),
    ),
  };

  static _MemorySnapshot _decodeJson(
    Object? raw, {
    bool preserveUnknown = false,
  }) {
    final decoded = _MemoryRecords();
    final reviews = <String, OxDreamingReview>{};
    var deleted = const OxDeletedMemoryLineages.empty();
    if (raw is! Map) {
      return (
        records: decoded,
        reviews: reviews,
        deleted: deleted,
        complete: raw == null,
      );
    }
    final agents = raw['agents'];
    if (agents is! Map) {
      return (
        records: decoded,
        reviews: reviews,
        deleted: deleted,
        complete: raw.isEmpty,
      );
    }
    var complete = raw.keys.every(
      (key) =>
          key == 'agents' ||
          key == 'dreaming' ||
          key == OxDeletedMemoryLineages.key,
    );
    try {
      deleted = OxDeletedMemoryLineages.fromJson(
        raw[OxDeletedMemoryLineages.key],
      );
    } on FormatException {
      if (!preserveUnknown) {
        throw const OxMemoryStorageException('备份中已删除记忆的标识无效。');
      }
      complete = false;
    }
    if (raw.containsKey('dreaming')) {
      try {
        final jobs = raw['dreaming'];
        if (jobs is! Map<String, dynamic>) throw const FormatException();
        for (final job in jobs.entries) {
          if (job.key.trim().isEmpty) throw const FormatException();
          reviews[job.key] = OxDreamingReview.decode(job.key, job.value);
        }
      } on FormatException {
        if (!preserveUnknown) {
          throw const OxMemoryStorageException('备份的记忆整理进度无效。');
        }
        complete = false;
      }
    }
    for (final entry in agents.entries) {
      final agentId = entry.key.toString();
      final list = entry.value;
      if (list is! List) {
        complete = false;
        continue;
      }
      final records = <OxMemoryRecord>[];
      for (final item in list) {
        if (item is! Map || item.keys.any((key) => key is! String)) {
          complete = false;
          continue;
        }
        final fields = Map<String, dynamic>.from(item);
        late final OxMemoryRecord record;
        try {
          record = OxMemoryRecord.fromJson(fields);
        } on FormatException {
          if (!preserveUnknown) {
            throw const OxMemoryStorageException('备份中的记忆历史格式不完整。');
          }
          complete = false;
          fields.remove('history');
          fields.remove('layerChanges');
          fields.remove('javaSource');
          fields.remove('dreaming');
          fields.remove('lineageAliases');
          fields.remove('sourceMessageDigest');
          record = OxMemoryRecord.fromJson(fields);
        }
        if (record.id.isEmpty) {
          complete = false;
          continue;
        }
        if (item.keys.any((key) => !_recordKeys.contains(key)) ||
            item.entries.any(
              (field) =>
                  field.key != 'history' &&
                  field.key != 'layerChanges' &&
                  field.key != 'javaSource' &&
                  field.key != 'dreaming' &&
                  field.key != 'lineageAliases' &&
                  field.key != 'recallPaused' &&
                  field.value != null &&
                  field.value is! String,
            ) ||
            (item['recallPaused'] != null && item['recallPaused'] is! bool) ||
            (item['layer'] != null && item['layer'] != record.layer.key)) {
          complete = false;
        }
        records.add(record.copyWith(agentId: agentId));
      }
      if (records.isNotEmpty) decoded[agentId] = records;
    }
    return (
      records: decoded,
      reviews: reviews,
      deleted: deleted,
      complete: complete,
    );
  }

  void dispose() {
    _recall.dispose();
    _fts.dispose();
  }
}
