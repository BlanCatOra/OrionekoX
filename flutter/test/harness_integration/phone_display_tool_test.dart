import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_service.dart';
import 'package:orionekox/core/services/tools/ox_phone_display_tools.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

class _Loopback extends HttpOverrides {}

enum _Observation { frame, noFrame, revoked, textOnly }

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(OxPhoneDisplayService.channelName);
  const agent = 'display-reader';
  const thread = 'thread';
  const screen = 'display-fixture';
  final pixels = Uint8List.fromList([255, 216, 7, 16, 96, 255, 217]);

  test('副屏应用目录和切换沿用显式授权，切换后撤回上一张画面', () async {
    final registry = OxToolRegistry()..upsert(OxPhoneDisplayTools.spec);
    final executor = OxToolExecutor(registry: registry);
    OxPhoneDisplayTools.bind(executor);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const notes = 'example.notes/.Main';
    const board = 'example.board/.Main';
    final calls = <MethodCall>[];
    final gestures = <MethodCall>[];
    final captures = <MethodCall>[];
    var captureBytes = pixels;
    var component = notes;
    var epoch = 16;
    var foregroundEpoch = 23;
    var allow = false;
    var controlled = true;
    String? chatSessionId = thread;
    Map<String, Object?> status() => {
      'supported': true,
      'connection': 'ready',
      'session': {
        'id': screen,
        'displayId': 9,
        'width': 720,
        'height': 1280,
        'label': component == notes ? '记事' : '画板',
        'component': component,
        'owner': controlled ? 'agent' : 'user',
        'controlEpoch': epoch,
        'ownerEpoch': 16,
        'foregroundEpoch': foregroundEpoch,
        'agentCanSwitchApps': allow,
        if (controlled) 'agentId': agent,
        if (controlled) 'chatSessionId': chatSessionId,
        'openedApps': [
          {'id': '1', 'component': notes, 'label': '记事'},
          {'id': '2', 'component': board, 'label': '画板'},
        ],
      },
    };

    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return status();
        case 'switchApp':
          calls.add(call);
          component = board;
          epoch++;
          foregroundEpoch++;
          return status();
        case 'capture':
          expect((call.arguments as Map)['foregroundEpoch'], foregroundEpoch);
          captures.add(call);
          return captureBytes;
        case 'tap':
          gestures.add(call);
          return null;
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<OxToolExecutionResult> execute(
      Map<String, Object> args, {
      String conversation = thread,
    }) => executor.execute(
      callId: 'display-action',
      toolName: 'phone_display',
      arguments: args,
      context: (agentId: agent, sessionId: conversation),
    );

    const switchToBoard = {'action': 'switch_app', 'app_id': '2'};
    expect((await execute({'action': 'apps'})).ok, isFalse);
    expect((await execute(switchToBoard)).ok, isFalse);
    expect(calls, isEmpty);
    allow = true;
    for (final args in [
      {'action': 'view'},
      {'action': 'apps'},
      {'action': 'tap', 'x': .25, 'y': .5},
      switchToBoard,
    ]) {
      final denied = await execute(args, conversation: 'other-thread');
      expect(denied.ok, isFalse);
      expect(denied.image, isNull);
    }
    chatSessionId = null;
    expect((await execute({'action': 'view'})).error, contains('授权当前对话'));
    expect(captures, isEmpty);
    expect(calls, isEmpty);
    expect(gestures, isEmpty);
    chatSessionId = thread;
    final listing = await execute({'action': 'apps'});
    expect(jsonDecode(listing.output), [
      {'id': '1', 'label': '记事', 'current': true},
      {'id': '2', 'label': '画板', 'current': false},
    ]);
    expect(
      (await execute({'action': 'switch_app', 'app_id': '3'})).ok,
      isFalse,
    );
    final firstFrame = await execute({'action': 'view'});
    expect(await firstFrame.image!.stillAuthorized(), isTrue);
    expect((captures.single.arguments as Map)['chatSessionId'], thread);
    expect(firstFrame.traceOutput, '副屏 记事 · 720×1280');
    final reference = firstFrame.output.split('view_id: ').last;
    final tap = {'action': 'tap', 'x': .25, 'y': .5, 'view_id': reference};
    expect((await execute(tap, conversation: 'other-thread')).ok, isFalse);
    expect(gestures, isEmpty);
    OxPhoneDisplayTools.bind(executor);
    expect((await execute(tap)).ok, isTrue);
    expect((gestures.single.arguments as Map)['foregroundEpoch'], 23);
    expect((gestures.single.arguments as Map)['chatSessionId'], thread);
    expect((gestures.single.arguments as Map)['viewFrame'], pixels);

    captureBytes = Uint8List.fromList([...pixels.reversed]);
    final newFrame = await execute({'action': 'view'});
    final newReference = newFrame.output.split('view_id: ').last;
    expect(newReference, isNot(reference));
    expect((await execute(tap)).error, contains('先调用 view'));
    expect((await execute({...tap, 'view_id': newReference})).ok, isTrue);
    expect((gestures.last.arguments as Map)['viewFrame'], captureBytes);
    chatSessionId = 'other-thread';
    expect(await newFrame.image!.stillAuthorized(), isFalse);
    chatSessionId = thread;
    foregroundEpoch++;
    expect(await firstFrame.image!.stillAuthorized(), isFalse);
    final stale = await execute(tap);
    expect(stale.ok, isFalse);
    expect(stale.error, contains('先调用 view'));
    expect(gestures, hasLength(2));
    expect((await execute(switchToBoard)).output, '副屏已切换至「画板」。');
    expect(calls.single.arguments, {
      'sessionId': screen,
      'agentId': agent,
      'chatSessionId': thread,
      'controlEpoch': 16,
      'appId': '2',
    });
    expect(await firstFrame.image!.stillAuthorized(), isFalse);
    expect((await execute(tap)).ok, isFalse);

    controlled = false;
    expect((await execute({'action': 'apps'})).ok, isFalse);
    expect((await execute(switchToBoard)).ok, isFalse);
    expect(calls, hasLength(1));
  });

  test('长按、双指缩放和按键沿用当前副屏授权，工具记录展示实际动作', () async {
    final registry = OxToolRegistry()..upsert(OxPhoneDisplayTools.spec);
    final executor = OxToolExecutor(registry: registry);
    OxPhoneDisplayTools.bind(executor);
    final calls = <MethodCall>[];
    var controlled = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'status') {
        return {
          'supported': true,
          'connection': 'ready',
          'textInputAvailable': true,
          'session': {
            'id': screen,
            'displayId': 9,
            'width': 720,
            'height': 1280,
            'label': '副屏样本',
            'owner': controlled ? 'agent' : 'user',
            'controlEpoch': controlled ? 31 : 32,
            'foregroundEpoch': 15,
            if (controlled) 'agentId': agent,
            if (controlled) 'chatSessionId': thread,
          },
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<OxToolExecutionResult> execute(Map<String, Object> arguments) =>
        executor.execute(
          callId: 'action-${calls.length}',
          toolName: 'phone_display',
          arguments: arguments,
          context: (agentId: agent, sessionId: thread),
        );

    expect((await execute({'action': 'press_key', 'key': 'home'})).ok, isFalse);
    expect(
      (await execute({'action': 'long_press', 'x': 1.1, 'y': 0})).ok,
      isFalse,
    );
    final hold = await execute({'action': 'long_press', 'x': .4, 'y': .6});
    expect(hold.ok, isTrue);
    expect(hold.output, contains('长按'));
    final key = await execute({'action': 'press_key', 'key': 'backspace'});
    expect(key.ok, isTrue);
    expect(key.output, contains('发送退格'));
    const start = [
      {'x': .4, 'y': .5},
      {'x': .6, 'y': .5},
    ];
    const finish = [
      {'x': .2, 'y': .5},
      {'x': .8, 'y': .5},
    ];
    expect(
      (await execute({
        'action': 'pinch',
        'from': [start.first],
        'to': finish,
      })).ok,
      isFalse,
    );
    expect(
      (await execute({
        'action': 'pinch',
        'from': start,
        'to': [finish.first, finish.first],
      })).ok,
      isFalse,
    );
    final zoom = await execute({
      'action': 'pinch',
      'from': start,
      'to': finish,
    });
    expect(zoom.output, contains('双指缩放'));
    expect(calls.map((call) => call.method), [
      'longPress',
      'pressKey',
      'pinch',
    ]);
    expect(calls.first.arguments, {
      'sessionId': screen,
      'agentId': agent,
      'chatSessionId': thread,
      'controlEpoch': 31,
      'foregroundEpoch': 15,
      'x': .4,
      'y': .6,
    });
    expect(calls[1].arguments, {
      'sessionId': screen,
      'agentId': agent,
      'chatSessionId': thread,
      'controlEpoch': 31,
      'foregroundEpoch': 15,
      'key': 'backspace',
    });
    expect(calls.last.arguments, {
      'sessionId': screen,
      'agentId': agent,
      'chatSessionId': thread,
      'controlEpoch': 31,
      'foregroundEpoch': 15,
      'from': [.4, .5, .6, .5],
      'to': [.2, .5, .8, .5],
    });
    controlled = false;
    expect(
      (await execute({'action': 'press_key', 'key': 'enter'})).ok,
      isFalse,
    );
    expect(
      (await execute({'action': 'pinch', 'from': start, 'to': finish})).ok,
      isFalse,
    );
    expect(calls, hasLength(3));

    String title(String arguments) => OxToolPresentation.forTrace(
      OxToolCallTrace(
        id: 'display-action',
        toolName: 'phone_display',
        argsSummary: arguments,
        outputSummary: '',
        durationMs: 0,
        success: false,
      ),
    ).title;
    expect(title('{"action":"long_press"}'), '长按副屏');
    expect(title('{"action":"pinch"}'), '双指缩放副屏');
    expect(title('{"action":"press_key","key":"backspace"}'), '副屏退格');
    expect(title('{"action":"lo'), '操作手机副屏');
  });

  test('升级旧副屏工具的动作声明时保留授权和停用状态', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    providers.toolRegistry.upsert(
      OxPhoneDisplayTools.spec.copyWith(
        policy: OxToolPolicy.ask,
        enabled: false,
        inputSchema: const {'type': 'object'},
      ),
    );
    providers.ensureBuiltinTools();
    final restored = providers.toolRegistry.byName('phone_display')!;
    expect(restored.inputSchema, OxPhoneDisplayTools.spec.inputSchema);
    expect(restored.policy, OxToolPolicy.ask);
    expect(restored.enabled, isFalse);
  });

  test('副屏文字只由获准对话在当前控制代次发送', () async {
    const text = 'Paper shelf 42?';
    final registry = OxToolRegistry()..upsert(OxPhoneDisplayTools.spec);
    final executor = OxToolExecutor(registry: registry);
    OxPhoneDisplayTools.bind(executor);
    final writes = <Map<Object?, Object?>>[];
    var textAvailable = true;
    var revokedInNative = false;
    PlatformException? dispatchFailure;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return {
            'supported': true,
            'connection': 'ready',
            'textInputAvailable': textAvailable,
            'session': {
              'id': screen,
              'displayId': 9,
              'width': 576,
              'height': 1024,
              'label': '副屏样本',
              'owner': 'agent',
              'controlEpoch': 31,
              'agentId': agent,
              'chatSessionId': thread,
            },
          };
        case 'typeText':
          if (revokedInNative) {
            throw PlatformException(
              code: 'owner_changed',
              message: '副屏控制权已变更。',
            );
          }
          final request = Map<Object?, Object?>.from(call.arguments as Map);
          if (dispatchFailure case final error?) throw error;
          writes.add(request);
          return null;
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<OxToolExecutionResult> type({
      String owner = agent,
      String input = text,
    }) => executor.execute(
      callId: 'write-1',
      toolName: 'phone_display',
      arguments: {'action': 'type', 'text': input},
      context: (agentId: owner, sessionId: thread),
    );

    expect((await type(owner: 'other-agent')).ok, isFalse);
    final maxUnicode = '😀' * OxPhoneDisplayService.maxTextLength;
    final tooLong = await type(input: '${maxUnicode}a');
    expect(tooLong.error, contains('512 个 Unicode 码点'));
    final multiline = await type(input: 'line\nfeed');
    expect(multiline.error, contains('请输入单行文字'));
    final malformed = await type(input: String.fromCharCode(0xD800));
    expect(malformed.error, contains('无效的 Unicode 字符'));
    textAvailable = false;
    expect((await type()).error, contains('暂不支持键盘输入'));
    expect(writes, isEmpty);
    textAvailable = true;
    final done = await type();
    expect(done.ok, isTrue);
    expect(done.output, isNot(contains(text)));
    expect(done.output, contains('发送文字按键（${text.length} 个字符）'));
    expect(writes.single, {
      'sessionId': screen,
      'agentId': agent,
      'chatSessionId': thread,
      'controlEpoch': 31,
      'text': text,
    });
    dispatchFailure = PlatformException(
      code: 'text_unmappable',
      message: '副屏键盘无法映射第 1 个 Unicode 码点 U+1F600。整段文字未派发。',
    );
    final unmapped = await type(input: maxUnicode);
    expect(unmapped.ok, isFalse);
    expect(unmapped.error, dispatchFailure.message);
    dispatchFailure = PlatformException(
      code: 'text_input_failed',
      message: '系统已确认 3/15 个字符的按键派发请求。第 4 个字符的按键派发状态未确认。',
    );
    final partial = await type();
    expect(partial.ok, isFalse);
    expect(partial.error, dispatchFailure.message);
    dispatchFailure = null;
    revokedInNative = true;
    final revoked = await type();
    expect(revoked.ok, isFalse);
    expect(revoked.error, '副屏控制权已变更。');
    expect(writes, hasLength(1));
  });

  test('等候副屏状态时停止，原轮次结束后也没有发送触摸', () async {
    final executor = OxToolExecutor(
      registry: OxToolRegistry()..upsert(OxPhoneDisplayTools.spec),
    );
    OxPhoneDisplayTools.bind(executor);
    final requested = Completer<void>();
    final status = Completer<Map<String, Object?>>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'status');
      requested.complete();
      return status.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final cancellation = OxToolCancellation();
    final tool = executor.execute(
      callId: 'pending-status',
      toolName: 'phone_display',
      arguments: const {'action': 'tap', 'x': .5, 'y': .5},
      context: (agentId: agent, sessionId: thread),
      cancellation: cancellation,
    );
    await requested.future;
    cancellation.cancel();
    status.complete({
      'supported': true,
      'connection': 'ready',
      'session': {
        'id': screen,
        'displayId': 9,
        'width': 720,
        'height': 1280,
        'label': '副屏样本',
        'owner': 'agent',
        'agentId': agent,
        'chatSessionId': thread,
        'controlEpoch': 31,
      },
    });
    expect((await tool).deniedReason, '本轮工具调用已结束');
  });

  test('停止回复取消当前副屏长按，后续轮次沿用同一授权', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final started = Completer<Map<Object?, Object?>>();
    final cancelled = Completer<Map<Object?, Object?>>();
    final finished = Completer<void>();
    addTearDown(() {
      if (!finished.isCompleted) finished.complete();
    });
    Map<Object?, Object?>? laterTap;
    late String authorizedThread;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return {
            'supported': true,
            'connection': 'ready',
            'session': {
              'id': screen,
              'displayId': 9,
              'width': 720,
              'height': 1280,
              'label': '副屏样本',
              'owner': 'agent',
              'agentId': agent,
              'chatSessionId': authorizedThread,
              'controlEpoch': 31,
              'foregroundEpoch': 15,
            },
          };
        case 'longPress':
          started.complete(Map.of(call.arguments as Map));
          await finished.future;
          return null;
        case 'cancelOperation':
          cancelled.complete(Map.of(call.arguments as Map));
          return null;
        case 'tap':
          laterTap = Map.of(call.arguments as Map);
          return null;
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        await request.drain<void>();
        final action = switch (++requests) {
          1 => 'long_press',
          2 => 'tap',
          _ => null,
        };
        final delta = action == null
            ? {'content': '点按已完成。'}
            : {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'screen-$action',
                    'type': 'function',
                    'function': {
                      'name': 'phone_display',
                      'arguments': jsonEncode({
                        'action': action,
                        'x': .5,
                        'y': .5,
                      }),
                    },
                  },
                ],
              };
        request.response.headers.contentType = ContentType(
          'text', 'event-stream', charset: 'utf-8',
        );
        final frame = jsonEncode({
          'choices': [
            {'delta': delta},
          ],
        });
        request.response.write('data: $frame\n\ndata: [DONE]\n\n');
        await request.response.close();
      });
      final app = OxAppProviders()..ensureBuiltinTools();
      addTearDown(app.dispose);
      app.upsertProvider(OxProviderConfig(
        id: 'screen-provider',
        name: '回环 Provider',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        selectedModel: 'screen-model',
        models: const ['screen-model'],
      ));
      app.upsertAgent(const OxAgentSummary(
        id: agent,
        name: '副屏读者',
        providerId: 'screen-provider',
      ));
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      chat.createSession('副屏操作', agentId: agent);
      authorizedThread = chat.activeSessionId;
      final first = chat.sendMessageWithActiveConfig('长按副屏');
      final hold = await started.future.timeout(const Duration(seconds: 5));
      final interrupted = chat.messages.last;
      chat.stopStream();
      expect(await cancelled.future.timeout(const Duration(seconds: 5)), {
        'sessionId': screen,
        'agentId': agent,
        'chatSessionId': authorizedThread,
        'controlEpoch': 31,
        'operationId': hold['operationId'],
      });
      expect(interrupted.deliveryState, 'interrupted');
      expect(
        interrupted.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.cancelled,
      );
      await chat.sendMessageWithActiveConfig('点按副屏');
      finished.complete();
      await first;
      expect(laterTap?['operationId'], isA<int>());
      expect(laterTap?['operationId'], isNot(hold['operationId']));
      expect(laterTap?['controlEpoch'], 31);
      expect(laterTap?['chatSessionId'], authorizedThread);
      expect(chat.messages.last.text, '点按已完成。');
      expect(interrupted.toolChain.single.outputSummary, '已取消');
      expect(requests, 3);
    }, _Loopback());
  });

  for (final takeBack in [false, true]) {
    final name = takeBack ? '接管后已拍摄的画面在请求写出前撤回' : '副屏画面随紧接的请求发送，返回后叙述继续且只保留摘要';
    test(name, () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var controlled = true;
      var foregroundEpoch = 9;
      var backCount = 0;
      late String authorizedThread;
      final captures = <Map<Object?, Object?>>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'status':
            return {
              'supported': true,
              'connection': 'ready',
              'session': {
                'id': screen,
                'displayId': 9,
                'width': 576,
                'height': 1024,
                'label': '副屏样本',
                'owner': controlled ? 'agent' : 'user',
                'controlEpoch': controlled ? 4 : 5,
                'foregroundEpoch': foregroundEpoch,
                if (controlled) 'agentId': agent,
                if (controlled) 'chatSessionId': authorizedThread,
              },
            };
          case 'capture':
            captures.add(Map<Object?, Object?>.from(call.arguments as Map));
            if (takeBack) controlled = false;
            return pixels;
          case 'pressBack':
            foregroundEpoch++;
            backCount++;
            return null;
          default:
            fail('未预期的副屏调用 ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final received = <Map<String, dynamic>>[];
        server.listen((request) async {
          received.add(
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>,
          );
          final action = switch (received.length) {
            1 => 'view',
            2 => 'back',
            _ => null,
          };
          final output = (received.last['messages'] as List)
              .whereType<Map>()
              .where((row) => row['tool_call_id'] == 'screen-view')
              .lastOrNull?['content'];
          final delta = action == null
              ? {'content': '已返回上一个应用。'}
              : {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'screen-$action',
                      'type': 'function',
                      'function': {
                        'name': 'phone_display',
                        'arguments': jsonEncode({
                          'action': action,
                          if (action == 'back')
                            'view_id': (output as String)
                                .split('view_id: ')
                                .last,
                        }),
                      },
                    },
                  ],
                };
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          final frame = jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          });
          request.response.write('data: $frame\n\ndata: [DONE]\n\n');
          await request.response.close();
        });
        final app = OxAppProviders()..ensureBuiltinTools();
        addTearDown(app.dispose);
        app.upsertProvider(
          OxProviderConfig(
            id: 'screen-provider',
            name: '回环 Provider',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            selectedModel: 'screen-model',
            models: const ['screen-model'],
            supportsVision: true,
          ),
        );
        app.upsertAgent(
          const OxAgentSummary(
            id: agent,
            name: '副屏读者',
            providerId: 'screen-provider',
          ),
        );
        final chat = OxChatRuntimeController(
          appProviders: app,
          seedInitialDemo: false,
        );
        addTearDown(chat.dispose);
        chat.createSession('副屏查看', agentId: agent);
        authorizedThread = chat.activeSessionId;
        await chat.sendMessageWithActiveConfig('看看副屏');
        expect(captures.single, {
          'sessionId': screen,
          'agentId': agent,
          'chatSessionId': authorizedThread,
          'controlEpoch': 4,
          'foregroundEpoch': 9,
          'operationId': isA<int>(),
        });
        final reply = chat.messages.last;
        final encoded = base64Encode(pixels);
        expect(jsonEncode(reply.toJson()), isNot(contains(encoded)));
        if (takeBack) {
          expect(received, hasLength(1));
          expect(backCount, 0);
          expect(reply.deliveryState, 'failed');
          expect(chat.lastErrorMessage, contains('画面未发送'));
        } else {
          expect(received, hasLength(3));
          expect(backCount, 1);
          expect(reply.text, '已返回上一个应用。');
          final messages = received[1]['messages'] as List;
          final result = messages[messages.length - 2] as Map;
          expect(result['role'], 'tool');
          expect(result['tool_call_id'], 'screen-view');
          expect(result['content'], contains('view_id: '));
          expect(
            reply.toolChain.first.outputSummary,
            isNot(contains('view_id')),
          );
          expect(
            jsonEncode(messages.last),
            contains('data:image/jpeg;base64,$encoded'),
          );
          final finalMessages = received.last['messages'] as List;
          expect(jsonEncode(finalMessages), isNot(contains('data:image/jpeg')));
          expect(finalMessages.last['tool_call_id'], 'screen-back');
        }
      }, _Loopback());
    });
  }

  for (final observation in _Observation.values) {
    final name = switch (observation) {
      _Observation.frame => '动作回执随下一次模型请求带回画面，保存摘要',
      _Observation.noFrame => '新画面超时后保留动作回执，无额外派发',
      _Observation.revoked => '回读后接管会在模型请求前撤回画面',
      _Observation.textOnly => '纯文字模型的回读请求在派发前结束',
    };
    test(name, () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var controlled = true;
      late String authorizedThread;
      final dispatched = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') {
          return {
            'supported': true,
            'connection': 'ready',
            'session': {
              'id': screen,
              'displayId': 9,
              'width': 576,
              'height': 1024,
              'label': '副屏样本',
              'owner': controlled ? 'agent' : 'user',
              'controlEpoch': controlled ? 4 : 5,
              'foregroundEpoch': 9,
              if (controlled) 'agentId': agent,
              if (controlled) 'chatSessionId': authorizedThread,
            },
          };
        }
        expect(call.method, 'tap');
        dispatched.add(call);
        if (observation == _Observation.revoked) controlled = false;
        return observation == _Observation.noFrame ? null : pixels;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final requests = <Map<String, dynamic>>[];
        server.listen((request) async {
          requests.add(
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>,
          );
          final delta = requests.length == 1
              ? {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'tap-with-observation',
                      'type': 'function',
                      'function': {
                        'name': 'phone_display',
                        'arguments': jsonEncode({
                          'action': 'tap',
                          'x': .35,
                          'y': .6,
                          'observe_after': true,
                        }),
                      },
                    },
                  ],
                }
              : {'content': '已读取副屏回执。'};
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          final frame = jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          });
          request.response.write('data: $frame\n\ndata: [DONE]\n\n');
          await request.response.close();
        });
        final app = OxAppProviders()..ensureBuiltinTools();
        addTearDown(app.dispose);
        app.upsertProvider(
          OxProviderConfig(
            id: 'screen-provider',
            name: '回环 Provider',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            selectedModel: 'screen-model',
            models: const ['screen-model'],
            supportsVision: observation != _Observation.textOnly,
          ),
        );
        app.upsertAgent(
          const OxAgentSummary(
            id: agent,
            name: '副屏读者',
            providerId: 'screen-provider',
          ),
        );
        final chat = OxChatRuntimeController(
          appProviders: app,
          seedInitialDemo: false,
        );
        addTearDown(chat.dispose);
        chat.createSession('副屏点按', agentId: agent);
        authorizedThread = chat.activeSessionId;
        await chat.sendMessageWithActiveConfig('点按并查看结果');

        if (observation == _Observation.textOnly) {
          expect(dispatched, isEmpty);
        } else {
          expect(dispatched.single.arguments, {
            'sessionId': screen,
            'agentId': agent,
            'chatSessionId': authorizedThread,
            'controlEpoch': 4,
            'foregroundEpoch': 9,
            'operationId': isA<int>(),
            'observeAfter': true,
            'x': .35,
            'y': .6,
          });
        }
        final reply = chat.messages.last;
        final encoded = base64Encode(pixels);
        expect(jsonEncode(reply.toJson()), isNot(contains(encoded)));
        if (observation == _Observation.revoked) {
          expect(requests, hasLength(1));
          expect(chat.lastErrorMessage, contains('画面未发送'));
          return;
        }
        expect(requests, hasLength(2));
        final messages = requests.last['messages'] as List;
        final output = messages.whereType<Map>().singleWhere(
          (row) => row['tool_call_id'] == 'tap-with-observation',
        )['content'];
        switch (observation) {
          case _Observation.frame:
            expect(output, contains('已向副屏「副屏样本」派发点按，已取得新画面。\nview_id: '));
            expect(
              jsonEncode(messages.last),
              contains('data:image/jpeg;base64,$encoded'),
            );
            expect(reply.toolChain.single.outputSummary, endsWith('已取得新画面。'));
          case _Observation.noFrame:
            expect(output, contains('已向副屏「副屏样本」派发点按，暂未取得新画面。'));
            expect(output, contains('调用 view'));
            expect(jsonEncode(messages), isNot(contains('data:image/jpeg')));
          case _Observation.textOnly:
            expect(output, contains('省略 observe_after'));
            expect(jsonEncode(messages), isNot(contains('data:image/jpeg')));
          case _Observation.revoked:
            break;
        }
      }, _Loopback());
    });
  }
}
