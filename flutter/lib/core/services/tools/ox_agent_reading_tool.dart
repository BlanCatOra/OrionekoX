import 'dart:convert';

import '../agents/ox_agent_reading_store.dart';
import '../attachments/ox_workspace_store.dart';
import 'ox_agent_activity_tool.dart';
import 'ox_tool_registry.dart';

abstract final class OxAgentReadingTool {
  static const name = 'agent_reading';
  static const _listSize = 12;

  static const spec = OxToolSpec(
    name: name,
    description:
        '使用当前 Agent 的阅读资料。list 查看资料、进度，指定 reading_id 时查看读后感。'
        'read 可选一项或继续未读完的资料。has_more 为 true 时，使用 reading_id 和上一页 page_token'
        '作为 previous_page 继续读。读完最后一页后，用 finish 提交 reading_id、末页 page_token 和读后感。'
        'save_work 可用 artifact_id 收录此 Agent 已发布的作品。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'read', 'finish', 'save_work'],
        },
        'reading_id': {'type': 'string', 'description': '一项阅读资料的标识'},
        'offset': {'type': 'integer', 'minimum': 0, 'description': '清单翻页'},
        'previous_page': {'type': 'string', 'description': '阅读时确认的上一页令牌'},
        'page_token': {'type': 'string', 'description': '完成时确认的末页令牌'},
        'reflection': {
          'type': 'string',
          'maxLength': OxAgentReadingStore.maxReflectionUnits,
          'description': '对所读资料的简短感想',
        },
        'artifact_id': {'type': 'string', 'description': '已发布的本 Agent 作品标识'},
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static Future<({String output, OxAgentReadingPage? page})> execute(
    OxAgentReadingStore store,
    OxWorkspaceStore workspace,
    Map<String, dynamic> arguments, {
    required String agentId,
    required void Function() checkCurrent,
  }) async {
    checkCurrent();
    final action = arguments['action'];
    final allowed = switch (action) {
      'list' => const {'action', 'reading_id', 'offset'},
      'read' => const {'action', 'reading_id', 'previous_page'},
      'finish' => const {'action', 'reading_id', 'page_token', 'reflection'},
      'save_work' => const {'action', 'artifact_id'},
      _ => null,
    };
    if (allowed == null || !arguments.keys.every(allowed.contains)) {
      throw const FormatException('请选择阅读操作并核对参数。');
    }
    final readingId = _readText(arguments, 'reading_id');
    final Map<String, Object> result;
    OxAgentReadingPage? page;
    switch (action) {
      case 'list':
        final offset = arguments['offset'] ?? 0;
        if (offset is! int ||
            offset < 0 ||
            (readingId != null && offset != 0)) {
          throw const FormatException('请使用清单返回的翻页位置。');
        }
        if (readingId != null) {
          final item = await store.find(agentId, readingId);
          result = item == null
              ? {'status': 'missing'}
              : {
                  'status': 'listed',
                  ..._itemDetails(store, item),
                  if (item.reflection.isNotEmpty) 'reflection': item.reflection,
                };
        } else {
          final entries = await store.items(
            agentId,
            limit: _listSize + 1,
            offset: offset,
          );
          result = {
            'status': 'listed',
            'entries': [
              for (final item in entries.take(_listSize))
                _itemDetails(store, item),
            ],
            if (entries.length > _listSize) 'next_offset': offset + _listSize,
          };
        }
      case 'read':
        page = await store.readPage(
          agentId,
          itemId: readingId,
          previousPage: _readText(arguments, 'previous_page'),
          checkCurrent: checkCurrent,
        );
        result = page == null
            ? {'status': 'empty', 'message': '当前没有可续读的资料。'}
            : {
                'status': 'reading',
                'reading_id': page.item.id,
                'title': page.item.title,
                'text': page.text,
                'page_token': page.token,
                'has_more': !page.last,
              };
      case 'finish':
        final token = _readText(arguments, 'page_token');
        final reflection = _readText(
          arguments,
          'reflection',
          maxLength: OxAgentReadingStore.maxReflectionUnits,
        );
        if (readingId == null || token == null || reflection == null) {
          throw const FormatException('请提供资料标识、末页令牌和读后感。');
        }
        final item = await store.finish(
          agentId,
          readingId,
          token,
          reflection,
          checkCurrent: checkCurrent,
        );
        result = {'status': 'finished', ..._itemDetails(store, item)};
      case 'save_work':
        final link = OxAgentActivityTool.share(
          workspace,
          {'artifact_id': arguments['artifact_id']},
          agentId: agentId,
          checkCurrent: checkCurrent,
        );
        final item = await store.enqueue(
          agentId,
          link.path,
          checkCurrent: () {
            checkCurrent();
            if (!OxAgentActivityTool.canShare(workspace, agentId, link)) {
              throw const FormatException('这份作品已变更，请重新选择。');
            }
          },
        );
        result = {'status': 'saved', ..._itemDetails(store, item)};
      default:
        throw const FormatException('请选择阅读操作。');
    }
    checkCurrent();
    return (output: jsonEncode(result), page: page);
  }

  static String? _readText(
    Map<String, dynamic> arguments,
    String key, {
    int maxLength = 256,
  }) {
    if (!arguments.containsKey(key)) return null;
    final text = arguments[key];
    if (text is! String ||
        text.trim().isEmpty ||
        text.length > maxLength ||
        text.contains('\u0000')) {
      throw const FormatException('阅读参数格式无效。');
    }
    return text;
  }

  static Map<String, Object> _itemDetails(
    OxAgentReadingStore store,
    OxAgentReadingItem item,
  ) => {
    'reading_id': item.id,
    'title': item.title,
    'available': store.sourceAvailable(item),
    'progress': item.progress,
    'state': item.finishedAtMs != null
        ? 'finished'
        : item.startedAtMs != null
        ? 'reading'
        : 'queued',
  };

  static String traceSummary(String output) =>
      switch ((jsonDecode(output) as Map)['status']) {
        'listed' => '已查看阅读资料',
        'reading' => '已打开阅读资料',
        'finished' => '已保存读后感',
        'saved' => '已加入阅读资料',
        'missing' => '阅读记录已移除',
        _ => '暂无可续读资料',
      };
}
