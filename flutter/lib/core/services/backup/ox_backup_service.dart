import 'dart:convert';

import 'package:flutter/foundation.dart' show compute, setEquals;

import 'package:orionekox/core/services/agents/ox_waifu_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_waifu.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_avatars.dart';
import 'package:orionekox/core/services/backup/ox_backup_chat_assets.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace_originals.dart';
import 'package:orionekox/core/services/backup/ox_legacy_agent_backup.dart' show oxLegacyAgentSource;
import 'package:orionekox/core/services/backup/ox_legacy_local_backup.dart';
import 'package:orionekox/core/services/backup/ox_backup_wallpaper.dart';
import 'ox_backup_companions.dart';
import 'ox_backup_chat_changes.dart';

import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/chat_features/ox_local_compaction.dart';
import 'package:orionekox/core/services/chat_features/ox_named_desktop_chat_state.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_legacy_skin_presets.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';

import '../memory/ox_memory_deleted_lineages.dart';
import '../memory/ox_memory_record.dart';
import '../migration/ox_legacy_groups.dart' show oxLegacyGroupHistoryKey;
import '../migration/ox_legacy_life.dart';
import 'ox_backup_chat_sources.dart';

export 'ox_backup_chat_changes.dart' show OxBackupChatChanges;

/// 备份导出范围。
enum OxBackupScope {
  all('全部数据'),
  selectedAgent('指定 Agent'),
  settingsOnly('仅设置');

  const OxBackupScope(this.label);

  final String label;

  static OxBackupScope fromKey(String? key) {
    for (final s in OxBackupScope.values) {
      if (s.name == key) return s;
    }
    return OxBackupScope.all;
  }
}

/// 导入预检结果。
///
/// 预检只读：不写入任何数据，只报告将发生什么，供用户确认后再执行。
class OxBackupPreflight {
  const OxBackupPreflight({
    required this.ok,
    this.message = '',
    this.conflicts = 0,
    this.preservedLocal = 0,
    this.missingSources = 0,
    this.entries = 0,
    this.photoCount = 0,
    this.missingPhotos = 0,
    this.settingsOnly = false,
    this.hasWallpaper = false,
    this.missingWallpaper = false,
    this.workflowSummary = '',
    this.terminalHistory,
    this.chatSourceCopies = const {},
    this.chatChanges = OxBackupChatChanges.empty,
    this.memoryDeletion = const OxBackupMemoryDeletionImpact._(),
    this.workspace,
    this.waifu,
  });

  /// 预检是否通过。
  final bool ok;
  final Map<String, String> chatSourceCopies;
  final OxBackupChatChanges chatChanges;
  String get chatSourceSummary => chatSourceCopies.isEmpty
      ? ''
      : '${chatSourceCopies.length} 个来源会话将通过副本恢复，保留本机原话。';

  /// 面向用户的说明。
  final String message;

  /// 将被覆盖的冲突项数量。
  final int conflicts;

  /// 将保留的本地新增项数量。
  final int preservedLocal;

  /// 缺失原件数量。
  final int missingSources;

  /// 备份内的条目总数。
  final int entries;
  final int photoCount;
  final int missingPhotos;
  final bool settingsOnly;
  final bool hasWallpaper;
  final bool missingWallpaper;
  final String workflowSummary;
  final ({int retained, int overflow})? terminalHistory;
  String get terminalHistorySummary {
    final history = terminalHistory;
    if (history == null) return '';
    final overflow = history.overflow > 0 ? '，${history.overflow} 条超出保留上限' : '';
    return '终端历史保留 ${history.retained} 条$overflow。';
  }
  final OxBackupMemoryDeletionImpact memoryDeletion;
  final OxWorkspaceBackupCounts? workspace;
  final OxWaifuBackupReview? waifu;

  /// 是否需要在导入前提示用户。
  bool get needsConfirmation =>
      conflicts > 0 || missingSources > 0 || memoryDeletion.hasImpact ||
      (terminalHistory?.overflow ?? 0) > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ok': ok,
        'message': message,
        'conflicts': conflicts,
        'preservedLocal': preservedLocal,
        'missingSources': missingSources,
        'entries': entries,
        if (photoCount > 0) 'photoCount': photoCount,
        if (missingPhotos > 0) 'missingPhotos': missingPhotos,
        if (settingsOnly) 'settingsOnly': true,
        if (hasWallpaper) 'hasWallpaper': true,
        if (missingWallpaper) 'missingWallpaper': true,
        if (workflowSummary.isNotEmpty) 'workflowSummary': workflowSummary,
        if (terminalHistorySummary.isNotEmpty) 'terminalHistorySummary': terminalHistorySummary,
        if (chatSourceSummary.isNotEmpty) 'chatSourceSummary': chatSourceSummary,
        if (chatChanges.entries > 0) 'chatChanges': chatChanges.summary(),
        if (memoryDeletion.skippedIncoming > 0)
          'skippedDeletedIncoming': memoryDeletion.skippedIncoming,
        if (memoryDeletion.removedLocal > 0)
          'removedDeletedLocal': memoryDeletion.removedLocal,
        if (waifu != null) 'waifuSummary': waifu!.summary,
        if (workspace != null) 'workspaceSummary': workspace!.summary,
      };
}

typedef _BackupMemoryTarget = ({
  String owner,
  String id,
  OxMemoryLayer layer,
  int version,
});

class OxBackupMemoryDeletionImpact {
  const OxBackupMemoryDeletionImpact._({
    this._skipped = const {},
    this._removed = const {},
    this._skippedRows = 0,
  });

  final Set<_BackupMemoryTarget> _skipped;
  final Set<_BackupMemoryTarget> _removed;
  final int _skippedRows;

  int get skippedIncoming => _skipped.length;
  int get removedLocal => _removed.length;
  bool get hasImpact => skippedIncoming > 0 || removedLocal > 0;

  List<String> get summary => [
    if (skippedIncoming > 0) '本机已删除的来档笔记将跳过，共 $skippedIncoming 条。',
    if (removedLocal > 0) '源设备已删除的本机匹配笔记将移除，共 $removedLocal 条。',
  ];

  bool matches(OxBackupMemoryDeletionImpact other) =>
      setEquals(_skipped, other._skipped) && setEquals(_removed, other._removed);

  static OxBackupMemoryDeletionImpact _inspect(Object? local, Object? incoming) {
    if (incoming is! Map) return const OxBackupMemoryDeletionImpact._();
    final localDeleted = OxDeletedMemoryLineages.fromJson(
      local is Map ? local[OxDeletedMemoryLineages.key] : null,
    );
    final incomingDeleted = OxDeletedMemoryLineages.fromJson(
      incoming[OxDeletedMemoryLineages.key],
    );
    if (localDeleted.isEmpty && incomingDeleted.isEmpty) {
      return const OxBackupMemoryDeletionImpact._();
    }

    _BackupMemoryTarget target(OxMemoryRecord record) => (
      owner: record.agentId,
      id: record.id,
      layer: record.layer,
      version: record.version,
    );
    final skipped = <_BackupMemoryTarget>{};
    var skippedRows = 0;
    for (final record in _records(incoming)) {
      final deletedLocally = localDeleted.contains(record);
      if (deletedLocally) skipped.add(target(record));
      if (deletedLocally || incomingDeleted.contains(record)) skippedRows++;
    }
    return OxBackupMemoryDeletionImpact._(
      skipped: skipped,
      removed: {
        if (!incomingDeleted.isEmpty)
          for (final record in _records(local))
            if (incomingDeleted.contains(record)) target(record),
      },
      skippedRows: skippedRows,
    );
  }

  static Iterable<OxMemoryRecord> _records(Object? snapshot) sync* {
    if (snapshot case {'agents': final Map owners}) {
      for (final entry in owners.entries) {
        if (entry.value is! List) continue;
        for (final fields in (entry.value as List).whereType<Map>()) {
          if (fields.keys.any((key) => key is! String)) continue;
          final record = OxMemoryRecord.fromJson(Map<String, dynamic>.from(fields));
          if (record.id.isNotEmpty) yield record.copyWith(agentId: entry.key.toString());
        }
      }
    }
  }
}

