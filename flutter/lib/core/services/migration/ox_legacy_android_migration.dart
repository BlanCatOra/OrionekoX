import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/services.dart';

import '../attachments/ox_attachment_bytes.dart';
import '../credentials/ox_credential_vault.dart';
import '../memory/ox_memory_store.dart';
import '../ox_persistence_service.dart';
import '../ox_wallpaper_photo.dart';
import '../settings/ox_theme_skin_service.dart' show OxFileSkinStore;
import 'ox_legacy_conversations.dart';
import 'ox_legacy_groups.dart';
import 'ox_legacy_life.dart';
import 'ox_legacy_memory.dart';
import 'ox_legacy_profiles.dart';
import 'ox_legacy_sqlite_memory.dart';
import 'ox_legacy_workspaces.dart';

class OxLegacyAndroidMigration {
  const OxLegacyAndroidMigration(
    this.persistence, {
    this.readPreferences = _readPreferences,
    this.readDisplayPreferences = _readDisplayPreferences,
    this.readGroupPreferences = _readGroupPreferences,
    this.readHomePreferences = _readHomePreferences,
    this.unwrapCredentials = _unwrapCredentials,
  });

  static const _channel = MethodChannel('orionekox/legacy_user_data');
  static const _revision = 1;

  final OxPersistenceService persistence;
  final Future<Map<String, Object?>> Function() readPreferences;
  final Future<Map<String, Object?>> Function() readDisplayPreferences;
  final Future<Map<String, Object?>> Function() readGroupPreferences;
  final Future<Map<String, Object?>> Function() readHomePreferences;
  final Future<Map<String, String?>> Function(Map<String, String>)
  unwrapCredentials;

  static Future<Map<String, Object?>> _readPreferences() async =>
      await _channel.invokeMapMethod<String, Object?>('readPreferences') ??
      const {};

  static Future<Map<String, Object?>> _readDisplayPreferences() async =>
      await _channel.invokeMapMethod<String, Object?>(
        'readDisplayPreferences',
      ) ??
      const {};

  static Future<Map<String, Object?>> _readGroupPreferences() async =>
      await _channel.invokeMapMethod<String, Object?>('readGroupPreferences') ??
      const {};

  static Future<Map<String, Object?>> _readHomePreferences() async =>
      await _channel.invokeMapMethod<String, Object?>('readHomePreferences') ??
      const {};

  static Future<Map<String, String?>> _unwrapCredentials(
    Map<String, String> values,
  ) async =>
      await _channel.invokeMapMethod<String, String?>('unwrapCredentials', {
        'values': values,
      }) ??
      const {};

