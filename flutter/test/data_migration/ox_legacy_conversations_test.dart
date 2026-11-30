import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/migration/ox_legacy_conversations.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory files;
  setUp(() async {
    files = await Directory.systemTemp.createTemp('ox_legacy_conversations_');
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
    String name = 'chat.json',
  }) => write('oxagents/$id/$name', jsonEncode(rows));

  Future<OxLegacyConversations> plan(
    Map<String, String> agents, {
    Map<String, dynamic>? state,
    Set<String> completed = const {},
    String? active,
  }) => oxPlanLegacyConversations(
    files: files,
    current: state ?? _state(agents.values),
    agentIds: agents,
    completedSourceIds: completed,
    sourceActiveAgentId: active,
  );

  test(
    'each live owner gets one separate session; deletion stays deleted',
    () async {
      const mapping = {
        'old-chat': 'current',
        'draft-only': 'notes',
        'empty': 'empty',
        'deleted': 'missing',
        'deleted-earlier': 'none',
      };
      final old = await chat('old-chat', [_row('user', '历史正文')]);
      await chat('empty', [_row('user', '  ')]);
      await chat('deleted', [_row('user', '没有当前归属')]);
      const draft = '  草稿原文\n\n第二行\n';
      await write('oxdrafts/draft-only.txt', draft);
      await write('oxdrafts/empty.txt', '  \n');
      final state = _state(['current', 'notes', 'empty'])
        ..addAll({
          'sessionId': 'flutter-current',
          'activeChatSessionId': 'flutter-current',
          'agentId': 'current',
          'chatSessions': [
            {'id': 'flutter-current', 'agentId': 'current', 'title': '当前会话'},
          ],
          'chatMessages': {
            'flutter-current': [
              {'id': 'current-message', 'text': '当前正文', 'isUser': true},
            ],
          },
          'chatDrafts': {'flutter-current': '当前草稿'},
          'other': ['keep'],
        });
      final before = jsonEncode(state);
      final result = await plan(
        mapping,
        state: state,
        completed: {'deleted-earlier'},
        active: 'draft-only',
      );
      expect(result.changed, isTrue);
      expect(result.hasPending, isFalse);
      expect(result.completedSourceIds, {
        'old-chat',
        'draft-only',
        'deleted-earlier',
      });
      expect(jsonEncode(state), before);
      expect(result.state['sessionId'], 'flutter-current');
      expect(result.state['activeChatSessionId'], 'flutter-current');
      expect(result.state['agentId'], 'current');
      expect(result.state['other'], ['keep']);
      expect(_sessions(result), hasLength(3));

      final imported = _legacySession(result, 'current');
      final draftSession = _legacySession(result, 'notes');
      expect(_rows(result, imported).single.text, '历史正文');
      expect(_rows(result, draftSession), isEmpty);
      expect(result.state['chatDrafts'], {
        'flutter-current': '当前草稿',
        draftSession: draft,
      });
      expect(
        result.state['chatMessages']['flutter-current'],
        state['chatMessages']['flutter-current'],
      );
      expect(jsonDecode(await old.readAsString()), [_row('user', '历史正文')]);

      final afterDeletion = {
        ...result.state,
        'chatSessions': _sessions(result)
            .where((row) => row['id'] != imported)
            .toList(),
        'chatMessages': Map<String, dynamic>.of(result.state['chatMessages'])
          ..remove(imported),
      };
      final retried = await plan(
        mapping,
        state: afterDeletion,
        completed: result.completedSourceIds,
      );
      expect(retried.changed, isFalse);
      expect(retried.hasPending, isFalse);
      expect(retried.completedSourceIds, result.completedSourceIds);
      expect(retried.state, afterDeletion);
    },
  );

  test(
    'committed backup takes precedence; an unreadable Agent retries atomically',
    () async {
      const mapping = {
        'recovered': 'a',
        'busy': 'b',
        'uncommitted': 'c',
        'empty-backup': 'd',
      };
      final primary = await chat('recovered', [_row('user', 'primary')]);
      final backup = await chat('recovered', [
        _row('user', 'backup'),
      ], name: 'chat.json.bak');
      await chat('recovered', [_row('user', 'new')], name: 'chat.json.new');
      await chat('uncommitted', [
        _row('user', 'new only'),
      ], name: 'chat.json.new');
      await chat('empty-backup', [_row('user', 'deleted previously')]);
      await chat('empty-backup', [], name: 'chat.json.bak');
      await chat('busy', [_row('user', 'old copy')]);
      final unavailable = await write(
        'oxagents/busy/chat.json.bak',
        '[{"role":',
      );
      await write('oxdrafts/busy.txt', 'draft for busy');

      final initial = await plan(mapping);
      expect(initial.changed, isTrue);
      expect(initial.hasPending, isTrue);
      expect(initial.completedSourceIds, {'recovered'});
      final id = _legacySession(initial, 'a');
      expect(_rows(initial, id).single.text, 'backup');
      expect(_sessions(initial), hasLength(1));
      expect(initial.state['chatDrafts'], isEmpty);
      expect(await primary.exists(), isTrue);
      expect(await backup.exists(), isTrue);
      expect(await unavailable.readAsString(), '[{"role":');

      await chat('busy', [_row('user', 'fixed')], name: 'chat.json.bak');
      final repaired = await plan(
        mapping,
        state: initial.state,
        completed: initial.completedSourceIds,
      );
      expect(repaired.hasPending, isFalse);
      expect(repaired.completedSourceIds, {'recovered', 'busy'});
      final secondId = _legacySession(repaired, 'b');
      expect(_rows(repaired, secondId).single.text, 'fixed');
      expect(repaired.state['chatDrafts'][secondId], 'draft for busy');
      expect(_legacySession(repaired, 'a'), id);
    },
  );

  test('ambiguous draft names are left in the Java source', () async {
    final capped = 'x' * 64;
    final mapping = {
      'agent.a': 'a',
      '${capped}1': 'b',
      '${capped}2': 'c',
      'star🦊': 'd',
    };
    // 旧目录中未映射的 Agent 也可能与已映射 Agent 共享草稿文件名。
    await chat('agent_a', []);
    await chat('agent.a', [_row('user', 'chat with ambiguous draft')]);
    final same = await write('oxdrafts/agent_a.txt', 'owner unknown');
    final long = await write('oxdrafts/$capped.txt', 'capped owner unknown');
    await write('oxdrafts/star__.txt', 'unique Unicode source');
    final result = await plan(mapping);
    expect(result.hasPending, isFalse);
    expect(result.completedSourceIds, {'agent.a', 'star🦊'});
    final withChat = _legacySession(result, 'a');
    final withDraft = _legacySession(result, 'd');
    expect(_rows(result, withChat).single.text, 'chat with ambiguous draft');
    expect(result.state['chatDrafts'], {withDraft: 'unique Unicode source'});
    expect(await same.readAsString(), 'owner unknown');
    expect(await long.readAsString(), 'capped owner unknown');
  });

  test(
    'current focus wins, and an archived owner is not selected from Java',
    () async {
      const mapping = {
        'ox': 'default',
        'old-active': 'other',
        'old-archive': 'archived',
      };
      await chat('ox', [_row('user', 'default history')]);
      await chat('old-active', [_row('user', 'active history')]);
      await chat('old-archive', [_row('user', 'archived history')]);
      final state = _state(
        ['default', 'other', 'archived'],
        archived: {'archived'},
      );
      final byDefault = await plan(mapping, state: state);
      expect(
        byDefault.state['sessionId'],
        _legacySession(byDefault, 'default'),
      );
      final explicit = await plan(mapping, state: state, active: 'old-active');
      expect(explicit.state['sessionId'], _legacySession(explicit, 'other'));
      final archived = await plan(mapping, state: state, active: 'old-archive');
      expect(archived.state['sessionId'], isNull);
      expect(
        _rows(archived, _legacySession(archived, 'archived')).single.text,
        'archived history',
      );

      final selectedAgent = await plan(
        mapping,
        state: {...state, 'agentId': 'other'},
      );
      expect(selectedAgent.state['agentId'], 'other');
      expect(selectedAgent.state['sessionId'], isNull);
      final existing = await plan(
        mapping,
        active: 'old-active',
        state: {
          ...state,
          'sessionId': 'removed-current',
          'activeChatSessionId': 'current',
          'chatSessions': [
            {'id': 'current', 'agentId': 'default', 'title': '已有会话'},
          ],
        },
      );
      expect(existing.state['sessionId'], 'current');
      expect(existing.state['activeChatSessionId'], 'current');
      expect(existing.state['agentId'], 'default');
    },
  );

  test('restored API history uses the canonical reply and excludes display records', () async {
    const sent = '原始用户消息';
    const quoted = '> 对话者: 旧开场白\n> 白纸上的记录\n\n$sent';
    const queued = '旧队列消息';
    const interrupted = '中断的历史';
    const splitFirst = '第一段';
    const splitLast = '第二段';
    const canonical = '第一段。\n第二段！';
    final legacyId = sha1
        .convert(utf8.encode('user|1000|$sent'))
        .toString()
        .substring(0, 16);
    await chat('legacy', [
      _row('assistant', '旧开场白', ts: 900),
      _row(
        'user',
        sent,
        ts: 1000,
        extra: {
          'delivery': 'complete',
          'reply_to_sender': '对话者',
          'reply_to_text': '旧开场白\r\n白纸上的记录',
        },
      ),
      _row(
        'user',
        queued,
        id: 'queued',
        ts: 1010,
        extra: {'delivery': 'queued'},
      ),
      _row(
        'assistant',
        '工具调用记录',
        ts: 1020,
        extra: {
          'kind': 'tool',
          'turn_id': legacyId,
          'context_message': jsonEncode({
            'role': 'assistant',
            'tool_calls': [
              {
                'id': 'call-old',
                'function': {'name': 'legacy-tool', 'arguments': '{}'},
              },
            ],
          }),
          'payload': jsonEncode({'t': 'legacy-tool', 'b': '{}', 'e': false}),
        },
      ),
      _row(
        'tool',
        '工具回执',
        ts: 1030,
        extra: {
          'turn_id': legacyId,
          'context_message': jsonEncode({
            'role': 'tool',
            'tool_call_id': 'call-old',
            'content': 'failure',
          }),
          'payload': jsonEncode({
            't': 'legacy-tool',
            'b': 'failure',
            'e': true,
          }),
        },
      ),
      _row(
        'assistant',
        splitFirst,
        ts: 1040,
        extra: {
          'turn_id': legacyId,
          'kind': 'reply_segment',
          'available_at': 1040,
          'sender': '旧版署名',
          'context_message': jsonEncode({
            'role': 'assistant',
            'content': canonical,
            'ox_guard_raw_original': '不展示的原文',
          }),
        },
      ),
      _row(
        'assistant',
        splitLast,
        ts: 1060,
        extra: {
          'turn_id': legacyId,
          'kind': 'reply_segment',
          'available_at': 1060,
          'context_skip': true,
          'reaction': '🧪',
          'reactions': '["🧪","👍","🎉"]',
        },
      ),
      _row(
        'assistant',
        interrupted,
        ts: 1070,
        extra: {'turn_id': 'queued', 'delivery': 'interrupted'},
      ),
      _row('system', '系统记录', ts: 1075, extra: {'turn_id': legacyId}),
      _row('custom-role', '未知角色记录', ts: 1080, extra: {'turn_id': legacyId}),
      _row(
        'assistant',
        '旧工具卡片正文',
        ts: 1081,
        extra: {
          'turn_id': legacyId,
          'payload': '{"t":"older-tool","b":"stored detail","e":false}',
        },
      ),
      _row(
        'assistant',
        '旧处理状态',
        ts: 1082,
        extra: {'turn_id': legacyId, 'kind': 'thinking'},
      ),
      _row('assistant', '失去归属的答案', ts: 1085, extra: {'turn_id': 'removed'}),
      _row('assistant', '显式跳过的正文', ts: 1090, extra: {'context_skip': true}),
      _row('user', '    ', ts: 1100),
      _row('user', '旧失败消息', ts: 1110, extra: {'delivery': 'failed'}),
      _row(
        'assistant',
        '有展示但无标准正文',
        ts: 1120,
        extra: {'context_message': '{"role":"assistant","content":""}'},
      ),
    ]);
    final current = _state(['live']);
    current['agents'] = [
      {
        'id': 'live',
        'name': '测试 Agent',
        'providerId': 'capture',
        'model': 'capture-model',
      },
    ];
    current['providers'] = [
      {
        'id': 'capture',
        'name': '测试服务',
        'endpoint': 'https://provider.example.test/v1',
        'models': ['capture-model'],
        'selectedModel': 'capture-model',
        'authType': 'none',
      },
    ];
    final result = await plan(
      {'legacy': 'live'},
      state: current,
      active: 'legacy',
    );
    final messages = _rows(result, _legacySession(result, 'live'));
    expect(messages.map((row) => row.text), [
      '旧开场白',
      quoted,
      '工具调用记录',
      '工具回执',
      canonical,
      '系统记录',
      '未知角色记录',
      '旧工具卡片正文',
      '旧处理状态',
      queued,
      interrupted,
      '失去归属的答案',
      '显式跳过的正文',
      '旧失败消息',
      '有展示但无标准正文',
    ]);
    final user = messages[1];
    final reply = messages[4];
    expect(reply.turnId, user.id);
    expect(reply.createdAtMs, 1040);
    expect(reply.rawMarkdown, canonical);
    expect(reply.visibleTextAt(1050), splitFirst);
    expect(reply.visibleTextAt(1060), canonical);
    expect(reply.replySegments.map((row) => row.text), [splitFirst, splitLast]);
    expect(reply.transcriptAuthor, '旧版署名');
    expect(reply.reaction, '👍');
    expect(
      messages[2].toolChain.single.resolvedOutcome,
      OxToolCallOutcome.unconfirmed,
    );
    expect(
      messages[3].toolChain.single.resolvedOutcome,
      OxToolCallOutcome.failed,
    );
    expect(messages[3].toolChain.single.callId, 'call-old');
    expect(messages[7].toolChain.single.toolName, 'older-tool');
    expect(messages[8].sourceAuthorLabel, '处理记录');
    final queuedRow = messages.singleWhere((row) => row.text == queued);
    expect(queuedRow.deliveryState, 'interrupted');
    expect(queuedRow.sourceAuthorLabel, '发送中断');
    expect(
      messages.singleWhere((row) => row.text == interrupted).deliveryState,
      'interrupted',
    );
    expect(
      messages.singleWhere((row) => row.text == '旧失败消息').deliveryState,
      'failed',
    );
    expect(OxChatMessage.fromJson(queuedRow.toJson()).isModelHistory, isFalse);
    expect(messages.where((row) => row.isModelHistory).map((row) => row.text), [
      '旧开场白',
      quoted,
      canonical,
    ]);
    expect(jsonEncode(result.state), isNot(contains('不展示的原文')));

    final disk = await write('flutter.json', jsonEncode(result.state));
    final persistence = OxPersistenceService(filePath: disk.path);
    final providers = OxAppProviders(persistence: persistence)
      ..restoreFromDisk();
    final stream = _CaptureStream();
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(providers.dispose);
    addTearDown(runtime.dispose);
    expect(
      runtime.messages.map((row) => row.text),
      messages.map((row) => row.text),
    );
    expect(
      await runtime.sendMessageWithActiveConfig('继续当前对话'),
      isTrue,
      reason: runtime.lastErrorMessage,
    );
    final outgoing = await stream.request.future.timeout(
      const Duration(seconds: 5),
    );
    expect(
      (outgoing['messages'] as List)
          .where((row) => row['role'] == 'user' || row['role'] == 'assistant')
          .map((row) => row['content']),
      ['旧开场白', quoted, canonical, '继续当前对话'],
    );
  });

  test(
    'legacy file references require their own Agent and matching bytes',
    () async {
      final note = await write(
        'oxworkspace/old/attachments/note.txt',
        'saved attachment',
      );
      final source = await write('oxagents/old/media/photo.png', '');
      await source.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLttAAAAABJRU5ErkJggg==',
        ),
      );
      final wrongOwner = await write(
        'oxworkspace/other/attachments/foreign.txt',
        'other owner',
      );
      final outside = await write('outside.txt', 'outside');
      final symlink = await Link('${note.parent.path}/link.txt')
          .create(outside.path);
      final symlinkedDir = await Link('${note.parent.path}/other')
          .create(wrongOwner.parent.path);
      final bytes = await note.readAsBytes();
      final digest = sha256.convert(bytes).toString();
      await chat('old', [
        _row(
          'user',
          'verified text',
          extra: {
            'file_path': note.path,
            'file_name': 'Note.txt',
            'attachment_bytes': bytes.length,
            'attachment_sha256': digest.toUpperCase(),
            'attachment_mime': 'text/plain',
          },
        ),
        _row(
          'user',
          '',
          extra: {'image_path': source.path, 'attachment_mime': 'image/png'},
        ),
        _row(
          'user',
          'caption with missing attachment',
          extra: {
            'file_path': '${note.parent.path}/missing.txt',
            'file_name': 'Missing.txt',
          },
        ),
        _row('user', '', extra: {'file_name': 'Only a name.txt'}),
        for (final (index, path, size, hash) in [
          (0, wrongOwner.path, -1, ''),
          (1, outside.path, -1, ''),
          (2, symlink.path, -1, ''),
          (3, '${symlinkedDir.path}/foreign.txt', -1, ''),
          (4, '${note.parent.path}/../attachments/note.txt', -1, ''),
          (5, note.parent.path, -1, ''),
          (6, note.path, bytes.length + 1, digest),
          (7, note.path, bytes.length, 'a' * 64),
        ])
          _row(
            'user',
            '',
            id: 'invalid-$index',
            extra: {
              'file_path': path,
              'file_name': 'Unavailable $index.txt',
              'attachment_bytes': size,
              'attachment_sha256': hash,
            },
          ),
      ]);
      final result = await plan({'old': 'live'});
      expect(result.hasPending, isFalse);
      final rows = _rows(result, _legacySession(result, 'live'));
      final verified = rows[0].attachments.single;
      expect(verified.path, await note.resolveSymbolicLinks());
      expect(verified.name, 'Note.txt');
      expect(verified.bytes, bytes.length);
      expect(verified.sha256, digest);
      final image = rows[1].attachments.single;
      expect(image.path, await source.resolveSymbolicLinks());
      expect(image.kind, OxAttachmentKind.image);
      expect(
        image.sha256,
        sha256.convert(await source.readAsBytes()).toString(),
      );
      expect(rows[1].text, '（看这张图片）');
      expect(rows[1].isModelHistory, isTrue);
      expect(rows[2].attachments.single.name, 'Missing.txt');
      expect(rows[2].attachments.single.hasLocalFile, isFalse);
      expect(rows[2].isModelHistory, isTrue);
      expect(rows[3].attachments.single.name, 'Only a name.txt');
      for (final row in rows.skip(3)) {
        expect(row.isModelHistory, isFalse);
        expect(row.attachments.single.hasLocalFile, isFalse);
        expect(row.attachments.single.sha256, isEmpty);
      }
      expect(await note.readAsBytes(), bytes);
      expect(await outside.readAsString(), 'outside');
      expect(await symlink.exists(), isTrue);
    },
    skip: Platform.isWindows,
  );

  test(
    'a broken draft keeps its Agent uncommitted until it can be read',
    () async {
      await chat('old', [_row('user', '会话文件可读取')]);
      final draft = await write('oxdrafts/old.txt', '');
      await draft.writeAsBytes([0xff]);
      final first = await plan({'old': 'live'});
      expect(first.hasPending, isTrue);
      expect(first.changed, isFalse);
      expect(first.completedSourceIds, isEmpty);

      await draft.writeAsString('可读取的草稿');
      final second = await plan({'old': 'live'}, state: first.state);
      expect(second.hasPending, isFalse);
      expect(second.completedSourceIds, {'old'});
      expect(
        second.state['chatDrafts'][_legacySession(second, 'live')],
        '可读取的草稿',
      );
    },
  );
}

