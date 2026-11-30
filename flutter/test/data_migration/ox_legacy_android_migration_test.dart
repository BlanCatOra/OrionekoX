import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/migration/ox_legacy_android_migration.dart';
import 'package:orionekox/core/services/migration/ox_legacy_groups.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'synthetic_keyed_vault.dart';

const receiptKey = OxPersistenceService.legacyAndroidImportKey;
const _wallpaperJpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh'
    '0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIy'
    'MjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAEAA'
    'QDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAb/xAAUEAEAAAAAAAAAAAAAAAAAAAAA'
    '/8QAFQEBAQAAAAAAAAAAAAAAAAAABQb/xAAUEQEAAAAAAAAAAAAAAAAAAAAA/9oADAMBAAIRAx'
    'EAPwC7AQh1/9k=';
const _earlierReceipt = {
  'version': 1,
  'completed': true,
  'workspacesCompleted': true,
  'groupsCompleted': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory files;
  late File state;
  late SyntheticKeyedVault vault;
  late OxPersistenceService persistence;

  OxLegacyAndroidMigration displayMigration(Map<String, Object?> prefs) =>
      OxLegacyAndroidMigration(
        persistence,
        readPreferences: () async => const {},
        readGroupPreferences: () async => const {},
        readDisplayPreferences: () async => prefs,
      );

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

  test('启动从旧版显示设置恢复字号、减弱动效和受管壁纸', () async {
    final bytes = base64Decode(_wallpaperJpeg);
    final source = File('${files.path}/ox-wallpaper.jpg')
      ..writeAsBytesSync(bytes);
    const channel = MethodChannel('orionekox/legacy_user_data');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'readPreferences' || 'readGroupPreferences' => <String, Object?>{},
        'readDisplayPreferences' => {
          'body_scale': '1.15',
          'material_reduce_motion': 'true',
          'wallpaper_id': 'custom',
        },
        _ => throw StateError('Unexpected method ${call.method}'),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await OxLegacyAndroidMigration(persistence).run(files);

    final saved = persistence.loadSync();
    expect(saved[receiptKey]['displayPreferencesCompleted'], isTrue);
    final app = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(app.dispose);
    expect(app.fontScale, 1.15);
    expect(app.motion.reduceMotion, isTrue);
    expect(app.wallpaperPreset, '相册自选');
    expect(app.customWallpaperPath, startsWith('${state.path}.wallpapers/'));
    expect(
      await OxWallpaperPhoto.readManaged(state.path, app.customWallpaperPath),
      bytes,
    );
    expect(source.readAsBytesSync(), bytes);
  });

  test('旧回执补迁动效字段，随后保留 Flutter 的更改', () async {
    final motion = {
      'enabled': false,
      'durationScale': 0.75,
      'hapticsEnabled': false,
    };
    await persistence.saveConfirmed({
      'fontScale': 1.0,
      'motion': motion,
      'wallpaperPreset': 'warmPaper',
      'customWallpaperPath': '',
      receiptKey: _earlierReceipt,
    });
    var reads = 0;
    final migration = OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async => throw StateError('已有配置回执'),
      readGroupPreferences: () async => throw StateError('已有群组回执'),
      readDisplayPreferences: () async {
        reads++;
        return {
          'body_scale': '1.3',
          'material_reduce_motion': 'true',
          'wallpaper_id': 'custom',
        };
      },
    );
    await migration.run(files);
    final saved = persistence.loadSync();
    expect(saved['fontScale'], 1.0);
    expect(saved['motion'], {...motion, 'reduceMotion': true});
    expect(saved['wallpaperPreset'], 'warmPaper');
    expect(saved['customWallpaperPath'], '');
    expect(saved[receiptKey], {
      ..._earlierReceipt,
      'displayPreferencesCompleted': true,
    });
    expect(Directory('${state.path}.wallpapers').existsSync(), isFalse);
    await persistence.saveConfirmed({
      ...saved,
      'motion': {...motion, 'reduceMotion': false},
    });
    await migration.run(files);
    expect(reads, 1);
    expect(persistence.loadSync()['motion'], {
      ...motion,
      'reduceMotion': false,
    });
  });

  test('已有 Flutter 显式减弱动效和已保存皮肤时保留设置', () async {
    final skinDir = Directory('${files.path}/oxskin')..createSync();
    final skin = File('${skinDir.path}/oxui.json');
    final config = jsonEncode({
      'format': 'oxskin.envelope/1',
      'config': {'fontScale': 0.9, 'wallpaperPreset': 'warmPaper'},
    });
    skin.writeAsStringSync(config);
    await persistence.saveConfirmed({
      'motion': {'reduceMotion': false},
      receiptKey: _earlierReceipt,
    });
    await displayMigration({
      'body_scale': '1.3',
      'material_reduce_motion': 'true',
      'wallpaper_id': 'custom',
    }).run(files);

    final saved = persistence.loadSync();
    expect(saved.containsKey('fontScale'), isFalse);
    expect(saved['motion']['reduceMotion'], isFalse);
    expect(saved.containsKey('wallpaperPreset'), isFalse);
    expect(saved.containsKey('customWallpaperPath'), isFalse);
    expect(saved[receiptKey]['displayPreferencesCompleted'], isTrue);
    expect(skin.readAsStringSync(), config);
  });

  test('旧壁纸校验失败后保留其他设置，修复原件后可重试', () async {
    final source = File('${files.path}/ox-wallpaper.jpg')
      ..writeAsStringSync('invalid image');
    final migration = displayMigration({
      'body_scale': '0.85',
      'material_reduce_motion': 'false',
      'wallpaper_id': 'custom',
    });
    await migration.run(files);
    final pending = persistence.loadSync();
    expect(pending['fontScale'], 0.85);
    expect(pending['motion']['reduceMotion'], isFalse);
    expect(pending.containsKey('wallpaperPreset'), isFalse);
    expect(pending.containsKey('customWallpaperPath'), isFalse);
    expect(pending[receiptKey]['displayPreferencesCompleted'], isFalse);
    expect(source.readAsStringSync(), 'invalid image');

    final bytes = base64Decode(_wallpaperJpeg);
    source.writeAsBytesSync(bytes);
    await migration.run(files);
    final saved = persistence.loadSync();
    expect(saved[receiptKey]['displayPreferencesCompleted'], isTrue);
    final path = saved['customWallpaperPath'] as String;
    expect(await OxWallpaperPhoto.readManaged(state.path, path), bytes);
    expect(File(path).parent.listSync(), hasLength(1));
    expect(source.readAsBytesSync(), bytes);
  });

  test('新装无旧值时保持默认，超出共同范围的字号不换算', () async {
    await displayMigration({}).run(files);
    expect(state.existsSync(), isFalse);
    await displayMigration({
      'body_scale': '1.4',
      'material_reduce_motion': 'invalid',
      'wallpaper_id': 'builtin',
    }).run(files);
    final app = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(app.dispose);
    expect(app.fontScale, 1.0);
    expect(app.motion.reduceMotion, isFalse);
    expect(app.wallpaperPreset, 'warmPaper');
    expect(app.customWallpaperPath, isEmpty);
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
