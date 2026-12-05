import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:orionekox/core/services/agents/ox_waifu_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_waifu.dart';
import 'package:orionekox/core/services/chat_features/ox_named_desktop_chat_state.dart';
import 'package:orionekox/core/services/chat_features/ox_session_archive.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';

/// 备份导入合并凭据后的落盘结果。
typedef OxBackupPreferenceMerge = void Function(
  Map<String, dynamic> proposed,
  Map<String, dynamic> latest,
);

class OxVaultImportResult {
  const OxVaultImportResult({
    required this.skippedUnreadableSecrets,
    this.warningMessage,
    this.missingCredentialSlots = const {},
  });

  /// 因跨设备密钥不匹配或密文损坏而未覆盖本机状态的凭据槽位数。
  final int skippedUnreadableSecrets;
  final String? warningMessage;

  /// 归档中有凭据、本机仍缺失的槽位标识。
  final Set<String> missingCredentialSlots;
}

class OxStateRecoveryCandidate {
  const OxStateRecoveryCandidate._(
    this._path,
    this.name,
    this.modified,
    this._digest,
  );

  final String _path;
  final String name;
  final DateTime modified;
  final Digest _digest;
}

/// 将状态写入本地 JSON，凭据由当前平台的原生通道加密。
///
/// 普通偏好保留在 JSON 中直接读写；所有凭据槽位在磁盘与 `.tmp` 临时文件中
/// 仅以 `ox1:` 密文（或空串）落地，禁止新明文凭据写盘。同步 `saveSync`、异步确认
/// `saveConfirmed` 与后台加密通过统一版本号、串行队列与独立临时文件保证提交顺序一致。
class OxPersistenceService {
  OxPersistenceService({
    String? filePath,
    OxVaultClient? vaultClient,
  })  : _filePath = filePath ?? resolveDefaultStatePath(),
        _vault = vaultClient ?? OxPlatformVaultClient();

  static const MethodChannel _storageChannel =
      MethodChannel('orionekox/storage');
  static const legacyAndroidImportKey = 'legacyAndroidImport';
  static const groupConversationsKey = 'groupConversations';
  static const desktopProjectRoutesKey = 'chatDesktopProjectRoutes';
  static const parkedCustomSkinKey = 'parkedCustomSkin';

