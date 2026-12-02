import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/chat_features/ox_named_desktop_chat_state.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _area = OxNamedDesktopChatState.key;
const _initial = 's_main';
const _ordinary = 's_regular';

Map<String, dynamic> _row(String id, {String? profile}) => {
  'id': id,
  'title': 'Conversation $id',
  'agentId': 'ox',
  'updatedAt': '刚刚',
  'modelOverride': '',
  if (profile != null)
    'desktopProjectRoute': {
      'name': 'review',
      'backend': 'opencode',
      'model': 'work-model',
      'cwd': '/example/project',
      'profile': profile,
    },
};

List<Object?> _ids(Map state) => [
  for (final row in state['chatSessions'] as List) (row as Map)['id'],
];

Map<String, dynamic> _replay(String owner) => {
  'owner': owner,
  'agent': 'ox',
  'user': 'u-$owner',
  'reply': 'r-$owner',
  'bridge': 'oxs_1111111111111111',
  'attempt': 'attempt-$owner',
  'turn': '1' * 32,
  'connection': '1' * 64,
  'seen': 3,
};

Map<String, dynamic> _state({bool ordinary = true}) => {
  'chatSessions': [
    _row(_initial, profile: 'studio'),
    if (ordinary) _row(_ordinary, profile: 'official'),
  ],
  'activeChatSessionId': _initial,
  'sessionId': _initial,
  'agentId': 'ox',
  'chatMessages': {
    _initial: [
      {'id': 'u-$_initial', 'isUser': true, 'text': 'Named provider history'},
      {
        'id': 'r-$_initial',
        'isUser': false,
        'turnId': 'u-$_initial',
        'text': 'Named provider reply',
        'deliveryState': 'streaming',
      },
    ],
    if (ordinary)
      _ordinary: [
        {
          'id': 'ordinary-old',
          'isUser': true,
          'text': 'Existing ordinary history',
        },
      ],
  },
  'chatDrafts': {_initial: 'Named provider draft'},
  'chatPendingAttachments': {
    _initial: [
      {
        'id': 'file',
        'name': 'Notes.txt',
        'kind': 'file',
        'path': '/example/Notes.txt',
      },
    ],
  },
  'chatQuoteDrafts': {
    _initial: {
      'session': _initial,
      'agent': 'ox',
      'selection': 'selected',
      'message': 'u-$_initial',
    },
  },
  'chatHarnessReplay': _replay(_initial),
};

