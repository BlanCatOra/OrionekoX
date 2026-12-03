import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/tools/ox_ask_user_question.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_question_choice.dart';
import 'package:orionekox/features/chat/widgets/ox_user_question_card.dart';

class _QuestionStream extends OxChatStreamService {
  _QuestionStream({
    this.arguments =
        '{"questions":[{"id":"title","question":"草稿的名称是什么？",'
        '"options":[],"allow_free_text":true}]}',
  });

  final String arguments;
  final requests = <Map<String, dynamic>>[];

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
    requests.add(body);
    if (requests.length.isOdd) {
      onToolCall?.call(
        sessionId,
        OxStreamToolCallDelta(
          index: 0,
          id: 'call-title',
          name: OxAskUserQuestion.name,
          arguments: arguments,
        ),
      );
    } else {
      onDelta(sessionId, '已准备草稿。');
    }
    await onDone(sessionId);
  }
}

void main() {
  testWidgets('答题卡逐题显示，仅开放指定输入并提交稳定选项 ID', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(330, 630);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    var submitCount = 0;
    final questions = OxUserQuestionnaire(
      questions: [
        OxUserQuestion(
          id: 'order',
          question: '采用哪种顺序？',
          options: const [
            OxUserQuestionOption(
              id: 'alpha',
              label: '按名称',
              description: '名称升序',
            ),
            OxUserQuestionOption(id: 'date', label: '按时间'),
          ],
        ),
        OxUserQuestion(
          id: 'display',
          question: '显示名称是什么？',
          options: [],
          allowFreeText: true,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OxUserQuestionCard(
              questions: questions,
              onSubmit: (answers) {
                submitCount += 1;
                expect(answers['order']?.optionId, 'alpha');
                expect(answers['display']?.text, '示例列表');
                return true;
              },
              onCancel: () => fail('提交答复不应触发取消'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder button(String label) => find.widgetWithText(OxButton, label);
    expect(find.byType(OxTextField), findsNothing);
    expect(tester.widget<OxButton>(button('下一题')).onPressed, isNull);
    await tester.tap(find.text('按名称'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('按名称，名称升序')),
      isSemantics(
        label: '按名称，名称升序',
        hasCheckedState: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(button('下一题'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 题，共 2 题'), findsOneWidget);
    expect(find.text('采用哪种顺序？'), findsNothing);
    expect(tester.widget<OxButton>(button('提交答复')).onPressed, isNull);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.enterText(find.byType(TextField), '  示例列表  ');
    await tester.pumpAndSettle();
    await tester.ensureVisible(button('上一题'));
    await tester.tap(button('上一题'));
    await tester.pumpAndSettle();
    tester.view.resetViewInsets();
    await tester.ensureVisible(button('下一题'));
    await tester.tap(button('下一题'));
    await tester.pumpAndSettle();
    expect(find.text('  示例列表  '), findsOneWidget);
    await tester.tap(button('提交答复'));
    await tester.pumpAndSettle();
    expect(submitCount, 1);
    expect(find.text('已提交答复'), findsOneWidget);
    expect(button('提交答复'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('窄屏放大字号时可切换多选与自填，并返回修改', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.reset);
    const firstLabel = '包含版本说明和完整的更新记录';
    const secondLabel = '包含配置示例';
    final questions = OxUserQuestionnaire(
      questions: [
        OxUserQuestion(
          id: 'sections',
          question: '导出哪些内容？',
          options: const [
            OxUserQuestionOption(id: 'notes', label: firstLabel),
            OxUserQuestionOption(id: 'example', label: secondLabel),
          ],
          multiSelect: true,
          allowFreeText: true,
        ),
        OxUserQuestion(
          id: 'format',
          question: '使用什么格式？',
          options: const [
            OxUserQuestionOption(id: 'markdown', label: 'Markdown'),
          ],
        ),
      ],
    );
    Map<String, OxUserQuestionAnswer>? submitted;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: OxUserQuestionCard(
              questions: questions,
              onSubmit: (answers) {
                submitted = answers;
                return true;
              },
              onCancel: () => fail('提交答复不应触发取消'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder button(String label) => find.widgetWithText(OxButton, label);
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    void expectSelected(String label, bool selected) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(
          label: label,
          hasCheckedState: true,
          isChecked: selected,
          isInMutuallyExclusiveGroup: false,
          hasTapAction: true,
        ),
      );
    }

    final next = button('下一题');
    expect(tester.widget<OxButton>(next).onPressed, isNull);
    await tap(find.text(secondLabel));
    expectSelected(secondLabel, true);
    await tap(find.text(secondLabel));
    expectSelected(secondLabel, false);
    expect(tester.widget<OxButton>(next).onPressed, isNull);

    await tap(find.text(secondLabel));
    await tap(find.text(firstLabel));
    expectSelected(firstLabel, true);
    expectSelected(secondLabel, true);
    final field = find.byType(TextField);
    await tester.ensureVisible(field);
    await tester.enterText(field, '汇总文档');
    await tester.pumpAndSettle();
    expectSelected(firstLabel, false);
    expectSelected(secondLabel, false);
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    expect(tester.widget<OxButton>(next).onPressed, isNull);
    await tester.enterText(field, '更新后的说明');
    await tester.pumpAndSettle();
    await tap(find.text(secondLabel));
    await tap(find.text(firstLabel));
    expect(tester.widget<TextField>(field).controller?.text, isEmpty);
    await tap(next);
    await tap(button('上一题'));
    expectSelected(firstLabel, true);
    expectSelected(secondLabel, true);
    await tap(next);
    await tap(find.text('Markdown'));
    await tap(button('提交答复'));
    expect(submitted?['sections']?.optionIds, ['notes', 'example']);
    expect(submitted?['sections']?.text, isNull);
    expect(submitted?['format']?.optionId, 'markdown');
    expect(tester.takeException(), isNull);
  });

  testWidgets('聊天输入区按会话展示答题卡，窄屏键盘下仍能提交', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final stream = _QuestionStream();
    final providers = OxAppProviders()..ensureBuiltinTools();
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'local-stub',
        name: 'Local stub',
        endpoint: 'http://127.0.0.1:1/v1',
        models: ['gpt-4.1-mini'],
        selectedModel: 'gpt-4.1-mini',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'trial-agent',
        name: 'Trial agent',
        providerId: 'local-stub',
        model: 'gpt-4.1-mini',
      ),
    );
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
      seedCardGreeting: false,
    )..updateActiveSessionBinding(agentId: 'trial-agent');
    addTearDown(() {
      runtime.dispose();
      providers.dispose();
    });
    final origin = runtime.activeSessionId;
    await tester.pumpWidget(
      MaterialApp(
        home: ChatWorkbenchPage(providers: providers, runtime: runtime),
      ),
    );
    final sent = runtime.sendMessageWithActiveConfig('准备草稿');
    await tester.pumpAndSettle();
    expect(find.byType(OxUserQuestionCard), findsOneWidget);
    expect(find.text('草稿的名称是什么？'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat_composer')), findsNothing);

    runtime.createSession('其他会话');
    await tester.pumpAndSettle();
    expect(find.byType(OxUserQuestionCard), findsNothing);
    expect(find.byKey(const ValueKey('chat_composer')), findsOneWidget);
    runtime.switchSession(origin);
    await tester.pumpAndSettle();
    expect(find.byType(OxUserQuestionCard), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.enterText(find.byType(TextField), '本地样例');
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(OxButton, '提交答复');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(await sent, isTrue);
    expect(stream.requests, hasLength(2));
    final result = (stream.requests.last['messages'] as List).singleWhere(
      (row) => row['role'] == 'tool',
    );
    expect(result['tool_call_id'], 'call-title');
    expect(result['content'], contains('本地样例'));
    expect(find.byType(OxUserQuestionCard), findsNothing);
    expect(find.byKey(const ValueKey('chat_composer')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('同 Agent 会话往返保留原补问题序、选项和自填草稿', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    final stream = _QuestionStream(arguments: '''
{"questions":[
  {"id":"sections","question":"需要哪些内容？","multi_select":true,
   "options":[{"id":"notes","label":"版本说明"},{"id":"example","label":"配置示例"}]},
  {"id":"details","question":"还要补充什么？","options":[],"allow_free_text":true}
]}
''');
    final providers = OxAppProviders()..ensureBuiltinTools();
    providers.upsertProvider(const OxProviderConfig(
      id: 'local-stub',
      name: 'Local stub',
      endpoint: 'http://127.0.0.1:1/v1',
      models: ['gpt-4.1-mini'],
      selectedModel: 'gpt-4.1-mini',
    ));
    providers.upsertAgent(const OxAgentSummary(
      id: 'archive-agent',
      name: '档案整理',
      providerId: 'local-stub',
      model: 'gpt-4.1-mini',
    ));
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
      seedCardGreeting: false,
    )..updateActiveSessionBinding(agentId: 'archive-agent');
    addTearDown(() {
      runtime.dispose();
      providers.dispose();
    });
    runtime.renameActiveSession('整理版本记录');
    final origin = runtime.activeSession;
    final other = runtime.createSession(
      '备用档案',
      agentId: origin.agentId,
      select: false,
    );
    expect(origin.agentId, other.agentId);
    await tester.pumpWidget(MaterialApp(
      home: ChatWorkbenchPage(providers: providers, runtime: runtime),
    ));
    final sent = runtime.sendMessageWithActiveConfig('核对发布内容');
    await tester.pumpAndSettle();
    final request = runtime.pendingUserQuestion!;
    expect(request.sessionId, origin.id);

    final card = find.byType(OxUserQuestionCard);
    final composer = find.byKey(const ValueKey('chat_composer'));
    final field = find.descendant(of: card, matching: find.byType(TextField));
    Finder action(String label) => find.descendant(
      of: card,
      matching: find.widgetWithText(OxButton, label),
    );
    Finder choice(String id) => find.descendant(
      of: card,
      matching: find.byKey(ValueKey(id)),
    );
    bool selected(String id) =>
        tester.widget<OxQuestionChoice>(choice(id)).selected;
    String noteText() => tester.widget<TextField>(field).controller!.text;

    Future<void> tap(Finder finder) async {
      expect(finder, findsOneWidget);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> type(Finder input, String text) async {
      await tester.ensureVisible(input);
      await tester.enterText(input, text);
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
    }

    Future<void> switchTo(OxChatSessionMeta from, OxChatSessionMeta to) async {
      await tap(find.byWidgetPredicate(
        (widget) => widget is Text &&
            widget.data == from.title &&
            widget.maxLines == 1 &&
            widget.overflow == TextOverflow.ellipsis,
      ));
      expect(find.text('会话、智能体与模型'), findsOneWidget);
      await tap(find.byWidgetPredicate(
        (widget) => widget is OxListTile && widget.title == to.title,
      ));
      expect(runtime.activeSessionId, to.id);
    }

    await tap(choice('example'));
    await tap(choice('notes'));
    await tap(action('下一题'));
    const note = '  保留配置示例\n请注明使用条件  ';
    await type(field, note);

    await switchTo(origin, other);
    expect(card, findsNothing);
    expect(runtime.pendingUserQuestion, isNull);
    expect(composer, findsOneWidget);
    final otherInput = find.descendant(
      of: composer,
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(otherInput).controller!.text, isEmpty);
    await type(otherInput, '另一份待发送的档案');
    expect(stream.requests, hasLength(1));

    await switchTo(other, origin);
    expect(runtime.pendingUserQuestion, same(request));
    expect(find.text('第 2 题，共 2 题'), findsOneWidget);
    expect(noteText(), note);
    await tap(action('上一题'));
    expect(selected('notes'), isTrue);
    expect(selected('example'), isTrue);
    await tap(action('下一题'));
    expect(noteText(), note);
    expect(stream.requests, hasLength(1));

    await tap(action('提交答复'));
    expect(await sent, isTrue);
    expect(runtime.pendingUserQuestion, isNull);
    expect(request.draft, isNull);
    expect(stream.requests, hasLength(2));
    final result = (stream.requests.last['messages'] as List).singleWhere(
      (row) => row['role'] == 'tool',
    );
    expect(result['tool_call_id'], request.callId);
    expect(jsonDecode(result['content'] as String), {
      'status': 'answered',
      'answers': {
        'sections': {
          'option_ids': ['notes', 'example'],
          'labels': ['版本说明', '配置示例'],
        },
        'details': {'text': note.trim()},
      },
    });

    await switchTo(origin, other);
    expect(runtime.currentDraft, '另一份待发送的档案');
    final another = runtime.sendMessageWithActiveConfig('核对另一组内容');
    await tester.pumpAndSettle();
    final second = runtime.pendingUserQuestion!;
    expect(second.callId, request.callId);
    expect(second.sessionId, other.id);
    expect(second, isNot(same(request)));
    expect(find.text('第 1 题，共 2 题'), findsOneWidget);
    expect(selected('notes'), isFalse);
    expect(selected('example'), isFalse);
    expect(tester.widget<OxButton>(action('下一题')).onPressed, isNull);
    await tap(action('取消答复'));
    expect(await another, isTrue);
    expect(stream.requests, hasLength(4));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