  static Map<String, String> legacyAndroidAgentIds(Object? receipt) {
    if (receipt is! Map || receipt['version'] != 1) return const {};
    final aliases = receipt['agentIds'];
    return {
      if (aliases is Map)
        for (final entry in aliases.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
    };
  }

  /// 临时文件后缀：写入先落到独立临时文件，再原子改名到目标路径。
  static const String _tempSuffix = '.tmp';

  final String _filePath;
  final OxVaultClient _vault;

  /// 归档冷库。仅用于导出时把归档会话原文并回快照，不影响加密与备份格式。
  OxSessionArchive? archiveForBackup;

  String get filePath => _filePath;

  /// 识别已有的设置或独立保存的用户数据，包括旧版未记录引导状态的安装。
  bool get hasInstallationData {
    final file = File(_filePath);
    if (FileSystemEntity.typeSync(file.path) != FileSystemEntityType.notFound) {
      return true;
    }
    final root = file.parent.path;
    return File('$_filePath.memory/memory.md').existsSync() ||
        Directory('$root/operit-packages').existsSync() ||
        Directory('$root/oxharness').existsSync() ||
        File('$root/ubuntu-rootfs/etc/os-release').existsSync() ||
        (root.endsWith('${Platform.pathSeparator}files') &&
            (Directory('$root/oxagents').existsSync() ||
                File('${file.parent.parent.path}/shared_prefs/orioneko_config.xml')
                    .existsSync()));
  }

  /// 已落盘确认的槽位密文（`slotKey -> ox1:...`）。
  final Map<String, String> _committedWrapped = <String, String>{};

  /// 会话内已验证的明文与密文配对缓存，避免未改动的密钥重复调用通道重加密。
  final Map<String, ({String plaintext, String wrapped})> _wrappedCache =
      <String, ({String plaintext, String wrapped})>{};

  /// 已解封供内存态消费的明文凭据（`slotKey -> plaintext`）。
  final Map<String, String> _unlockedSecrets = <String, String>{};

  /// 通过同步 `saveSync` 写入、尚在排队加密或因非 Android 环境未能加密落盘的会话内明文。
  /// 仅驻留内存以保证当次会话读取一致，严禁写入磁盘或 `.tmp`。
  final Map<String, String> _sessionUnpersistedSecrets = <String, String>{};

  /// 当前排队等待后台加密的槽位集合。
  final Set<String> _slotWrapPending = <String>{};

  /// 历史遗留且尚未完成 Keystore 迁移的磁盘明文凭据槽位（`slotKey -> rawPlain`）。
  /// 在迁移成功或显式删除前，禁止用空串或半迁移状态覆盖原磁盘文件。
  final Map<String, String> _legacyUnmigratedOnDisk = <String, String>{};

  /// 磁盘存在 `ox1:` 密文但尚未完成异步解封的槽位；未显式覆盖/删除前不得被空串抹除。
  final Set<String> _pendingUnlockSlots = <String>{};

  /// 解密失败（密文损坏或密钥不匹配）的槽位及错误原因；未显式覆盖/删除前保留磁盘原值。
  final Map<String, String> _corruptedSlots = <String, String>{};

  /// 统一单调递增版本号：协调 `saveConfirmed`、`saveSync` 与后台加密的提交顺序。
  int _revision = 0;

  /// 权威逻辑状态基线与顶层键最新修订号。
  final Map<String, dynamic> _committedLogicalBase = <String, dynamic>{};
  final Map<String, int> _keyRevision = <String, int>{};
  final Map<String, int> _slotRevision = <String, int>{};

  /// 供 `deleteSlotsSync` 向 `saveSync` 传递显式删除槽位，保持 `saveSync(state)` 单参签名兼容子类。
  final Set<String> _pendingSyncDeletedSlots = <String>{};

  bool _diskInitialized = false;
  bool _migrationFailed = false;
  bool _migrationScheduled = false;
  int _tempSeq = 0;

  Future<void>? _serialTail;
  Object? _lastQueueError;
  String? _lastVaultError;

  /// 凭据层可见错误回调，供状态容器同步展示给用户。
  void Function(String? error)? onVaultErrorChanged;

  /// 最近一次凭据加解密或密文校验错误；正常时为 null。
  String? get lastVaultError => _lastVaultError;

  /// 当前存在损坏或不可解密密文的槽位映射（只读）。
  Map<String, String> get corruptedSlots =>
      Map<String, String>.unmodifiable(_corruptedSlots);

  /// 是否存在尚未完成异步解封的磁盘密文槽位。
  bool get hasPendingUnlock => _pendingUnlockSlots.isNotEmpty;

  /// 异步解析并创建持久化实例：清理上次中断残留的 `.tmp`，并完成既有密文解封与旧明文迁移。
  static Future<OxPersistenceService> create({
    String? overrideFilePath,
    OxVaultClient? vaultClient,
  }) async {
    String resolvedPath;
    if (overrideFilePath != null && overrideFilePath.trim().isNotEmpty) {
      resolvedPath = overrideFilePath.trim();
    } else {
      const envDir = String.fromEnvironment('OX_STATE_DIR', defaultValue: '');
      if (envDir.isNotEmpty) {
        resolvedPath =
            '$envDir${Platform.pathSeparator}orionekox_state.json';
      } else if (Platform.isAndroid) {
        final nativeDir = await queryNativeFilesDir();
        resolvedPath = (nativeDir != null && nativeDir.isNotEmpty)
            ? '$nativeDir${Platform.pathSeparator}orionekox_state.json'
            : resolveDefaultStatePath();
      } else {
        resolvedPath = resolveDefaultStatePath();
      }
    }
    final service = OxPersistenceService(
      filePath: resolvedPath,
      vaultClient: vaultClient,
    );
    await service.discardInterruptedWrite();
    if (!service.stateUnavailable) {
      await service.initializeVault();
      service._isolateSavedNamedDesktopChats();
    }
    return service;
  }

  /// 同步解析默认持久化文件路径（不猜测任何第三方 Android 包目录）。
  static String resolveDefaultStatePath() {
    const envDir = String.fromEnvironment('OX_STATE_DIR', defaultValue: '');
    if (envDir.isNotEmpty) {
      return '$envDir${Platform.pathSeparator}orionekox_state.json';
    }
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.trim().isNotEmpty) {
        return '$appData${Platform.pathSeparator}orionekox${Platform.pathSeparator}orionekox_state.json';
      }
    } else if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return '$home/Library/Application Support/orionekox/orionekox_state.json';
      }
    } else if (!Platform.isAndroid && !Platform.isIOS) {
      final xdg = Platform.environment['XDG_DATA_HOME'];
      if (xdg != null && xdg.trim().isNotEmpty) {
        return '$xdg${Platform.pathSeparator}orionekox${Platform.pathSeparator}orionekox_state.json';
      }
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return '$home${Platform.pathSeparator}.local${Platform.pathSeparator}share${Platform.pathSeparator}orionekox${Platform.pathSeparator}orionekox_state.json';
      }
    }
    return '${Directory.systemTemp.path}${Platform.pathSeparator}orionekox_state.json';
  }

  /// 查询宿主 Android MainActivity 注册的 orionekox/storage 通道获取应用私有 filesDir。
  static Future<String?> queryNativeFilesDir() async {
    try {
      final res = await _storageChannel.invokeMethod<String>('getFilesDir');
      if (res != null && res.trim().isNotEmpty) return res.trim();
    } catch (_) {}
    return null;
  }

  /// 在串行队列中解封磁盘上的 `ox1:` 密文，并将历史遗留明文凭据迁移为加密格式。
  Future<void> initializeVault() {
    return _enqueueSerial<void>(() async {
      await _unlockAndMigrateOnDisk();
    });
  }

  /// 等待串行队列中所有挂起的加密与写盘任务全部排空。
  ///
  /// [throwOnError] 为 true 时，若最近一次异步任务失败则抛出对应异常。
  Future<void> flush({bool throwOnError = false}) async {
    while (_serialTail != null) {
      await _serialTail;
    }
    if (throwOnError && _lastQueueError != null) {
      final err = _lastQueueError!;
      throw err;
    }
  }

  Future<Map<String, dynamic>> load() async {
    if (stateUnavailable) return <String, dynamic>{};
    final raw = await _readRawDiskMapAsync();
    if (raw.isEmpty) return <String, dynamic>{};

    final slots = OxStateSecretCodec.extractSlots(raw);
    final needsVaultPass = slots.entries.any((e) {
      final v = e.value;
      if (v.isEmpty) return false;
      if (!isOxVaultWrapped(v)) return true;
      return !_unlockedSecrets.containsKey(e.key) ||
          _committedWrapped[e.key] != v;
    });
    if (needsVaultPass) {
      await initializeVault();
      final refreshed = await _readRawDiskMapAsync();
      if (refreshed.isEmpty) return <String, dynamic>{};
      return _hydrateFromDiskMap(refreshed, scheduleMigrationIfNeeded: false);
    }
    return _hydrateFromDiskMap(raw, scheduleMigrationIfNeeded: false);
  }

  Map<String, dynamic> loadSync() {
    if (stateUnavailable) return <String, dynamic>{};
    final raw = _readRawDiskMapSync();
    if (raw.isEmpty) return <String, dynamic>{};
    return _hydrateFromDiskMap(raw, scheduleMigrationIfNeeded: true);
  }

  bool _legacyTargetUnavailable = false;
  bool get legacyTargetUnavailable => _legacyTargetUnavailable;
  bool _stateNeedsRecovery = false;
  bool get stateUnavailable => _stateNeedsRecovery || _legacyTargetUnavailable;

  /// 在应用启动期间读取旧版数据，并把导入收据和记录一起提交。
  Future<void> migrateLegacyAndroidState(
    Future<Map<String, dynamic>?> Function(Map<String, dynamic> current) plan,
  ) async {
    if (_stateNeedsRecovery) {
      _inspectStateOnDisk();
      if (_stateNeedsRecovery) return;
    }
    final Map<String, dynamic> raw;
    try {
      raw = _readMigrationTarget();
      _legacyTargetUnavailable = false;
    } on FileSystemException {
      _legacyTargetUnavailable = true;
      return;
    } on FormatException {
      _legacyTargetUnavailable = true;
      return;
    }
    final current = _hydrateFromDiskMap(
      raw,
      scheduleMigrationIfNeeded: false,
    );
    final next = await plan(current);
    if (next == null) return;
    await _saveConfirmed(next, migrationBase: raw);
  }

  Map<String, dynamic> _readMigrationTarget() {
    final type = FileSystemEntity.typeSync(_filePath, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw FileSystemException('无法读取应用状态');
    }
    return _readRawDiskMapSync(strict: true);
  }

  /// 原子更新动效偏好，保留磁盘中的其他字段和正在加密的凭据修订。
  void saveMotionPreferenceSync(Map<String, dynamic> value) =>
      _savePreferenceFieldSync('motion', value);

  void saveBodyLineHeightSync(double? value) =>
      _savePreferenceFieldSync('bodyLineHeightOverride', value);

  Map<String, dynamic> _readStateForPreferenceWrite() {
    final raw = _readRawDiskMapSync(strict: true);
    if (_stateNeedsRecovery &&
        FileSystemEntity.typeSync(_filePath, followLinks: false) ==
            FileSystemEntityType.file) {
      _inspectStateOnDisk();
    }
    return raw;
  }

  void _savePreferenceFieldSync(String key, Object? value) {
    final raw = _readStateForPreferenceWrite();
    _ensureDiskStateInitializedSync(raw);
    raw[key] = value;
    _writeAtomicSync(raw);
    _committedLogicalBase[key] = OxStateSecretCodec.deepCopyValue(value);
    _keyRevision[key] = ++_revision;
  }

  void saveThemePreferenceSync(
    String variant, {
    String? parkedSkinFingerprint,
  }) {
    _saveSelectedPreferences({
      'theme': variant,
      parkedCustomSkinKey: parkedSkinFingerprint,
    });
  }

  void saveWallpaperSelectionSync({String? preset, String? path}) {
    if (preset == null && path == null) return;
    _saveSelectedPreferences({
      if (preset != null) 'wallpaperPreset': preset,
      if (path != null) 'customWallpaperPath': path,
    });
  }

  void _saveSelectedPreferences(Map<String, dynamic> selection) {
    // 在提交锁内读取最新字段，保留由其他窗口刚写入的状态。
    if (_stateNeedsRecovery) _readStateForPreferenceWrite();
    final raw = <String, dynamic>{};
    _writeAtomicSync(raw, beforeWrite: () {
      raw.addAll(_readRawDiskMapSync(strict: true));
      _ensureDiskStateInitializedSync(raw);
      raw.addAll(selection);
    });
    _committedLogicalBase.addAll(selection);
    final revision = ++_revision;
    for (final key in selection.keys) {
      _keyRevision[key] = revision;
    }
  }

  /// 原子提交聊天记录与草稿，通过写盘后才发布新的摘要或恢复原文。
  void saveCompactedChatSync(Map<String, dynamic> chat) {
    final raw = _readRawDiskMapSync(strict: true);
    _ensureDiskStateInitializedSync(raw);
    _commitChatFields(raw, chat);
  }

  /// 从磁盘核对群聊快照后原子提交群聊记录，保留其他应用状态。
  void saveGroupConversationsSync(
    List<Map<String, dynamic>> conversations, {
    required Object? expected,
  }) {
    final raw = _readRawDiskMapSync(strict: true);
    if (!OxStateSecretCodec.deepEquals(raw[groupConversationsKey], expected)) {
      throw StateError('群聊记录已更新，请重新打开后再试。');
    }
    _ensureDiskStateInitializedSync(raw);
    _commitChatFields(raw, {groupConversationsKey: conversations});
  }

  /// 在原会话追加已完成的跟进，保留其他会话、草稿及当前选中的会话。
  bool appendFollowUpReplySync({
    required String agent,
    required String session,
    required Map<String, dynamic> reply,
  }) {
    final raw = _readRawDiskMapSync(strict: true);
    final sessions = raw['chatSessions'];
    if (sessions is! List || !sessions.whereType<Map>().any(
      (row) => row['id'] == session && (row['agentId'] ?? 'ox') == agent,
    )) {
      return false;
    }
    final allMessages = raw['chatMessages'];
    if (allMessages != null && allMessages is! Map) return false;
    final messages = Map<String, dynamic>.from(allMessages as Map? ?? const {});
    final existing = messages[session];
    if (existing != null && existing is! List) return false;
    final rows = existing as List? ?? const [];
    if (rows.whereType<Map>().any(
      (row) => row['id'] == reply['id'] || row['id'] == reply['turnId'],
    )) {
      return false;
    }
    _ensureDiskStateInitializedSync(raw);
    messages[session] = [...rows, reply];
    _commitChatFields(raw, {'chatMessages': messages});
    return true;
  }

  void saveChatQuoteSync(String session, {String? previous, Map<String, dynamic>? next,
      Map<String, dynamic> chat = const {}}) {
    final lockFile = File('$_filePath.quote.lock');
    lockFile.parent.createSync(recursive: true);
    final guard = lockFile.openSync(mode: FileMode.append);
    try {
      guard.lockSync(FileLock.exclusive);
      final raw = _readRawDiskMapSync(strict: true);
      _ensureDiskStateInitializedSync(raw);
      final quotes = Map<String, dynamic>.from(raw['chatQuoteDrafts'] as Map? ?? const {});
      final current = quotes[session];
      if ((current is Map ? current['selection'] : null) != previous) {
        throw StateError('此会话的引用已在另一处更改。');
      }
      if (next == null) {
        quotes.remove(session);
      } else {
        quotes[session] = next;
      }
      _commitChatFields(raw, {...chat, 'chatQuoteDrafts': quotes});
    } finally {
      guard.closeSync();
    }
  }

  void _commitChatFields(Map<String, dynamic> raw, Map<String, dynamic> chat) {
    final fields = <String, dynamic>{
      for (final entry in chat.entries)
        if ((entry.value != null || raw.containsKey(entry.key)) &&
            (!OxStateSecretCodec.deepEquals(raw[entry.key], entry.value) ||
                !OxStateSecretCodec.deepEquals(_committedLogicalBase[entry.key], entry.value)))
          entry.key: OxStateSecretCodec.deepCopyValue(entry.value),
    };
    raw.addAll(fields);
    _writeAtomicSync(raw);
    final revision = ++_revision;
    for (final entry in fields.entries) {
      _committedLogicalBase[entry.key] = entry.value;
      _keyRevision[entry.key] = revision;
    }
  }

  /// 读取供备份导出的磁盘状态副本：保留设备绑定密文，剥离任何未加密明文，不解封密文。
  ///
  /// 归档会话的原文在冷库里，导出前并回 `chatMessages`，避免备份缺段。
  Map<String, dynamic> loadForBackupExportSync() {
    final raw = _readRawDiskMapSync();
    if (raw.isEmpty) return <String, dynamic>{};
    final state = OxStateSecretCodec.sanitizeForBackupExport(raw);
    final archive = archiveForBackup;
    return archive == null ? state : archive.rehydrateForExport(state);
  }

  /// 异步保存状态：若有明文凭据，必须先完成原生加密，再原子落盘，失败直接抛错且不覆盖旧数据。
  Future<void> save(Map<String, dynamic> state) {
    return saveConfirmed(state);
  }

  /// 事务型保存确认：所有新增、修改或待迁移的凭据必须经原生 Keystore 加密成功且原子写盘后才返回。
  ///
  /// 加密等待期间若有较新的同步偏好或草稿写入，按顶层键版本号合并保留新状态；
  /// 任一环节失败时保留既有已提交密文与磁盘原文件不变，并抛出异常供上层阻断保存确认。
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const <String>{},
  }) {
    return _saveConfirmed(state, deletedSlots: deletedSlots);
  }

  /// 工具设置按写盘时的注册表合并；仅在凭据加密与原子写入都成功后发布。
  Future<void> saveToolRegistryConfirmed(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function() registryAtCommit,
    required void Function() publish,
  }) => _saveConfirmed(
    state,
    liveField: (key: 'toolRegistry', value: registryAtCommit),
    publish: publish,
  );

  Future<void> saveMcpServersConfirmed(
    Map<String, dynamic> state, {
    required Set<String> deletedSlots,
    required List<Map<String, dynamic>> Function() serversAtCommit,
    required void Function() publish,
  }) => _saveConfirmed(
    state,
    deletedSlots: deletedSlots,
    liveField: (key: 'mcpServers', value: serversAtCommit),
    publish: publish,
  );

  Future<void> saveCustomVaultConfirmed(
    Map<String, dynamic> state, {
    required Set<String> deletedSlots,
    required List<Map<String, dynamic>> Function() entriesAtCommit,
    required void Function() publish,
  }) => _saveConfirmed(
    state,
    deletedSlots: deletedSlots,
    liveField: (key: 'customVaultEntries', value: entriesAtCommit),
    publish: publish,
  );

  Future<void> saveTerminalHistoryConfirmed(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function() historyAtCommit,
    required void Function() publish,
  }) => _saveConfirmed(
    state,
    liveField: (key: 'terminalHistory', value: historyAtCommit),
    publish: publish,
  );

  Future<void> saveSkillsConfirmed(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function() skillsAtCommit,
    required void Function() publish,
  }) => _saveConfirmed(
    state,
    liveField: (key: 'skillStore', value: skillsAtCommit),
    publish: publish,
  );

  Future<void> saveWorkspaceConfirmed(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function() workspaceAtCommit,
    required void Function() publish,
  }) => _saveConfirmed(
    state,
    liveField: (key: 'workspaceStore', value: workspaceAtCommit),
    publish: publish,
  );

  Future<void> _saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const <String>{},
    ({String key, Object? Function() value})? liveField,
    void Function()? publish,
    Map<String, dynamic>? migrationBase,
  }) {
    _ensureDiskStateInitializedSync();
    final snapshot = OxStateSecretCodec.deepCopyMap(state)
      ..remove(groupConversationsKey);
    final enqueueRev = ++_revision;

    final changedKeysAtEnqueue = <String>{
      for (final key in snapshot.keys)
        if (!_committedLogicalBase.containsKey(key) ||
            !OxStateSecretCodec.deepEquals(
              _committedLogicalBase[key],
              snapshot[key],
            ))
          key,
    };
    final removedKeysAtEnqueue = <String>{
      for (final key in _committedLogicalBase.keys)
        if (key != groupConversationsKey && !snapshot.containsKey(key)) key,
    };

    return _enqueueSerial<void>(() async {
      final extracted = OxStateSecretCodec.extractSlots(snapshot);
      final toWrap = <String, String>{};

      for (final entry in _legacyUnmigratedOnDisk.entries) {
        if (deletedSlots.contains(entry.key)) continue;
        final cached = _wrappedCache[entry.key];
        if (cached != null && cached.plaintext == entry.value) continue;
        if (entry.value.isNotEmpty) {
          toWrap[entry.key] = entry.value;
        }
      }

      for (final entry in extracted.entries) {
        final slot = entry.key;
        final val = entry.value;
        if (deletedSlots.contains(slot) || val.isEmpty) continue;
        if (isOxVaultWrapped(val)) continue;
        final cached = _wrappedCache[slot];
        if (cached != null && cached.plaintext == val) continue;
        toWrap[slot] = val;
      }

      Map<String, String> wrappedBatch = const <String, String>{};
      if (toWrap.isNotEmpty) {
        try {
          wrappedBatch = await _vault.wrapBatch(toWrap);
        } catch (e) {
          _lastQueueError = e;
          _setVaultError(_formatVaultError(e));
          rethrow;
        }
      }
      if (migrationBase != null && toWrap.entries.any((entry) {
        final value = wrappedBatch[entry.key];
        return value == null || !isOxVaultWrapped(value);
      })) {
        throw StateError('旧版凭据尚未保存，请重试。');
      }

      // 将本次确认快照与加密等待期间可能到达的较新修订按顶层键版本合并。
      final mergedLogical = OxStateSecretCodec.deepCopyMap(_committedLogicalBase);
      for (final key in removedKeysAtEnqueue) {
        if ((_keyRevision[key] ?? 0) <= enqueueRev) {
          mergedLogical.remove(key);
        }
      }
      for (final key in changedKeysAtEnqueue) {
        if ((_keyRevision[key] ?? 0) <= enqueueRev) {
          mergedLogical[key] = OxStateSecretCodec.deepCopyValue(snapshot[key]);
        }
      }
      for (final key in snapshot.keys) {
        if (!mergedLogical.containsKey(key) &&
            (_keyRevision[key] ?? 0) <= enqueueRev) {
          mergedLogical[key] = OxStateSecretCodec.deepCopyValue(snapshot[key]);
        }
      }

      if (liveField != null) {
        mergedLogical[liveField.key] = liveField.value();
      }

      final tempCache =
          Map<String, ({String plaintext, String wrapped})>.of(_wrappedCache);
      for (final entry in wrappedBatch.entries) {
        final plain = toWrap[entry.key] ?? '';
        if (plain.isNotEmpty && entry.value.isNotEmpty) {
          tempCache[entry.key] = (plaintext: plain, wrapped: entry.value);
        }
      }

      final mergedSlots = OxStateSecretCodec.extractSlots(mergedLogical);
      final nextCommitted = Map<String, String>.of(_committedWrapped);
      for (final slot in deletedSlots) {
        if ((_slotRevision[slot] ?? 0) <= enqueueRev) {
          nextCommitted.remove(slot);
        }
      }
      for (final entry in mergedSlots.entries) {
        final slot = entry.key;
        final val = entry.value;
        if (deletedSlots.contains(slot) &&
            (_slotRevision[slot] ?? 0) <= enqueueRev) {
          nextCommitted.remove(slot);
          continue;
        }
        if (val.isEmpty) {
          if (!_pendingUnlockSlots.contains(slot) &&
              !_corruptedSlots.containsKey(slot) &&
              !_slotWrapPending.contains(slot)) {
            nextCommitted.remove(slot);
          }
        } else if (isOxVaultWrapped(val)) {
          nextCommitted[slot] = val;
        } else if (tempCache[slot]?.plaintext == val) {
          nextCommitted[slot] = tempCache[slot]!.wrapped;
        }
      }

      final diskState = OxStateSecretCodec.buildDiskSafeState(
        mergedLogical,
        resolveDiskValue: (slot, current) {
          if (deletedSlots.contains(slot) &&
              (_slotRevision[slot] ?? 0) <= enqueueRev) {
            return '';
          }
          if (isOxVaultWrapped(current)) return current;
          return nextCommitted[slot] ?? '';
        },
      );

      try {
        if (migrationBase != null &&
            !OxStateSecretCodec.deepEquals(migrationBase, _readMigrationTarget())) {
          throw StateError('应用状态已更新，请在下次启动时接续导入。');
        }
        _writeAtomicSync(diskState);
      } catch (e) {
        _lastQueueError = e;
        rethrow;
      }

      // 加密与原子写盘均已成功，统一提交内存态。
      _wrappedCache
        ..clear()
        ..addAll(tempCache);
      _committedWrapped
        ..clear()
        ..addAll(nextCommitted);

      for (final key in removedKeysAtEnqueue) {
        if ((_keyRevision[key] ?? 0) <= enqueueRev) {
          _keyRevision[key] = enqueueRev;
        }
      }
      for (final key in changedKeysAtEnqueue) {
        if ((_keyRevision[key] ?? 0) <= enqueueRev) {
          _keyRevision[key] = enqueueRev;
        }
      }
      _committedLogicalBase
        ..clear()
        ..addAll(mergedLogical);

      for (final slot in deletedSlots) {
        if ((_slotRevision[slot] ?? 0) <= enqueueRev) {
          _slotRevision[slot] = enqueueRev;
          _legacyUnmigratedOnDisk.remove(slot);
          _sessionUnpersistedSecrets.remove(slot);
          _slotWrapPending.remove(slot);
          _wrappedCache.remove(slot);
          _unlockedSecrets.remove(slot);
          _pendingUnlockSlots.remove(slot);
          _corruptedSlots.remove(slot);
        }
      }

      for (final slot in wrappedBatch.keys) {
        _legacyUnmigratedOnDisk.remove(slot);
      }
      if (_legacyUnmigratedOnDisk.isEmpty) {
        _migrationFailed = false;
      }

      for (final entry in mergedSlots.entries) {
        final slot = entry.key;
        final val = entry.value;
        if (deletedSlots.contains(slot) &&
            (_slotRevision[slot] ?? 0) <= enqueueRev) {
          continue;
        }
        if (val.isNotEmpty && !isOxVaultWrapped(val)) {
          if (_wrappedCache[slot]?.plaintext == val &&
              _committedWrapped[slot] == _wrappedCache[slot]?.wrapped) {
            _unlockedSecrets[slot] = val;
            _sessionUnpersistedSecrets.remove(slot);
            _slotWrapPending.remove(slot);
            _pendingUnlockSlots.remove(slot);
            _corruptedSlots.remove(slot);
            if ((_slotRevision[slot] ?? 0) < enqueueRev) {
              _slotRevision[slot] = enqueueRev;
            }
          }
        } else if (val.isEmpty &&
            !_pendingUnlockSlots.contains(slot) &&
            !_corruptedSlots.containsKey(slot) &&
            !_slotWrapPending.contains(slot)) {
          _unlockedSecrets.remove(slot);
          _sessionUnpersistedSecrets.remove(slot);
          _wrappedCache.remove(slot);
        }
      }

      _lastQueueError = null;
      if (liveField != null) {
        _keyRevision[liveField.key] = ++_revision;
        publish!();
      }
      _refreshVaultErrorFromCorrupted();
    });
  }

  /// 同步删除指定凭据槽位并保存状态；内部委托 [saveSync] 以保持测试子类覆写行为一致。
  void deleteSlotsSync(Set<String> deletedSlots, Map<String, dynamic> state) {
    if (deletedSlots.isEmpty) {
      saveSync(state);
      return;
    }
    _pendingSyncDeletedSlots.addAll(deletedSlots);
    try {
      saveSync(state);
    } finally {
      _pendingSyncDeletedSlots.clear();
    }
  }

  /// 同步保存普通偏好，并将任何未加密的新凭据送入串行异步加密队列。
  ///
  /// 规则：
  /// - 新明文绝不写入磁盘或 `.tmp`，既有已提交 `ox1:` 密文不被空串覆盖；
  /// - 若原磁盘文件含有尚未完成迁移的历史明文凭据：迁移失败时拒绝覆盖原文件并抛出
  ///   [OxVaultException]，迁移进行中则延迟整次写盘至异步加密完成后统一原子写入。
  void saveSync(Map<String, dynamic> state) {
    _ensureDiskStateInitializedSync();
    _ensureStateWritable();
    final deletedSlots = Set<String>.of(_pendingSyncDeletedSlots);
    final snapshot = OxStateSecretCodec.deepCopyMap(state)
      ..remove(groupConversationsKey);
    final syncRev = ++_revision;

    final removedKeys = <String>[
      for (final key in _committedLogicalBase.keys)
        if (key != groupConversationsKey && !snapshot.containsKey(key)) key,
    ];
    for (final key in removedKeys) {
      _committedLogicalBase.remove(key);
      _keyRevision[key] = syncRev;
    }
    for (final entry in snapshot.entries) {
      final key = entry.key;
      if (!_committedLogicalBase.containsKey(key) ||
          !OxStateSecretCodec.deepEquals(
            _committedLogicalBase[key],
            entry.value,
          )) {
        _committedLogicalBase[key] =
            OxStateSecretCodec.deepCopyValue(entry.value);
        _keyRevision[key] = syncRev;
      }
    }

    for (final slot in deletedSlots) {
      _slotRevision[slot] = syncRev;
      _legacyUnmigratedOnDisk.remove(slot);
      _sessionUnpersistedSecrets.remove(slot);
      _slotWrapPending.remove(slot);
      _committedWrapped.remove(slot);
      _wrappedCache.remove(slot);
      _unlockedSecrets.remove(slot);
      _pendingUnlockSlots.remove(slot);
      _corruptedSlots.remove(slot);
    }

    final extracted = OxStateSecretCodec.extractSlots(snapshot);

    // 若原文件仍存在尚未完成加密迁移的旧明文凭据，绝不能用空串覆盖原文件，也不能向 .tmp 写明文。
    if (_legacyUnmigratedOnDisk.isNotEmpty) {
      for (final entry in extracted.entries) {
        final slot = entry.key;
        final val = entry.value;
        if (deletedSlots.contains(slot)) continue;
        if (val.isNotEmpty &&
            !isOxVaultWrapped(val) &&
            _legacyUnmigratedOnDisk[slot] != val) {
          _slotRevision[slot] = syncRev;
          _sessionUnpersistedSecrets[slot] = val;
        }
      }
      if (_migrationFailed) {
        final err = OxVaultException(
          _lastVaultError ?? '旧版明文凭据尚未完成安全迁移，已拒绝覆盖原持久化文件',
          code: 'LEGACY_MIGRATION_PENDING',
        );
        _lastQueueError = err;
        _setVaultError(err.message);
        throw err;
      }
      if (!_migrationScheduled) {
        _migrationScheduled = true;
        unawaited(
          initializeVault().whenComplete(() {
            _migrationScheduled = false;
          }),
        );
      }
      return;
    }

    final pendingWrap = <String, String>{};
    for (final entry in extracted.entries) {
      final slot = entry.key;
      final val = entry.value;
      if (deletedSlots.contains(slot)) continue;

      if (val.isEmpty) {
        if (!_pendingUnlockSlots.contains(slot) &&
            !_corruptedSlots.containsKey(slot) &&
            !_slotWrapPending.contains(slot)) {
          _slotRevision[slot] = syncRev;
          _sessionUnpersistedSecrets.remove(slot);
          _committedWrapped.remove(slot);
          _wrappedCache.remove(slot);
          _unlockedSecrets.remove(slot);
        }
        continue;
      }

      if (isOxVaultWrapped(val)) {
        _slotRevision[slot] = syncRev;
        _sessionUnpersistedSecrets.remove(slot);
        _slotWrapPending.remove(slot);
        _committedWrapped[slot] = val;
        continue;
      }

      final cached = _wrappedCache[slot];
      if (cached != null && cached.plaintext == val) {
        _slotRevision[slot] = syncRev;
        _sessionUnpersistedSecrets.remove(slot);
        _slotWrapPending.remove(slot);
        _committedWrapped[slot] = cached.wrapped;
        _unlockedSecrets[slot] = val;
        _pendingUnlockSlots.remove(slot);
        _corruptedSlots.remove(slot);
      } else {
        final alreadyFailedSameValue = _sessionUnpersistedSecrets[slot] == val &&
            _lastVaultError != null &&
            !_slotWrapPending.contains(slot);
        _slotRevision[slot] = syncRev;
        _sessionUnpersistedSecrets[slot] = val;
        if (!alreadyFailedSameValue) {
          _slotWrapPending.add(slot);
          pendingWrap[slot] = val;
        }
      }
    }

    final syncDiskState = OxStateSecretCodec.buildDiskSafeState(
      _committedLogicalBase,
      resolveDiskValue: (slot, current) {
        if (deletedSlots.contains(slot)) return '';
        if (isOxVaultWrapped(current)) return current;
        return _committedWrapped[slot] ?? '';
      },
    );

    _writeAtomicSync(syncDiskState);
    if (deletedSlots.isNotEmpty) {
      _refreshVaultErrorFromCorrupted();
    }

    if (pendingWrap.isNotEmpty) {
      _enqueueBackgroundWrap(pendingWrap, syncRev);
    }
  }

  /// 导入合并后的备份数据：
  /// - 空凭据不覆盖本机已有有效凭据；
  /// - 同设备可解封的 `ox1:` 密文正常恢复；
  /// - 跨设备或损坏的 `ox1:` 密文不覆盖本机有效凭据（无本机凭据则置空并记录告警）；
  /// - 旧版备份中的明文凭据先经 Keystore 加密后再原子落盘。
  Future<OxVaultImportResult> importMergedState(
    Map<String, dynamic> mergedState, {
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) => _importMergedState(mergedState, reviewAtCommit: reviewAtCommit,
    reconcilePreferences: reconcilePreferences);

  Future<OxVaultImportResult> importWithWorkspace(
    Map<String, dynamic> mergedState, {
    required Map<String, dynamic> Function(Object?) workspaceAtCommit,
    required void Function(Map<String, dynamic>) publishWorkspace,
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) => _importMergedState(
    mergedState,
    workspaceAtCommit: workspaceAtCommit,
    publishWorkspace: publishWorkspace,
    reviewAtCommit: reviewAtCommit,
    reconcilePreferences: reconcilePreferences,
  );

  Future<OxVaultImportResult> importWithWaifuRules(
    Map<String, dynamic> mergedState, {
    required void Function(Map<String, dynamic>) stageRules,
    Map<String, dynamic> Function(Object?)? workspaceAtCommit,
    void Function(Map<String, dynamic>)? publishWorkspace,
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) => _importMergedState(
    mergedState,
    stageRules: stageRules,
    workspaceAtCommit: workspaceAtCommit,
    publishWorkspace: publishWorkspace,
    reviewAtCommit: reviewAtCommit,
    reconcilePreferences: reconcilePreferences,
  );

  /// 主状态先提交待恢复的规则。全部文件写入完成后清除记录；中断时可在下次启动继续。
  int recoverWaifuRulesSync(OxWaifuStore store, {String? owner}) {
    final raw = _readRawDiskMapSync(strict: true);
    final pending = raw[OxBackupWaifu.pendingKey];
    if (pending == null) return 0;
    _ensureDiskStateInitializedSync(raw);
    final completed = <String>{};
    try {
      return OxBackupWaifu.recover(raw, store, owner: owner, completed: completed.add);
    } finally {
      if (completed.isNotEmpty) {
        _acknowledgeWaifuFiles(pending['files'] as Map, completed);
      }
    }
  }

  void _acknowledgeWaifuFiles(Map expected, Set<String> completed) {
    final latest = _readRawDiskMapSync(strict: true);
    final current = latest[OxBackupWaifu.pendingKey];
    if (current is! Map || current['files'] is! Map) return;
    final files = current['files'] as Map;
    final before = files.length;
    files.removeWhere((id, value) => completed.contains(id) && expected[id] == value);
    if (files.length == before) return;
    if (files.isEmpty) latest.remove(OxBackupWaifu.pendingKey);
    _writeAtomicSync(latest);
    if (files.isEmpty) {
      _committedLogicalBase.remove(OxBackupWaifu.pendingKey);
    } else {
      _committedLogicalBase[OxBackupWaifu.pendingKey] = current;
    }
    _keyRevision[OxBackupWaifu.pendingKey] = ++_revision;
  }

  Future<OxVaultImportResult> _importMergedState(
    Map<String, dynamic> mergedState, {
    void Function(Map<String, dynamic>)? stageRules,
    Map<String, dynamic> Function(Object?)? workspaceAtCommit,
    void Function(Map<String, dynamic>)? publishWorkspace,
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) {
    _ensureDiskStateInitializedSync();
    final snapshot = OxStateSecretCodec.deepCopyMap(mergedState);
    final importRev = ++_revision;

    return _enqueueSerial<OxVaultImportResult>(() async {
      await _unlockAndMigrateOnDisk();

      final deletedSlots = <String>{};
      final previousServers = _committedLogicalBase['mcpServers'], incomingServers = snapshot['mcpServers'];
      if (previousServers is List && incomingServers is List) {
        final old = {for (final s in previousServers.whereType<Map>()) s['id']: s};
        for (final s in incomingServers.whereType<Map>()) {
          final previous = old[s['id']];
          if (previous != null && !OxMcpServerConfig.sameStoredTarget(s, previous)) {
            deletedSlots.addAll(OxStateSecretCodec.slotsForMcpServer(s['id'].toString()));
          } else if (previous != null && !OxMcpServerConfig.sameStoredOAuthBinding(s, previous)) {
            deletedSlots.add(OxStateSecretCodec.mcpOAuthSlot(s['id'].toString()));
          }
        }
      }
      final incomingSlots = OxStateSecretCodec.extractSlots(snapshot)..removeWhere((key, _) => deletedSlots.contains(key));
      final wrappedToVerify = <String, String>{};
      final plainToWrap = <String, String>{};

      for (final entry in _legacyUnmigratedOnDisk.entries) {
        if (!deletedSlots.contains(entry.key) && entry.value.isNotEmpty) {
          plainToWrap[entry.key] = entry.value;
        }
      }

      for (final entry in incomingSlots.entries) {
        final slot = entry.key;
        final val = entry.value;
        if (val.isEmpty) continue;
        if (isOxVaultWrapped(val)) {
          wrappedToVerify[slot] = val;
        } else {
          plainToWrap[slot] = val;
        }
      }

      var skippedCount = 0;
      final verifiedWrapped = <String, String>{};
      final verifiedPlain = <String, String>{};

      if (wrappedToVerify.isNotEmpty) {
        final unwrapped = await _vault.unwrapBatch(wrappedToVerify);
        for (final entry in unwrapped.entries) {
          final slot = entry.key;
          final item = entry.value;
          if (item.status == OxUnwrapStatus.ok) {
            verifiedWrapped[slot] = wrappedToVerify[slot]!;
            verifiedPlain[slot] = item.value;
          } else if (item.status == OxUnwrapStatus.corrupted) {
            skippedCount += 1;
          }
        }
      }

      if (plainToWrap.isNotEmpty) {
        final newlyWrapped = await _vault.wrapBatch(plainToWrap);
        for (final entry in newlyWrapped.entries) {
          verifiedWrapped[entry.key] = entry.value;
          verifiedPlain[entry.key] = plainToWrap[entry.key]!;
        }
      }

      // Agent 工具可在凭据校验期间保存文件。按提交时的工作区合并，再一次写入整份归档。
      const workspaceKey = 'workspaceStore';
      final latestWorkspace = _committedLogicalBase[workspaceKey];
      final workspace = workspaceAtCommit?.call(latestWorkspace);
      if (workspace != null) {
        snapshot[workspaceKey] = workspace;
      } else if (!snapshot.containsKey(workspaceKey) || (_keyRevision[workspaceKey] ?? 0) > importRev) {
        if (_committedLogicalBase.containsKey(workspaceKey)) {
          snapshot[workspaceKey] = latestWorkspace;
        } else {
          snapshot.remove(workspaceKey);
        }
      }

      if (!snapshot.containsKey(groupConversationsKey) ||
          (_keyRevision[groupConversationsKey] ?? 0) > importRev) {
        if (_committedLogicalBase.containsKey(groupConversationsKey)) {
          snapshot[groupConversationsKey] =
              _committedLogicalBase[groupConversationsKey];
        } else {
          snapshot.remove(groupConversationsKey);
        }
      }

      reviewAtCommit?.call();
      stageRules?.call(snapshot);
      final nextCommitted = Map<String, String>.of(_committedWrapped)..removeWhere((key, _) => deletedSlots.contains(key));
      final nextUnlocked = Map<String, String>.of(_unlockedSecrets)..removeWhere((key, _) => deletedSlots.contains(key));

      for (final entry in incomingSlots.entries) {
        final slot = entry.key;
        final val = entry.value;
        if (verifiedWrapped.containsKey(slot)) {
          nextCommitted[slot] = verifiedWrapped[slot]!;
          nextUnlocked[slot] = verifiedPlain[slot]!;
        } else if (val.isEmpty || isOxVaultWrapped(val)) {
          // 备份中为空串或为无法解封的跨设备密文：若本机已有有效凭据则保留本机凭据，否则置空。
          if (!_committedWrapped.containsKey(slot) ||
              _corruptedSlots.containsKey(slot)) {
            nextCommitted.remove(slot);
            nextUnlocked.remove(slot);
          }
        }
      }

      final diskState = OxStateSecretCodec.buildDiskSafeState(
        snapshot,
        resolveDiskValue: (slot, _) => nextCommitted[slot] ?? '',
      );
      _writeAtomicSync(diskState, beforeWrite: reconcilePreferences == null ? null : () {
        reconcilePreferences(diskState, _readRawDiskMapSync(strict: true));
      });
      final commitRevision = ++_revision;
      for (final slot in incomingSlots.keys) {
        _slotRevision[slot] = commitRevision;
        if (!verifiedWrapped.containsKey(slot)) continue;
        _wrappedCache[slot] = (
          plaintext: verifiedPlain[slot]!,
          wrapped: verifiedWrapped[slot]!,
        );
        _legacyUnmigratedOnDisk.remove(slot);
        _sessionUnpersistedSecrets.remove(slot);
        _slotWrapPending.remove(slot);
        _corruptedSlots.remove(slot);
        _pendingUnlockSlots.remove(slot);
      }
      for (final slot in deletedSlots) {
        _wrappedCache.remove(slot);
        _legacyUnmigratedOnDisk.remove(slot);
        _sessionUnpersistedSecrets.remove(slot);
        _slotWrapPending.remove(slot);
        _corruptedSlots.remove(slot);
        _pendingUnlockSlots.remove(slot);
        _slotRevision[slot] = commitRevision;
      }

      _committedWrapped
        ..clear()
        ..addAll(nextCommitted);
      _unlockedSecrets
        ..clear()
        ..addAll(nextUnlocked);
      if (_legacyUnmigratedOnDisk.isEmpty) {
        _migrationFailed = false;
      }

      final hydratedLogical = OxStateSecretCodec.hydrateLogicalState(
        diskState,
        resolveMemoryValue: (slot, _) => _unlockedSecrets[slot] ?? '',
      );
      _committedLogicalBase
        ..clear()
        ..addAll(hydratedLogical);
      for (final key in hydratedLogical.keys) {
        _keyRevision[key] = commitRevision;
      }
      if (workspace != null) publishWorkspace!(workspace);
      _lastQueueError = null;

      String? warning;
      if (skippedCount > 0) {
        warning = '备份中含 $skippedCount 项其他设备绑定或损坏的密文凭据，已保留本机凭据，其余项需重新填写。';
        _setVaultError(warning);
      } else {
        _refreshVaultErrorFromCorrupted();
      }
      return OxVaultImportResult(
        skippedUnreadableSecrets: skippedCount,
        warningMessage: warning,
        missingCredentialSlots: Set.unmodifiable(
          wrappedToVerify.keys.where((slot) => !nextCommitted.containsKey(slot)),
        ),
      );
    });
  }

  /// 检查主文件后再回收中断的写入。主文件不可用时保留恢复候选。
  Future<void> discardInterruptedWrite() async {
    discardInterruptedWriteSync();
  }

  /// 回收本轮导入新建的图片，保护其他提交已经引用或替换的原件。
  void discardUnreferencedBackupImages(
    Map<String, FileStat> created,
    Iterable<String> activePaths,
  ) {
    if (created.isEmpty || stateUnavailable) return;
    try {
      _withStateCommitLock(() {
        final candidates = created.keys.toSet()..removeAll(activePaths);
        void retainReferenced(Object? value) {
          if (candidates.isEmpty) return;
          switch (value) {
            case String path:
              candidates.remove(path.startsWith('image:') ? path.substring(6) : path);
            case List items:
              items.forEach(retainReferenced);
            case Map entries:
              entries.values.forEach(retainReferenced);
          }
        }

        retainReferenced(_readRawDiskMapSync(strict: true));
        for (final path in candidates) {
          final file = File(path);
          try {
            if (FileSystemEntity.typeSync(file.parent.path, followLinks: false) !=
                    FileSystemEntityType.directory ||
                FileSystemEntity.typeSync(path, followLinks: false) !=
                    FileSystemEntityType.file) {
              continue;
            }
            final current = file.statSync();
            final original = created[path]!;
            if (current.size == original.size && current.modified == original.modified &&
                current.changed == original.changed) {
              file.deleteSync();
            }
          } on FileSystemException {
            // 继续回收同一轮的其他图片。
          }
        }
      });
    } on FileSystemException {
      // 无法读取引用时保留原件和导入错误。
    } on FormatException {
      // 损坏的主状态由恢复入口处理。
    }
  }

  void discardInterruptedWriteSync() {
    _inspectStateOnDisk();
    if (stateUnavailable || _interruptedWriteFiles().isEmpty) return;
    try {
      _withStateCommitLock(() {
        _inspectStateOnDisk();
        if (stateUnavailable) return;
        for (final file in _interruptedWriteFiles()) {
          try {
            file.deleteSync();
          } on FileSystemException {
            // 文件可能已被清理，仍可以读取已提交的状态。
          }
        }
      });
    } on FileSystemException {
      // 只读目录仍可加载现有的主文件。
    }
  }

  void _inspectStateOnDisk() {
    final targetType = FileSystemEntity.typeSync(_filePath, followLinks: false);
    if (targetType == FileSystemEntityType.notFound) {
      _stateNeedsRecovery = _interruptedWriteFiles().any(
        (file) => _readStateCandidate(file) != null,
      );
      return;
    }
    try {
      OxNamedDesktopChatState.decode(_readDiskDocumentSync());
      _stateNeedsRecovery = false;
    } on OxNamedDesktopChatStateException {
      _legacyTargetUnavailable = true;
      _stateNeedsRecovery = true;
    } on FileSystemException {
      _stateNeedsRecovery = true;
    } on FormatException {
      _stateNeedsRecovery = true;
    }
  }

  List<File> _interruptedWriteFiles() {
    final target = File(_filePath);
    final filename = target.uri.pathSegments.last;
    try {
      return [
        for (final entity in target.parent.listSync(followLinks: false))
          if (entity is File &&
              entity.uri.pathSegments.last.startsWith('$filename.') &&
              entity.path.endsWith(_tempSuffix))
            entity,
      ];
    } on PathNotFoundException {
      return const [];
    } on FileSystemException {
      return const [];
    }
  }

  ({Map<String, dynamic> document, Digest digest, DateTime modified})?
      _readStateCandidate(File file) {
    try {
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      final bytes = file.readAsBytesSync();
      final document = _decodeDiskDocument(utf8.decode(bytes));
      OxStateSecretCodec.assertNoPlaintextSecrets(
        OxNamedDesktopChatState.decode(document),
      );
      return (
        document: document,
        digest: sha256.convert(bytes),
        modified: file.lastModifiedSync(),
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on OxVaultException {
      return null;
    }
  }

  List<OxStateRecoveryCandidate> stateRecoveryCandidates() {
    if (!_stateNeedsRecovery) return const [];
    final candidates = [
      for (final file in _interruptedWriteFiles())
        if (_readStateCandidate(file) case final candidate?)
          OxStateRecoveryCandidate._(
            file.path,
            file.uri.pathSegments.last,
            candidate.modified,
            candidate.digest,
          ),
    ];
    candidates.sort((a, b) {
      final byTime = b.modified.compareTo(a.modified);
      return byTime == 0 ? a.name.compareTo(b.name) : byTime;
    });
    return candidates;
  }

  /// 保留原主文件，明确选择候选后再恢复。调用方随后重新打开状态服务。
  void restoreStateCandidate(OxStateRecoveryCandidate selected) {
    _withStateCommitLock(() {
      _inspectStateOnDisk();
      if (!_stateNeedsRecovery) {
        throw StateError('主文件已经可以读取，请重试。');
      }
      if (!_interruptedWriteFiles().any((file) => file.path == selected._path)) {
        throw StateError('恢复文件已移动，请重试。');
      }
      final candidate = _readStateCandidate(File(selected._path));
      if (candidate == null || candidate.digest != selected._digest) {
        throw StateError('恢复文件已变化，请重新选择。');
      }
      final target = File(_filePath);
      final targetType = FileSystemEntity.typeSync(_filePath, followLinks: false);
      if (targetType != FileSystemEntityType.notFound &&
          targetType != FileSystemEntityType.file) {
        throw FileSystemException('无法保留原主文件。', _filePath);
      }
      final archive = target.parent.createTempSync('.ox-state-recovery-');
      File? archived;
      try {
        if (targetType == FileSystemEntityType.file) {
          archived = target.renameSync(
            '${archive.path}/${target.uri.pathSegments.last}',
          );
        }
        _replaceStateFileSync(candidate.document);
      } catch (_) {
        if (archived != null &&
            FileSystemEntity.typeSync(_filePath, followLinks: false) ==
                FileSystemEntityType.notFound) {
          archived.renameSync(_filePath);
        }
        rethrow;
      }
      for (final file in _interruptedWriteFiles()) {
        try {
          file.renameSync('${archive.path}/${file.uri.pathSegments.last}');
        } on FileSystemException {
          // 已恢复的状态仍可用，保留未能移入存档的文件。
        }
      }
    });
  }

  // ---------------------------------------------------------------- 内部实现

  void _ensureDiskStateInitializedSync([Map<String, dynamic>? existing]) {
    if (_diskInitialized) return;
    _diskInitialized = true;
    final raw = existing ?? _readRawDiskMapSync();
    if (raw.isEmpty) return;

    final diskSlots = OxStateSecretCodec.extractSlots(raw);
    for (final entry in diskSlots.entries) {
      final slot = entry.key;
      final val = entry.value;
      if (val.isEmpty) continue;
      if (isOxVaultWrapped(val)) {
        _committedWrapped[slot] = val;
        if (!_unlockedSecrets.containsKey(slot) &&
            !_corruptedSlots.containsKey(slot)) {
          _pendingUnlockSlots.add(slot);
        }
      } else {
        _legacyUnmigratedOnDisk[slot] = val;
        _unlockedSecrets[slot] = val;
      }
    }

    final hydrated = _hydrateFromDiskMap(raw, scheduleMigrationIfNeeded: false);
    if (_committedLogicalBase.isEmpty) {
      _committedLogicalBase.addAll(hydrated);
    }
  }

  Future<T> _enqueueSerial<T>(Future<T> Function() task) {
    final completer = Completer<T>();
    final prev = _serialTail;
    late final Future<void> current;
    Future<void> run() async {
      try {
        final value = await task();
        completer.complete(value);
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        if (identical(_serialTail, current)) {
          _serialTail = null;
        }
      }
    }

    current = prev == null ? run() : prev.then((_) => run());
    _serialTail = current;
    return completer.future;
  }

  void _enqueueBackgroundWrap(Map<String, String> pendingWrap, int gen) {
    unawaited(
      _enqueueSerial<void>(() async {
        final activeToWrap = <String, String>{};
        for (final entry in pendingWrap.entries) {
          final slot = entry.key;
          if ((_slotRevision[slot] ?? 0) != gen) continue;
          final cached = _wrappedCache[slot];
          if (cached != null &&
              cached.plaintext == entry.value &&
              _committedWrapped[slot] == cached.wrapped) {
            _sessionUnpersistedSecrets.remove(slot);
            _slotWrapPending.remove(slot);
            continue;
          }
          activeToWrap[slot] = entry.value;
        }
        if (activeToWrap.isEmpty) return;

        Map<String, String> wrapped;
        try {
          wrapped = await _vault.wrapBatch(activeToWrap);
        } catch (e) {
          for (final slot in activeToWrap.keys) {
            if ((_slotRevision[slot] ?? 0) == gen) {
              _slotWrapPending.remove(slot);
            }
          }
          _lastQueueError = e;
          _setVaultError(_formatVaultError(e));
          return;
        }

        var changed = false;
        for (final entry in wrapped.entries) {
          final slot = entry.key;
          final plain = activeToWrap[slot] ?? '';
          if (plain.isNotEmpty && entry.value.isNotEmpty) {
            _wrappedCache[slot] = (plaintext: plain, wrapped: entry.value);
          }
          if ((_slotRevision[slot] ?? 0) != gen) continue;
          _slotWrapPending.remove(slot);
          _sessionUnpersistedSecrets.remove(slot);
          if (plain.isEmpty || entry.value.isEmpty) continue;
          _committedWrapped[slot] = entry.value;
          _unlockedSecrets[slot] = plain;
          _pendingUnlockSlots.remove(slot);
          _corruptedSlots.remove(slot);
          changed = true;
        }
        if (!changed) return;

        final baseState = _committedLogicalBase.isNotEmpty
            ? _committedLogicalBase
            : await _readRawDiskMapAsync();
        if (baseState.isEmpty) return;
        final diskState = OxStateSecretCodec.buildDiskSafeState(
          baseState,
          resolveDiskValue: (slot, current) {
            if (isOxVaultWrapped(current)) return current;
            return _committedWrapped[slot] ?? '';
          },
        );
        try {
          await _writeAtomicAsync(diskState);
          _lastQueueError = null;
          _refreshVaultErrorFromCorrupted();
        } catch (e) {
          _lastQueueError = e;
          _setVaultError('凭据密文写盘失败：$e');
        }
      }),
    );
  }

  Future<void> _unlockAndMigrateOnDisk() async {
    final raw = await _readRawDiskMapAsync();
    _diskInitialized = true;
    if (raw.isEmpty) return;

    final diskSlots = OxStateSecretCodec.extractSlots(raw);
    final wrappedOnDisk = <String, String>{};
    final legacyPlainOnDisk = <String, String>{};

    for (final entry in diskSlots.entries) {
      final slot = entry.key;
      final val = entry.value;
      if (val.isEmpty) continue;
      if (isOxVaultWrapped(val)) {
        _legacyUnmigratedOnDisk.remove(slot);
        _committedWrapped[slot] = val;
        final cached = _wrappedCache[slot];
        if (cached != null &&
            cached.wrapped == val &&
            _unlockedSecrets[slot] == cached.plaintext) {
          _pendingUnlockSlots.remove(slot);
          continue;
        }
        wrappedOnDisk[slot] = val;
      } else {
        legacyPlainOnDisk[slot] = val;
        _legacyUnmigratedOnDisk[slot] = val;
        if (!_sessionUnpersistedSecrets.containsKey(slot)) {
          _unlockedSecrets[slot] = val;
        }
      }
    }

    if (wrappedOnDisk.isNotEmpty) {
      try {
        final unwrapped = await _vault.unwrapBatch(wrappedOnDisk);
        for (final entry in unwrapped.entries) {
          final slot = entry.key;
          final item = entry.value;
          final rawWrapped = wrappedOnDisk[slot]!;
          switch (item.status) {
            case OxUnwrapStatus.ok:
              _unlockedSecrets[slot] = item.value;
              _wrappedCache[slot] =
                  (plaintext: item.value, wrapped: rawWrapped);
              _pendingUnlockSlots.remove(slot);
              _corruptedSlots.remove(slot);
            case OxUnwrapStatus.plaintext:
              _unlockedSecrets[slot] = item.value;
              legacyPlainOnDisk[slot] = item.value;
              _legacyUnmigratedOnDisk[slot] = item.value;
              _pendingUnlockSlots.remove(slot);
              _corruptedSlots.remove(slot);
            case OxUnwrapStatus.empty:
              _unlockedSecrets.remove(slot);
              _pendingUnlockSlots.remove(slot);
              _corruptedSlots.remove(slot);
            case OxUnwrapStatus.corrupted:
              _unlockedSecrets.remove(slot);
              _pendingUnlockSlots.remove(slot);
              _corruptedSlots[slot] = item.error.isEmpty
                  ? '密文损坏或无法由当前设备密钥解封'
                  : item.error;
          }
        }
        _refreshVaultErrorFromCorrupted();
      } catch (e) {
        // Keystore 暂时不可达时保留磁盘原密文与待解封标记，不覆盖为空。
        _pendingUnlockSlots.addAll(wrappedOnDisk.keys);
        _setVaultError(_formatVaultError(e));
      }
    }

    final hydratedDisk = _hydrateFromDiskMap(
      raw,
      scheduleMigrationIfNeeded: false,
    );
    for (final entry in hydratedDisk.entries) {
      if ((_keyRevision[entry.key] ?? 0) == 0) {
        _committedLogicalBase[entry.key] = entry.value;
      }
    }
    if (_committedLogicalBase.isNotEmpty) {
      final refreshedBase = OxStateSecretCodec.hydrateLogicalState(
        _committedLogicalBase,
        resolveMemoryValue: (slot, cur) {
          if (cur.isEmpty && (_slotRevision[slot] ?? 0) == 0) {
            return _unlockedSecrets[slot] ?? '';
          }
          return cur;
        },
      );
      _committedLogicalBase
        ..clear()
        ..addAll(refreshedBase);
    }

    if (legacyPlainOnDisk.isNotEmpty) {
      final toMigrate = <String, String>{
        ...legacyPlainOnDisk,
        for (final entry in _sessionUnpersistedSecrets.entries)
          if (entry.value.isNotEmpty) entry.key: entry.value,
      };
      try {
        final migrated = await _vault.wrapBatch(toMigrate);
        for (final entry in migrated.entries) {
          final slot = entry.key;
          final plain = toMigrate[slot] ?? '';
          if (plain.isNotEmpty && entry.value.isNotEmpty) {
            _committedWrapped[slot] = entry.value;
            _wrappedCache[slot] = (plaintext: plain, wrapped: entry.value);
            _unlockedSecrets[slot] = plain;
            _legacyUnmigratedOnDisk.remove(slot);
            _sessionUnpersistedSecrets.remove(slot);
            _slotWrapPending.remove(slot);
            _pendingUnlockSlots.remove(slot);
            _corruptedSlots.remove(slot);
          }
        }
        _migrationFailed = false;
        final latestRaw = await _readRawDiskMapAsync();
        final mergedBase = <String, dynamic>{
          ...(latestRaw.isEmpty ? raw : latestRaw),
          for (final entry in _committedLogicalBase.entries)
            if ((_keyRevision[entry.key] ?? 0) > 0)
              entry.key: OxStateSecretCodec.deepCopyValue(entry.value),
        };
        final migratedDisk = OxStateSecretCodec.buildDiskSafeState(
          mergedBase,
          resolveDiskValue: (slot, current) {
            if (isOxVaultWrapped(current)) return current;
            return _committedWrapped[slot] ?? '';
          },
        );
        await _writeAtomicAsync(migratedDisk);
        _lastQueueError = null;
        _refreshVaultErrorFromCorrupted();
      } catch (e) {
        // 迁移中断或通道不可用时保留原磁盘文件不动，禁止写新明文或清空旧凭据。
        _migrationFailed = true;
        _lastQueueError = e;
        _setVaultError(_formatVaultError(e));
      }
    }
  }

  Map<String, dynamic> _hydrateFromDiskMap(
    Map<String, dynamic> raw, {
    required bool scheduleMigrationIfNeeded,
  }) {
    _diskInitialized = true;
    var hasLegacyPlaintext = false;
    final hydrated = OxStateSecretCodec.hydrateLogicalState(
      raw,
      resolveMemoryValue: (slot, rawDiskValue) {
        if (rawDiskValue.isEmpty) {
          if (!_slotWrapPending.contains(slot) &&
              !_sessionUnpersistedSecrets.containsKey(slot)) {
            _committedWrapped.remove(slot);
            _unlockedSecrets.remove(slot);
          }
          return _sessionUnpersistedSecrets[slot] ??
              _unlockedSecrets[slot] ??
              '';
        }
        if (isOxVaultWrapped(rawDiskValue)) {
          _legacyUnmigratedOnDisk.remove(slot);
          if (_committedWrapped[slot] != rawDiskValue) {
            _committedWrapped[slot] = rawDiskValue;
            final cached = _wrappedCache[slot];
            if (cached != null && cached.wrapped == rawDiskValue) {
              _unlockedSecrets[slot] = cached.plaintext;
              _pendingUnlockSlots.remove(slot);
            } else {
              _unlockedSecrets.remove(slot);
              if (!_corruptedSlots.containsKey(slot)) {
                _pendingUnlockSlots.add(slot);
              }
            }
          } else if (!_unlockedSecrets.containsKey(slot) &&
              !_corruptedSlots.containsKey(slot)) {
            _pendingUnlockSlots.add(slot);
          }
          return _sessionUnpersistedSecrets[slot] ??
              _unlockedSecrets[slot] ??
              '';
        }
        // 旧版明文字段：内存态立即可用，记录待迁移状态并在后台排入加密迁移队列。
        hasLegacyPlaintext = true;
        _legacyUnmigratedOnDisk[slot] = rawDiskValue;
        _unlockedSecrets[slot] = rawDiskValue;
        return _sessionUnpersistedSecrets[slot] ?? rawDiskValue;
      },
    );

    if (_committedLogicalBase.isEmpty) {
      _committedLogicalBase.addAll(OxStateSecretCodec.deepCopyMap(hydrated));
    }

    if (hasLegacyPlaintext &&
        scheduleMigrationIfNeeded &&
        !_migrationFailed &&
        !_migrationScheduled) {
      _migrationScheduled = true;
      unawaited(
        initializeVault().whenComplete(() {
          _migrationScheduled = false;
        }),
      );
    }
    return hydrated;
  }

  Future<Map<String, dynamic>> _readRawDiskMapAsync() async {
    return _readRawDiskMapSync();
  }

  Map<String, dynamic> _readDiskDocumentSync() {
    return _decodeDiskDocument(File(_filePath).readAsStringSync());
  }

  static Map<String, dynamic> _decodeDiskDocument(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    throw const FormatException('应用状态应为 JSON 对象');
  }

  void _isolateSavedNamedDesktopChats() {
    if (stateUnavailable) return;
    final Map<String, dynamic> disk;
    try {
      disk = _readDiskDocumentSync();
    } on FileSystemException {
      return;
    } on FormatException {
      return;
    }
    if (!OxNamedDesktopChatState.needsIsolation(disk)) return;
    try {
      _writeAtomicSync(disk);
    } on FileSystemException {
      _legacyTargetUnavailable = true;
    } on OxVaultException {
      _legacyTargetUnavailable = true;
    } on OxNamedDesktopChatStateException {
      _legacyTargetUnavailable = true;
    }
  }

  Map<String, dynamic> _readRawDiskMapSync({bool strict = false}) {
    try {
      return OxNamedDesktopChatState.decode(_readDiskDocumentSync());
    } on OxNamedDesktopChatStateException {
      _legacyTargetUnavailable = true;
      if (strict) rethrow;
      return <String, dynamic>{};
    } on PathNotFoundException {
      if (strict &&
          FileSystemEntity.typeSync(_filePath, followLinks: false) !=
              FileSystemEntityType.notFound) {
        rethrow;
      }
      return <String, dynamic>{};
    } on FormatException {
      _stateNeedsRecovery = true;
      if (strict) rethrow;
      return <String, dynamic>{};
    } catch (_) {
      if (strict) rethrow;
      return <String, dynamic>{};
    }
  }

  String _nextTempFilePath() => '$_filePath.${pid}_${++_tempSeq}$_tempSuffix';

  Future<void> _writeAtomicAsync(Map<String, dynamic> diskSafeState) async {
    _writeAtomicSync(diskSafeState);
  }

  void _writeAtomicSync(Map<String, dynamic> diskSafeState, {void Function()? beforeWrite}) {
    _ensureStateWritable();
    _withStateCommitLock(() {
      beforeWrite?.call();
      final document = OxNamedDesktopChatState.encode(diskSafeState);
      OxStateSecretCodec.assertNoPlaintextSecrets(document);
      _replaceStateFileSync(document);
    });
  }

  void _ensureStateWritable() {
    if (stateUnavailable) throw StateError('应用状态暂时无法读取。');
  }

  void _withStateCommitLock(void Function() commit) {
    File(_filePath).parent.createSync(recursive: true);
    final lock = File('$_filePath.lock').openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.blockingExclusive);
      commit();
    } finally {
      lock.closeSync();
    }
  }

  void _replaceStateFileSync(Map<String, dynamic> diskSafeState) {
    final temp = File(_nextTempFilePath());
    try {
      temp.writeAsStringSync(jsonEncode(diskSafeState), flush: true);
      temp.renameSync(_filePath);
    } catch (_) {
      try {
        if (temp.existsSync()) temp.deleteSync();
      } catch (_) {}
      rethrow;
    }
  }

  void _refreshVaultErrorFromCorrupted() {
    if (_corruptedSlots.isEmpty) {
      _setVaultError(null);
    } else {
      _setVaultError(
        '检测到 ${_corruptedSlots.length} 项加密凭据损坏或与当前设备密钥不匹配，请重新填写密钥。',
      );
    }
  }

  void _setVaultError(String? message) {
    if (_lastVaultError == message) return;
    _lastVaultError = message;
    onVaultErrorChanged?.call(message);
  }

  static String _formatVaultError(Object error) {
    if (error is OxVaultException) return error.message;
    return error.toString();
  }
}
