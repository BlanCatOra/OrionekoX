import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/migration/ox_legacy_android_migration.dart';
import 'package:orionekox/core/services/migration/ox_legacy_groups.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'synthetic_keyed_vault.dart';

const receiptKey = OxPersistenceService.legacyAndroidImportKey;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory files;
  late File state;
  late SyntheticKeyedVault vault;
  late OxPersistenceService persistence;

  setUp(() {
    files = Directory.systemTemp.createTempSync('ox-legacy-state-');
    addTearDown(() => files.deleteSync(recursive: true));
    state = File('${files.path}/orionekox_state.json');
    vault = SyntheticKeyedVault();
    persistence = OxPersistenceService(
      filePath: state.path,
      vaultClient: vault,
    );
  });

  test('已有配置和专属文件的回执时补迁群聊，部分失败可重试', () async {
    final first = Directory('${files.path}/oxgroups/501')
      ..createSync(recursive: true);
    final second = Directory('${files.path}/oxgroups/502')
      ..createSync(recursive: true);
    final valid = jsonEncode([
      {
        'id': 'original-1',
        'role': 'assistant',
        'sender': 'Cedar Finch',
        'owner_id': 'cedar',
        'content': 'The harbor is open.',
        'ts': 1000,
      },
    ]);
    File('${first.path}/chat.json').writeAsStringSync(valid);
    final secondLog = File('${second.path}/chat.json')..writeAsStringSync('{');
    await persistence.saveConfirmed({
      'agents': [
        {'id': 'cedar-copy', 'name': 'Cedar Finch'},
      ],
      'chatDrafts': {'personal': 'unrelated draft'},
      receiptKey: {
        'version': 1,
        'completed': true,
        'workspacesCompleted': true,
        'agentIds': {'cedar': 'cedar-copy'},
      },
    });
    final migration = OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async => throw StateError('已有配置收据'),
      readGroupPreferences: () async => {
        'chat_501': 'cedar',
        'chat_502': 'cedar',
        'name_501': 'Harbor',
        'name_502': 'Harbor',
      },
    );
    await migration.run(files);
    final initial = persistence.loadSync();
    expect(initial[receiptKey]['groupsCompleted'], false);
    expect(initial[receiptKey]['groups'], ['501']);
    expect(initial['chatDrafts'], {'personal': 'unrelated draft'});
    final groups = initial[oxLegacyGroupHistoryKey] as List;
    expect(groups.single['messages'].single['sender'], 'Cedar Finch');

    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    providers.restoreFromDisk();
    expect(await providers.removeLegacyGroupHistory('501'), true);
    expect(providers.legacyGroupHistory, isEmpty);

    secondLog.writeAsStringSync(valid);
    await migration.run(files);
    final updated = persistence.loadSync();
    expect(updated[receiptKey]['groupsCompleted'], true);
    expect(updated[receiptKey]['groups'], ['501', '502']);
    expect(updated['chatDrafts'], {'personal': 'unrelated draft'});
    expect((updated[oxLegacyGroupHistoryKey] as List).single['id'], '502');
    expect(File('${first.path}/chat.json').readAsStringSync(), valid);
  });

  test('已有旧版迁移收据时仅补迁专属文件，移除后保持收据', () async {
    final oldWorkspace = Directory('${files.path}/oxworkspace/willow')
      ..createSync(recursive: true);
    final note = File('${oldWorkspace.path}/garden.txt')
      ..writeAsStringSync('Private garden');
    await persistence.saveConfirmed({
      'agents': [
        {'id': 'willow-copy', 'name': 'Willow'},
      ],
      'chatDrafts': {'willow-session': 'draft from previous upgrade'},
      receiptKey: {
        'version': 1,
        'completed': true,
        'agentIds': {'willow': 'willow-copy'},
      },
    });
    final migration = OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async => throw StateError('已保存的设置不再迁移'),
    );
    await migration.run(files);
    final current = persistence.loadSync();
    final store = OxWorkspaceStore()..restore(current['workspaceStore']);
    addTearDown(store.dispose);
    expect(store.files, isEmpty);
    expect(
      store.byPath('garden.txt', ownerId: 'willow-copy')?.content,
      note.readAsStringSync(),
    );
    expect(current['chatDrafts'], {
      'willow-session': 'draft from previous upgrade',
    });
    expect(current[receiptKey]['workspacesCompleted'], isTrue);

    store.remove('garden.txt', ownerId: 'willow-copy');
    await persistence.saveConfirmed({
      ...current,
      'workspaceStore': store.toJson(),
    });
    await migration.run(files);
    expect(persistence.loadSync()['workspaceStore']['files'], isEmpty);
    expect(note.readAsStringSync(), 'Private garden');
  });

  test('首次迁移同时保存配置、对话和收据，重启后保留用户删除', () async {
    final agent = Directory('${files.path}/oxagents/willow')
      ..createSync(recursive: true);
    final source = File('${agent.path}/agent.json')
      ..writeAsStringSync(
        jsonEncode({
          'spec': '1',
          'id': 'willow',
          'name': 'Willow',
          'provider_id': 'gemini',
          'agents_md': 'Keep the willow notes.',
        }),
      );
    final history = File('${agent.path}/chat.json')
      ..writeAsStringSync(
        jsonEncode([
          {
            'id': 'past-user',
            'role': 'user',
            'content': 'Keep this note.',
            'ts': 1010,
          },
          {
            'id': 'past-reply',
            'role': 'assistant',
            'content': 'Saved.',
            'ts': 1020,
          },
        ]),
      );
    final drafts = Directory('${files.path}/oxdrafts')..createSync();
    File('${drafts.path}/willow.txt').writeAsStringSync('Unsent draft');
    final originalSource = source.readAsStringSync();
    final originalHistory = history.readAsStringSync();
    const secret = 'sample enrollment phrase';
    final sealed = vault.encodeForCurrentDevice(secret);
    final preferences = <String, String>{
      'ox.provider.id': 'gemini',
      'ox.provider.base_url': 'https://models.example.invalid/v1',
      'ox.provider.model': 'notes-model',
      'ox.provider.api_key': sealed,
      'ox.active_agent_id': 'willow',
      'chat_split_mode': 'short',
    };
    var nativeReads = 0;
    OxLegacyAndroidMigration migrate(OxPersistenceService storage) =>
        OxLegacyAndroidMigration(
          storage,
          readPreferences: () async {
            nativeReads++;
            return preferences;
          },
          unwrapCredentials: (values) async => {
            for (final entry in values.entries)
              entry.key: entry.value == sealed ? secret : null,
          },
        );

    await migrate(persistence).run(files);
    final current = persistence.loadSync();
    final receipt = current[receiptKey] as Map;
    final agentId = (receipt['agentIds'] as Map)['willow'];
    final sessionId = current['activeChatSessionId'] ?? current['sessionId'];
    expect(receipt['completed'], isTrue);
    expect(agentId, 'willow');
    expect(current['agentId'], agentId);
    expect(current['chatSplitMode'], 'short');
    expect((current['chatDrafts'] as Map)[sessionId], 'Unsent draft');
    expect((current['chatMessages'] as Map)[sessionId], hasLength(2));
    final provider = (current['providers'] as List).whereType<Map>().firstWhere(
      (item) => item['id'] == receipt['globalProviderId'],
    );
    expect(provider['apiKey'], secret);
    expect(provider['protocol'], 'openai');
    expect(state.readAsStringSync(), isNot(contains(secret)));
    expect(source.readAsStringSync(), originalSource);
    expect(history.readAsStringSync(), originalHistory);

    await persistence.saveConfirmed({
      ...current,
      'chatSessions': [],
      'chatMessages': <String, dynamic>{},
      'chatDrafts': <String, dynamic>{},
    });
    final reopened = OxPersistenceService(
      filePath: state.path,
      vaultClient: vault,
    );
    await reopened.initializeVault();
    await migrate(reopened).run(files);
    expect(nativeReads, 1);
    expect(reopened.loadSync()['chatSessions'], isEmpty);
    expect(reopened.loadSync()['chatDrafts'], isEmpty);
  });

  test('迁移加密期间发现并行更新时保留目标原件', () async {
    state.writeAsStringSync('{"theme":"paperInk"}');
    await persistence.initializeVault();
    vault.wrapStarted = Completer<void>();
    vault.wrapGate = Completer<void>();
    final started = vault.wrapStarted!.future;
    final importing = persistence.migrateLegacyAndroidState(
      (current) async => {
        ...current,
        receiptKey: {'version': 1, 'completed': true},
        'providers': [
          {
            'id': 'imported',
            'name': 'Imported',
            'apiKey': 'test fixture phrase',
          },
        ],
      },
    );
    final rejected = expectLater(importing, throwsStateError);
    await started;
    state.writeAsStringSync('{"theme":"obsidianGlass","fontScale":1.2}');
    vault.wrapGate!.complete();
    await rejected;
    expect(jsonDecode(state.readAsStringSync()), {
      'theme': 'obsidianGlass',
      'fontScale': 1.2,
    });
  });

  test('已选中的 Flutter 会话优先于旧版活跃 Agent', () async {
    await persistence.saveConfirmed({
      'agents': [
        {'id': 'current', 'name': 'Current'},
      ],
      'agentId': 'unavailable',
      'activeChatSessionId': 'existing',
      'chatSessions': [
        {'id': 'existing', 'agentId': 'current', 'title': 'Existing'},
      ],
    });
    final folder = Directory('${files.path}/oxagents/willow')
      ..createSync(recursive: true);
    File('${folder.path}/agent.json').writeAsStringSync(
      jsonEncode({'spec': '1', 'id': 'willow', 'name': 'Willow'}),
    );
    await OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async => const {'ox.active_agent_id': 'willow'},
    ).run(files);

    final saved = persistence.loadSync();
    expect(saved['activeChatSessionId'], 'existing');
    expect(saved['agentId'], 'current');
    expect((saved[receiptKey] as Map)['agentIds'], contains('willow'));
  });

  test('无法读取目标 JSON 时保留字节，恢复后可以重新导入', () async {
    state.writeAsStringSync('{"chatDrafts":');
    var reads = 0;
    final migration = OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async {
        reads++;
        return const {'chat_split_mode': 'short'};
      },
    );
    await migration.run(files);
    expect(persistence.legacyTargetUnavailable, isTrue);
    expect(reads, 0);
    expect(() => persistence.saveSync({'theme': 'paperInk'}), throwsStateError);
    expect(state.readAsStringSync(), '{"chatDrafts":');

    state.writeAsStringSync('{"theme":"paperInk"}');
    await migration.run(files);
    expect(persistence.legacyTargetUnavailable, isFalse);
    expect(state.readAsStringSync(), contains('"chatSplitMode":"short"'));
  });

  test('安装导入收据留在本地备份之外', () {
    final backup = OxBackupService(
      readState: () => {
        receiptKey: {'version': 1, 'completed': true},
        'theme': 'paperInk',
      },
    ).exportSnapshot(OxBackupScope.all);
    expect(backup['data'], isNot(contains(receiptKey)));
    expect((backup['data'] as Map)['theme'], 'paperInk');
  });

  test('归档会话保留记录，已删除的迁入 Provider 保持原会话绑定', () {
    const archivedSession = '${oxLegacyChatSessionPrefix}archive';
    const originalProvider = '${oxLegacyProviderPrefix}removed';
    persistence.saveSync({
      'agentId': 'active',
      'activeProviderId': 'current',
      'agents': [
        {'id': 'active', 'name': 'Active', 'providerId': originalProvider},
        {'id': 'archive', 'name': 'Archive', 'archived': true},
      ],
      'providers': [
        {
          'id': 'current',
          'name': 'Current',
          'endpoint': 'https://current.example.invalid',
          'models': ['local'],
          'selectedModel': 'local',
        },
      ],
      'chatSessions': [
        {'id': archivedSession, 'agentId': 'archive', 'title': 'Archive'},
      ],
      'chatMessages': {
        archivedSession: [
          {'id': 'stored', 'text': 'Stored reply', 'isUser': false},
        ],
      },
    });
    final providers = OxAppProviders(persistence: persistence)
      ..restoreFromDisk();
    addTearDown(providers.dispose);
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    expect(chat.activeSession.agentId, 'active');
    expect(
      chat.sessions.map((session) => session.id),
      contains(archivedSession),
    );
    expect(providers.resolveProviderForAgent(providers.currentAgent), isNull);
    expect(providers.activeProvider?.id, 'current');
  });
}