void main() {
  late File disk;
  late OxPersistenceService store;

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('ox-named-chat-');
    addTearDown(() => temp.delete(recursive: true));
    disk = File('${temp.path}/state.json');
    store = OxPersistenceService(filePath: disk.path);
  });

  Map<String, dynamic> readLegacy() =>
      jsonDecode(disk.readAsStringSync()) as Map<String, dynamic>;

  void writeLegacy(Map<String, dynamic> state) =>
      disk.writeAsStringSync(jsonEncode(state));

  test('旧版普通写入与命名会话的附属数据一起恢复', () {
    final original = _state();
    (original['chatSessions'] as List).insert(0, _row('first-visible'));
    (original['chatSessions'] as List).add(
      _row('last-named', profile: 'studio'),
    );
    store.saveSync(original);
    final legacy = readLegacy();
    final protected = legacy[_area] as Map;
    expect(protected['version'], 1);
    expect(_ids(legacy), ['first-visible', _ordinary]);
    expect(legacy['sessionId'], 'first-visible');
    expect(legacy['activeChatSessionId'], 'first-visible');
    for (final field in [
      'chatMessages',
      'chatDrafts',
      'chatPendingAttachments',
      'chatQuoteDrafts',
    ]) {
      expect(legacy[field], isNot(contains(_initial)), reason: field);
      expect(
        (protected[field] as Map)[_initial],
        (original[field] as Map)[_initial],
        reason: field,
      );
    }
    expect(legacy['chatHarnessReplay'], isNull);
    expect(protected['replay'], _replay(_initial));

    (legacy['chatSessions'] as List).insert(0, _row('new-ordinary'));
    final legacyMessages = (legacy['chatMessages'] as Map)[_ordinary] as List;
    legacyMessages.add({
      'id': 'ordinary-new',
      'text': 'Written by the old GUI',
    });
    (legacy['chatDrafts'] as Map)[_ordinary] = 'Legacy draft';
    legacy['sessionId'] = _ordinary;
    legacy['activeChatSessionId'] = _ordinary;
    writeLegacy(legacy);

    final upgraded = store.loadSync();
    expect(_ids(upgraded), [
      'new-ordinary',
      'first-visible',
      _initial,
      _ordinary,
      'last-named',
    ]);
    expect(upgraded['sessionId'], _ordinary);
    expect((upgraded['chatMessages'] as Map)[_ordinary], legacyMessages);
    expect((upgraded['chatDrafts'] as Map)[_ordinary], 'Legacy draft');
    for (final field in [
      'chatMessages',
      'chatDrafts',
      'chatPendingAttachments',
      'chatQuoteDrafts',
    ]) {
      expect(
        (upgraded[field] as Map)[_initial],
        (original[field] as Map)[_initial],
        reason: field,
      );
    }
    expect(upgraded['chatHarnessReplay'], _replay(_initial));
  });

  test('已有命名 s_main 启动时分区，旧版空占位不改变新会话身份', () async {
    writeLegacy(_state(ordinary: false));
    final migrated = await OxPersistenceService.create(
      overrideFilePath: disk.path,
    );
    final legacy = readLegacy();
    final placeholder = _ids(legacy).single;
    expect(placeholder, isNot(_initial));
    expect(legacy['sessionId'], placeholder);
    expect((legacy['chatMessages'] as Map).keys, isEmpty);
    expect(_ids(migrated.loadSync()), [_initial]);
    expect(migrated.loadSync()['sessionId'], _initial);

    (legacy['chatMessages'] as Map)[placeholder] = [
      {'id': 'legacy-user', 'isUser': true, 'text': 'New ordinary chat'},
    ];
    (legacy['chatDrafts'] as Map)[placeholder] = 'Ordinary draft';
    writeLegacy(legacy);

    final upgraded = migrated.loadSync();
    expect(_ids(upgraded), [placeholder, _initial]);
    expect(upgraded['sessionId'], placeholder);
    expect(
      (upgraded['chatMessages'] as Map)[_initial],
      (_state()['chatMessages'] as Map)[_initial],
    );
    expect(
      (upgraded['chatMessages'] as Map)[placeholder],
      (legacy['chatMessages'] as Map)[placeholder],
    );
    migrated.saveSync(upgraded);
    expect(_ids(readLegacy()), [placeholder]);
    expect(_ids(migrated.loadSync()), [placeholder, _initial]);
  });

  test('显式同 ID 的旧版数据冲突保留原始文件并拒绝覆盖', () async {
    store.saveSync(_state(ordinary: false));
    final legacy = readLegacy();
    (legacy['chatSessions'] as List).add(_row(_initial));
    (legacy['chatMessages'] as Map)[_initial] = [
      {'id': 'old-gui-user', 'text': 'Different conversation'},
    ];
    writeLegacy(legacy);
    final before = disk.readAsStringSync();

    final reopened = await OxPersistenceService.create(
      overrideFilePath: disk.path,
    );
    expect(reopened.legacyTargetUnavailable, isTrue);
    expect(() => reopened.saveSync({}), throwsStateError);
    expect(disk.readAsStringSync(), before);
  });

  test('普通续收与隐藏的待续收同时存在时各自保留', () {
    store.saveSync(_state());
    final legacy = readLegacy()..['chatHarnessReplay'] = _replay(_ordinary);
    writeLegacy(legacy);
    final logical = store.loadSync();
    expect(logical['chatHarnessReplay'], _replay(_ordinary));

    store.saveSync(logical..['chatHarnessReplay'] = null);
    for (var i = 0; i < 2; i++) {
      final packed = readLegacy();
      expect(packed['chatHarnessReplay'], isNull);
      expect((packed[_area] as Map)['deferredReplays'], {
        _initial: _replay(_initial),
      });
      store.saveSync(store.loadSync());
    }
  });

  test('引用写入和跟进追加直接按隐藏会话的归属落盘', () {
    store.saveSync(_state());
    final quote = {'session': _initial, 'agent': 'ox', 'selection': 'next'};
    store.saveChatQuoteSync(_initial, previous: 'selected', next: quote);
    expect(
      () => store.saveChatQuoteSync(_initial, previous: 'selected'),
      throwsStateError,
    );
    final reply = {'id': 'follow-up', 'text': 'Ready to review'};
    expect(
      store.appendFollowUpReplySync(
        agent: 'ox',
        session: _initial,
        reply: reply,
      ),
      isTrue,
    );

    final packed = readLegacy();
    expect((packed['chatMessages'] as Map)[_initial], isNull);
    expect((packed['chatQuoteDrafts'] as Map)[_initial], isNull);
    final logical = store.loadSync();
    expect((logical['chatQuoteDrafts'] as Map)[_initial], quote);
    expect(((logical['chatMessages'] as Map)[_initial] as List).last, reply);
  });

  test('已保存的命名历史在新版换 Agent 后继续隔离', () {
    final state = _state()..['chatHarnessReplay'] = null;
    store.saveSync(state);
    final providers = OxAppProviders(persistence: store)..restoreFromDisk();
    providers.upsertAgent(
      const OxAgentSummary(id: 'other-agent', name: 'Other'),
    );
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(providers.dispose);
    addTearDown(chat.dispose);
    chat.updateActiveSessionBinding(agentId: 'other-agent');

    expect(chat.activeSession.id, _initial);
    expect(chat.activeSession.desktopProjectRoute, isNull);
    expect(_ids(readLegacy()), [_ordinary]);
    expect(_ids(store.loadSync()), [_initial, _ordinary]);
    expect(chat.messages.first.text, 'Named provider history');
  });

  test('全量备份保留命名会话的保护区，普通备份沿用现有格式', () async {
    final source = OxBackupService(readState: store.loadSync);
    final target = OxBackupService(readState: () => {});
    store.saveSync({
      'chatSessions': [_row(_ordinary)],
      'agentId': 'ox',
    });
    final oldCompatible =
        source.exportSnapshot(OxBackupScope.all)['data'] as Map;
    expect(oldCompatible.containsKey(_area), isFalse);
    expect(_ids(oldCompatible), [_ordinary]);

    store.saveSync(_state());
    final snapshot = source.exportSnapshot(OxBackupScope.all);
    final document = await source.exportDocument(OxBackupScope.all);
    for (final raw in [jsonEncode(snapshot), document.json]) {
      final envelope = jsonDecode(raw) as Map;
      expect(envelope['format'], 'orionekox.backup.named-desktop');
      expect(envelope['version'], 2);
      final data = envelope['data'] as Map;
      expect(_ids(data), [_ordinary]);
      expect((data['chatMessages'] as Map)[_initial], isNull);
      expect((data[_area] as Map)['version'], 1);
      expect((await target.preflightDocument(raw)).ok, isTrue);
      final plan = await target.prepareDocument(raw);
      expect(_ids(plan.state), [_initial, _ordinary]);
      expect(
        (plan.state['chatDrafts'] as Map)[_initial],
        'Named provider draft',
      );
      expect(plan.state['chatHarnessReplay'], _replay(_initial));
    }

    final conflict = OxBackupService(
      readState: () => {
        'chatSessions': [_row(_initial)],
      },
    ).exportJson(OxBackupScope.all);
    expect(source.preflight(conflict).ok, isFalse);
    expect(() => source.prepareImport(conflict), throwsFormatException);
  });

  test('备份中的同 ID 命名会话按来源核对，配置或聊天不同则保留本机记录', () async {
    final initialState = _state()..['chatHarnessReplay'] = null;
    store.saveSync(initialState);
    final service = OxBackupService(readState: store.loadSync);
    final original = disk.readAsStringSync();
    for (final foreign in [
      _state()..['chatSessions'] = [_row(_initial, profile: 'another'), _row(_ordinary)],
      _state()..['chatMessages'] = {_initial: [{'id': 'other-turn', 'isUser': true, 'text': 'Separate chat'}]},
    ]) {
      final backup = OxBackupService(readState: () => foreign).exportJson(OxBackupScope.all);
      expect(service.preflight(backup).ok, isFalse);
      expect(() => service.prepareImport(backup), throwsFormatException);
      expect(disk.readAsStringSync(), original);
    }
    final same = service.exportJson(OxBackupScope.all);
    expect(service.preflight(same).ok, isTrue);

    final detached = OxBackupService(readState: () => {
      'chatDrafts': {_initial: 'Detached draft'},
    }).exportJson(OxBackupScope.all);
    expect(service.preflight(detached).ok, isFalse);
    expect(() => service.prepareImport(detached), throwsFormatException);
    expect(disk.readAsStringSync(), original);
  });
}