typedef OxBackupDocument = ({
  String json,
  int size,
  int missingPhotos,
  int missingCompanionPhotos,
  bool missingWallpaper,
  int waifuFiles,
  int unavailableWaifu,
});
typedef OxBackupImportPlan = ({
  Map<String, dynamic> state,
  OxBackupPreferenceMerge reconcilePreferences,
  Map<String, dynamic>? incomingMemory,
  OxBackupAvatarPlan avatars,
  OxBackupChatAssets chatAssets,
  OxBackupWallpaperPlan wallpaper,
  OxBackupCompanions companions,
  OxLegacySkinPresets? appearance,
  OxWorkflowBackup? workflows,
  OxBackupWorkspace? workspace,
  OxBackupWorkspaceOriginals? workspaceOriginals,
  OxBackupWaifu? waifu,
  bool restoresChatSessions,
  Map<String, String> chatSourceCopies,
  OxBackupChatChanges chatChanges,
  OxBackupMemoryDeletionImpact memoryDeletion,
});

class OxBackupChatChanged extends FormatException {
  const OxBackupChatChanged() : super('聊天内容已变更，请核对最新预检后再导入。');
}

class OxBackupChatSourcesChanged extends FormatException {
  const OxBackupChatSourcesChanged() : super('会话来源已变更，请重新确认导入方案。');
}

class OxBackupMemoryDeletionChanged extends FormatException {
  const OxBackupMemoryDeletionChanged() : super('记忆删除影响已变化，请核对最新预检后再导入。');
}

class OxBackupPreferencesChanged extends FormatException {
  OxBackupPreferencesChanged(String key)
    : super('本机${_labels[key] ?? '设置「$key」'}已更新。请核对预检后重试。');

  static const _labels = {
    'fontScale': '字号',
    'fontScaleFollowsTheme': '字号来源',
    'bodyLineHeightOverride': '正文行高',
    'highContrast': '高对比度',
    'theme': '主题',
    OxPersistenceService.parkedCustomSkinKey: '主题',
    'customWallpaperPath': '壁纸',
    'motion': '动效设置',
    'appLanguage': '应用语言',
  };
}

typedef _ArchiveInput = ({
  String raw,
  Map<String, dynamic> current,
  String? statePath,
  OxStagedLegacyLocalBackup? stagedBackup,
});
typedef _ArchiveData = ({
  Map data,
  bool external,
  String? legacyAgent,
  String? legacyLocalBackup,
  Map<String, Object?> legacyHomePreferences,
  OxBackupAvatarPlan avatars,
  OxBackupChatAssets chatAssets,
  OxBackupWallpaperPlan wallpaper,
  OxBackupCompanions companions,
  OxLegacySkinPresets? appearance,
  OxWorkflowBackup? workflows,
  OxBackupWorkspace? workspace,
  OxBackupWorkspaceOriginals? workspaceOriginals,
  OxBackupWaifu? waifu,
});

/// 备份服务：导出快照、预检导入、执行导入。
///
/// 事实来源是全局状态容器里的持久化数据；这里只负责选取范围、生成快照
/// 与核对导入影响，不新增存储层。
class OxBackupService {
  OxBackupService({
    required this.readState,
    this.readMemory,
    this.ensureWorkflows,
    this.readLegacyAppearance,
    String? statePath,
    OxWaifuStore? waifuStore,
  }) : _avatars = OxBackupAvatars(statePath),
       _waifu = waifuStore ?? OxWaifuStore(statePath);

  final OxBackupAvatars _avatars;
  final OxWaifuStore _waifu;

  /// 读取当前完整状态；由调用方注入，避免服务自己持有存储。
  final Map<String, dynamic> Function() readState;
  final Map<String, dynamic> Function()? readMemory;
  final void Function()? ensureWorkflows;
  final List<Map<String, dynamic>> Function()? readLegacyAppearance;

  /// 按范围生成导出快照。
  ///
  /// 设备绑定密文绝不解封为明文导出；若状态中存在未封装明文凭据，导出时一律剥离。
  Map<String, dynamic> exportSnapshot(OxBackupScope scope, {String agentId = '', List<OxWorkspaceFile> workspaceFiles = const []}) {
    final snapshot = _scopedSnapshot(scope, agentId, workspaceFiles);
    OxBackupWorkspace.inspect(snapshot, snapshot['data'] as Map);
    _embedWorkflows(snapshot, _avatars.statePath);
    _embedWaifu(snapshot, _waifu);
    _embedPhotos(snapshot, _avatars);
    OxBackupWallpaper(_avatars.statePath).embed(snapshot['data'] as Map);
    OxBackupCompanions.embed(snapshot['data'] as Map, _avatars.statePath);
    _embedLegacyAppearance(snapshot, _appearanceSnapshot(scope), _avatars.statePath);
    _protectNamedDesktopBackup(snapshot);
    return snapshot;
  }

  Future<OxBackupDocument> exportDocument(OxBackupScope scope, {String agentId = '', List<OxWorkspaceFile> workspaceFiles = const []}) async {
    final snapshot = _scopedSnapshot(scope, agentId, workspaceFiles);
    if (_avatars.statePath == null) _embedWaifu(snapshot, _waifu);
    final task = (
      snapshot: snapshot,
      statePath: _avatars.statePath,
      appearance: _appearanceSnapshot(scope),
    );
    if (task.appearance.isNotEmpty ||
        workspaceFiles.isNotEmpty ||
        _avatars.hasPhotos(snapshot['data'] as Map) ||
        OxBackupWallpaper.hasPhoto(snapshot['data'] as Map) ||
        OxBackupCompanions.hasPhotos(snapshot['data'] as Map) ||
        (scope != OxBackupScope.settingsOnly &&
            (OxWorkflowBackup.exists(_avatars.statePath) || OxBackupWaifu.hasWorkspace(_avatars.statePath)))) {
      return compute(_encodeDocument, task);
    }
    return _encodeDocument(task);
  }

  static OxBackupDocument _encodeDocument(
    ({
      Map<String, dynamic> snapshot,
      String? statePath,
      List<Map<String, dynamic>> appearance,
    }) task,
  ) {
    OxBackupWorkspace.inspect(task.snapshot, task.snapshot['data'] as Map);
    _embedWorkflows(task.snapshot, task.statePath);
    final missing = _embedPhotos(task.snapshot, OxBackupAvatars(task.statePath));
    final missingWallpaper = OxBackupWallpaper(task.statePath).embed(task.snapshot['data'] as Map);
    _embedLegacyAppearance(task.snapshot, task.appearance, task.statePath);
    if (task.snapshot['scope'] != OxBackupScope.settingsOnly.name && OxBackupWaifu.hasWorkspace(task.statePath)) {
      _embedWaifu(task.snapshot, OxWaifuStore(task.statePath));
    }
    final rules = (task.snapshot['data'] as Map)[OxBackupWaifu.key] as Map?;
    final missingCompanions = OxBackupCompanions.embed(task.snapshot['data'] as Map, task.statePath);
    _protectNamedDesktopBackup(task.snapshot);
    final json = jsonEncode(task.snapshot);
    return (
      json: json,
      size: utf8.encode(json).length,
      missingPhotos: missing,
      missingCompanionPhotos: missingCompanions,
      missingWallpaper: missingWallpaper,
      waifuFiles: (rules?['files'] as Map?)?.length ?? 0,
      unavailableWaifu: (rules?['unavailable'] as Map?)?.length ?? 0,
    );
  }

  static const _backupFormat = 'orionekox.backup';
  static const _namedDesktopBackupFormat = 'orionekox.backup.named-desktop';

  static void _protectNamedDesktopBackup(Map<String, dynamic> snapshot) {
    final data = OxNamedDesktopChatState.encode(snapshot['data'] as Map<String, dynamic>);
    if (data.containsKey(OxNamedDesktopChatState.key)) {
      // Older importers must leave the versioned Provider conversations unmerged.
      snapshot['format'] = _namedDesktopBackupFormat;
      snapshot['version'] = 2;
    }
    snapshot['data'] = data;
  }