  Future<void> run(Directory files) async {
    await persistence.migrateLegacyAndroidState((current) async {
      final key = OxPersistenceService.legacyAndroidImportKey;
      final saved = current[key];
      if (saved != null && (saved is! Map || saved['version'] != _revision)) {
        return null;
      }
      final prior = saved as Map?;
      final previousMemory = prior?['memoryAgents'];
      final memoryAgents = previousMemory is List
          ? previousMemory.whereType<String>().toSet()
          : <String>{};
      final previousSqlite = OxLegacySqliteProgress(prior?['sqliteMemory']);
      if (prior?['completed'] == true &&
          prior?['workspacesCompleted'] == true &&
          prior?['groupsCompleted'] == true &&
          prior?['displayPreferencesCompleted'] == true &&
          prior?['lifeCompleted'] == true &&
          OxPersistenceService.legacyAndroidAgentIds(prior).keys.every(
            (id) => memoryAgents.contains(id) && previousSqlite.complete(id),
          )) {
        return null;
      }
      final profilesState = prior?['completed'] == true
          ? current
          : await _planProfiles(files, current, prior);
      var state = profilesState ?? current;
      final receipt = Map<String, dynamic>.from(state[key] as Map? ?? const {});
      final agentIds = OxPersistenceService.legacyAndroidAgentIds(receipt);
      if (profilesState != null && receipt['workspacesCompleted'] != true) {
        final savedPaths = receipt['workspacePaths'];
        final workspaces = await oxPlanLegacyWorkspaces(
          files: files,
          current: state,
          agentIds: agentIds,
          completedPaths: {
            if (savedPaths is Map)
              for (final entry in savedPaths.entries)
                if (entry.key is String && entry.value is List)
                  entry.key as String: (entry.value as List)
                      .whereType<String>()
                      .toList(),
          },
        );
        state = workspaces.state;
        receipt['workspacesCompleted'] =
            receipt['completed'] == true && !workspaces.hasPending;
        if (workspaces.completedPaths.isNotEmpty) {
          receipt['workspacePaths'] = workspaces.completedPaths;
        }
      }
      if (receipt['groupsCompleted'] != true) {
        final preferences = await _preferencesOrRetry(readGroupPreferences);
        if (preferences != null && preferences.isNotEmpty) {
          final savedGroups = receipt['groups'];
          final groups = await oxPlanLegacyGroups(
            files: files,
            current: state,
            preferences: preferences,
            agentIds: agentIds,
            completedSourceIds: {
              if (savedGroups is List) ...savedGroups.whereType<String>(),
            },
          );
          state = groups.state;
          receipt['groupsCompleted'] = !groups.hasPending;
          receipt['groups'] = groups.completedSourceIds.toList()..sort();
        } else if (preferences != null && receipt.isNotEmpty) {
          receipt['groupsCompleted'] = true;
        }
      }
      if (receipt['displayPreferencesCompleted'] != true) {
        final preferences = await _preferencesOrRetry(readDisplayPreferences);
        if (preferences != null &&
            (preferences.isNotEmpty || receipt.isNotEmpty)) {
          final display = await _planDisplay(files, state, preferences);
          state = display.state;
          receipt['displayPreferencesCompleted'] = display.complete;
        }
      }
      var nextMemoryAgents = memoryAgents;
      final records = <OxMemoryRecord>[];
      if (agentIds.keys.any((id) => !memoryAgents.contains(id))) {
        final memory = await oxPlanLegacyMemory(
          files: files,
          current: state,
          agentIds: agentIds,
          completedSourceIds: memoryAgents,
        );
        nextMemoryAgents = memory.completed;
        records.addAll(memory.records);
      }
      final sqlite = await oxPlanLegacySqliteMemory(
        files: files,
        current: state,
        agentIds: agentIds,
        textCompleted: nextMemoryAgents,
        previous: previousSqlite,
      );
      final sqliteChanged = !OxStateSecretCodec.deepEquals(
        sqlite.progress.toJson(),
        previousSqlite.toJson(),
      );
      final textChanged = nextMemoryAgents.length > memoryAgents.length;
      if (textChanged || sqliteChanged) {
        final staged = {...state};
        if (OxMemoryStore.stageLegacyAndroidImport(
          staged,
          statePath: persistence.filePath,
          records: [...records, ...sqlite.records],
        )) {
          state = staged;
          if (textChanged) {
            receipt['memoryAgents'] = nextMemoryAgents.toList()..sort();
          }
          if (sqliteChanged) receipt['sqliteMemory'] = sqlite.progress.toJson();
        }
      }
      if (receipt['lifeCompleted'] != true) {
        final savedFiles = receipt['lifeFiles'];
        final completedFiles = savedFiles is List
            ? savedFiles.whereType<String>().toSet()
            : <String>{};
        final layoutCompleted = receipt['homeLayoutCompleted'] == true;
        final preferences = layoutCompleted
            ? const <String, Object?>{}
            : await _preferencesOrRetry(readHomePreferences);
        final documents = await oxReadLegacyLifeDocuments(
          files,
          completedFiles: !layoutCompleted && preferences?['layout'] != null
              ? completedFiles.difference(const {
                  'oxcards/notes.json',
                  'oxcards/anniversary.json',
                })
              : completedFiles,
        );
        final life = oxPlanLegacyLife(
          current: state,
          documents: documents,
          preferences: preferences ?? const {},
          completedFiles: completedFiles,
          layoutCompleted: layoutCompleted,
          layoutAvailable: preferences != null,
        );
        if (life.hasSource || (receipt.isNotEmpty && preferences != null)) {
          state = life.state;
          receipt['lifeFiles'] = life.completedFiles.toList()..sort();
          receipt['homeLayoutCompleted'] = life.layoutCompleted;
          receipt['lifeCompleted'] =
              life.layoutCompleted &&
              life.completedFiles.containsAll(oxLegacyLifeFiles);
        }
      }
      if (receipt.isEmpty) return null;
      final next = <String, dynamic>{
        ...state,
        key: {...receipt, 'version': _revision},
      };
      return OxStateSecretCodec.deepEquals(next, current) ? null : next;
    });
  }

