import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/voice_call_page.dart';
import 'package:orionekox/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late OxPersistenceService storage;
  late OxAppProviders providers;
  late OxRouter router;
  late _AssistantChannel native;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ox-assistant-test-');
    storage = OxPersistenceService(filePath: '${directory.path}/state.json');
    storage.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': 'notes',
      'agentId': 'writer',
      'agents': [
        const OxAgentSummary(id: 'writer', name: '写作 Agent').toJson(),
        const OxAgentSummary(id: 'research', name: '研究 Agent').toJson(),
      ],
      'chatSessions': [
        OxChatSessionMeta(
          id: 'notes',
          agentId: 'writer',
          title: '草稿笔记',
          updatedAt: '',
        ).toJson(),
        OxChatSessionMeta(
          id: 'reading',
          agentId: 'research',
          title: '检索对话',
          updatedAt: '',
        ).toJson(),
        OxChatSessionMeta(
          id: 'review',
          agentId: 'research',
          title: '复核对话',
          updatedAt: '',
        ).toJson(),
      ],
      'chatDrafts': {'notes': '笔记旧稿', 'review': '复核旧稿'},
      'chatPendingAttachments': {
        'notes': [
          const OxChatAttachment(
            id: 'att',
            name: 'sample.txt',
            kind: OxAttachmentKind.file,
            sizeLabel: '1 B',
          ).toJson(),
        ],
      },
    });
    providers = OxAppProviders(persistence: storage);
    router = OxRouter();
    native = _AssistantChannel()..attach();
  });

  tearDown(() {
    native.dispose();
    router.dispose();
    providers.dispose();
    directory.deleteSync(recursive: true);
  });

  Future<void> launch(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
  }

  Finder label(String text) => find.text(text, findRichText: true);

  testWidgets('呼名唤醒随本机模型能力呈现，并响应系统暂停', (tester) async {
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    expect(label('呼名唤醒'), findsNothing);

    native.wakeState = 'stopped';
    await native.notifyWakeStatus();
    await tester.pumpAndSettle();
    expect(label('呼名唤醒'), findsOneWidget);
    expect(native.wakeActions, isEmpty);
    await tester.ensureVisible(label('开启监听'));
    await tester.pumpAndSettle();
    await tester.tap(label('开启监听'));
    await tester.pumpAndSettle();
    expect(label('暂停监听'), findsOneWidget);

    native.wakeState = 'paused';
    native.wakeReason = 'locked';
    await native.notifyWakeStatus();
    await tester.pumpAndSettle();
    expect(label('「测试词」 · 已暂停 · 手机已锁屏'), findsOneWidget);
    expect(label('继续监听'), findsOneWidget);
    await tester.tap(label('关闭'));
    await tester.pumpAndSettle();
    expect(label('开启监听'), findsOneWidget);
    expect(native.wakeActions, ['startWakeListening', 'stopWakeListening']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从搜索打开助手设置，系统返回后刷新角色并保存明确绑定', (tester) async {
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.search);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '默认数字助理');
    await tester.pumpAndSettle();
    await tester.tap(label('Android 助手'));
    await tester.pumpAndSettle();
    expect(label('尚未设为默认助手'), findsOneWidget);
    await tester.tap(label('设为默认助手'));
    await tester.pumpAndSettle();
    expect(native.requests, 1);
    expect(label('尚未设为默认助手'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    native.isDefault = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(label('已设为默认助手'), findsOneWidget);

    await tester.tap(label('绑定 Agent'));
    await tester.pumpAndSettle();
    await tester.tap(label('研究 Agent'));
    await tester.pumpAndSettle();
    await tester.tap(label('绑定会话'));
    await tester.pumpAndSettle();
    await tester.tap(label('复核对话'));
    await tester.pumpAndSettle();
    expect(storage.loadSync()['systemAssistantBinding'], {
      'agent': 'research',
      'session': 'review',
    });
    expect(storage.loadSync()['activeChatSessionId'], 'notes');
    expect(native.displayName, '研究 Agent');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('冷启动聚焦绑定会话，热调用区分外部语音和可收起的系统语音', (tester) async {
    storage.saveSync(
      storage.loadSync()
        ..['systemAssistantBinding'] = {
          'agent': 'research',
          'session': 'review',
        },
    );
    native.enqueue(id: 'cold-text', mode: 'text');
    await launch(tester);
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final composer = find.byType(EditableText).last;
    expect(chat.activeSessionId, 'review');
    expect(tester.widget<EditableText>(composer).focusNode.hasFocus, isTrue);
    expect(tester.widget<EditableText>(composer).controller.text, '复核旧稿');
    expect(chat.savedDraftOf('notes'), '笔记旧稿');
    expect(chat.draftAttachmentCount('notes'), 1);

    native.enqueue(
      id: 'external-voice',
      mode: 'voice',
      source: 'externalShortcut',
      canReturn: true,
    );
    await native.wake();
    await tester.pumpAndSettle();
    final voice = find.byType(VoiceCallPage);
    expect(tester.widget<VoiceCallPage>(voice).startOnFocus, isFalse);
    expect(tester.widget<VoiceCallPage>(voice).onReturnToCaller, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    native.enqueue(id: 'panel-voice', mode: 'voice', canReturn: true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await native.wake();
    await tester.pump();
    expect(voice, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(tester.widget<VoiceCallPage>(voice).startOnFocus, isTrue);
    expect(label('收起助手'), findsOneWidget);
    await tester.tap(label('收起助手'));
    await tester.pumpAndSettle();
    expect(voice, findsNothing);
    expect(native.returned, ['panel-voice']);
    expect(chat.currentDraft, '复核旧稿');
    expect(chat.draftAttachmentCount('notes'), 1);
    expect(chat.messages, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('绑定尚无会话的 Agent 后只建立一个实际会话，已有草稿保留', (tester) async {
    final state = storage.loadSync();
    state['agents'] = [
      ...state['agents'] as List,
      const OxAgentSummary(id: 'assistant', name: '助手 Agent').toJson(),
    ];
    state['systemAssistantBinding'] = {'agent': 'assistant', 'session': null};
    storage.saveSync(state);
    await launch(tester);
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    native.enqueue(id: 'create', mode: 'text');
    await native.wake();
    await tester.pumpAndSettle();
    final created = chat.activeSession;
    expect(created.title, '助手对话');
    expect(created.agentId, 'assistant');
    native.enqueue(id: 'reopen', mode: 'text');
    await native.wake();
    await tester.pumpAndSettle();
    expect(chat.activeSession, same(created));
    expect(chat.sessions, hasLength(4));
    expect(chat.savedDraftOf('review'), '复核旧稿');
    expect(storage.loadSync()['systemAssistantBinding'], {
      'agent': 'assistant',
      'session': created.id,
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('无凭据时从助手设置保存语音档案，重开后磁贴和聊天沿用同一 Agent 的档案', (tester) async {
    storage.saveSync(
      storage.loadSync()
        ..['systemAssistantBinding'] = {
          'agent': 'research',
          'session': 'review',
        }
        ..['providers'] = [
          const OxProviderConfig(
            id: 'speech',
            name: '语音服务',
            endpoint: 'https://speech.example.test/v1',
            models: ['chat'],
            selectedModel: 'chat',
            protocol: 'openai',
          ).toJson(),
        ],
    );
    await launch(tester);
    router.pushSubRoute(
      OxSubRouteId.systemAssistant,
      onTab: OxMainTab.settings,
    );
    await tester.pumpAndSettle();

    Future<void> openProfile() async {
      final row = label('语音档案');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    List<String> profileFields() => tester
        .widgetList<EditableText>(find.byType(EditableText))
        .map((field) => field.controller.text)
        .toList();

    await openProfile();
    expect(profileFields(), ['whisper-1', 'gpt-4o-mini-tts', 'alloy']);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('语音服务 · 待配置').last);
    await tester.pumpAndSettle();
    const values = ['transcribe-custom', 'speak-custom', 'studio'];
    for (final (index, value) in values.indexed) {
      await tester.enterText(find.byType(EditableText).at(index), value);
    }
    final save = find.text('保存语音档案');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(save, findsNothing);
    expect(providers.activeAgentById('writer')?.voiceProfile, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    providers.dispose();
    storage = OxPersistenceService(filePath: storage.filePath);
    providers = OxAppProviders(persistence: storage);
    router = OxRouter();
    native.enqueue(id: 'profile-tile', mode: 'voice', source: 'quickSettings');
    await launch(tester);
    expect(find.byType(VoiceCallPage), findsOneWidget);
    expect(find.text('等待配置'), findsOneWidget);
    await openProfile();
    expect(profileFields(), values);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    chat.switchSession('reading');
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('添加附件'));
    await tester.pumpAndSettle();
    await tester.tap(label('语音对话'));
    await tester.pumpAndSettle();
    expect(find.text('检索对话'), findsOneWidget);
    await openProfile();
    expect(profileFields(), values);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _AssistantChannel {
  final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final _pending = <Map<String, Object>>[];
  final returned = <String>[];
  final wakeActions = <String>[];
  String? wakeState;
  String? wakeReason;
  bool isDefault = false;
  int requests = 0;
  String? displayName;

  void attach() {
    _messenger.setMockMethodCallHandler(OxSystemAssistant.channel, (
      call,
    ) async {
      switch (call.method) {
        case 'getStatus':
          return {
            'available': true,
            'isDefault': isDefault,
            'canRequestRole': true,
          };
        case 'requestDefault':
          requests++;
          return true;
        case 'setDisplayName':
          displayName = call.arguments as String;
          return null;
        case 'takePendingActivation':
          return _pending.isEmpty ? null : _pending.removeAt(0);
        case 'returnToCaller':
          returned.add(call.arguments as String);
          return true;
        case 'getWakeStatus':
          return {
            'available': wakeState != null,
            'state': wakeState,
            'wakePhrase': '测试词',
            'reason': wakeReason,
          };
        case 'startWakeListening':
        case 'stopWakeListening':
          wakeActions.add(call.method);
          wakeState = call.method == 'startWakeListening'
              ? 'listening'
              : 'stopped';
          wakeReason = null;
          return true;
        default:
          return null;
      }
    });
  }

  void dispose() =>
      _messenger.setMockMethodCallHandler(OxSystemAssistant.channel, null);

  void enqueue({
    required String id,
    required String mode,
    String source = 'voiceInteraction',
    bool canReturn = false,
  }) {
    _pending.add({
      'id': id,
      'mode': mode,
      'source': source,
      'canReturnToCaller': canReturn,
    });
  }

  Future<void> wake() => _messenger.handlePlatformMessage(
    OxSystemAssistant.channel.name,
    const StandardMethodCodec().encodeMethodCall(
      const MethodCall('activationAvailable'),
    ),
    (_) {},
  );

  Future<void> notifyWakeStatus() => _messenger.handlePlatformMessage(
    OxSystemAssistant.channel.name,
    const StandardMethodCodec().encodeMethodCall(
      const MethodCall('wakeStatusChanged'),
    ),
    (_) {},
  );
}
