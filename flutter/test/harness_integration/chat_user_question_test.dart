import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_catalog.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_ask_user_question.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _model = 'gpt-4.1-mini';
const _choices = {
  'id': 'destination',
  'question': '草稿放在哪里？',
  'options': [
    {'id': 'desk', 'label': '桌面'},
    {'id': 'folder', 'label': '项目目录'},
  ],
};
const _text = {
  'id': 'name',
  'question': '草稿使用什么名称？',
  'options': [],
  'allow_free_text': true,
};
const _sections = {
  'id': 'sections',
  'header': '草稿章节',
  'question': '草稿需要包含哪些部分？',
  'options': [
    {'id': 'intro', 'label': '简介'},
    {'id': 'examples', 'label': '示例'},
    {'id': 'references', 'label': '参考资料'},
  ],
  'multi_select': true,
};
const _choiceAnswer = {'destination': OxUserQuestionAnswer.option('folder')};

void _sse(HttpResponse response, Map<String, dynamic> delta) {
  response.write('data: ${jsonEncode(delta)}\n\n');
}

void _chatDelta(HttpResponse response, Map<String, dynamic> delta) =>
    _sse(response, {
      'choices': [
        {'index': 0, 'delta': delta},
      ],
    });

Map<String, dynamic> _call(
  int index,
  String id,
  String name,
  Map<String, dynamic> args,
) => {
  'index': index,
  'id': id,
  'type': 'function',
  'function': {'name': name, 'arguments': jsonEncode(args)},
};

Future<
  ({
    OxAppProviders providers,
    OxChatRuntimeController runtime,
    OxPersistenceService persistence,
    List<Map<String, dynamic>> requests,
    void Function() closeChat,
  })
>
_harness(
  void Function(HttpResponse response, int index) respond, {
  String protocol = 'openai',
}) async {
  final directory = await Directory.systemTemp.createTemp('ox_question_');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final requests = <Map<String, dynamic>>[];
  server.listen((request) async {
    requests.add(
      jsonDecode(await utf8.decoder.bind(request).join())
          as Map<String, dynamic>,
    );
    request.response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    respond(request.response, requests.length);
    await request.response.close();
  });
  final persistence = OxPersistenceService(
    filePath: '${directory.path}/state.json',
  );
  final providers = OxAppProviders(persistence: persistence)
    ..ensureBuiltinTools();
  providers.upsertProvider(
    OxProviderConfig(
      id: 'local-test',
      name: 'Local test',
      endpoint: 'http://127.0.0.1:${server.port}/v1',
      models: const [_model],
      selectedModel: _model,
      protocol: protocol,
    ),
  );
  providers.upsertAgent(
    const OxAgentSummary(
      id: 'question-agent',
      name: 'Question agent',
      providerId: 'local-test',
      model: _model,
    ),
  );
  final runtime = OxChatRuntimeController(
    appProviders: providers,
    seedInitialDemo: false,
    seedCardGreeting: false,
  )..updateActiveSessionBinding(agentId: 'question-agent');
  var closed = false;
  void closeChat() {
    if (closed) return;
    closed = true;
    runtime.dispose();
  }

  addTearDown(() async {
    closeChat();
    providers.dispose();
    await server.close(force: true);
    await directory.delete(recursive: true);
  });
  return (
    providers: providers,
    runtime: runtime,
    persistence: persistence,
    requests: requests,
    closeChat: closeChat,
  );
}

Future<OxPendingUserQuestion> _pending(OxChatRuntimeController runtime) async {
  final result = Completer<OxPendingUserQuestion>();
  void update() {
    final request = runtime.pendingUserQuestion;
    if (request != null && !result.isCompleted) result.complete(request);
  }

  runtime.addListener(update);
  update();
  try {
    return await result.future.timeout(const Duration(seconds: 4));
  } finally {
    runtime.removeListener(update);
  }
}

