import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/migration/ox_legacy_groups.dart';

void main() {
  late Directory files;
  setUp(() async {
    files = await Directory.systemTemp.createTemp('ox_legacy_groups_');
  });
  tearDown(() => files.delete(recursive: true));

  Future<File> write(String relative, String text) async {
    final file = File('${files.path}/$relative');
    await file.parent.create(recursive: true);
    return file.writeAsString(text);
  }

  Future<File> chat(
    String id,
    List<Map<String, dynamic>> rows, {
    String fileName = 'chat.json',
  }) => write('oxgroups/$id/$fileName', jsonEncode(rows));

  Future<OxLegacyGroups> plan(
    Map<String, Object?> preferences, {
    Map<String, dynamic> current = const {},
    Map<String, String> agentIds = const {},
    Set<String> completed = const {},
  }) => oxPlanLegacyGroups(
    files: files,
    current: current,
    preferences: preferences,
    agentIds: agentIds,
    completedSourceIds: completed,
  );

  test(
    'preserves journal order, historical senders, quotes and job outcomes',
    () async {
      final source = [
        {
          ..._row('user', '  文本原样\n', id: 'request', ts: 110),
          'kind': 'group_request',
          'delivery': 'sending',
          'payload': jsonEncode({
            'members': [
              {
                'id': 'left-job',
                'agent': 'left',
                'name': '同名',
                'delivery': 'complete',
              },
              {
                'id': 'right-job',
                'agent': 'right',
                'name': '同名',
                'delivery': 'sending',
              },
              {
                'id': 'former-job',
                'agent': 'former',
                'name': '曾经的成员',
                'delivery': 'failed',
                'error': '请求失败',
              },
            ],
          }),
        },
        {
          ..._row('assistant', '第一段', id: 'segment-a', ts: 112),
          'kind': 'reply_segment',
          'turn_id': 'left-job',
          'owner_id': 'left',
          'sender': '同名',
          'context_message': jsonEncode({
            'role': 'assistant',
            'content': '第一段\n第二段',
          }),
        },
        {
          ..._row('assistant', '第二段', id: 'segment-b', ts: 115),
          'kind': 'reply_segment',
          'turn_id': 'left-job',
          'owner_id': 'left',
          'sender': '同名',
          'context_skip': true,
        },
        {
          ..._row('assistant', '工具调用', id: 'tool-call', ts: 113),
          'kind': 'tool',
          'turn_id': 'right-job',
          'payload': jsonEncode({'t': '读取时间', 'b': '调用参数', 'e': false}),
          'context_message': jsonEncode({
            'role': 'assistant',
            'tool_calls': [
              {
                'id': 'tool-1',
                'function': {'name': 'read_time', 'arguments': '{}'},
              },
            ],
          }),
        },
        {
          ..._row('assistant', '工具返回', id: 'tool-result', ts: 113),
          'kind': 'tool',
          'turn_id': 'right-job',
          'payload': jsonEncode({'t': '读取时间', 'b': '环境不可用', 'e': true}),
          'context_message': jsonEncode({
            'role': 'tool',
            'tool_call_id': 'tool-1',
            'content': '环境不可用',
          }),
        },
        {
          ..._row('assistant', '旧格式发送者', id: 'legacy-speaker', ts: 114),
          'sender': 'right',
        },
        {
          ..._row('assistant', '旧格式同名发送者', id: 'unknown-speaker', ts: 114),
          'sender': '同名',
        },
        {
          ..._row('assistant', '已移除成员的记录', id: 'former-message', ts: 114),
          'turn_id': 'former-job',
        },
        {
          ..._row('user', '引用回复', id: 'quote', ts: 114),
          'reply_to_id': 'legacy-speaker',
          'reply_to_sender': 'right',
          'reply_to_text': '当时的原文快照',
          'delivery': 'cancelled',
          'delivery_error': '已取消',
        },
      ];
      final journal = await chat('42', source);
      const preferences = {
        'chat_42': 'left, right, left, ,right',
        'name_42': '群聊名称',
        'created_42': true,
      };
      final current = <String, dynamic>{
        'agents': [
          {'id': 'live-left', 'name': '现用名称'},
          {'id': 'same-name-new-agent', 'name': '同名'},
        ],
        'chatSessions': [
          {'id': 'current-session', 'agentId': 'live-left'},
        ],
        'activeChatSessionId': 'current-session',
      };
      final result = await plan(
        preferences,
        current: current,
        agentIds: {'left': 'live-left', 'right': 'deleted-right'},
      );

      expect(result.hasPending, isFalse);
      expect(result.completedSourceIds, {'42'});
      expect(result.state['chatSessions'], current['chatSessions']);
      expect(result.state['activeChatSessionId'], 'current-session');
      expect(current.containsKey(oxLegacyGroupHistoryKey), isFalse);
      final group = _groups(result).single;
      expect(group['id'], '42');
      expect(group['title'], '群聊名称');
      expect(group['locallyCreated'], isTrue);
      expect(group['updatedAtMs'], 115);
      expect(group['members'], [
        {'sourceId': 'left', 'name': '同名', 'agentId': 'live-left'},
        {'sourceId': 'right', 'name': '同名'},
      ]);
      final messages = _messages(group);
      expect(
        messages.map((row) => row['text']),
        source.map((row) => row['content']),
      );
      expect(messages[0]['sender'], '我');
      expect(messages[0]['state'], 'interrupted');
      expect(messages[0]['memberStates'], [
        {'sourceId': 'left', 'name': '同名', 'state': 'complete'},
        {'sourceId': 'right', 'name': '同名', 'state': 'interrupted'},
        {
          'sourceId': 'former',
          'name': '曾经的成员',
          'state': 'failed',
          'error': '请求失败',
        },
      ]);
      expect(messages[1]['senderSourceId'], 'left');
      expect(messages[2]['senderSourceId'], 'left');
      expect(messages[3]['role'], 'tool');
      expect(messages[3]['sender'], '同名');
      expect(messages[3]['senderSourceId'], 'right');
      expect(messages[3]['tool'], {
        'name': '读取时间',
        'text': '调用参数',
        'state': 'unconfirmed',
        'callId': 'tool-1',
      });
      expect(messages[4]['tool'], {
        'name': '读取时间',
        'text': '环境不可用',
        'state': 'failed',
        'callId': 'tool-1',
      });
      expect(messages[5]['sender'], '同名');
      expect(messages[5]['senderSourceId'], 'right');
      expect(messages[6]['sender'], '同名');
      expect(messages[6].containsKey('senderSourceId'), isFalse);
      expect(messages[7]['sender'], '曾经的成员');
      expect(messages[7]['senderSourceId'], 'former');
      expect(messages[8]['state'], 'cancelled');
      expect(messages[8]['stateDetail'], '已取消');
      expect(messages[8]['reply'], {
        'id': messages[5]['id'],
        'sender': '同名',
        'text': '当时的原文快照',
      });
      expect(await journal.readAsString(), jsonEncode(source));
    },
  );

  test(
    'backup wins, staged journal is ignored, corrupt siblings retry',
    () async {
      final primary = await chat('10', [_row('user', '当前文件')]);
      final backup = await chat('10', [
        _row('user', '已提交的备份'),
      ], fileName: 'chat.json.bak');
      final staged = await chat('10', [
        _row('user', '未提交的新文件'),
      ], fileName: 'chat.json.new');
      await chat('11', [_row('user', '也未提交')], fileName: 'chat.json.new');
      final broken = await write('oxgroups/12/chat.json', '[{"role":');
      await chat('13', [_row('user', '清空前的内容')]);
      await chat('13', [], fileName: 'chat.json.bak');
      await chat('99', [_row('user', '已移除的旧群')]);
      final preferences = {
        'chat_10': '',
        'chat_11': 'member',
        'log_11': jsonEncode([_row('assistant', '旧版偏好日志')]),
        'chat_12': 'member',
        'log_12': jsonEncode([_row('user', '较早的旧记录')]),
        'chat_13': '',
        'log_13': jsonEncode([_row('user', '清空前的偏好记录')]),
        'chat_14': '',
        'created_14': true,
        'chat_15': '',
        'log_15': jsonEncode([_row('user', '只有偏好记录')]),
        'chat_9223372036854775807': '',
        'name_99': '孤立的群名',
        'created_99': true,
        'log_99': '[]',
        'chat_-42': '',
        'chat_0': '',
        'chat_010': '',
        'chat_9223372036854775808': '',
        'chat_17/../18': '',
      };
      final initial = await plan(preferences);
      expect(initial.hasPending, isTrue);
      expect(initial.completedSourceIds, {
        '10',
        '11',
        '13',
        '14',
        '15',
        '9223372036854775807',
      });
      final byId = {
        for (final group in _groups(initial)) group['id']: _messages(group),
      };
      expect(byId['10']!.single['text'], '已提交的备份');
      expect(byId['11']!.single['text'], '旧版偏好日志');
      expect(byId['13'], isEmpty);
      expect(byId['14'], isEmpty);
      expect(byId['15']!.single['text'], '只有偏好记录');
      expect(await broken.readAsString(), '[{"role":');
      expect(
        (jsonDecode(await primary.readAsString()) as List).single['content'],
        '当前文件',
      );
      expect(
        (jsonDecode(await backup.readAsString()) as List).single['content'],
        '已提交的备份',
      );
      expect(
        (jsonDecode(await staged.readAsString()) as List).single['content'],
        '未提交的新文件',
      );
      expect(Directory('${files.path}/oxgroups/14').existsSync(), isFalse);

      await chat('12', [_row('user', '已恢复的内容')]);
      final afterDelete = {
        ...initial.state,
        oxLegacyGroupHistoryKey: _groups(initial)
            .where((group) => group['id'] != '10')
            .toList(),
      };
      final repaired = await plan(
        preferences,
        current: afterDelete,
        completed: initial.completedSourceIds,
      );
      expect(repaired.hasPending, isFalse);
      expect(repaired.completedSourceIds, {
        ...initial.completedSourceIds,
        '12',
      });
      expect(_groups(repaired).where((group) => group['id'] == '10'), isEmpty);
      expect(_messages(_groups(repaired).last).single['text'], '已恢复的内容');

      final rerun = await plan(
        preferences,
        current: repaired.state,
        completed: repaired.completedSourceIds,
      );
      expect(rerun.state, same(repaired.state));
      expect(rerun.completedSourceIds, repaired.completedSourceIds);
      expect(rerun.hasPending, isFalse);
    },
  );

  test(
    'message IDs remain stable with repeated IDs and old derived IDs',
    () async {
      final oldId = sha1
          .convert(utf8.encode('assistant|20|无 ID 的旧行'))
          .toString()
          .substring(0, 16);
      final rows = [
        _row('assistant', '无 ID 的旧行', ts: 20),
        _row('assistant', '相同源 ID 的第一条', id: 'same'),
        _row('assistant', '相同源 ID 的第二条', id: 'same'),
        {..._row('user', '明确的引用'), 'reply_to_id': oldId},
        {
          ..._row('user', '有歧义的引用'),
          'reply_to_id': 'same',
          'reply_to_text': '保留引用快照',
        },
        {..._row('user', '已不存在的引用'), 'reply_to_id': 'removed'},
      ];
      await chat('20', rows);
      await chat('21', rows);
      const preferences = {
        'chat_20': '',
        'chat_21': '',
        'name_20': '同名群',
        'name_21': '同名群',
      };
      final first = await plan(preferences);
      final second = await plan(preferences);
      expect(second.state, first.state);
      expect(_groups(first).map((group) => group['title']), ['同名群', '同名群']);
      final ids = _groups(first)
          .expand(_messages)
          .map((row) => row['id'])
          .toList();
      expect(ids.toSet(), hasLength(12));
      final messages = _messages(_groups(first).first);
      expect(messages[3]['reply'], {
        'id': messages[0]['id'],
        'text': '无 ID 的旧行',
        'sender': 'Agent',
      });
      expect(messages[4]['reply'], {'sourceId': 'same', 'text': '保留引用快照'});
      expect(messages[5]['reply'], {'sourceId': 'removed'});

      final existing = await plan(preferences, current: first.state);
      expect(existing.state, same(first.state));
      expect(existing.completedSourceIds, {'20', '21'});
    },
  );

  test(
    'attachment ownership, expected bytes and digest survive reopening',
    () async {
      final original = await write(
        'oxgroups/30/attachments/saved.txt',
        'first',
      );
      final otherGroup = await write(
        'oxgroups/31/attachments/saved.txt',
        'first',
      );
      final workspace = await write(
        'oxworkspace/member/attachments/saved.txt',
        'first',
      );
      final nested = await write(
        'oxgroups/30/attachments/sub/saved.txt',
        'first',
      );
      final originalDigest = sha256.convert(utf8.encode('first')).toString();
      final wrongDigest = sha256.convert(utf8.encode('other')).toString();
      final photo = await write('oxgroups/30/attachments/legacy.png', 'image');
      await chat('30', [
        {
          ..._row('user', ''),
          'file_path': original.path,
          'file_name': '报告.txt',
          'attachment_sha256': originalDigest.toUpperCase(),
          'attachment_bytes': '5',
          'attachment_mime': 'text/plain',
        },
        {
          ..._row('user', ''),
          'file_path': original.path,
          'file_name': '大小不符.txt',
          'attachment_bytes': 8,
        },
        {
          ..._row('user', ''),
          'file_path': original.path,
          'file_name': '摘要不符.txt',
          'attachment_sha256': wrongDigest,
          'attachment_bytes': 5,
        },
        {
          ..._row('user', ''),
          'file_path': original.path,
          'file_name': '摘要损坏.txt',
          'attachment_sha256': 'invalid',
        },
        {
          ..._row('user', ''),
          'file_path': otherGroup.path,
          'file_name': 'saved.txt',
          'attachment_sha256': originalDigest,
        },
        {
          ..._row('user', ''),
          'file_path': workspace.path,
          'file_name': 'saved.txt',
          'attachment_sha256': originalDigest,
        },
        {
          ..._row('user', ''),
          'file_path': nested.path,
          'file_name': 'saved.txt',
          'attachment_sha256': originalDigest,
        },
        {
          ..._row('user', ''),
          'file_name': 'saved.txt',
          'attachment_sha256': originalDigest,
        },
        {..._row('user', ''), 'image_path': photo.path},
      ]);
      final result = await plan({'chat_30': 'member'});
      expect(result.hasPending, isFalse);
      final messages = _messages(_groups(result).single);
      final attachments = [
        for (final row in messages) row['attachment'] as Map<String, dynamic>,
      ];
      expect(attachments[0], {
        'name': '报告.txt',
        'fileName': 'saved.txt',
        'bytes': 5,
        'sha256': originalDigest,
        'mime': 'text/plain',
      });
      for (final unavailable in attachments.sublist(1, 8)) {
        expect(unavailable['name'], isNotEmpty);
        expect(unavailable.containsKey('fileName'), isFalse);
        expect(
          await oxReadLegacyGroupAttachment(
            files: files,
            groupId: '30',
            attachment: unavailable,
          ),
          isNull,
        );
      }
      expect(attachments.last, {
        'name': 'legacy.png',
        'fileName': 'legacy.png',
        'bytes': 5,
        'sha256': sha256.convert(utf8.encode('image')).toString(),
        'mime': 'image/png',
      });
      final loaded = await oxReadLegacyGroupAttachment(
        files: files,
        groupId: '30',
        attachment: attachments[0],
      );
      expect(utf8.decode(loaded!), 'first');

      await original.writeAsString('other');
      expect(
        await oxReadLegacyGroupAttachment(
          files: files,
          groupId: '30',
          attachment: attachments[0],
        ),
        isNull,
      );
      expect(
        await oxReadLegacyGroupAttachment(
          files: files,
          groupId: '../30',
          attachment: attachments[0],
        ),
        isNull,
      );
      expect(
        await oxReadLegacyGroupAttachment(
          files: files,
          groupId: '30',
          attachment: {
            ...attachments[0],
            'fileName': '../../31/attachments/saved.txt',
          },
        ),
        isNull,
      );
    },
  );

  test(
    'symlink journals, group directories and attachment paths stay unavailable',
    () async {
      final journal = await chat('51', [_row('user', '其他群的内容')]);
      final valid = await chat('52', [_row('user', '较新的主文件')]);
      await Link('${valid.path}.bak').create(journal.path);
      await Link('${files.path}/oxgroups/53').create(journal.parent.path);
      final original = await write(
        'oxgroups/51/attachments/saved.txt',
        'first',
      );
      final linked = Link('${files.path}/oxgroups/51/attachments/link.txt');
      await linked.create(original.path);
      await chat('54', [
        {
          ..._row('user', ''),
          'file_path': '${files.path}/oxgroups/54/attachments/saved.txt',
        },
      ]);
      await Link('${files.path}/oxgroups/54/attachments')
          .create(original.parent.path);
      await chat('51', [
        {..._row('user', ''), 'file_path': linked.path},
      ]);
      final result = await plan({
        'chat_51': '',
        'chat_52': '',
        'chat_53': '',
        'chat_54': '',
        'log_52': jsonEncode([_row('user', '较早的偏好日志')]),
      });
      expect(result.hasPending, isTrue);
      expect(result.completedSourceIds, {'51', '54'});
      for (final group in _groups(result)) {
        expect(
          _messages(group).single['attachment'],
          isNot(contains('fileName')),
        );
      }
      expect(await Link('${valid.path}.bak').exists(), isTrue);
      expect(await linked.exists(), isTrue);
    },
    skip: Platform.isWindows,
  );

  test('named pipes are never read as chats or attachments', () async {
    final pipe = '${files.path}/oxgroups/60/chat.json';
    final attachment = '${files.path}/oxgroups/61/attachments/reader.txt';
    await File(pipe).parent.create(recursive: true);
    await File(attachment).parent.create(recursive: true);
    final created = await Process.run('mkfifo', [pipe, attachment]);
    expect(created.exitCode, 0);
    await chat('61', [
      {..._row('user', '文件'), 'file_path': attachment},
    ]);
    final result = await plan({'chat_60': '', 'chat_61': ''})
        .timeout(const Duration(seconds: 3));
    expect(result.hasPending, isTrue);
    expect(result.completedSourceIds, {'61'});
    expect(_messages(_groups(result).single).single['attachment'], {
      'name': 'reader.txt',
    });
  }, skip: !Platform.isLinux);
}

Map<String, dynamic> _row(
  String role,
  String text, {
  String? id,
  int ts = 100,
}) => {'role': role, 'content': text, 'ts': ts, 'id': ?id};

List<Map<String, dynamic>> _groups(OxLegacyGroups result) =>
    (result.state[oxLegacyGroupHistoryKey] as List)
        .cast<Map<String, dynamic>>();

List<Map<String, dynamic>> _messages(Map<String, dynamic> group) =>
    (group['messages'] as List).cast<Map<String, dynamic>>();
