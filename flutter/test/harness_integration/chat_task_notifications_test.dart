import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, SizedBox;
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

class _WaitingStream extends OxChatStreamService {
  _WaitingStream({this.answer = '第七页已校对。'});

  final String answer;
  int count = 0;
  Completer<void>? request;
  late Future<void> Function() finish;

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
  }) {
    count++;
    request = Completer<void>();
    finish = () async {
      onDelta(sessionId, answer);
      await onDone(sessionId);
      request!.complete();
    };
    return request!.future;
  }

  @override
  void stop() {
    if (request?.isCompleted == false) request!.complete();
  }
}

class _SegmentWrite extends OxPersistenceService {
  _SegmentWrite({required super.filePath});

  bool reject = true;

  @override
  void saveSync(Map<String, dynamic> state) {
    final rows = (state['chatMessages'] as Map).values.expand((r) => r as List);
    if (reject && rows.any((r) => (r as Map)['replySegments'] is List)) {
      reject = false;
      throw const FileSystemException('暂时无法写入');
    }
    super.saveSync(state);
  }
}

void main() {
  testWidgets('主动联系保留应用内状态，后台不重复通用系统提醒', (tester) async {
    final app = OxAppProviders();
    final stream = _WaitingStream();
    final runtime = OxChatRuntimeController(
      appProviders: app, streamService: stream, seedInitialDemo: false,
    );
    final calls = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = OxChatTaskNotifications.channel;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    final notices = OxChatTaskNotifications(
      runtime, app, (_) {}, hasContactNotice: (_) => true,
    )..attach();
    addTearDown(() {
      notices.dispose();
      runtime.dispose();
      app.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    final pending = runtime.sendLiveSse(
      endpoint: Uri.parse('https://example.test/chat'), headers: {}, prompt: '问候',
    );
    await tester.pump();
    notices.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    await stream.finish();
    await pending;
    await tester.pump();
    expect(calls, isNot(contains('show')));
    expect(app.notificationSync.inAppTasks.single.summary, '回复已完成');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('切句回复待保存，原通知和会话在重试写入后更新', (tester) async {
    final directory = Directory.systemTemp.createTempSync('reply_save_');
    final disk = _SegmentWrite(filePath: '${directory.path}/state.json');
    final providers = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'survey', name: '校对助手'));
    final stream = _WaitingStream(answer: '海图已核对。航标已确认。记录已整理。');
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: disk,
      streamService: stream,
      seedInitialDemo: false,
    )..createSession('核对航线', agentId: 'survey');
    final posts = <Map>[];
    final opened = <OxChatTaskRef>[];
    Map<String, String>? event;
    const channel = OxChatTaskNotifications.channel;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'show':
          posts.add(call.arguments as Map);
          return true;
        case 'pending':
          return event;
        case 'acknowledge':
          event = null;
        case 'windowActive':
          return false;
      }
      return null;
    });
    final notices = OxChatTaskNotifications(runtime, providers, (task) {
      opened.add(task);
      runtime.switchSession(task.session);
      runtime.revealMessage(task.message);
    })..attach();
    addTearDown(() {
      notices.dispose();
      runtime.dispose();
      providers.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      directory.deleteSync(recursive: true);
    });
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(
        controller: providers.themeController,
        child: ChatWorkbenchPage(providers: providers, runtime: runtime),
      ),
    ));

    final turn = runtime.sendLiveSse(
      endpoint: Uri.parse('http://localhost/chat'),
      headers: {},
      prompt: '核对后分句回答。',
      rules: OxReplyRules.parse('```ox-waifu\n{"version":1,"mode":"longform"}\n```'),
    );
    await tester.pump();
    final task = runtime.runningNotificationTask!;
    notices.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    await stream.finish();
    expect(await turn, isTrue);
    await tester.pumpAndSettle();

    final reply = runtime.notificationMessage(task)!;
    expect(reply.awaitingSegmentCommit, isTrue);
    expect(disk.reject, isFalse);
    expect(posts.last, {...task.toFields(), 'status': 'save_pending'});
    expect(posts.map((post) => post['status']), isNot(contains('sent')));
    expect(providers.notificationSync.inAppTasks.single.summary, '回复待保存');

    event = {...task.toFields(), 'id': 'open-pending', 'action': 'open'};
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('actionAvailable')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(opened, [task]);
    expect(runtime.highlightedMessageId, reply.id);
    expect(find.text('回复待保存'), findsOneWidget);
    final retry = find.text('重试保存回复');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();

    final saved = disk.loadSync()['chatMessages'][task.session].last as Map;
    expect(saved['id'], task.message);
    expect(saved['text'], stream.answer);
    expect(saved['replySegments'], hasLength(3));
    expect(runtime.notificationMessage(task), same(reply));
    expect(find.text('回复待保存'), findsNothing);
    expect(posts.last, {...task.toFields(), 'status': 'sent'});
    expect(providers.notificationSync.inAppTasks.single.summary, '回复已完成');
    expect(stream.count, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.linux}));

  for (final (name, hour, quiet, staysBackground, staysRunning, after) in [
    ('进入安静时段时清除卡片', 22, true, true, true, 'clear'),
    ('走出安静时段时显示卡片', 6, true, true, true, 'show'),
    ('关闭安静时段时不更新卡片', 22, false, true, true, null),
    ('回前台后不在时段边界更新卡片', 22, true, false, true, null),
    ('原轮提前完成后不在时段边界更新卡片', 6, true, true, false, null),
  ]) {
    testWidgets(name, (tester) async {
      final providers = OxAppProviders()
        ..upsertAgent(const OxAgentSummary(id: 'weather', name: '天气记录'))
        ..updateNotificationPrefs(enabled: true, taskComplete: true, quietHours: quiet);
      final stream = _WaitingStream();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        streamService: stream,
        seedInitialDemo: false,
      )..createSession('气象笔记', agentId: 'weather');
      final calls = <MethodCall>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = OxChatTaskNotifications.channel;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'show' || call.method == 'clear') calls.add(call);
        return call.method == 'show' ? true : null;
      });
      var now = DateTime(2026, 1, 2, hour, 59, 58);
      final notices = OxChatTaskNotifications(runtime, providers, (_) {}, now: () => now)
        ..attach();
      addTearDown(() {
        notices.dispose();
        runtime.dispose();
        providers.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      });
      final turn = runtime.sendLiveSse(
        endpoint: Uri.parse('http://localhost/chat'),
        headers: {},
        prompt: '核对观测数据。',
      );
      await tester.pump();
      notices.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      final task = runtime.runningNotificationTask!;
      expect(providers.notificationSync.inAppTasks.single.chatTask, task);
      expect(calls.last.method, isIn(quiet && hour == 6 ? ['clear'] : ['show']));
      if (!staysBackground) {
        notices.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump();
      }
      if (!staysRunning) {
        await stream.finish();
        await turn;
        await tester.pump();
      }
      calls.clear();
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(calls, isEmpty);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(calls.map((call) => call.method), [if (after != null) after]);
      if (after == 'show') {
        expect(calls.single.arguments, {
          ...task.toFields(),
          'status': 'running',
          'promote': true,
        });
      }
      expect(providers.notificationSync.inAppTasks.single.chatTask, task);
      expect(runtime.runningNotificationTask, staysRunning ? task : isNull);
      if (staysRunning) {
        await stream.finish();
        await turn;
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('系统拒绝通知时可在应用内查看，关闭通知不影响正在生成的回复', (tester) async {
    final providers = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'orchard', name: '果园'));
    final stream = _WaitingStream();
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
    )..createSession('生长记录', agentId: 'orchard');
    const channel = OxChatTaskNotifications.channel;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final posts = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'show') {
        posts.add(call);
        return false;
      }
      return null;
    });
    final notices = OxChatTaskNotifications(runtime, providers, (_) {})
      ..attach();
    addTearDown(() {
      notices.dispose();
      runtime.dispose();
      providers.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    final turn = runtime.sendLiveSse(
      endpoint: Uri.parse('https://example.test/chat'),
      headers: {},
      prompt: '这段正文只留在对话里',
    );
    await tester.pump();
    final owner = runtime.runningNotificationTask!;
    notices.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    expect(posts.single.arguments, {
      ...owner.toFields(),
      'status': 'running',
      'promote': true,
    });
    final inApp = providers.notificationSync.inAppTasks.single;
    expect(inApp.chatTask, owner);
    expect(inApp.summary, '正在生成回复');
    expect(inApp.permissionGranted, isFalse);
    expect(providers.notificationSync.dispatchedNotifications, isEmpty);
    providers.updateNotificationPrefs(enabled: false);
    await tester.pump();
    expect(providers.notificationSync.inAppTasks, isEmpty);
    expect(runtime.runningNotificationTask, owner);
    runtime.stopStream();
    await turn;
    expect(posts, hasLength(1));
  });

  testWidgets('冷启动点击已中断回复会定位历史，不会重发或停止其它会话', (tester) async {
    final providers = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'original', name: '星图'))
      ..upsertAgent(const OxAgentSummary(id: 'other', name: '航线'));
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    runtime.createSession('原会话', agentId: 'original');
    final ref = (
      agent: 'original',
      session: runtime.activeSessionId,
      message: 'a1',
      turn: 'u1',
    );
    runtime.messages.add(
      OxChatMessage(
        id: ref.message,
        turnId: ref.turn,
        isUser: false,
        text: '已收到的部分',
        deliveryState: 'interrupted',
      ),
    );
    runtime.switchSession('s_main');
    final opened = <OxChatTaskRef>[];
    final calls = <String>[];
    var pending = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = OxChatTaskNotifications.channel;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'pending' && pending) {
        return {...ref.toFields(), 'id': 'cold', 'action': 'open'};
      }
      if (call.method == 'acknowledge') pending = false;
      return null;
    });
    final service = OxChatTaskNotifications(runtime, providers, opened.add)
      ..attach();
    addTearDown(() {
      service.dispose();
      runtime.dispose();
      providers.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(opened, [ref]);
    expect(calls.where((s) => s == 'acknowledge'), hasLength(1));
    expect(runtime.runningNotificationTask, isNull);
    expect(runtime.notificationMessage(ref)!.deliveryState, 'interrupted');
  });

  testWidgets('后台通知打开原 Agent 的回复，过期及错归属停止不影响新轮次', (tester) async {
    final providers = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'alpha', name: '星图'))
      ..upsertAgent(const OxAgentSummary(id: 'beta', name: '航线'));
    final stream = _WaitingStream();
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
    );
    runtime.createSession('航线记录', agentId: 'beta');
    final other = runtime.activeSessionId;
    await tester.pump(const Duration(milliseconds: 5));
    runtime.createSession('观测', agentId: 'alpha');
    final origin = runtime.activeSessionId;
    final calls = <MethodCall>[];
    final opened = <OxChatTaskRef>[];
    Map<String, String>? event;
    const channel = OxChatTaskNotifications.channel;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'pending' => event,
        'acknowledge' => (event = null),
        'show' => true,
        _ => null,
      };
    });
    final notices = OxChatTaskNotifications(runtime, providers, opened.add)
      ..attach();
    addTearDown(() {
      notices.dispose();
      runtime.dispose();
      providers.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    Future<void> drain() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
    }

    Future<void> action(String name, Map<String, String> owner) async {
      event = {...owner, 'id': 'event', 'action': name};
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('actionAvailable'),
        ),
        (_) {},
      );
      await drain();
      expect(event, isNull);
    }

    final turn = runtime.sendLiveSse(
      endpoint: Uri.parse('https://example.test/chat'),
      headers: {},
      prompt: '私有正文',
    );
    await drain();
    final owner = runtime.runningNotificationTask!;
    runtime.switchSession(other);
    notices.didChangeAppLifecycleState(AppLifecycleState.paused);
    await drain();
    final posted = Map<String, Object>.from(
      calls.lastWhere((c) => c.method == 'show').arguments,
    );
    expect(posted, {...owner.toFields(), 'status': 'running', 'promote': true});
    expect(owner.agent, 'alpha');
    expect(owner.session, origin);
    expect(providers.notificationSync.inAppTasks.single.summary, '正在生成回复');
    await action('open', owner.toFields());
    expect(opened.single, owner);
    await action('stop', {...owner.toFields(), 'agent': 'beta'});
    await action('stop', {...owner.toFields(), 'turn': 'other-turn'});
    expect(runtime.runningNotificationTask, owner);
    await action('stop', owner.toFields());
    await turn;
    expect(runtime.runningNotificationTask, isNull);
    expect(runtime.notificationMessage(owner)?.deliveryState, 'interrupted');
    final next = runtime.sendLiveSse(
      endpoint: Uri.parse('https://example.test/chat'),
      headers: {},
      prompt: '新轮次',
    );
    await drain();
    final newOwner = runtime.runningNotificationTask!;
    expect(newOwner.session, other);
    final opens = opened.length;
    await action('stop', owner.toFields());
    expect(opened, hasLength(opens));
    expect(runtime.runningNotificationTask, newOwner);
    runtime.stopStream();
    await next;
  });

  testWidgets('Linux 只发布后台完成，按原轮次打开，失焦和重新启用不补发', (tester) async {
    final providers = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'catalog', name: '编目'));
    final stream = _WaitingStream();
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
    );
    final posts = <MethodCall>[];
    final opened = <OxChatTaskRef>[];
    Map<String, String>? event;
    var systemAvailable = true;
    Completer<bool>? desktopResponse;
    var clears = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = OxChatTaskNotifications.channel;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'show':
          posts.add(call);
          return desktopResponse?.future ?? systemAvailable;
        case 'clear':
          clears++;
          return null;
        case 'pending':
          return event;
        case 'acknowledge':
          event = null;
      }
      return null;
    });
    final notices = OxChatTaskNotifications(runtime, providers, opened.add)
      ..attach();
    addTearDown(() {
      notices.dispose();
      runtime.dispose();
      providers.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    Future<void> drain() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 3));
      }
    }

    var number = 0;
    Future<void> send() {
      runtime.createSession('校样 ${++number}', agentId: 'catalog');
      return runtime.sendLiveSse(
        endpoint: Uri.parse('http://localhost/chat'),
        headers: {},
        prompt: '请核对。',
      );
    }

    Future<void> focus(bool active) async {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('windowActivityChanged', active),
        ),
        (_) {},
      );
      await drain();
    }

    Future<void> action(Map<String, String> ref) async {
      event = {...ref, 'id': 'click', 'action': 'open'};
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('actionAvailable'),
        ),
        (_) {},
      );
      await drain();
      expect(event, isNull);
    }

    await focus(true);
    var turn = send();
    await drain();
    final original = runtime.runningNotificationTask!;
    await focus(false);
    await drain();
    expect(posts, isEmpty);
    await stream.finish();
    await turn;
    await drain();
    expect(posts.single.arguments, {...original.toFields(), 'status': 'sent'});
    expect(providers.notificationSync.inAppTasks.single.chatTask, original);
    notices.didChangeAppLifecycleState(AppLifecycleState.hidden);
    await drain();
    expect(posts, hasLength(1));
    await action({...original.toFields(), 'turn': 'unrelated'});
    await action(original.toFields());
    expect(opened, [original]);
    await focus(true);
    await drain();
    turn = send();
    await drain();
    await stream.finish();
    await turn;
    await focus(false);
    await drain();
    expect(posts, hasLength(1));

    turn = send();
    await drain();
    providers.updateNotificationPrefs(taskComplete: false);
    await stream.finish();
    await turn;
    providers.updateNotificationPrefs(taskComplete: true);
    await drain();
    expect(posts, hasLength(1));
    turn = send();
    await drain();
    providers.updateNotificationPrefs(enabled: false);
    await stream.finish();
    await turn;
    providers.updateNotificationPrefs(enabled: true);
    await drain();
    expect(posts, hasLength(1));

    turn = send();
    await drain();
    runtime.stopStream();
    await turn;
    await drain();
    expect(posts, hasLength(1));
    systemAvailable = false;
    turn = send();
    await drain();
    final last = runtime.runningNotificationTask!;
    await stream.finish();
    await turn;
    await drain();
    final local = providers.notificationSync.inAppTasks.firstWhere(
      (item) => item.chatTask == last,
    );
    expect(local.summary, '回复已完成');
    expect(local.permissionGranted, isFalse);
    expect(posts, hasLength(2));

    desktopResponse = Completer<bool>();
    turn = send();
    await drain();
    final pending = runtime.runningNotificationTask!;
    await stream.finish();
    await turn;
    await drain();
    expect(posts, hasLength(3));
    final previousClears = clears;
    await focus(true);
    expect(clears, greaterThan(previousClears));
    desktopResponse.complete(true);
    await drain();
    expect(
      providers.notificationSync.dispatchedNotifications.where(
        (n) => n.chatTask == pending,
      ),
      isEmpty,
    );
    await focus(false);
    expect(posts, hasLength(3));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
