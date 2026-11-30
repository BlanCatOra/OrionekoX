import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_group_conversation_store.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

const _first = OxGroupMember(agentId: 'first', name: '第一位成员');
const _second = OxGroupMember(agentId: 'second', name: '第二位成员');
const _third = OxGroupMember(agentId: 'third', name: '第三位成员');
const _stateKey = OxPersistenceService.groupConversationsKey;

bool _available(String agentId) => true;

void main() {
  late Directory directory;
  late String path;
  late OxPersistenceService disk;
  late OxGroupConversationStore store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ox_group_store_');
    path = '${directory.path}/state.json';
    disk = OxPersistenceService(filePath: path);
    store = _open(disk);
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test('用户消息与成员快照提交后清理本群草稿，并保留其他会话状态', () {
    final first = store.create(
      title: '讨论组',
      members: [_second, _first, _second],
    );
    final second = store.create(title: '记录组', members: [_third]);
    final attachments = <Map<String, dynamic>>[
      {'name': '记录.txt', 'mime': 'text/plain'},
    ];
    final quote = <String, dynamic>{'id': 'old-message', 'text': '前一条消息'};
    store.saveDraft(
      first.id,
      OxGroupDraft(text: '写在草稿中', attachments: attachments, quote: quote),
    );
    store.saveDraft(second.id, const OxGroupDraft(text: '另一个群的草稿'));
    disk.saveSync({
      'theme': 'paperInk',
      'chatDrafts': {'private': '私聊草稿'},
      'chatMessages': {
        'private': [
          {'id': 'private-message', 'text': '私聊文本'},
        ],
      },
    });

    final run = store.enqueue(
      first.id,
      text: '群聊文本',
      attachments: attachments,
      quote: quote,
      isEligible: _available,
    );
    attachments.single['name'] = '替换后的文件';
    quote['text'] = '已经改变的引用';

    final latest = disk.loadSync();
    expect(latest['theme'], 'paperInk');
    expect(latest['chatDrafts'], {'private': '私聊草稿'});
    expect(latest['chatMessages']['private'].single['id'], 'private-message');
    final row = (latest[_stateKey] as List).first as Map;
    expect(row['draft'], {'text': ''});
    expect((row['runs'] as List).single['id'], run.id);
    expect(store.byId(second.id)?.draft.text, '另一个群的草稿');
    expect(run.members.map((member) => member.agentId), ['second', 'first']);
    expect(run.attachments.single['name'], '记录.txt');
    expect(run.quote?['text'], '前一条消息');

    final reopened = _open(OxPersistenceService(filePath: path));
    final restored = reopened.byId(first.id)!.runs.single;
    expect(restored.id, run.id);
    expect(
      restored.members.map((member) => member.id),
      run.members.map((member) => member.id),
    );
    expect(restored.attachments, run.attachments);
    expect(restored.quote, run.quote);
    expect(reopened.byId(second.id)?.draft.text, '另一个群的草稿');
  });

  test('冷启动仅标记中断，明确重试保留完成回复和旧尝试事件', () {
    final group = store.create(
      title: '讨论组',
      members: [_first, _second, _third],
    );
    final run = store.enqueue(group.id, text: '问题', isEligible: _available);
    final [first, second, third] = run.members;
    final firstAttempt = store.startMember(group.id, run.id, first.id)!;
    final visibleReply = {'id': first.id, 'text': '已完成'};
    expect(store.startMember(group.id, run.id, first.id), isNull);
    expect(
      store.finishMember(
        group.id,
        run.id,
        first.id,
        attempt: firstAttempt.attempt,
        state: OxGroupMemberState.complete,
        reply: visibleReply,
      ),
      isTrue,
    );

    final secondAttempt = store.startMember(group.id, run.id, second.id)!;
    final partial = {
      'id': second.id,
      'text': '部分回复',
      'harnessEvents': [
        {'id': 'event-a', 'kind': 'tool_start'},
      ],
    };
    expect(
      store.checkpointMember(
        group.id,
        run.id,
        second.id,
        attempt: secondAttempt.attempt,
        reply: partial,
      ),
      isTrue,
    );

    final recovered = _open(OxPersistenceService(filePath: path));
    OxGroupRun current() => recovered.byId(group.id)!.runs.single;
    expect(current().members.map((member) => member.state), [
      OxGroupMemberState.complete,
      OxGroupMemberState.interrupted,
      OxGroupMemberState.interrupted,
    ]);
    expect(current().members[1].reply, partial);
    expect(recovered.startMember(group.id, run.id, second.id), isNull);
    expect(recovered.startMember(group.id, run.id, third.id), isNull);
    expect(
      recovered
          .retry(
            group.id,
            run.id,
            isEligible: (agentId) => agentId != second.agentId,
          )
          .map((member) => member.id),
      [third.id],
    );
    expect(
      recovered
          .retry(group.id, run.id, isEligible: _available)
          .map((member) => member.id),
      [second.id],
    );

    final retry = recovered.startMember(group.id, run.id, second.id)!;
    expect(retry.attempt, secondAttempt.attempt + 1);
    expect(retry.previousReplies, [partial]);
    expect(
      recovered.checkpointMember(
        group.id,
        run.id,
        second.id,
        attempt: secondAttempt.attempt,
        reply: {'text': '迟到的事件'},
      ),
      isFalse,
    );
    expect(
      recovered.finishMember(
        group.id,
        run.id,
        second.id,
        attempt: secondAttempt.attempt,
        state: OxGroupMemberState.complete,
        reply: {'text': '迟到的结果'},
      ),
      isFalse,
    );
    final result = {'id': second.id, 'text': '重试后的结果'};
    expect(
      recovered.finishMember(
        group.id,
        run.id,
        second.id,
        attempt: retry.attempt,
        state: OxGroupMemberState.complete,
        reply: result,
      ),
      isTrue,
    );
    expect(recovered.cancel(group.id, run.id), isTrue);
    expect(current().members.map((member) => member.state), [
      OxGroupMemberState.complete,
      OxGroupMemberState.complete,
      OxGroupMemberState.cancelled,
    ]);
    expect(current().members[0].reply, visibleReply);
    expect(current().members[1].reply, result);
    expect(current().members[1].previousReplies, [partial]);
  });

  test('取消后迟到的结果无效，修改成员只影响以后的发送', () {
    final group = store.create(title: '讨论组', members: [_first, _second]);
    final run = store.enqueue(group.id, text: '问题', isEligible: _available);
    final first = store.startMember(group.id, run.id, run.members.first.id)!;
    expect(store.cancel(group.id, run.id), isTrue);
    expect(
      store.finishMember(
        group.id,
        run.id,
        first.id,
        attempt: first.attempt,
        state: OxGroupMemberState.complete,
      ),
      isFalse,
    );
    store.update(
      group.id,
      title: '讨论组',
      members: [
        _third,
        const OxGroupMember(agentId: 'first', name: '更新名称'),
      ],
    );
    final pending = store
        .retry(group.id, run.id, isEligible: _available)
        .single;
    expect(pending.id, first.id);
    expect(pending.name, _first.name);
    expect(
      store.startMember(
        group.id,
        run.id,
        pending.id,
        isEligible: (agentId) => false,
      ),
      isNull,
    );
    final later = store.enqueue(
      group.id,
      text: '下一条问题',
      isEligible: _available,
    );
    expect(later.members.map((member) => member.agentId), ['third', 'first']);
    expect(later.members.last.name, '更新名称');
  });

  test('写盘失败保留草稿与任务状态，旧快照无法覆盖新记录', () {
    final group = store.create(title: '讨论组', members: [_first]);
    store.saveDraft(group.id, const OxGroupDraft(text: '仍需发送'));
    final stale = _open(disk);
    final original = File(path);
    final saved = original.renameSync('$path.saved');
    final blocked = Directory(path)..createSync();
    try {
      expect(
        () => store.enqueue(group.id, text: '仍需发送', isEligible: _available),
        throwsA(isA<FileSystemException>()),
      );
      expect(store.byId(group.id)?.draft.text, '仍需发送');
      expect(store.byId(group.id)?.runs, isEmpty);
    } finally {
      blocked.deleteSync();
      saved.renameSync(path);
    }

    final run = store.enqueue(group.id, text: '发送', isEligible: _available);
    var retained = original.renameSync('$path.saved');
    blocked.createSync();
    try {
      expect(
        () => store.startMember(group.id, run.id, run.members.single.id),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        store.byId(group.id)?.runs.single.members.single.state,
        OxGroupMemberState.queued,
      );
    } finally {
      blocked.deleteSync();
      retained.renameSync(path);
    }
    expect(
      () => stale.saveDraft(group.id, const OxGroupDraft(text: '陈旧草稿')),
      throwsStateError,
    );
    expect(store.byId(group.id)?.draft.text, isEmpty);
    expect(stale.byId(group.id)?.draft.text, '仍需发送');
    final claim = store.startMember(group.id, run.id, run.members.single.id)!;
    final persistedRun =
        ((disk.loadSync()[_stateKey] as List).single['runs'] as List).single;
    expect((persistedRun['members'] as List).single['state'], 'sending');
    expect((persistedRun['members'] as List).single['attempt'], claim.attempt);
  });

  test('续接旧群沿用归档标识、顺序、归属和附件元数据', () {
    final old = [
      {
        'id': 'old-question',
        'role': 'user',
        'text': '旧问题',
        'memberStates': [
          {'sourceId': 'old-agent', 'state': 'interrupted'},
        ],
      },
      {
        'id': 'old-reply',
        'role': 'assistant',
        'text': '旧回复',
        'senderSourceId': 'old-agent',
        'senderAgentId': _first.agentId,
        'reply': {'id': 'old-question', 'text': '旧问题'},
        'attachment': {'name': '记录.txt', 'fileName': '1234.txt', 'bytes': 32},
      },
    ];
    disk.saveSync({
      'legacyAndroidGroups': [
        {'id': '29', 'title': '旧群聊', 'messages': old},
      ],
    });
    final continued = store.create(
      legacyGroupId: '29',
      legacyMessages: old,
      title: '旧群聊',
      members: [_first],
    );
    expect(continued.id, '29');
    expect(continued.legacyGroupId, '29');
    expect(continued.legacyMessages, old);
    expect(continued.runs, isEmpty);
    final again = store.create(legacyGroupId: '29', title: '其他名称', members: []);
    expect(again, same(continued));
    final reopened = _open(OxPersistenceService(filePath: path));
    expect(reopened.groups.single.legacyMessages, old);
    expect(disk.loadSync()['legacyAndroidGroups'].single['messages'], old);
  });

  test('慢速凭据提交保留等待期间写入的群聊记录', () async {
    final vault = _PausedVault();
    final pendingDisk = OxPersistenceService(
      filePath: path,
      vaultClient: vault,
    );
    final pendingStore = _open(pendingDisk);
    final group = pendingStore.create(title: '讨论组', members: [_first]);
    final oldSnapshot = pendingDisk.loadSync();
    final saving = pendingDisk.saveConfirmed({
      ...oldSnapshot,
      'theme': 'liquidGlass',
      'providers': [
        {'id': 'provider', 'apiKey': 'synthetic-credential'},
      ],
    });
    await vault.started.future;
    try {
      pendingStore.saveDraft(group.id, const OxGroupDraft(text: '等待期间的草稿'));
    } finally {
      vault.resume.complete();
      await saving;
    }
    expect(pendingDisk.loadSync()['theme'], 'liquidGlass');
    expect(
      (pendingDisk.loadSync()[_stateKey] as List).single['draft']['text'],
      '等待期间的草稿',
    );
  });
}

OxGroupConversationStore _open(OxPersistenceService disk) =>
    OxGroupConversationStore(persistence: disk)..restoreSync(disk.loadSync());

class _PausedVault implements OxVaultClient {
  final started = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async {
    started.complete();
    await resume.future;
    return {for (final slot in entries.keys) slot: 'ox1:synthetic'};
  }

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(Map<String, String> entries) =>
      throw UnsupportedError('测试期间无需读取密文');
}