  static bool _supportsBackupFormat(Map envelope) =>
      envelope['format'] == _backupFormat ||
      envelope['format'] == _namedDesktopBackupFormat && envelope['version'] == 2;

  List<Map<String, dynamic>> _appearanceSnapshot(OxBackupScope scope) =>
      scope == OxBackupScope.selectedAgent ? const [] : readLegacyAppearance?.call() ?? const [];

  static void _embedLegacyAppearance(
    Map snapshot,
    List<Map<String, dynamic>> presets,
    String? statePath,
  ) {
    if (presets.isEmpty) return;
    final payload = OxLegacySkinPresets.exportForBackup(presets, statePath: statePath);
    if (payload != null) {
      (snapshot['data'] as Map)[OxLegacySkinPresets.backupKey] = payload;
    }
  }

  static void _embedWaifu(Map snapshot, OxWaifuStore store) {
    final archive = OxBackupWaifu.capture(snapshot, store);
    if (archive != null) (snapshot['data'] as Map)[OxBackupWaifu.key] = archive.toJson();
  }

  static void _embedWorkflows(Map snapshot, String? path) {
    if (snapshot['scope'] == OxBackupScope.settingsOnly.name) return;
    final archive = OxWorkflowBackup.snapshot(path, owner: snapshot['agentId'] as String?);
    if (archive != null) (snapshot['data'] as Map)[OxWorkflowBackup.key] = archive;
  }

  static int _embedPhotos(Map snapshot, OxBackupAvatars avatars) {
    final missing = avatars.embed(snapshot['data'] as Map);
    if (missing > 0) snapshot['missingAvatars'] = missing;
    return missing;
  }

  Map<String, dynamic> _scopedSnapshot(OxBackupScope scope, String agentId, List<OxWorkspaceFile> workspaceFiles) {
    if (workspaceFiles.isNotEmpty &&
        (scope == OxBackupScope.settingsOnly ||
            (scope == OxBackupScope.selectedAgent &&
                (agentId.isEmpty || workspaceFiles.any((file) => file.ownerId != agentId))))) {
      throw const FormatException('所选工作区文件与备份范围不匹配。');
    }
    if (scope != OxBackupScope.settingsOnly) ensureWorkflows?.call();
    final raw = Map<String, dynamic>.of(readState());
    final workspace = raw.remove(OxBackupWorkspace.localKey);
    raw.remove(OxPersistenceService.legacyAndroidImportKey);
    raw.remove(OxPersistenceService.desktopProjectRoutesKey);
    raw..remove(oxLegacyLocalBackupReceipts)..remove(OxLegacySkinPresets.stateKey);
    raw.remove(OxBackupChatAssets.key);
    raw..remove(OxBackupWorkspace.key)..remove(OxBackupWaifu.key)..remove(OxBackupWaifu.pendingKey);
    final state = OxStateSecretCodec.sanitizeForBackupExport(raw);
    if (workspaceFiles.isNotEmpty) {
      state[OxBackupWorkspace.key] = OxBackupWorkspace.exportSelected(workspace, workspaceFiles);
    }
    state..remove(OxWorkflowBackup.pendingKey)..remove(OxWorkflowBackup.key);
    if (state['mcpServers'] case final List servers) {
      state['mcpServers'] = [for (final s in servers.whereType<Map>()) Map<String, dynamic>.from(s)..remove('launchGrant')];
    }
    if (scope != OxBackupScope.settingsOnly) {
      if (readMemory != null) state['memoryStore'] = readMemory!();
      if (state['memoryStore'] case final Map memory
          when memory.containsKey(OxDeletedMemoryLineages.key)) {
        final deletions = OxDeletedMemoryLineages.fromJson(
          memory[OxDeletedMemoryLineages.key],
        );
        final exported = Map<String, dynamic>.from(memory)
          ..remove(OxDeletedMemoryLineages.key);
        if (!deletions.isEmpty) {
          exported[OxDeletedMemoryLineages.key] = deletions.toJson();
        }
        state['memoryStore'] = exported;
      }
      final agents = state['agents'];
      if (agents is List) {
        // 新快照显式记录空列表，恢复时可区分空配置与旧版缺失的字段。
        for (final agent in agents.whereType<Map<String, dynamic>>()) {
          agent.putIfAbsent('promptModules', () => const <Object?>[]);
          agent.putIfAbsent('disabledTools', () => const <String>[]);
        }
      }
    }
    final snapshot = <String, dynamic>{
      'format': _backupFormat,
      'version': 1,
      'scope': scope.name,
      'exportedAt': DateTime.now().toIso8601String(),
    };

    switch (scope) {
      case OxBackupScope.all:
        snapshot['data'] = state;
      case OxBackupScope.settingsOnly:
        snapshot['data'] = <String, dynamic>{
          for (final key in _settingKeys)
            if (state.containsKey(key)) key: state[key],
        };
      case OxBackupScope.selectedAgent:
        snapshot['agentId'] = agentId;
        snapshot['data'] = <String, dynamic>{
          'agents': <dynamic>[
            for (final a in (state['agents'] as List<dynamic>? ?? <dynamic>[]))
              if (a is Map && a['id']?.toString() == agentId) a,
          ],
          'memoryStore': _memoryForAgent(state, agentId),
          if (state.containsKey(OxBackupWorkspace.key))
            OxBackupWorkspace.key: state[OxBackupWorkspace.key],
        };
    }
    return snapshot;
  }

  /// 导出为 JSON 字符串。
  String exportJson(OxBackupScope scope, {String agentId = '', List<OxWorkspaceFile> workspaceFiles = const []}) =>
      jsonEncode(exportSnapshot(scope, agentId: agentId, workspaceFiles: workspaceFiles));

  // 短文本实时预检，含照片的大归档在工作 isolate 中解析和校验。
  static const _inlineLimit = 32 * 1024;

  _ArchiveInput _archiveInput(
    String raw, {
    bool includeMemory = false,
    OxStagedLegacyLocalBackup? stagedBackup,
  }) {
    final current = readState();
    return (
      raw: raw,
      current: includeMemory && readMemory != null
          ? {...current, 'memoryStore': readMemory!()}
          : current,
      statePath: _avatars.statePath,
      stagedBackup: stagedBackup,
    );
  }

  Future<OxBackupPreflight> preflightDocument(
    String raw, {
    OxStagedLegacyLocalBackup? stagedBackup,
  }) async {
    late final ({OxBackupPreflight preview, OxBackupWallpaperPlan? wallpaper}) inspected;
    try {
      inspected = raw.length <= _inlineLimit || _avatars.statePath == null
          ? _inspectDocument(raw, stagedBackup: stagedBackup)
          : await compute(
              _preflightDocument,
              _archiveInput(raw, includeMemory: true, stagedBackup: stagedBackup),
            );
    } on Exception {
      return const OxBackupPreflight(ok: false, message: '无法读取本机备份资料，请稍后重试。');
    }
    if (inspected.preview.ok && inspected.wallpaper != null) {
      try {
        await inspected.wallpaper!.validate();
      } on FormatException catch (error) {
        return OxBackupPreflight(ok: false, message: error.message);
      }
    }
    return inspected.preview;
  }

  static ({OxBackupPreflight preview, OxBackupWallpaperPlan? wallpaper})
      _preflightDocument(_ArchiveInput input) {
    return OxBackupService(readState: () => input.current, statePath: input.statePath)
        ._inspectDocument(input.raw, stagedBackup: input.stagedBackup);
  }

  ({OxBackupPreflight preview, OxBackupWallpaperPlan? wallpaper}) _inspectDocument(
    String raw, {
    OxStagedLegacyLocalBackup? stagedBackup,
  }) {
    OxBackupWallpaperPlan? photo;
    final preview = _preflight(
      raw,
      onWallpaper: (plan) => photo = plan,
      stagedBackup: stagedBackup,
    );
    return (preview: preview, wallpaper: photo);
  }

  OxBackupPreflight preflight(String rawJson) => _preflight(rawJson);

