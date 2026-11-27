import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';

void main() {
  final source = <Map<String, dynamic>>[
    {'role': 'system', 'content': '主提示'},
    {'role': 'user', 'content': '最早一轮'},
    {'role': 'assistant', 'content': '答一'},
    {
      'role': 'user',
      'content': [
        {
          'type': 'image_url',
          'image_url': {'url': 'data:image/png;base64,AA=='},
        },
        {'type': 'text', 'text': '看图'},
      ],
    },
    {
      'role': 'assistant',
      'content': '',
      'tool_calls': [
        {
          'id': 'lookup',
          'type': 'function',
          'function': {'name': 'book', 'arguments': '{}'},
        },
      ],
      'content_blocks': [
        {
          'type': 'thinking',
          'thinking': 'public summary',
          'signature': 'test-signature',
        },
      ],
    },
    {'role': 'tool', 'tool_call_id': 'lookup', 'name': 'book', 'content': '书单'},
    {'role': 'assistant', 'content': '答二'},
    {'role': 'user', 'content': '最新一轮'},
  ];
  Map<String, dynamic> event(OxOperitPromptHistory h, String stage) => h.event(
    stage: stage,
    sessionId: 'chat',
    hookId: 'trim',
    packageId: 'local.example',
    model: 'local',
    tools: [],
  );
  List<dynamic> rows(OxOperitPromptHistory h) =>
      event(h, 'before_finalize_prompt')['eventPayload']['preparedHistory']
          as List;
  test('裁剪保留原始附件、工具调用及结果和签名区块，聊天记录保持原样', () {
    final history = OxOperitPromptHistory(source);
    final before = jsonEncode(source);
    final first = rows(history);
    final next = history.apply({
      'preparedHistory': [first.first, ...first.skip(3)],
    });
    expect(next.messages.length, 6);
    expect(next.messages[1], same(source[3]));
    expect(next.messages[2], same(source[4]));
    expect(next.messages[3], same(source[5]));
    expect(jsonEncode(source), before);
    final payload = event(next, 'before_send_to_model')['eventPayload'];
    expect(payload['stage'], 'before_send_to_model');
    expect(payload['processedInput'], '最新一轮');
    expect(payload['preparedHistory'][1]['content'], '看图');
    expect(jsonEncode(payload).contains('base64,AA=='), isFalse);
    expect(jsonEncode(payload).contains('test-signature'), isFalse);
  });
  test('当前输入更新记录在下一阶段，原始输入不变，前轮同名消息保持原样', () {
    final history = OxOperitPromptHistory(source);
    final next = history.apply('新输入');
    expect(source.last['content'], '最新一轮');
    expect(
      event(next, 'before_send_to_model')['eventPayload']['rawInput'],
      '最新一轮',
    );
    expect(next.messages.last['content'], '新输入');
    expect(next.apply(null), same(next));
  });
  test('修改有图消息中的文字时保留原来的图片', () {
    final history = OxOperitPromptHistory([source[3]]);
    final parts = history.apply('看这张图').messages.single['content'] as List;
    expect(parts.first, same((source[3]['content'] as List).first));
    expect(parts.last['text'], '看这张图');
  });
  test('移除工具结果或孤立工具结果得到可见错误', () {
    final history = OxOperitPromptHistory(source);
    final items = rows(history);
    expect(
      () => history.apply([items[0], items[4], items[7]]),
      throwsFormatException,
    );
    expect(
      () => history.apply([items[0], items[5], items[7]]),
      throwsFormatException,
    );
  });
  test('预处理后的历史与原聊天各自保留，后续阶段还可以引用原先的附件', () {
    final history = OxOperitPromptHistory(source);
    final first = rows(history);
    final trimmed = history.apply({
      'preparedHistory': [first.first, first.last],
      'metadata': {'floor': 1},
    });
    final payload = event(trimmed, 'before_send_to_model')['eventPayload'];
    expect(payload['preparedHistory'], hasLength(2));
    expect(payload['chatHistory'], hasLength(8));
    expect(payload['metadata']['floor'], 1);
    final restore = trimmed.apply({
      'preparedHistory': [
        payload['chatHistory'][3],
        payload['preparedHistory'].last,
      ],
    });
    expect(restore.messages.first, same(source[3]));
    final changed = trimmed.apply({
      'chatHistory': [payload['chatHistory'][1]],
      'rawInput': '原文修订',
    });
    expect(changed.messages, trimmed.messages);
    final second = event(changed, 'before_send_to_model')['eventPayload'];
    expect(second['rawInput'], '原文修订');
    expect(second['chatHistory'].single['content'], '最早一轮');
  });
  test('工具权限相关变更以可见错误结束', () {
    final history = OxOperitPromptHistory(source);
    expect(
      () => history.apply({
        'availableTools': [
          {'name': 'new'},
        ],
      }),
      throwsFormatException,
    );
  });
  test('同文的用户消息遵循轮次身份，两个附件不会串用', () {
    final other = {
      'role': 'user',
      'content': [
        {'type': 'text', 'text': '看图'},
        {
          'type': 'image_url',
          'image_url': {'url': 'test-two'},
        },
      ],
    };
    final history = OxOperitPromptHistory([source[3], other]);
    final items = rows(history);
    expect(history.apply([items.last]).messages.single, same(other));
    expect(
      () => history.apply([
        {'kind': 'USER', 'content': '看图'},
      ]),
      throwsFormatException,
    );
  });
}
