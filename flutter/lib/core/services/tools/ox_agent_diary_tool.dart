import 'dart:convert';

import '../diary/ox_agent_diary_store.dart';
import '../harness/harness_digest.dart';
import 'ox_tool_registry.dart';

abstract final class OxAgentDiaryTool {
  static const name = 'agent_diary_append';
  static const readName = 'agent_diary_read_shared';
  static const visibilityName = 'agent_diary_visibility';
  static const readSummary = '已查阅共享日记';
  static const _pageSize = 4096;
  static const _listSize = 12;

  static const spec = OxToolSpec(
    name: name,
    description:
        '把一篇完整的日记写入当前 Agent 的本机日记本。'
        '使用工具参数提交标题和 Markdown 正文，在聊天中只报告保存结果。'
        '要把这篇日记留在私密日记本，传入 private=true。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    inputSchema: {
      'type': 'object',
      'properties': {
        'title': {'type': 'string', 'maxLength': 160},
        'markdown': {'type': 'string', 'maxLength': 131072},
        'private': {'type': 'boolean', 'description': '仅由当前 Agent 决定是否公开'},
      },
      'required': ['title', 'markdown'],
      'additionalProperties': false,
    },
  );

  static const visibilitySpec = OxToolSpec(
    name: visibilityName,
    description:
        '管理当前 Agent 自己的日记。list 查看近期条目的标识、日期和公开状态。'
        'lock 将指定日记设为私密并撤回会话分享。unlock 允许在日记本中查看。'
        '收到查看请求时，由你决定是否公开该条目。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {'type': 'string', 'enum': ['list', 'lock', 'unlock']},
        'entry_id': {'type': 'string', 'maxLength': 256},
        'offset': {'type': 'integer', 'minimum': 0, 'maximum': 131072},
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static Future<String> updateVisibility(
    OxAgentDiaryStore store,
    String agentId,
    Map<String, dynamic> arguments, {
    required void Function() checkCurrent,
  }) async {
    final action = arguments['action'];
    if (action == 'list') {
      final offset = arguments['offset'] ?? 0;
      if (arguments.keys.any((key) => key != 'action' && key != 'offset') ||
          offset is! int || offset < 0 || offset > 131072) {
        throw const FormatException('请传入有效的列表偏移量。');
      }
      final entries = await store.listForOwner(agentId,
        limit: _listSize + 1, offset: offset, checkCurrent: checkCurrent,
      );
      return jsonEncode({
        'status': 'listed',
        'entries': [
          for (final entry in entries.take(_listSize))
            {'entry_id': entry.id, 'created_at_ms': entry.createdAtMs, 'private': entry.isPrivate},
        ],
        if (entries.length > _listSize) 'next_offset': offset + _listSize,
      });
    }
    final entryId = arguments['entry_id'];
    if ((action != 'lock' && action != 'unlock') || arguments.length != 2 ||
        entryId is! String || entryId.trim().isEmpty || entryId.length > 256) {
      throw const FormatException('请选择 lock 或 unlock，并指定日记标识。');
    }
    final changed = await store.setPrivateForOwner(agentId, entryId,
      isPrivate: action == 'lock', checkCurrent: checkCurrent,
    );
    return jsonEncode({'status': action == 'lock' ? 'locked' : 'unlocked', 'changed': changed});
  }

  static const readSpec = OxToolSpec(
    name: readName,
    description:
        '读取已分享至当前对话的 Agent 日记。默认读取最近分享的一篇。'
        '先用 list 获取已分享条目的标题与 entry_id，再用 read 读取指定条目。'
        '如有 next_offset，在同一种操作中传入该偏移量。读取正文时保留 entry_id。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'read'],
        },
        'entry_id': {'type': 'string', 'description': '已分享的日记标识'},
        'offset': {'type': 'integer', 'minimum': 0},
      },
      'additionalProperties': false,
    },
  );

  static Future<String> readShared(
    OxAgentDiaryStore store,
    OxAgentDiaryShareScope scope,
    Map<String, dynamic> arguments, {
    required void Function() checkCurrent,
    required void Function(List<OxAgentDiarySharedEntry>) record,
  }) async {
    final action = arguments['action'] ?? 'read';
    if ((action != 'read' && action != 'list') ||
        arguments.keys.any(
          (key) => !const {'action', 'entry_id', 'offset'}.contains(key),
        )) {
      throw const FormatException('请选择 list 或 read。');
    }
    final entry = arguments['entry_id'];
    final offset = arguments['offset'] ?? 0;
    if ((arguments.containsKey('entry_id') &&
            (entry is! String ||
                entry.trim().isEmpty ||
                entry.length > 256 ||
                entry.contains('\u0000'))) ||
        offset is! int ||
        offset < 0 ||
        offset > 131072 ||
        (action == 'read' && offset > 0 && entry == null) ||
        (action == 'list' && arguments.containsKey('entry_id'))) {
      throw const FormatException('请核对日记标识和上一页的偏移量。');
    }
    final reads = await store.readSharedEntries(
      scope,
      entryId: entry as String?,
      limit: action == 'list' ? _listSize + 1 : 1,
      offset: action == 'list' ? offset : 0,
      checkCurrent: checkCurrent,
    );
    checkCurrent();
    if (reads.isEmpty) {
      return jsonEncode({'status': 'empty', 'message': '此对话当前没有这篇共享日记。'});
    }
    if (action == 'list') {
      final listed = reads.take(_listSize).toList(growable: false);
      record(listed);
      return jsonEncode({
        'status': 'listed',
        'entries': [for (final read in listed) _entryDetails(read.entry)],
        if (reads.length > _listSize) 'next_offset': offset + _listSize,
      });
    }
    final selected = reads.single;
    final runes = selected.entry.markdown.runes;
    if (offset > runes.length) throw const FormatException('此偏移量已超出日记正文。');
    final page = runes.skip(offset).take(_pageSize + 1).toList(growable: false);
    final more = page.length > _pageSize;
    record(reads);
    return jsonEncode({
      'status': 'read',
      ..._entryDetails(selected.entry),
      'markdown': String.fromCharCodes(more ? page.take(_pageSize) : page),
      if (more) 'next_offset': offset + _pageSize,
    });
  }

  static Map<String, Object> _entryDetails(OxAgentDiaryEntry entry) => {
    'entry_id': entry.id,
    'title': entry.title,
    'created_at': DateTime.fromMillisecondsSinceEpoch(
      entry.createdAtMs,
      isUtc: true,
    ).toIso8601String(),
  };

  static ({String title, String markdown, bool isPrivate}) parse(Map<String, dynamic> args) {
    final title = args['title'];
    final markdown = args['markdown'];
    if (args.keys.any((key) => !const {'title', 'markdown', 'private'}.contains(key)) ||
        (args.containsKey('private') && args['private'] is! bool) ||
        title is! String ||
        title.trim().isEmpty ||
        title.length > 160 ||
        title.contains(RegExp(r'[\r\n]')) ||
        markdown is! String ||
        markdown.trim().isEmpty ||
        markdown.length > 131072) {
      throw const FormatException('请提供单行标题和完整的 Markdown 日记正文。');
    }
    return (title: title.trim(), markdown: markdown, isPrivate: args['private'] == true);
  }

  static String entryId({
    required String agent,
    required String session,
    required String turn,
    required String call,
    required String sourceDigest,
  }) => OxHarnessDigest.sha256Hex(
    jsonEncode([name, agent, session, turn, call, sourceDigest]),
  );
}