  OxBackupPreflight _preflight(String rawJson, {
    void Function(OxBackupWallpaperPlan)? onWallpaper,
    OxStagedLegacyLocalBackup? stagedBackup,
  }) {
    if (rawJson.trim().isEmpty) {
      return const OxBackupPreflight(ok: false, message: '备份内容为空');
    }
    Map<String, dynamic> decoded;
    try {
      final parsed = jsonDecode(rawJson);
      if (parsed is! Map<String, dynamic>) {
        return const OxBackupPreflight(ok: false, message: '备份格式不是对象');
      }
      decoded = parsed;
    } catch (_) {
      return const OxBackupPreflight(ok: false, message: '备份不是合法 JSON');
    }

    if (!_supportsBackupFormat(decoded)) {
      return const OxBackupPreflight(ok: false, message: '不是本应用的备份文件');
    }
    final rawData = decoded['data'];
    if (rawData is! Map<String, dynamic>) {
      return const OxBackupPreflight(ok: false, message: '备份缺少数据段');
    }
    final Map<String, dynamic> data;
    try {
      data = OxNamedDesktopChatState.decode(rawData);
    } on OxNamedDesktopChatStateException catch (error) {
      return OxBackupPreflight(ok: false, message: error.message);
    }
    if (!_validAgentToolLists(data['agents'])) {
      return const OxBackupPreflight(ok: false, message: 'Agent 的停用工具列表格式有误');
    }

    final current = readState();
    late OxBackupAvatarPlan avatars;
    late OxBackupChatAssets chatAssets;
    late OxBackupWallpaperPlan wallpaper;
    late OxBackupCompanions companions;
    OxLegacySkinPresets? appearance;
    OxWorkflowBackup? workflow;
    OxWorkflowBackupCounts? workflowCounts;
    OxWorkspaceBackupCounts? workspace;
    OxWaifuBackupReview? waifu;
    late OxBackupChatSources chatSources;
    late OxBackupChatChanges chatChanges;
    late OxBackupMemoryDeletionImpact memoryDeletion;
    var foreignSessions = 0;
    try {
      _checkScope(decoded, data);
      _checkNamedChatOwnership(current, data);
      final legacyLocalBackup = _legacyLocalBackupId(decoded, stagedBackup);
      _checkNewLocalBackup(legacyLocalBackup, current, data);
      final legacyAgent = _legacyAgentOwner(decoded, data);
      _checkNewArchiveAgent(legacyAgent, current);
      final originals = OxBackupWorkspaceOriginals.inspect(data, owner: legacyAgent);
      if (originals != null && _avatars.statePath == null) {
        throw const FormatException('请打开本机资料目录后导入工作区原件。');
      }
      final localMemory = _localMemory(current, data);
      chatSources = OxBackupChatSources.plan(current, data, localMemory);
      memoryDeletion = OxBackupMemoryDeletionImpact._inspect(
        localMemory,
        chatSources.data['memoryStore'],
      );
      waifu = OxBackupWaifu.inspect(decoded, data)?.review(_waifu);
      workspace = OxBackupWorkspace.inspect(
        decoded, data, originals: originals?.files ?? const [],
      )?.merge(current[OxBackupWorkspace.localKey]).counts;
      avatars = _avatars.inspect(data, current);
      chatAssets = OxBackupChatAssets.inspect(
        data,
        stagedFiles: stagedBackup?.files ?? const {},
      );
      wallpaper = OxBackupWallpaper.inspect(data);
      companions = OxBackupCompanions.inspect(data, current);
      appearance = _appearanceImport(data, stagedBackup);
      if (wallpaper.hasImage) onWallpaper?.call(wallpaper);
      workflow = _workflows(decoded, chatSources.data);
      final filtered = _ownedChatData(current, chatSources.data);
      foreignSessions = filtered.foreign.length;
      final chat = _mergeChatHistory(current, filtered.data);
      chatChanges = OxBackupChatChanges.inspect(current, filtered.data, chat);
      if (workflow != null) {
        workflowCounts = workflow.preview(_avatars.statePath, {
          for (final key in ['agents', 'chatSessions'])
            key: _mergeValue(current[key], filtered.data[key] ?? current[key], [key]),
        });
      }
    } on FormatException catch (error) {
      return OxBackupPreflight(ok: false, message: error.message);
    } on Exception {
      return const OxBackupPreflight(ok: false, message: '无法读取本机备份资料，请稍后重试。');
    }
    var entries = chatChanges.entries + companions.images.length + avatars.count +
        chatAssets.count +
        (wallpaper.hasImage ? 1 : 0) +
        (workspace?.added ?? 0) +
        (waifu?.added ?? 0) +
        (appearance?.count ?? 0);
    var conflicts = chatChanges.conflicts;
    var preserved = (workspace?.retainedLocal ?? 0) + (waifu?.retained ?? 0);
    var missing = companions.missing + avatars.missing +
        (wallpaper.missing ? 1 : 0) +
        (waifu?.unavailable ?? 0) +
        (appearance?.unavailableAssets ?? 0);

    final settingsOnly = decoded['scope'] == OxBackupScope.settingsOnly.name;
    final reviewedSettings = [
      ..._settingKeys,
      if (decoded['source'] == oxLegacyLocalBackupSource) ...['chatSplitMode', 'userNickname'],
    ];
    for (final key in reviewedSettings.where(data.containsKey)) {
      if (key == OxLegacySkinPresets.backupKey) continue;
      entries++;
      final next = _mergeValue(current[key], data[key], [key]);
      if (!OxStateSecretCodec.deepEquals(current[key], next)) conflicts++;
    }
    if (wallpaper.hasImage &&
        !OxBackupWallpaper(_avatars.statePath).containsCurrentImage(current, wallpaper)) {
      conflicts++;
    }

    // 逐类核对：Agent 与 Provider 按 id 比对，记忆按 Agent 计数。
    for (final key in <String>['agents', 'providers']) {
      final incoming = data[key];
      if (incoming is! List) continue;
      final existing = current[key];
      final existingIds = <String>{};
      if (existing is List) {
        for (final item in existing) {
          if (item is Map) {
            final id = item['id']?.toString() ?? '';
            if (id.isNotEmpty) existingIds.add(id);
          }
        }
      }
      final seen = <String>{};
      for (final item in incoming) {
        if (item is! Map) continue;
        entries++;
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty) {
          missing++;
        } else if (seen.add(id) && existingIds.contains(id)) {
          conflicts++;
        }
      }
      preserved += existingIds.difference(seen).length;
    }

    final memory = chatSources.data['memoryStore'];
    if (memory is Map) {
      final agents = memory['agents'];
      if (agents is Map) {
        for (final list in agents.values) {
          if (list is List) entries += list.length;
        }
      }
    }
    entries -= memoryDeletion._skippedRows;

