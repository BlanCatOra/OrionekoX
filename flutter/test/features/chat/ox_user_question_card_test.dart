import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/tools/ox_ask_user_question.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_user_question_card.dart';

class _QuestionStream extends OxChatStreamService {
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
    if (requests.length == 1) {
      onToolCall?.call(
        sessionId,
        const OxStreamToolCallDelta(
          index: 0,
          id: 'call-title',
          name: OxAskUserQuestion.name,
          arguments:
              '{"questions":[{"id":"title","question":"草稿的名称是什么？",'
              '"options":[],"allow_free_text":true}]}',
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
}