  Future<Map<String, Object?>?> _preferencesOrRetry(
    Future<Map<String, Object?>> Function() read,
  ) async {
    try {
      return await read();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<({Map<String, dynamic> state, bool complete})> _planDisplay(
    Directory files,
    Map<String, dynamic> current,
    Map<String, Object?> preferences,
  ) async {
    if (preferences.isEmpty) return (state: current, complete: true);
    final skinRoot = Directory(
      '${File(persistence.filePath).parent.path}${Platform.pathSeparator}oxskin',
    );
    // 已保存的 Flutter 皮肤配置也可能提供显示偏好。
    final savedSkin = OxFileSkinStore(skinRoot).loadCurrent().data?['config'];
    final skin = savedSkin is Map ? savedSkin : const {};
    final next = {...current};
    final scale = switch (preferences['body_scale']) {
      final num value => value.toDouble(),
      final String value => double.tryParse(value),
      _ => null,
    };
    if (scale != null &&
        scale >= 0.85 &&
        scale <= 1.35 &&
        !current.containsKey('fontScale') &&
        !skin.containsKey('fontScale')) {
      next['fontScale'] = scale;
    }

    final reduced = switch (preferences['material_reduce_motion']) {
      true || 'true' => true,
      false || 'false' => false,
      _ => null,
    };
    final motion = current['motion'];
    if (reduced != null &&
        (motion == null ||
            motion is Map<String, dynamic> &&
                !motion.containsKey('reduceMotion')) &&
        !skin.containsKey('reduceMotion')) {
      next['motion'] = {
        if (motion is Map<String, dynamic>) ...motion,
        'reduceMotion': reduced,
      };
    }
    if (preferences['wallpaper_id'] == 'custom' &&
        !current.containsKey('wallpaperPreset') &&
        !current.containsKey('customWallpaperPath') &&
        !skin.containsKey('wallpaperPreset') &&
        !skin.containsKey('customWallpaperPath')) {
      final path = await _copyWallpaper(files);
      if (path == null) return (state: next, complete: false);
      next['wallpaperPreset'] = '相册自选';
      next['customWallpaperPath'] = path;
    }
    return (state: next, complete: true);
  }

  Future<String?> _copyWallpaper(Directory files) async {
    try {
      final root = await files.resolveSymbolicLinks();
      final path = '$root${Platform.pathSeparator}ox-wallpaper.jpg';
      final stat = await oxLegacyRegularFile(path);
      if (stat == null || await File(path).resolveSymbolicLinks() != path) {
        return null;
      }
      final data = BytesBuilder(copy: false);
      await readAttachmentDigest(
        path: path,
        expectedBytes: stat.size,
        checkSize: (bytes) {
          if (bytes <= 0 || bytes > OxWallpaperPhoto.maxBytes) {
            throw const FormatException('旧版壁纸大小无效。');
          }
        },
        onChunk: data.add,
      );
      if (await File(path).resolveSymbolicLinks() != path) return null;
      return await OxWallpaperPhoto.persist(
        persistence.filePath,
        data.takeBytes(),
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _planProfiles(
    Directory files,
    Map<String, dynamic> current,
    Map? prior,
  ) async {
    final preferences = await readPreferences();
    final agentsDir = Directory(
      '${files.path}${Platform.pathSeparator}oxagents',
    );
    if (preferences.isEmpty && !await agentsDir.exists()) return null;

    final priorConversations = prior?['conversations'];
    final oldProvider = prior?['globalProviderId'];
    final profiles = await oxPlanLegacyProfiles(
      files: files,
      current: current,
      preferences: preferences,
      statePath: persistence.filePath,
      priorAgentIds: OxPersistenceService.legacyAndroidAgentIds(prior),
      priorGlobalProviderId: oldProvider is String ? oldProvider : null,
      unwrapCredentials: unwrapCredentials,
    );
    final selected = preferences['ox.active_agent_id'];
    final sourceActive = selected is String && selected.trim().isNotEmpty
        ? selected
        : 'ox';
    final conversations = await oxPlanLegacyConversations(
      files: files,
      current: profiles.state,
      agentIds: profiles.agentIds,
      completedSourceIds: {
        if (priorConversations is List)
          ...priorConversations.whereType<String>(),
      },
      sourceActiveAgentId: sourceActive,
    );

    final next = Map<String, dynamic>.of(conversations.state);
    if (!_hasActiveProfile(current, current['agentId'])) {
      final activeAgent =
          _selectedSessionOwner(current) ?? profiles.agentIds[sourceActive];
      if (_hasActiveProfile(next, activeAgent)) next['agentId'] = activeAgent;
    }
    final split = preferences['chat_split_mode'];
    if (!next.containsKey('chatSplitMode') &&
        const {'off', 'short', 'longform', 'auto'}.contains(split)) {
      next['chatSplitMode'] = split;
    }
    next[OxPersistenceService.legacyAndroidImportKey] = {
      ...?prior,
      'version': _revision,
      'completed': !profiles.hasPending && !conversations.hasPending,
      'agentIds': profiles.agentIds,
      'globalProviderId': ?profiles.globalProviderId,
      'conversations': conversations.completedSourceIds.toList()..sort(),
    };
    return next;
  }

  bool _hasActiveProfile(Map<String, dynamic> state, Object? id) {
    final agents = state['agents'];
    return id is String &&
        agents is List &&
        agents.whereType<Map>().any(
          (entry) => entry['id'] == id && entry['archived'] != true,
        );
  }

  String? _selectedSessionOwner(Map<String, dynamic> state) {
    final sessions = state['chatSessions'];
    if (sessions is! List) return null;
    for (final id in [state['sessionId'], state['activeChatSessionId']]) {
      if (id is! String || id.isEmpty) continue;
      final session = sessions
          .whereType<Map>()
          .where((entry) => entry['id'] == id)
          .firstOrNull;
      if (session?['agentId'] case final String owner when owner.isNotEmpty) {
        return owner;
      }
    }
    return null;
  }
}