    ({int retained, int overflow})? terminalHistory;
    if (data['terminalHistory'] case {'entries': final List imported} when imported.isNotEmpty) {
      final localHistory = current['terminalHistory'];
      final timeline = OxTerminalHistoryStore.mergeBackupEntries(
        localHistory is Map ? localHistory['entries'] : null,
        imported,
      );
      terminalHistory = (retained: timeline.entries.length, overflow: timeline.overflow);
      entries += timeline.imported;
      preserved += timeline.entries.length - timeline.imported;
    }
    var workflowSummary = '';
    if (workflow != null && workflowCounts != null) {
      final c = workflowCounts;
      entries += c.rules + c.runs;
      conflicts += c.replaces;
      preserved += c.kept + foreignSessions;
      workflowSummary = [
        '工作流 ${workflow.rules.where((r) => r['deleted'] != true).length} 条，运行记录 ${workflow.runs.length} 条',
        if (c.paused > 0) '导入后 ${c.paused} 条自动触发处于暂停状态',
        if (c.unbound > 0) '${c.unbound} 条待绑定会话',
        if (foreignSessions > 0) '$foreignSessions 个会话保留本机归属',
        if (workflow.policy != null) '自动运行授权沿用本机设置',
      ].join('，');
    }
    return OxBackupPreflight(
      ok: true,
      workflowSummary: workflowSummary,
      terminalHistory: terminalHistory,
      chatSourceCopies: chatSources.copies,
      chatChanges: chatChanges,
      memoryDeletion: memoryDeletion,
      workspace: workspace,
      waifu: waifu,
      message: [
        '可导入 $entries 项',
        if (wallpaper.hasImage) '含自定义壁纸',
        if (companions.images.isNotEmpty) '含 ${companions.images.length} 张陪伴形象',
        if (companions.missing > 0) '${companions.missing} 张陪伴图片缺少原图，保留本机形象',
        if (wallpaper.missing) '缺少壁纸原图，将保留本机壁纸',
        if (avatars.count > 0) '含 ${avatars.count} 张照片头像',
        if (appearance != null && appearance.count > 0) '含 ${appearance.count} 个外观预设',
        if (avatars.missing > 0) '${avatars.missing} 张头像缺少原图，将保留本机头像',
      ].join('，'),
      conflicts: conflicts,
      preservedLocal: preserved,
      missingSources: missing,
      entries: entries,
      photoCount: avatars.count,
      settingsOnly: settingsOnly,
      hasWallpaper: wallpaper.hasImage,
      missingWallpaper: wallpaper.missing,
      missingPhotos: avatars.missing,
    );
  }

  /// 导入：把备份数据合并进当前状态。
  ///
  /// 返回合并后的状态；调用方负责写回。冲突项以备份为准，本地新增保留。
  Map<String, dynamic> merge(String rawJson) => prepareImport(rawJson).state;

  OxBackupImportPlan prepareImport(
    String rawJson, {
    OxStagedLegacyLocalBackup? stagedBackup,
  }) {
    final input = _archiveInput(rawJson, stagedBackup: stagedBackup);
    return _mergeArchive(input.current, _parseArchive(input));
  }

  Future<OxBackupImportPlan> prepareDocument(
    String raw, {
    OxStagedLegacyLocalBackup? stagedBackup,
  }) async {
    if (raw.length <= _inlineLimit) {
      return prepareImport(raw, stagedBackup: stagedBackup);
    }
    final input = _archiveInput(raw, stagedBackup: stagedBackup);
    final parsed = await compute(_parseArchive, input);
    return _mergeArchive(readState(), parsed);
  }

  static _ArchiveData _parseArchive(_ArchiveInput input) {
    final parsed = jsonDecode(input.raw);
    if (parsed is! Map<String, dynamic>) {
      throw const FormatException('备份格式不是对象');
    }
    if (!_supportsBackupFormat(parsed)) {
      throw const FormatException('不是本应用的备份文件');
    }
    final rawData = parsed['data'];
    if (rawData is! Map<String, dynamic>) {
      throw const FormatException('备份缺少数据段');
    }
    final data = OxNamedDesktopChatState.decode(rawData);
    if (!_validAgentToolLists(data['agents'])) {
      throw const FormatException('Agent 的停用工具列表格式有误');
    }
    _checkScope(parsed, data);
    final legacyAgent = _legacyAgentOwner(parsed, data);
    final localBackup = _legacyLocalBackupId(parsed, input.stagedBackup);
    final originals = OxBackupWorkspaceOriginals.inspect(data, owner: legacyAgent);
    return (
      data: data,
      external: const {'kelivo', 'rikkaHub'}.contains(parsed['source']),
      legacyAgent: legacyAgent,
      legacyLocalBackup: localBackup,
      legacyHomePreferences: localBackup == null
          ? const {}
          : _legacyHomePreferences(parsed),
      avatars: OxBackupAvatars(input.statePath).inspect(data, input.current),
      chatAssets: OxBackupChatAssets.inspect(
        data,
        stagedFiles: input.stagedBackup?.files ?? const {},
      ),
      wallpaper: OxBackupWallpaper.inspect(data),
      companions: OxBackupCompanions.inspect(data, input.current),
      appearance: _appearanceImport(data, input.stagedBackup),
      waifu: OxBackupWaifu.inspect(parsed, data),
      workflows: _workflows(parsed, data),
      workspace: OxBackupWorkspace.inspect(parsed, data, originals: originals?.files ?? const []),
      workspaceOriginals: originals,
    );
  }

  OxBackupImportPlan _mergeArchive(Map<String, dynamic> current, _ArchiveData archive) {
    _checkNewArchiveAgent(archive.legacyAgent, current);
    _checkNewLocalBackup(archive.legacyLocalBackup, current, archive.data);
    _checkNamedChatOwnership(current, archive.data);
    final merged = Map<String, dynamic>.of(current);
    final localMemory = _localMemory(current, archive.data);
    final chatSources = OxBackupChatSources.plan(current, archive.data, localMemory);
    final sourceData = chatSources.data;
    final workflows = chatSources.copies.isEmpty
        ? archive.workflows
        : OxWorkflowBackup.decode(sourceData[OxWorkflowBackup.key], owner: archive.workflows?.owner);
    final data = _ownedChatData(current, sourceData).data;
    final chat = _mergeChatHistory(current, data);
    final chatChanges = OxBackupChatChanges.inspect(current, data, chat);
    merged.addAll(chat);
    final incomingMemory = data['memoryStore'];
    if (incomingMemory is Map && readMemory != null) {
      merged['memoryStore'] = localMemory;
    }
    for (final entry in data.entries) {
      final key = entry.key.toString();
      if (key == OxPersistenceService.legacyAndroidImportKey) continue;
      if (key == OxPersistenceService.desktopProjectRoutesKey) continue;
      if (key == oxLegacyLocalBackupReceipts) continue;
      if (key == OxBackupChatAssets.key) continue;
      if (key == OxLegacySkinPresets.backupKey) continue;
      if (key == OxBackupWaifu.key || key == OxWorkflowBackup.key ||
          key == OxBackupWorkspace.key || key == OxBackupWorkspace.localKey ||
          key == OxBackupWorkspaceOriginals.key) {
        continue;
      }
      final incoming = key == 'mcpServers' && entry.value is List
          ? [for (final s in (entry.value as List).whereType<Map>()) Map<String, dynamic>.from(s)..remove('launchGrant')]
          : entry.value;
      if (incoming case {'skills': final List skills}
          when archive.external && key == 'skillStore') {
        final local = merged[key];
        final names = <Object?>{
          if (local case {'skills': final List installed})
            for (final row in installed.whereType<Map>()) row['name'],
        };
        merged[key] = _mergeValue(local, {
          'skills': [
            for (final row in skills.whereType<Map>())
              if (!names.contains(row['name'])) row,
          ],
        }, [key]);
        continue;
      }
      if (key == 'chatQuoteDrafts' && incoming is Map) {
        final owners = OxWorkflowBackup.sessionOwners(data);
        final existingOwners = OxWorkflowBackup.sessionOwners(current);
        final quotes = Map<String, dynamic>.from(current[key] as Map? ?? const {});
        for (final item in incoming.entries) {
          final quote = item.value;
          if (quote is Map && item.key is String && owners.containsKey(item.key) &&
              (!existingOwners.containsKey(item.key) || existingOwners[item.key] == owners[item.key]) &&
              quote['agent'] == owners[item.key] && quote['session'] == item.key) {
            quotes[item.key] = Map.of(quote);
          }
        }
        merged[key] = quotes;
        continue;
      }
      if (key != 'chatMessages' && key != 'chatSessions') {
        merged[key] = _mergeValue(merged[key], incoming, [key]);
      }
    }
    if (data.containsKey('fontScale') && !data.containsKey('fontScaleFollowsTheme')) {
      merged.remove('fontScaleFollowsTheme');
    }
    final workspace = archive.workspace;
    if (workspace != null && workspace.files.isNotEmpty) {
      merged[OxBackupWorkspace.localKey] = workspace.merge(current[OxBackupWorkspace.localKey]).state;
    }
    if (archive.legacyLocalBackup case final fingerprint?) {
      if (archive.legacyHomePreferences.isNotEmpty) {
        final life = oxPlanLegacyLife(
          current: merged,
          preferences: archive.legacyHomePreferences,
        );
        for (final key in ['homeAppsStore', 'lifeStore']) {
          if (life.state.containsKey(key)) merged[key] = life.state[key];
        }
      }
      merged[oxLegacyLocalBackupReceipts] = [
        if (current[oxLegacyLocalBackupReceipts] case final List imports) ...imports,
        fingerprint,
      ];
    }
    return (
      state: merged,
      reconcilePreferences: _reconcilePreferences(current, data, archive),
      workspace: workspace,
      workspaceOriginals: archive.workspaceOriginals,
      waifu: archive.waifu,
      avatars: archive.avatars,
      chatAssets: archive.chatAssets,
      wallpaper: archive.wallpaper,
      companions: archive.companions,
      appearance: archive.appearance,
      workflows: workflows,
      restoresChatSessions: data['chatSessions'] is List && (data['chatSessions'] as List).isNotEmpty,
      chatSourceCopies: chatSources.copies,
      chatChanges: chatChanges,
      memoryDeletion: OxBackupMemoryDeletionImpact._inspect(localMemory, incomingMemory),
      incomingMemory: incomingMemory is Map<String, dynamic>
          ? incomingMemory
          : null,
    );
  }

  Map<String, dynamic> _mergeChatHistory(Map current, Map data) {
    final merged = <String, dynamic>{};
    if (data.containsKey('chatSessions')) {
      if (data['chatSessions'] is! List) throw const FormatException('备份会话列表格式有误。');
      merged['chatSessions'] = _mergeValue(current['chatSessions'], data['chatSessions'], ['chatSessions']);
    }
    const key = 'chatMessages';
    if (!data.containsKey(key)) return merged;
    final incoming = data[key];
    if (incoming is! Map || incoming.values.any((rows) => rows is! List)) {
      throw const FormatException('备份聊天记录格式有误。');
    }
    if (current[key] is Map &&
        (OxLocalCompaction.containsArchives(current) || OxLocalCompaction.containsArchives(data))) {
      final local = current[key] as Map;
      final owners = OxWorkflowBackup.sessionOwners(data);
      final chats = Map<String, dynamic>.from(local);
      for (final entry in incoming.entries) {
        final id = entry.key;
        final rows = local[id];
        final incomingRows = entry.value;
        if (id is! String) continue;
        if (rows is List && incomingRows is List &&
            (OxLocalCompaction.archivedRows(rows) || OxLocalCompaction.archivedRows(incomingRows))) {
          final agent = owners[id];
          if (agent != null) {
            chats[id] = OxLocalCompaction.mergeSession(rows, incomingRows, id, agent);
          }
        } else {
          chats[id] = _mergeValue(rows, incomingRows, [key, id]);
        }
      }
      merged[key] = chats;
    } else {
      merged[key] = _mergeValue(current[key], incoming, [key]);
    }
    return merged;
  }

  static OxBackupPreferenceMerge _reconcilePreferences(
    Map<String, dynamic> original,
    Map incoming,
    _ArchiveData archive,
  ) {
    final starting = <String, dynamic>{
      for (final key in _commitPreferenceKeys)
        if (original.containsKey(key)) key: OxStateSecretCodec.deepCopyValue(original[key]),
    };
    final included = {
      ...incoming.keys.whereType<String>(),
      if (incoming.containsKey('fontScale')) 'fontScaleFollowsTheme',
      // 同基色切换只改变暂存标记。核对归档中的主题选择时同时检查两项。
      if (incoming.containsKey('theme'))
        OxPersistenceService.parkedCustomSkinKey,
      if (incoming.containsKey(OxPersistenceService.parkedCustomSkinKey)) 'theme',
      if (archive.wallpaper.hasImage) 'customWallpaperPath',
      if (archive.appearance != null) OxLegacySkinPresets.stateKey,
    };
    bool same(Map a, Map b, String key) =>
        (key == OxPersistenceService.parkedCustomSkinKey ||
            a.containsKey(key) == b.containsKey(key)) &&
        OxStateSecretCodec.deepEquals(a[key], b[key]);

    return (proposed, latest) {
      for (final key in ['chatSessions', 'chatMessages']) {
        if (same(original, latest, key) || same(proposed, latest, key)) continue;
        if (incoming.containsKey('chatSessions') || incoming.containsKey('chatMessages')) {
          throw const OxBackupChatChanged();
        }
        if (latest.containsKey(key)) {
          proposed[key] = latest[key];
        } else {
          proposed.remove(key);
        }
      }
      for (final key in _commitPreferenceKeys) {
        if (same(starting, latest, key) || same(proposed, latest, key)) continue;
        if (included.contains(key) || !same(proposed, starting, key)) {
          throw OxBackupPreferencesChanged(key);
        }
        if (latest.containsKey(key)) {
          proposed[key] = latest[key];
        } else {
          proposed.remove(key);
        }
      }
    };
  }

  Object? _localMemory(Map current, Map incoming) =>
      incoming['memoryStore'] is Map || OxBackupChatSources.mayNeedCopies(current, incoming)
        ? readMemory?.call() ?? current['memoryStore']
        : current['memoryStore'];

  static void _checkNamedChatOwnership(Map current, Map incoming) {
    final local = current['chatSessions'];
    if (local is! List) return;
    final imported = incoming['chatSessions'] is List
        ? (incoming['chatSessions'] as List).whereType<Map>()
        : const <Map>[];
    final localById = {
      for (final row in local.whereType<Map>())
        if (row['id'] case final String id) id: row,
    };
    final importedIds = imported.map((row) => row['id']).toSet();
    for (final entry in localById.entries) {
      if (importedIds.contains(entry.key) ||
          !OxNamedDesktopChatState.protectsSession(entry.value)) {
        continue;
      }
      final hasDetachedData = OxNamedDesktopChatState.perSessionKeys.any((field) {
        final entries = incoming[field];
        return entries is Map && entries.containsKey(entry.key);
      });
      final replay = incoming['chatHarnessReplay'];
      if (hasDetachedData || replay is Map && replay['owner'] == entry.key) {
        throw const FormatException('备份缺少命名 Provider 会话的来源记录，未合并聊天。');
      }
    }
    for (final row in imported) {
      final saved = localById[row['id']];
      if (saved == null) continue;
      final localNamed = OxNamedDesktopChatState.protectsSession(saved);
      final incomingNamed = OxNamedDesktopChatState.protectsSession(row);
      if (localNamed != incomingNamed) {
        throw const FormatException('备份中的普通与命名 Provider 会话具有相同标识，未合并聊天。');
      }
      if (localNamed &&
          (!OxStateSecretCodec.deepEquals(
            [saved['agentId'], saved['desktopProjectRoute']],
            [row['agentId'], row['desktopProjectRoute']],
          ) || !_sameNamedChatHistory(current, incoming, row['id'] as String))) {
        throw const FormatException('备份存在同一标识的命名 Provider 会话，无法确认其配置和聊天来源。');
      }
    }
  }

  static bool _sameNamedChatHistory(Map current, Map incoming, String id) {
    List<List<Object?>> history(Map state) {
      final conversations = state['chatMessages'];
      final rows = conversations is Map ? conversations[id] : null;
      return [
        if (rows is List)
          for (final row in rows.whereType<Map>())
            [row['id'], row['isUser'], row['text'], row['rawMarkdown'] ?? '',
              row['attachments'] ?? [], row['nativeSession'] ?? ''],
      ];
    }
    final left = history(current);
    final right = history(incoming);
    if (OxStateSecretCodec.deepEquals(left, right)) return true;
    final shorter = left.length <= right.length ? left : right;
    final longer = identical(shorter, left) ? right : left;
    return shorter.any((row) => row[1] == true && row[0] is String) &&
        OxStateSecretCodec.deepEquals(shorter, longer.take(shorter.length).toList());
  }

  void verifyMemoryDeletionReview(
    Map<String, dynamic>? incomingMemory,
    OxBackupMemoryDeletionImpact reviewed,
  ) {
    if (incomingMemory == null) return;
    final current = readMemory?.call() ?? readState()['memoryStore'];
    if (!reviewed.matches(OxBackupMemoryDeletionImpact._inspect(current, incomingMemory))) {
      throw const OxBackupMemoryDeletionChanged();
    }
  }

  static OxWorkflowBackup? _workflows(Map envelope, Map data) =>
      OxWorkflowBackup.decode(data[OxWorkflowBackup.key],
        owner: envelope['scope'] == 'selectedAgent' ? envelope['agentId'] as String : null);

  /// 两份资料可含同名会话 ID。已有会话的归属、聊天和附件一起保留。
  static ({Map data, Set<String> foreign}) _ownedChatData(Map current, Map data) {
    final local = OxWorkflowBackup.sessionOwners(current);
    final incoming = OxWorkflowBackup.sessionOwners(data);
    final foreign = {for (final e in incoming.entries)
      if (local.containsKey(e.key) && local[e.key] != e.value) e.key};
    if (foreign.isEmpty) return (data: data, foreign: foreign);
    final filtered = Map.of(data);
    filtered['chatSessions'] = [for (final row in data['chatSessions'] as List)
      if (row is! Map || !foreign.contains(row['id'])) row];
    for (final key in ['chatMessages', 'chatDrafts', 'chatPendingAttachments', 'chatQuoteDrafts']) {
      if (data[key] case final Map source) {
        filtered[key] = Map.of(source)..removeWhere((id, _) => foreign.contains(id));
      }
    }
    if (foreign.contains(data['sessionId']) || foreign.contains(data['activeChatSessionId'])) {
      for (final key in ['agentId', 'sessionId', 'activeChatSessionId']) { filtered.remove(key); }
    }
    if (data['chatHarnessReplay'] case final Map replay) {
      if (foreign.contains(replay['owner'])) filtered.remove('chatHarnessReplay');
    }
    return (data: filtered, foreign: foreign);
  }

  static String? _legacyAgentOwner(Map envelope, Map data) {
    if (envelope['source'] != oxLegacyAgentSource) return null;
    const invalid = FormatException('旧版归档与 Agent 的归属不符。');
    if (envelope['scope'] != 'all' ||
        data.keys.any((key) => !const {
          'agents', 'providers', 'memoryStore',
          OxBackupWorkspace.key, OxBackupWorkspaceOriginals.key,
        }.contains(key))) {
      throw invalid;
    }
    final String id;
    switch (data['agents']) {
      case [{'id': final String value}] when OxWorkspaceOriginal.validArchiveOwner(value):
        id = value;
      default:
        throw invalid;
    }
    if (data.containsKey('providers')) {
      switch (data['providers']) {
        case [{'id': final String provider}] when provider == '$id-provider':
          break;
        default:
          throw invalid;
      }
    }
    if (data[OxBackupWorkspace.key] case {'files': final List documents}) {
      if (documents.any((row) => row is! Map || row['ownerId'] != id)) {
        throw invalid;
      }
    }
    if (data.containsKey('memoryStore')) {
      final memory = data['memoryStore'];
      if (memory is! Map || memory.length != 1 ||
          memory['agents'] is! Map || memory['agents'].length != 1 ||
          memory['agents'][id] is! List) {
        throw invalid;
      }
    }
    return id;
  }

  static OxLegacySkinPresets? _appearanceImport(
    Map data,
    OxStagedLegacyLocalBackup? staged,
  ) {
    if (!data.containsKey(OxLegacySkinPresets.backupKey)) return staged?.appearance;
    if (staged != null) {
      throw const FormatException('备份包含不同来源的外观预设。');
    }
    return OxLegacySkinPresets.fromBackup(data[OxLegacySkinPresets.backupKey]);
  }

  static String? _legacyLocalBackupId(
    Map envelope,
    OxStagedLegacyLocalBackup? staged,
  ) {
    if (envelope['source'] != oxLegacyLocalBackupSource) {
      if (staged != null) {
        throw const FormatException('原件与所选备份来源不匹配。');
      }
      return null;
    }
    final fingerprint = envelope['archiveFingerprint'];
    if (envelope['scope'] != 'all' ||
        fingerprint is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint) ||
        (staged != null && staged.fingerprint != fingerprint)) {
      throw const FormatException('旧版备份的来源记录无效。');
    }
    return fingerprint;
  }

  static Map<String, Object?> _legacyHomePreferences(Map envelope) {
    final raw = envelope['legacyHomePreferences'];
    if (raw is! Map) return const {};
    return {
      for (final key in ['layout', 'start_date'])
        if (raw[key] case final String value) key: value,
    };
  }

  static void _checkNewLocalBackup(String? fingerprint, Map current, Map incoming) {
    if (fingerprint == null) return;
    const duplicate = FormatException('这份旧版备份已导入。');
    if (current[oxLegacyLocalBackupReceipts] case final List imports
        when imports.contains(fingerprint)) {
      throw duplicate;
    }
    for (final key in const ['agents', 'providers', 'chatSessions', oxLegacyGroupHistoryKey]) {
      final local = current[key];
      final archived = incoming[key];
      if (local is! List || archived is! List) continue;
      final ids = local.whereType<Map>().map((row) => row['id']).whereType<String>().toSet();
      if (archived.whereType<Map>().any((row) => ids.contains(row['id']))) {
        throw duplicate;
      }
    }
  }

  static void _checkNewArchiveAgent(String? id, Map current) {
    if (id == null) return;
    bool containsId(Object? rows, String candidate) =>
        rows is List && rows.whereType<Map>().any((row) => row['id'] == candidate);
    if (containsId(current['agents'], id) ||
        containsId(current['providers'], '$id-provider')) {
      throw const FormatException('这份 Agent 归档已导入。');
    }
  }

  static void _checkScope(Map envelope, Map data) {
    if (data.containsKey(oxLegacyLocalBackupReceipts) ||
        data.containsKey(OxLegacySkinPresets.stateKey)) {
      throw const FormatException('备份包含设备内部的恢复记录。');
    }
    if (data.containsKey(OxWorkflowBackup.pendingKey) || data.containsKey(OxBackupWaifu.pendingKey)) {
      throw const FormatException('备份包含设备内部的恢复记录。');
    }
    OxLocalCompaction.validateBackup(data, OxWorkflowBackup.sessionOwners(data));
    final scope = envelope['scope'];
    if (data.containsKey(OxWorkflowBackup.key) &&
        !OxBackupScope.values.any((value) => value.name == scope)) {
      throw const FormatException('备份未注明有效的工作流范围。');
    }
    if (scope == 'settingsOnly' &&
        data.keys.any((key) => !_settingKeys.contains(key))) {
      throw const FormatException('备份包含所选设置范围以外的数据');
    }
    final memory = data['memoryStore'];
    if (memory is Map && memory.containsKey(OxDeletedMemoryLineages.key)) {
      if (scope != OxBackupScope.all.name &&
          scope != OxBackupScope.selectedAgent.name) {
        throw const FormatException('备份缺少有效的记忆范围。');
      }
      final deletions = memory[OxDeletedMemoryLineages.key];
      if (deletions is! Map || memory['agents'] is! Map) {
        throw const FormatException('备份中的记忆删除标识格式不完整。');
      }
      OxDeletedMemoryLineages.fromJson(deletions);
    }
    if (scope != 'selectedAgent') return;
    final selected = envelope['agentId'];
    final agents = data['agents'];
    const invalid = FormatException('备份数据与所选 Agent 不符');
    if (selected is! String || selected.isEmpty ||
        data.keys.any((key) =>
          key != 'agents' &&
          key != 'memoryStore' &&
          key != OxWorkflowBackup.key &&
          key != OxBackupWaifu.key &&
          key != OxBackupWorkspace.key)) {
      throw invalid;
    }
    if (agents != null && (agents is! List ||
        agents.any((agent) => agent is! Map || agent['id'] != selected))) {
      throw invalid;
    }
    if (memory == null) return;
    if (memory is! Map) throw invalid;
    for (final entry in memory.entries) {
      final owners = entry.value;
      if ((entry.key != 'agents' && entry.key != 'dreaming' &&
              entry.key != OxDeletedMemoryLineages.key) ||
          owners is! Map || owners.keys.any((id) => id != selected)) {
        throw invalid;
      }
    }
  }

  static bool _validAgentToolLists(dynamic agents) {
    if (agents is! List) return true;
    for (final agent in agents.whereType<Map>()) {
      if (!agent.containsKey('disabledTools')) continue;
      final tools = agent['disabledTools'];
      if (tools is! List || tools.any((t) => t is! String || t.trim().isEmpty)) {
        return false;
      }
    }
    return true;
  }

  /// 按对象键合并一个值。
  ///
  /// 规则：
  /// - List：按该路径下的**实际身份**合并，保留本地新增项
  /// - Map：递归逐键合并，**不整体替换**——否则 `memoryStore.agents` 里
  ///   其他 Agent 的记忆、`chatMessages` 里本地新增的会话都会丢失
  /// - 标量：备份值覆盖
  ///
  /// [path] 是从根到当前值的键路径，用于判断身份规则。
  dynamic _mergeValue(dynamic existing, dynamic incoming, [List<String> path = const []]) {
    if (incoming is List) {
      if (path.length == 2 && path[0] == 'terminalHistory' && path[1] == 'entries') {
        return OxTerminalHistoryStore.mergeBackupEntries(existing, incoming).entries;
      }
      final keyOf = _identityKeyFor(path);
      final isEntityWithSecrets = path.length == 1 &&
          (path.single == 'providers' ||
              path.single == 'agents' ||
              path.single == 'mcpServers');
      final byKey = <String, dynamic>{};
      final withoutKey = <dynamic>[];
      if (existing is List) {
        for (final item in existing) {
          final k = keyOf(item);
          if (k.isNotEmpty) {
            byKey[k] = item;
            continue;
          }
          withoutKey.add(item);
        }
      }
      for (final item in incoming) {
        final k = keyOf(item);
        if (k.isNotEmpty) {
          if (isEntityWithSecrets &&
              byKey[k] is Map &&
              item is Map) {
            byKey[k] = _mergeEntity(
              path.single,
              Map<String, dynamic>.from(byKey[k] as Map),
              Map<String, dynamic>.from(item),
            );
          } else {
            byKey[k] = item;
          }
          continue;
        }
        withoutKey.add(item);
      }
      return <dynamic>[...byKey.values, ...withoutKey];
    }

    if (incoming is Map) {
      final base = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      for (final e in incoming.entries) {
        final k = e.key.toString();
        base[k] = _mergeValue(base[k], e.value, [...path, k]);
      }
      return base;
    }

    return incoming;
  }

  /// 按路径返回该 List 元素的身份键函数。
  ///
  /// 不同数据的身份规则不同，不能一律用 `id`：
  /// - 记忆记录：`id + layer`（同一 id 不同层级是两条独立记录）
  /// - 其他（会话、消息、Provider 等）：`id`
  String Function(dynamic) _identityKeyFor(List<String> path) {
    final joined = path.join('/');
    if (joined == 'skillStore/skills') {
      return (item) => item is Map && item['name'] is String
          ? item['name'] as String
          : '';
    }
    // memoryStore/agents/<agentId> 下的列表是记忆记录。
    if (joined.startsWith('memoryStore/agents/')) {
      return (dynamic item) {
        if (item is! Map) return '';
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty) return '';
        final layer = item['layer']?.toString() ?? '';
        return layer.isEmpty ? id : '$id::$layer';
      };
    }
    return (dynamic item) {
      if (item is! Map) return '';
      return item['id']?.toString() ?? '';
    };
  }

  Map<String, dynamic> _mergeEntity(
    String collection,
    Map<String, dynamic> existing,
    Map<String, dynamic> incoming,
  ) {
    final merged = Map<String, dynamic>.of(incoming);
    if (collection == 'agents') {
      if (!incoming.containsKey('avatar') && existing['avatar'] is String) {
        merged['avatar'] = existing['avatar'];
      }
      if (!incoming.containsKey('voiceProfile') && existing['voiceProfile'] is Map) {
        merged['voiceProfile'] = existing['voiceProfile'];
      }
      for (final key in const ['promptModules', 'disabledTools']) {
        if (!incoming.containsKey(key) && existing[key] is List) {
          merged[key] = existing[key];
        }
      }
    }
    if (collection == 'mcpServers') {
      if (!OxMcpServerConfig.sameStoredTarget(incoming, existing)) {
        return merged..remove('headers')..remove('env')..remove('oauth');
      }
      if (!OxMcpServerConfig.sameStoredOAuthBinding(incoming, existing)) {
        merged.remove('oauth');
      } else if (existing['oauth'] case final current?) {
        merged['oauth'] = current;
      }
    }
    final secretKeys = switch (collection) {
      'providers' => const <String>['apiKey', 'customHeaders', 'braveSearchKey'],
      'agents' => const <String>[
          'harnessToken',
          'harnessCustomHeaders',
          'harnessKeyPool',
          'apiKey',
        ],
      'mcpServers' => const <String>['headers', 'env'],
      _ => const <String>[],
    };
    for (final key in secretKeys) {
      final incVal = merged[key];
      final incEmpty = incVal == null ||
          (incVal is String && incVal.trim().isEmpty) ||
          (incVal is Map && incVal.isEmpty);
      final oldVal = existing[key];
      final oldHasValue = oldVal != null &&
          ((oldVal is String && oldVal.trim().isNotEmpty) ||
              (oldVal is Map && oldVal.isNotEmpty));
      if (incEmpty && oldHasValue) {
        merged[key] = oldVal;
      }
    }
    return merged;
  }

  static const List<String> _settingKeys = <String>[
    OxLegacySkinPresets.backupKey,
    'appLanguage',
    'notificationsEnabled',
    'notifyTaskComplete',
    'notifyToolApproval',
    'notifyQuietHours',
    'theme',
    'defaultStartupRoot',
    'activeProviderId',
    'fontScale',
    'fontScaleFollowsTheme',
    'bodyLineHeightOverride',
    'highContrast',
    'backgroundIntensity',
    'wallpaperPreset',
    'wallpaperScope',
    'wallpaperBlurRadius',
    'pageBackgroundIntensities',
    'customWallpaperPath',
    OxBackupWallpaper.imageKey,
    'motion',
  ];

  static const _commitPreferenceKeys = <String>{
    ..._settingKeys,
    OxLegacySkinPresets.stateKey,
    OxPersistenceService.parkedCustomSkinKey,
    'semanticLabels', 'preferredRefreshRate', 'embeddingModel',
    'userNickname', 'userAvatar', 'chatSplitMode', 'showChatAvatars',
    'chatAvatarSize', 'chatAvatarsCircular', 'chatAvatarRoundness',
    'showChatHeaderModel', 'showChatAgentModel', 'showChatTimestamps',
    'showChatTokenStats', 'chatBubbleStyle', 'chatDensity', 'cardRadius',
    'permFsWrite', 'permNetAccess', 'permExecCmd', 'telemetry', 'redactLogs',
    'terminalFontSize', 'terminalCursor', 'terminalScrollback', 'terminalShortcuts',
    'compactKeepRecent', 'coreMemoryTokenBudgets', 'themeBrightnessMode',
    'sunLatitude', 'sunLongitude', 'sunLocationLabel', 'toolPermissionMode',
    'activeCustomPermissionProfileId', 'customPermissionProfiles', 'promptModules',
  };

  Map<String, dynamic> _memoryForAgent(
    Map<String, dynamic> state,
    String agentId,
  ) {
    final memory = state['memoryStore'];
    if (memory is! Map) return <String, dynamic>{};
    final agents = memory['agents'];
    final list = agents is Map ? agents[agentId] : null;
    final reviews = memory['dreaming'];
    final review = reviews is Map ? reviews[agentId] : null;
    final deletions = memory[OxDeletedMemoryLineages.key];
    final deleted = deletions is Map ? deletions[agentId] : null;
    if (list is! List && review == null && deleted == null) return <String, dynamic>{};
    return <String, dynamic>{
      'agents': <String, dynamic>{if (list is List) agentId: list},
      if (review != null) 'dreaming': <String, dynamic>{agentId: review},
      if (deleted != null) OxDeletedMemoryLineages.key: <String, dynamic>{agentId: deleted},
    };
  }
}