void main() {
  test('多选题严格校验模式，并接受一项选择或自填答复', () {
    for (final invalid in [
      null,
      'true',
      1,
      [true],
    ]) {
      expect(
        () => OxAskUserQuestion.parse({
          'questions': [
            {..._sections, 'multi_select': invalid},
          ],
        }),
        throwsFormatException,
        reason: 'multi_select=$invalid',
      );
    }
    expect(
      () => OxAskUserQuestion.parse({
        'questions': [
          {..._text, 'multi_select': true},
        ],
      }),
      throwsFormatException,
    );
    final single = OxAskUserQuestion.parse({
      'questions': [
        {..._choices, 'multi_select': false},
      ],
    });
    expect(single.questions.single.multiSelect, isFalse);
    expect(
      single.validateAnswers({
        'destination': OxUserQuestionAnswer.options(['folder']),
      }),
      isNull,
    );

    final multiple = OxAskUserQuestion.parse({
      'questions': [
        {..._sections, 'allow_free_text': true},
      ],
    });
    Object? encode(OxUserQuestionAnswer answer) => jsonDecode(
      OxAskUserQuestion.encode(
        multiple,
        OxUserQuestionnaireResponse.answered({'sections': answer}),
      ),
    )['answers']['sections'];
    expect(encode(OxUserQuestionAnswer.options(['examples'])), {
      'option_ids': ['examples'],
      'labels': ['示例'],
    });
    expect(encode(const OxUserQuestionAnswer.freeText('  项目描述  ')), {
      'text': '项目描述',
    });
  });

  test('关闭聊天释放待答复轮次，重新读取时显示已中断', () async {
    final fixture = await _harness((response, _) {
      _chatDelta(response, {
        'tool_calls': [
          _call(0, 'call-restart', OxAskUserQuestion.name, {
            'questions': [_choices],
          }),
        ],
      });
      response.write('data: [DONE]\n\n');
    });
    final runtime = fixture.runtime;
    final sent = runtime.sendMessageWithActiveConfig('准备草稿');
    final request = await _pending(runtime);
    final presence = fixture.providers.agentPresence
        .requestsFor(request.agentId)
        .single;
    expect(presence.kind, OxAgentRequestKind.selection);
    expect(presence.subject, isNull);
    fixture.closeChat();
    await sent.timeout(const Duration(seconds: 4));
    expect(
      fixture.providers.agentPresence.requestsFor(request.agentId),
      isEmpty,
    );
    expect(fixture.requests, hasLength(1));
    expect(
      runtime.answerUserQuestion(
        request,
        _choiceAnswer,
        selectionRevision: runtime.sessionSelectionRevision,
      ),
      isFalse,
    );

    final restored = OxChatRuntimeController(
      appProviders: fixture.providers,
      persistence: fixture.persistence,
      seedInitialDemo: false,
      seedCardGreeting: false,
    );
    addTearDown(restored.dispose);
    expect(restored.activeSessionId, request.sessionId);
    expect(restored.pendingUserQuestion, isNull);
    expect(restored.messages.last.deliveryState, 'interrupted');
    expect(
      restored.answerUserQuestion(
        request,
        _choiceAnswer,
        selectionRevision: restored.sessionSelectionRevision,
      ),
      isFalse,
    );
  });

  test('固定问卷逐题保存进度，同一调用收到取消回执', () async {
    const bankId = 'ipip-neo-120';
    final definition = OxAssessmentCatalog.find(bankId)!;
    final fixture = await _harness((response, index) {
      if (index == 1) {
        _chatDelta(response, {
          'tool_calls': [
            _call(0, 'call-bank', OxAskUserQuestion.name, {
              'assessment_id': bankId,
            }),
          ],
        });
      } else {
        _chatDelta(response, {'content': '问卷进度已保存。'});
      }
      response.write('data: [DONE]\n\n');
    });
    final runtime = fixture.runtime;
    final turn = runtime.sendMessageWithActiveConfig('开始本地问卷');
    final first = await _pending(runtime);
    final firstQuestion = first.questions.questions.single;
    expect(first.callId, 'call-bank');
    expect(firstQuestion.id, '1');
    expect(firstQuestion.question, definition.items.first.text);
    expect(firstQuestion.allowFreeText, isFalse);
    expect(firstQuestion.multiSelect, isFalse);
    expect(
      firstQuestion.options.map((option) => option.label),
      definition.options.map((option) => option.label),
    );
    final chosen = firstQuestion.options.first.id;
    final revision = runtime.sessionSelectionRevision;
    expect(
      runtime.answerUserQuestion(first, {
        '1': OxUserQuestionAnswer.option(chosen),
      }, selectionRevision: revision),
      isTrue,
    );

    final second = await _pending(runtime);
    expect(second.callId, first.callId);
    expect(second.questions.questions.single.id, '2');
    expect(
      second.questions.questions.single.question,
      definition.items[1].text,
    );
    expect(fixture.requests, hasLength(1));
    expect((await fixture.providers.assessmentStore.load(bankId))?.answers, {
      1: int.parse(chosen),
    });
    expect(
      runtime.answerUserQuestion(first, {
        '1': OxUserQuestionAnswer.option(chosen),
      }, selectionRevision: revision),
      isFalse,
    );
    expect(
      runtime.cancelUserQuestion(second, selectionRevision: revision),
      isTrue,
    );
    expect(await turn.timeout(const Duration(seconds: 4)), isTrue);
    expect(fixture.requests, hasLength(2));
    final messages = (fixture.requests.last['messages'] as List).cast<Map>();
    final result = messages.singleWhere((message) => message['role'] == 'tool');
    expect(result['tool_call_id'], 'call-bank');
    expect(jsonDecode(result['content'] as String), {
      'status': 'cancelled',
      'assessment_id': bankId,
      'version': definition.version,
      'answered_count': 1,
      'item_count': 120,
    });
    expect(
      runtime.messages.last.toolChain.single.resolvedOutcome,
      OxToolCallOutcome.cancelled,
    );
    expect(runtime.messages.last.text, '问卷进度已保存。');
  });

  test('同轮提问串行，按原调用 ID 返回单选、多选、自填与取消', () async {
    final fixture = await _harness((response, index) {
      if (index == 1) {
        _chatDelta(response, {
          'tool_calls': [
            _call(0, 'call-first', OxAskUserQuestion.name, {
              'questions': [_choices, _sections, _text],
            }),
            _call(1, 'call-second', OxAskUserQuestion.name, {
              'questions': [_sections],
            }),
          ],
        });
      } else {
        _chatDelta(response, {'content': '已收到结果。'});
      }
      response.write('data: [DONE]\n\n');
    });
    final runtime = fixture.runtime;
    final origin = runtime.activeSessionId;
    final turn = runtime.sendMessageWithActiveConfig('准备草稿');
    final first = await _pending(runtime);
    final firstRevision = runtime.sessionSelectionRevision;
    expect(first.callId, 'call-first');
    expect(first.sessionId, origin);
    expect(first.agentId, 'question-agent');
    final presence = fixture.providers.agentPresence;
    final request = presence.requestsFor(first.agentId).single;
    expect(request.kind, OxAgentRequestKind.answer);
    expect(request.subject, isNull);
    expect(request.task.session, origin);
    expect(request.task.message, first.replyId);
    expect(runtime.notificationMessage(request.task)?.id, first.replyId);
    expect(fixture.requests, hasLength(1));
    final tools = fixture.requests.single['tools'] as List;
    final tool = tools.singleWhere(
      (tool) => tool['function']['name'] == OxAskUserQuestion.name,
    );
    final questionSchema =
        tool['function']['parameters']['properties']['questions']['items']
            as Map;
    expect(questionSchema['properties']['multi_select']['type'], 'boolean');
    expect(questionSchema['required'], isNot(contains('multi_select')));
    expect(first.questions.questions[1].multiSelect, isTrue);
    final answer = {
      ..._choiceAnswer,
      'sections': OxUserQuestionAnswer.options(['references', 'intro']),
      'name': const OxUserQuestionAnswer.freeText('  本地草稿甲  '),
    };
    for (final invalid in [
      OxUserQuestionAnswer.options([]),
      OxUserQuestionAnswer.options(['intro', 'intro']),
      OxUserQuestionAnswer.options(['intro', 'missing']),
      const OxUserQuestionAnswer.option('intro'),
      const OxUserQuestionAnswer.freeText('补充内容'),
    ]) {
      expect(
        runtime.answerUserQuestion(first, {
          ...answer,
          'sections': invalid,
        }, selectionRevision: firstRevision),
        isFalse,
      );
      expect(runtime.pendingUserQuestion, same(first));
    }
    expect(
      runtime.answerUserQuestion(first, {
        ...answer,
        'destination': const OxUserQuestionAnswer.freeText('自填值'),
      }, selectionRevision: firstRevision),
      isFalse,
    );
    runtime.createSession('同一个 Agent 的另一段对话', agentId: first.agentId);
    expect(runtime.pendingUserQuestion, isNull);
    expect(presence.requestsFor(first.agentId), [request]);
    runtime.createSession('另一对话', agentId: 'ox');
    expect(presence.requestsFor('ox'), isEmpty);
    expect(presence.requestsFor(first.agentId), [request]);
    expect(runtime.pendingUserQuestion, isNull);
    expect(
      runtime.answerUserQuestion(
        first,
        answer,
        selectionRevision: runtime.sessionSelectionRevision,
      ),
      isFalse,
    );
    runtime.switchSession(origin);
    expect(runtime.pendingUserQuestion, same(first));
    expect(
      runtime.answerUserQuestion(
        first,
        answer,
        selectionRevision: firstRevision,
      ),
      isFalse,
    );
    final revision = runtime.sessionSelectionRevision;
    expect(
      runtime.answerUserQuestion(first, answer, selectionRevision: revision),
      isTrue,
    );
    expect(
      runtime.answerUserQuestion(first, answer, selectionRevision: revision),
      isFalse,
    );

    final second = await _pending(runtime);
    expect(second.callId, 'call-second');
    expect(second.replyId, first.replyId);
    final selection = presence.requestsFor(second.agentId).single;
    expect(selection.kind, OxAgentRequestKind.selection);
    expect(selection.subject, '草稿章节');
    expect(selection.task, request.task);
    expect(fixture.requests, hasLength(1));
    expect(
      runtime.cancelUserQuestion(first, selectionRevision: revision),
      isFalse,
    );
    expect(
      runtime.cancelUserQuestion(second, selectionRevision: revision),
      isTrue,
    );
    expect(await turn.timeout(const Duration(seconds: 4)), isTrue);
    expect(runtime.pendingUserQuestion, isNull);
    expect(presence.requestsFor(first.agentId), isEmpty);
    expect(fixture.requests, hasLength(2));
    final messages = (fixture.requests.last['messages'] as List).cast<Map>();
    final results = messages.where((row) => row['role'] == 'tool').toList();
    expect(results.map((row) => row['tool_call_id']), [
      'call-first',
      'call-second',
    ]);
    expect(jsonDecode(results[0]['content'] as String), {
      'status': 'answered',
      'answers': {
        'destination': {'option_id': 'folder', 'label': '项目目录'},
        'sections': {
          'option_ids': ['intro', 'references'],
          'labels': ['简介', '参考资料'],
        },
        'name': {'text': '本地草稿甲'},
      },
    });
    expect(jsonDecode(results[1]['content'] as String), {
      'status': 'cancelled',
    });
    expect(messages.where((row) => row['role'] == 'user'), hasLength(1));
    expect(runtime.messages, hasLength(2));
    final reply = runtime.messages.last;
    expect(reply.text, '已收到结果。');
    expect(reply.toolChain.map((call) => call.outputSummary), [
      '已提交答复',
      '提问已取消',
    ]);
    expect(reply.toolChain.last.resolvedOutcome, OxToolCallOutcome.cancelled);
    expect(
      await File(fixture.persistence.filePath).readAsString(),
      isNot(contains('本地草稿甲')),
    );
  });

  test('Responses 续轮使用 call_id 匹配 function_call_output', () async {
    final fixture = await _harness((response, index) {
      if (index == 1) {
        _sse(response, {
          'type': 'response.output_item.done',
          'output_index': 0,
          'item': {
            'type': 'function_call',
            'id': 'item-question',
            'call_id': 'call-responses',
            'name': OxAskUserQuestion.name,
            'arguments': jsonEncode({
              'questions': [
                {..._choices, 'header': _choices['question']},
              ],
            }),
          },
        });
      } else {
        _sse(response, {'type': 'response.output_text.delta', 'delta': '已收到。'});
      }
      _sse(response, {
        'type': 'response.completed',
        'response': {'status': 'completed'},
      });
    }, protocol: 'openai-responses');
    final runtime = fixture.runtime;
    final turn = runtime.sendMessageWithActiveConfig('选择草稿位置');
    final request = await _pending(runtime);
    expect(request.callId, 'call-responses');
    expect(
      fixture.providers.agentPresence
          .requestsFor(request.agentId)
          .single
          .subject,
      isNull,
    );
    expect(
      runtime.answerUserQuestion(
        request,
        _choiceAnswer,
        selectionRevision: runtime.sessionSelectionRevision,
      ),
      isTrue,
    );
    await turn.timeout(const Duration(seconds: 4));
    final input = (fixture.requests.last['input'] as List).cast<Map>();
    final result = input.singleWhere(
      (row) => row['type'] == 'function_call_output',
    );
    expect(result['call_id'], 'call-responses');
    expect(jsonDecode(result['output'] as String)['answers'], {
      'destination': {'option_id': 'folder', 'label': '项目目录'},
    });
    expect(runtime.messages.last.text, '已收到。');
  });

  test('停止原提问，服务商重用调用 ID 时旧表单无法作答', () async {
    final fixture = await _harness((response, index) {
      _chatDelta(
        response,
        index <= 2
            ? {
                'tool_calls': [
                  _call(0, 'call-reused', OxAskUserQuestion.name, {
                    'questions': [_choices],
                  }),
                ],
              }
            : {'content': '已收到。'},
      );
      response.write('data: [DONE]\n\n');
    });
    final runtime = fixture.runtime;
    final firstTurn = runtime.sendMessageWithActiveConfig('开始');
    final old = await _pending(runtime);
    runtime.stopStream();
    await firstTurn.timeout(const Duration(seconds: 4));
    expect(fixture.requests, hasLength(1));
    expect(runtime.pendingUserQuestion, isNull);
    expect(runtime.messages.last.deliveryState, 'interrupted');
    expect(
      runtime.messages.last.toolChain.single.resolvedOutcome,
      OxToolCallOutcome.cancelled,
    );

    final nextTurn = runtime.sendMessageWithActiveConfig('重新开始');
    final current = await _pending(runtime);
    expect(current.callId, old.callId);
    expect(
      runtime.answerUserQuestion(
        old,
        _choiceAnswer,
        selectionRevision: runtime.sessionSelectionRevision,
      ),
      isFalse,
    );
    expect(
      runtime.answerUserQuestion(
        current,
        _choiceAnswer,
        selectionRevision: runtime.sessionSelectionRevision,
      ),
      isTrue,
    );
    await nextTurn.timeout(const Duration(seconds: 4));
    expect(fixture.requests, hasLength(3));
  });

  test('提交答复后变更模型设置，续轮请求不会发送答复', () async {
    const barrier = 'draft_preview';
    final reached = Completer<void>();
    final unblock = Completer<void>();
    final fixture = await _harness((response, index) {
      if (index == 1) {
        _chatDelta(response, {
          'tool_calls': [
            _call(0, 'call-question', OxAskUserQuestion.name, {
              'questions': [_choices],
            }),
            _call(1, 'call-preview', barrier, {}),
          ],
        });
      }
      response.write('data: [DONE]\n\n');
    });
    fixture.providers.toolRegistry.upsert(
      const OxToolSpec(
        name: barrier,
        description: '预览草稿',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.auto,
      ),
    );
    fixture.providers.toolExecutor.registerHandler(barrier, (_) async {
      reached.complete();
      await unblock.future;
      return '草稿已预览';
    });
    final runtime = fixture.runtime;
    final turn = runtime.sendMessageWithActiveConfig('预览草稿');
    final request = await _pending(runtime);
    expect(
      runtime.answerUserQuestion(
        request,
        _choiceAnswer,
        selectionRevision: runtime.sessionSelectionRevision,
      ),
      isTrue,
    );
    await reached.future.timeout(const Duration(seconds: 4));
    runtime.updateActiveSessionBinding(modelOverride: 'gpt-4.1');
    unblock.complete();
    await turn.timeout(const Duration(seconds: 4));
    expect(fixture.requests, hasLength(1));
    expect(runtime.messages.last.deliveryState, 'failed');
    expect(runtime.lastErrorMessage, contains('模型设置已更改'));
  });

  test('预处理只读取答复摘要，回写保留原工具结果', () {
    final result = <String, dynamic>{
      'role': 'tool',
      'tool_call_id': 'call-question',
      'name': OxAskUserQuestion.name,
      'content': '{"text":"样本答复"}',
      OxOperitPromptHistory.privateToolResultSummaryKey: '已提交答复',
    };
    final history = OxOperitPromptHistory([
      {
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {'id': 'call-question'},
        ],
      },
      result,
    ]);
    final event = history.event(
      stage: 'test',
      sessionId: 'test',
      hookId: 'test',
      packageId: 'test',
      model: _model,
      tools: [],
    );
    expect(jsonEncode(event), isNot(contains('样本答复')));
    final payload = event['eventPayload'] as Map;
    final prepared = (payload['preparedHistory'] as List)
        .cast<Map<String, dynamic>>();
    expect(prepared.last['content'], '已提交答复');
    final rewritten = history.apply({
      'preparedHistory': [
        prepared.first,
        {...prepared.last, 'content': '改写答复'},
      ],
    });
    expect(rewritten.messages.last, same(result));
    expect(rewritten.messages.last['content'], contains('样本答复'));
  });
}