Map<String, dynamic> _state(
  Iterable<String> agents, {
  Set<String> archived = const {},
}) => {
  'agents': [
    for (final id in agents)
      {'id': id, 'name': id, if (archived.contains(id)) 'archived': true},
  ],
};

Map<String, dynamic> _row(
  String role,
  String content, {
  String? id,
  int ts = 0,
  Map<String, dynamic> extra = const {},
}) => {'role': role, 'content': content, 'ts': ts, 'id': ?id, ...extra};

List<Map<String, dynamic>> _sessions(OxLegacyConversations result) =>
    (result.state['chatSessions'] as List).cast<Map<String, dynamic>>();

String _legacySession(OxLegacyConversations result, String agent) =>
    _sessions(result).singleWhere(
          (row) =>
              row['agentId'] == agent &&
              (row['id'] as String).startsWith(oxLegacyChatSessionPrefix),
        )['id']
        as String;

List<OxChatMessage> _rows(OxLegacyConversations result, String session) =>
    (result.state['chatMessages'][session] as List)
        .cast<Map<String, dynamic>>()
        .map(OxChatMessage.fromJson)
        .toList();

class _CaptureStream extends OxChatStreamService {
  final request = Completer<Map<String, dynamic>>();

  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    request.complete(body);
    onDelta(sessionId, '收到');
    await onDone(sessionId);
  }
}
