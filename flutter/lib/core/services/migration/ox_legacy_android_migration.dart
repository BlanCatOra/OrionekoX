import 'dart:io';

import 'package:flutter/services.dart';

import '../credentials/ox_credential_vault.dart';
import '../ox_persistence_service.dart';
import 'ox_legacy_conversations.dart';
import 'ox_legacy_groups.dart';
import 'ox_legacy_profiles.dart';
import 'ox_legacy_workspaces.dart';

class OxLegacyAndroidMigration {
  const OxLegacyAndroidMigration(
    this.persistence, {
    this.readPreferences = _readPreferences,
    this.readGroupPreferences = _readGroupPreferences,
    this.unwrapCredentials = _unwrapCredentials,
  });

  static const _channel = MethodChannel('orionekox/legacy_user_data');
  static const _revision = 1;

  final OxPersistenceService persistence;
  final Future<Map<String, Object?>> Function() readPreferences;
  final Future<Map<String, Object?>> Function() readGroupPreferences;
  final Future<Map<String, String?>> Function(Map<String, String>)
  unwrapCredentials;

  static Future<Map<String, Object?>> _readPreferences() async =>
      await _channel.invokeMapMethod<String, Object?>('readPreferences') ??
      const {};

  static Future<Map<String, Object?>> _readGroupPreferences() async =>
      await _channel.invokeMapMethod<String, Object?>('readGroupPreferences') ??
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
      if (prior?['completed'] == true &&
          prior?['workspacesCompleted'] == true &&
          prior?['groupsCompleted'] == true) {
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
        final preferences = await _groupPreferencesOrRetry();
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
      if (receipt.isEmpty) return null;
      final next = <String, dynamic>{
        ...state,
        key: {...receipt, 'version': _revision},
      };
      return OxStateSecretCodec.deepEquals(next, current) ? null : next;
    });
  }

  Future<Map<String, Object?>?> _groupPreferencesOrRetry() async {
    try {
      return await readGroupPreferences();
    } on MissingPluginException {
      return null;
    } on PlatformException {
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
