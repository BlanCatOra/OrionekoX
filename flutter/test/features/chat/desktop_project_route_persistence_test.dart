import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _session = 's_project';
const _otherSession = 's_other';
const _agent = 'project';
const _otherAgent = 'other';
const _snapshotKey = OxPersistenceService.desktopProjectRoutesKey;

// d0538358 从会话行读取已知字段后重新写入，顶层状态沿用 loadSync 的副本。
const _legacySessionKeys = {
  'id',
  'title',
  'agentId',
  'updatedAt',
  'modelOverride',
  'memoryScope',
  'memoryBinding',
  'desktopPetId',
  'transcriptDigest',
  'pendingChatFeedback',
  'replyFork',
  'terminalSession',
  'terminalReplay',
  'desktopSync',
  'desktopReceipt',
  'nativeHistoryPrefix',
};

Map<String, dynamic> _row(Map<String, dynamic> state, String id) =>
    (state['chatSessions'] as List)
        .whereType<Map<String, dynamic>>()
        .singleWhere((session) => session['id'] == id);

void main() {
  late Directory root;
  late OxPersistenceService store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-route-persistence-');
    store = OxPersistenceService(filePath: '${root.path}/state.json');
    addTearDown(() => root.delete(recursive: true));
  });

  T openChat<T>(T Function(OxChatRuntimeController) check) {
    final persistence = OxPersistenceService(filePath: store.filePath);
    final providers = OxAppProviders(persistence: persistence)
      ..restoreFromDisk();
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    try {
      return check(chat);
    } finally {
      chat.dispose();
      providers.dispose();
    }
  }

  void seed({
    bool initial = false,
    bool withHistory = true,
    String baseBackend = 'claude',
  }) {
    final active = initial ? 's_main' : _session;
    store.saveSync({
      'agents': [
        OxAgentSummary(
          id: _agent,
          name: 'Project assistant',
          harness: baseBackend,
          harnessEndpoint: oxDesktopHarnessEndpoint,
          harnessCwd: '${root.path}/project',
          harnessModel: 'base-model',
        ).toJson(),
        const OxAgentSummary(id: _otherAgent, name: 'Other assistant').toJson(),
      ],
      'agentId': _agent,
      'sessionId': active,
      'chatSessions': [
        {
          'id': active,
          'agentId': _agent,
          'title': 'Project conversation',
          'updatedAt': '刚刚',
          if (initial)
            'initialProjectRoutePending': true
          else
            'desktopProjectRoute': {
              'name': 'review',
              'backend': 'opencode',
              'model': 'review-model',
              'cwd': '${root.path}/project',
            },
        },
        {'id': _otherSession, 'agentId': _otherAgent, 'title': 'Other chat'},
      ],
      if (!initial && withHistory)
        'chatMessages': {
          active: [
            {
              'id': 'user-one',
              'isUser': true,
              'text': 'Review the outline',
              'backend': 'opencode',
              'model': 'review-model',
            },
            {
              'id': 'reply-one',
              'turnId': 'user-one',
              'text': 'Outline reviewed',
              'backend': 'opencode',
              'nativeSession': 'native-original',
              'model': 'review-model',
            },
          ],
        },
    });
    // 验证行内旧数据可读，并通过新版运行时创建顶层兼容记录。
    expect(store.loadSync()[_snapshotKey], isNull);
    openChat((chat) {
      if (!initial) {
        expect(chat.activeSession.desktopProjectRoute?.name, 'review');
      }
      chat.flushDraftNow();
    });
  }

  void legacySave(void Function(Map<String, dynamic>) edit) {
    final legacy = OxPersistenceService(filePath: store.filePath);
    final data = legacy.loadSync();
    data['chatSessions'] = [
      for (final row in (data['chatSessions'] as List).whereType<Map>())
        <String, dynamic>{
          for (final key in _legacySessionKeys)
            if (row.containsKey(key)) key: row[key],
        },
    ];
    edit(data);
    legacy.saveSync(data);
  }

  test('旧版改标题和草稿后恢复同一项目绑定', () {
    seed();
    final snapshot = store.loadSync()[_snapshotKey];
    expect(snapshot, isA<Map>().having((row) => row['version'], 'version', 1));

    legacySave((data) {
      _row(data, _session)['title'] = 'Renamed in legacy GUI';
      data['chatDrafts'] = {_session: 'Kept draft'};
    });
    final rewritten = store.loadSync();
    expect(_row(rewritten, _session), isNot(contains('desktopProjectRoute')));
    expect(rewritten[_snapshotKey], snapshot);

    openChat((chat) {
      expect(chat.activeSession.title, 'Renamed in legacy GUI');
      expect(chat.currentDraft, 'Kept draft');
      expect(chat.activeSession.desktopProjectRoute?.name, 'review');
      final config = chat.harnessConfigForSession(chat.activeSession)!;
      expect(config.harness, 'opencode');
      expect(config.model, 'review-model');
      expect(config.cwd, '${root.path}/project');
      expect(chat.messages.last.nativeSession, 'native-original');
    });
    expect(_row(store.loadSync(), _session), contains('desktopProjectRoute'));
  });

  test('旧版保存空白初始会话后保留首次路由选择', () {
    seed(initial: true);
    legacySave((_) {});
    expect(
      _row(store.loadSync(), 's_main'),
      isNot(contains('initialProjectRoutePending')),
    );

    openChat((chat) {
      expect(chat.activeSession.toJson()['initialProjectRoutePending'], true);
      expect(chat.activeSession.desktopProjectRoute, isNull);
    });
  });

  test('单独保存的跟进回执不会使项目快照失效', () {
    seed();
    openChat((chat) {
      expect(
        chat.saveFollowUpUpdate(
          (agent: _agent, session: _session, message: 'status', turn: 'watch'),
          'Review is ready',
          'Review is ready',
        ),
        isTrue,
      );
    });
    legacySave((_) {});

    openChat((chat) {
      expect(chat.activeSession.desktopProjectRoute?.name, 'review');
      expect(chat.messages.last.id, 'status');
    });
  });

  test('全量备份携带会话配置，忽略设备本地的兼容记录', () {
    seed();
    final source = OxBackupService(
      readState: store.loadSync,
      statePath: store.filePath,
    );
    final backup = source.exportSnapshot(OxBackupScope.all);
    final data = backup['data'] as Map<String, dynamic>;
    expect(_row(data, _session), contains('desktopProjectRoute'));
    expect(data, isNot(contains(_snapshotKey)));

    data[_snapshotKey] = store.loadSync()[_snapshotKey];
    final target = OxBackupService(readState: () => {});
    final imported = target.prepareImport(jsonEncode(backup)).state;
    expect(_row(imported, _session), contains('desktopProjectRoute'));
    expect(imported, isNot(contains(_snapshotKey)));
  });

  test('新版换 Agent 后立即清除回退记录', () {
    seed();
    openChat((chat) => chat.updateActiveSessionBinding(agentId: _otherAgent));
    expect(store.loadSync()[_snapshotKey], isNull);
    legacySave((data) => _row(data, _session)['agentId'] = _agent);

    openChat((chat) => expect(chat.activeSession.desktopProjectRoute, isNull));
  });

  test('旧版更换 Agent 后丢弃旧快照', () {
    seed();
    legacySave((data) => _row(data, _session)['agentId'] = _otherAgent);

    openChat((chat) {
      expect(chat.activeSession.agentId, _otherAgent);
      expect(chat.activeSession.desktopProjectRoute, isNull);
    });
    expect(store.loadSync()[_snapshotKey], isNull);
  });

  test('旧版删除会话后移除该会话的回退记录', () {
    seed();
    legacySave((data) {
      (data['chatSessions'] as List).removeWhere(
        (row) => row['id'] == _session,
      );
      (data['chatMessages'] as Map).remove(_session);
      data['sessionId'] = _otherSession;
    });

    openChat((chat) => expect(chat.sessions.single.id, _otherSession));
    expect(store.loadSync()[_snapshotKey], isNull);
  });

  test('旧版清空后复用未发过消息的会话 ID，旧路由不会复活', () {
    seed(withHistory: false);
    legacySave((data) {
      data['chatSessions'] = [
        {
          'id': _session,
          'agentId': _agent,
          'title': 'New conversation',
          'updatedAt': '2025-01-01T00:00:00.000',
        },
      ];
      data['chatMessages'] = <String, dynamic>{};
    });

    openChat((chat) => expect(chat.activeSession.desktopProjectRoute, isNull));
    expect(store.loadSync()[_snapshotKey], isNull);
  });

  test('旧版切换工作目录后丢弃快照，切回原目录也不恢复', () {
    seed();
    void changeWorkspace(Map<String, dynamic> state, String directory) {
      final agent = (state['agents'] as List).singleWhere(
        (row) => row['id'] == _agent,
      );
      agent['harnessCwd'] = directory;
    }

    final changedDirectory = '${root.path}/another-project';
    legacySave((data) => changeWorkspace(data, changedDirectory));
    openChat((chat) {
      expect(chat.activeSession.desktopProjectRoute, isNull);
      expect(
        chat.harnessConfigForSession(chat.activeSession)?.cwd,
        changedDirectory,
      );
    });
    expect(store.loadSync()[_snapshotKey], isNull);

    legacySave((data) => changeWorkspace(data, '${root.path}/project'));
    openChat((chat) => expect(chat.activeSession.desktopProjectRoute, isNull));
  });

  for (final (backend, native) in [
    ('claude', 'native-other-backend'),
    ('opencode', 'native-other-session'),
    ('claude', ''),
  ]) {
    test('旧版保存 $backend 轮次后不恢复旧路由 ($native)', () {
      seed(baseBackend: backend);
      legacySave((data) {
        final history = (data['chatMessages'] as Map)[_session] as List;
        history.addAll([
          {
            'id': 'legacy-user',
            'isUser': true,
            'text': 'Continue the review',
            'backend': backend,
            'model': 'base-model',
          },
          {
            'id': 'legacy-reply',
            'turnId': 'legacy-user',
            'backend': backend,
            if (native.isNotEmpty) 'nativeSession': native,
            'deliveryState': native.isEmpty ? 'streaming' : 'sent',
            'model': 'base-model',
            'text': 'Further review',
          },
        ]);
      });

      openChat((chat) {
        expect(chat.activeSession.desktopProjectRoute, isNull);
        expect(
          chat.harnessConfigForSession(chat.activeSession)?.harness,
          backend,
        );
        expect(chat.messages.last.backend, backend);
        expect(chat.messages.last.nativeSession, native);
      });
      expect(store.loadSync()[_snapshotKey], isNull);
    });
  }
}
