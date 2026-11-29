import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace.dart';
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _agentId = 'reading-room';
const _otherAgent = 'archive-room';

OxWorkspaceFile _published(
  String name,
  DateTime at, {
  String agent = _agentId,
}) {
  final file = OxWorkspacePublish.prepare(
    {'name': name, 'content': '阅览室计划。'},
    agentId: agent,
    sessionId: 'source-session',
    messageId: 'source-reply',
    turnId: 'source-turn',
    sourceMessageDigest: 'source-digest',
    callId: name,
  );
  final publication = file.publication!;
  return file.copyWith(
    publication: OxWorkspacePublication(
      id: publication.id,
      versionDigest: publication.versionDigest,
      publishedAtMs: at.millisecondsSinceEpoch,
    ),
  );
}

void main() {
  final day = DateTime(2028, 2, 29);
  final nextDay = DateTime(2028, 3, 1);
  final now = nextDay.subtract(const Duration(milliseconds: 1));
  late OxWorkspaceStore workspace;
  late OxAgentAccountStore store;
  late OxAgentAccountsService accounts;
  late DateTime clock;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'ox-activity-tool-',
    );
    addTearDown(() => directory.delete(recursive: true));
    workspace = OxWorkspaceStore();
    addTearDown(workspace.dispose);
    clock = day;
    store = OxAgentAccountStore(
      null,
      vault: SyntheticKeyedVault(),
      resolveDirectory: () async => '${directory.path}/accounts',
      now: () => clock,
    );
    accounts = OxAgentAccountsService(store, isAgentActive: (_) => true);
    addTearDown(accounts.dispose);
  });

  Future<String> read(
    Map<String, dynamic> arguments, {
    OxAgentAccountsService? source,
  }) => OxAgentActivityTool.read(
    workspace,
    source ?? accounts,
    arguments,
    agentId: _agentId,
    checkCurrent: () {},
    now: now.toUtc(),
  );

  OxWorkspaceArtifactLink share(Map<String, dynamic> arguments) =>
      OxAgentActivityTool.share(
        workspace,
        arguments,
        agentId: _agentId,
        checkCurrent: () {},
      );

  test('按本机日期合并发布作品和社区结果，只返回允许的字段', () async {
    final note = _published('阅览室.md', now).copyWith(path: '阅览室 (2).md');
    final opening = _published('开馆.md', day);
    workspace
      ..upsert(note)
      ..upsert(opening)
      ..upsert(
        _published('前一天.md', day.subtract(const Duration(milliseconds: 1))),
      )
      ..upsert(_published('次日.md', nextDay))
      ..upsert(_published('其他 Agent.md', day, agent: _otherAgent));
    Future<OxAgentAccount> connect(String agent) => store.saveAccount(
      agentId: agent,
      origin: Uri.parse('https://social.example'),
      label: '阅读社内部别名',
      identity: const OxAgentSocialIdentity(
        remoteId: 'remote-account',
        handle: 'reader',
      ),
      accessToken: 'fixture-account-token',
      allowRead: true,
      allowDrafts: true,
      allowAutomation: true,
    );

    final own = await connect(_agentId);
    final other = await connect(_otherAgent);
    final draftAt = clock = day.add(const Duration(hours: 2));
    final draft = await store.saveDraft(
      account: own,
      id: 'private-draft-id',
      text: '草稿正文。',
      visibility: OxAgentPostVisibility.followers,
      actor: OxAgentAccountActor.workflow,
      sessionId: 'private-session-id',
    );
    final postAt = clock = day.add(const Duration(hours: 4));
    final claim = await store.beginPublish(
      await accounts.reviewDraft(_agentId, draft.id),
    );
    await store.finishPublish(
      claim,
      result: OxAgentAccountResult.succeeded,
      remoteId: 'remote-post-id',
    );
    final homeAt = clock = day.add(const Duration(hours: 6));
    await store.recordHome(
      own,
      actor: OxAgentAccountActor.agent,
      sessionId: 'private-session-id',
      result: OxAgentAccountResult.rejected,
      detail: 'auth_expired',
    );
    await store.recordHome(
      other,
      actor: OxAgentAccountActor.agent,
      sessionId: 'other-session',
      result: OxAgentAccountResult.succeeded,
    );
    await store.setPaused(own, true);

    Map<String, Object> artifact(OxWorkspaceFile file, DateTime at) => {
      'type': 'artifact',
      'artifact_id': file.publication!.id,
      'path': file.path,
      'occurred_at': at.toUtc().toIso8601String(),
    };
    Map<String, Object> community(
      String action,
      String actor,
      String result,
      DateTime at,
    ) => {
      'type': 'community',
      'action': action,
      'actor': actor,
      'result': result,
      'occurred_at': at.toUtc().toIso8601String(),
    };
    final result = await read({});
    expect(jsonDecode(result), {
      'date': '2028-02-29',
      'events': [
        artifact(note, now),
        community('home', 'agent', 'rejected', homeAt),
        community('publish', 'user', 'succeeded', postAt),
        community('draft', 'workflow', 'succeeded', draftAt),
        artifact(opening, day),
      ],
      'has_more': false,
      'community_available': true,
    });
    expect(OxAgentActivityTool.linksInRead(result).map((link) => link.path), [
      note.path,
      opening.path,
    ]);
  });

  test('校验日期和筛选条件，按时间截取默认和指定条数', () async {
    for (var minute = 0; minute < 16; minute++) {
      workspace.upsert(
        _published('开馆记录 $minute.md', day.add(Duration(minutes: minute))),
      );
    }
    for (final (arguments, expectedCount) in [
      ({'date': '2028-02-29', 'kind': 'artifact'}, 8),
      ({'kind': 'artifact', 'limit': 15}, 15),
    ]) {
      final result = jsonDecode(await read(arguments)) as Map;
      expect(result['has_more'], isTrue);
      expect(result.containsKey('community_available'), isFalse);
      expect((result['events'] as List).map((event) => event['path']), [
        for (var minute = 15; minute > 15 - expectedCount; minute--)
          '开馆记录 $minute.md',
      ]);
    }
    for (final arguments in <Map<String, dynamic>>[
      {'date': '2027-02-29'},
      {'date': '2028-03-01'},
      {'date': '1969-12-31'},
      {'date': '2028-02-29\n'},
      {'date': null},
      {'kind': 'diary'},
      {'limit': 0},
      {'limit': 16},
      {'limit': 1.0},
      {'agent_id': _otherAgent},
    ]) {
      await expectLater(
        read(arguments),
        throwsFormatException,
        reason: '$arguments',
      );
    }
  });

  test('区分社区无活动和存储不可用，重新核对读取期间的授权', () async {
    final open = jsonDecode(await read({'kind': 'community'})) as Map;
    expect(open['events'], isEmpty);
    expect(open['community_available'], isTrue);

    final opening = Completer<void>();
    final load = Completer<String>();
    final unavailable = OxAgentAccountsService(
      OxAgentAccountStore(
        null,
        resolveDirectory: () {
          if (!opening.isCompleted) opening.complete();
          return load.future;
        },
      ),
      isAgentActive: (_) => true,
    );
    addTearDown(unavailable.dispose);
    workspace.upsert(_published('阅览室.md', now));
    final artifactOnly = jsonDecode(
      await read({'kind': 'artifact'}, source: unavailable),
    ) as Map;
    expect(artifactOnly['events'], hasLength(1));
    expect(opening.isCompleted, isFalse);

    var current = true;
    final pending = OxAgentActivityTool.read(
      workspace,
      unavailable,
      {},
      agentId: _agentId,
      checkCurrent: () {
        if (!current) throw StateError('会话已更改');
      },
      now: now,
    );
    final rejected = expectLater(pending, throwsStateError);
    await opening.future;
    current = false;
    load.complete('');
    await rejected;
    final partial = jsonDecode(await read({}, source: unavailable)) as Map;
    expect(partial['events'], hasLength(1));
    expect(partial['community_available'], isFalse);
  });

  test('分享精确作品路径并拒绝其他 Agent、导入与已失效作品', () async {
    final artifact = _published('阅览室.md', day).copyWith(
      path: '阅览室 (2).md',
      origin: OxWorkspaceOrigin.userModified,
      content: '阅览室编辑稿。',
    );
    final imported = _published('备份.md', day);
    final backup = OxBackupWorkspace.inspect(
      {'scope': 'all'},
      {
        OxBackupWorkspace.localKey: {
          'files': [imported.toJson()],
        },
      },
    )!;
    workspace.restore(backup.merge(workspace.toJson()).state);
    expect(workspace.byPath(imported.path)?.isArtifact, isTrue);
    final other = _published('档案室.md', day, agent: _otherAgent);
    final snapshot = _published(
      '快照.md',
      day,
    ).copyWith(origin: OxWorkspaceOrigin.snapshotReadOnly);
    workspace
      ..upsert(artifact)
      ..upsert(other)
      ..upsert(snapshot);
    final id = artifact.publication!.id;
    final link = share({'artifact_id': id});
    expect(link.toJson(), {'id': id, 'path': artifact.path});
    expect(OxAgentActivityTool.canShare(workspace, _agentId, link), isTrue);
    expect(OxAgentActivityTool.canShare(workspace, _otherAgent, link), isFalse);
    expect(
      () => share({'artifact_id': id, 'path': artifact.path}),
      throwsFormatException,
    );
    expect(() => share({'artifact_id': artifact.path}), throwsFormatException);
    for (final target in [other, imported, snapshot]) {
      expect(
        () => share({'artifact_id': target.publication!.id}),
        throwsStateError,
      );
    }

    workspace.setStatus(artifact.path, OxWorkspaceStatus.missingOriginal);
    expect(() => share({'artifact_id': id}), throwsStateError);
    expect(OxAgentActivityTool.canShare(workspace, _agentId, link), isFalse);
    workspace.upsert(_published('替换记录.md', day).copyWith(path: artifact.path));
    expect(() => share({'artifact_id': id}), throwsStateError);
    expect(OxAgentActivityTool.canShare(workspace, _agentId, link), isFalse);
  });
}
