import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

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

const _agent = 'display-reader';
const _tap = {'action': 'tap', 'x': .42, 'y': .6};
const _next = {'action': 'tap', 'x': .42, 'y': .8};
final _before = Uint8List.fromList([255, 216, 7, 16, 96, 255, 217]);
final _after = Uint8List.fromList([255, 216, 11, 24, 120, 255, 217]);

Future<Uint8List> _scene({
  bool headerChanged = false,
  bool targetChanged = false,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xfff0e7d7), ui.BlendMode.src);
  if (headerChanged) {
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 48, 12),
      ui.Paint()..color = const ui.Color(0xff6544c5),
    );
  }
  if (targetChanged) {
    canvas.drawRect(
      const ui.Rect.fromLTWH(24, 30, 1, 1),
      ui.Paint()..color = const ui.Color(0xffb43c2f),
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(48, 48);
  try {
    final encoded = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return Uint8List.sublistView(encoded);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

class _Loopback extends HttpOverrides {}

class _Display {
  _Display() {
    OxPhoneDisplayTools.bind(executor);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'status':
          return {
            'supported': true,
            'connection': 'ready',
            'session': {
              'id': 'display-fixture',
              'displayId': 3,
              'width': 720,
              'height': 1280,
              'label': '副屏样本',
              'owner': controlled ? 'agent' : 'user',
              'controlEpoch': controlled ? 2 : 3,
              'foregroundEpoch': 8,
              if (controlled) 'agentId': _agent,
              if (controlled) 'chatSessionId': thread,
            },
          };
        case 'capture':
          return image;
        case 'tap':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          inputs.add(args);
          return onTap?.call(args);
        case 'cancelOperation':
          cancellations.add((call.arguments as Map)['operationId'] as int);
          return null;
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  static const _channel = MethodChannel(OxPhoneDisplayService.channelName);
  final executor = OxToolExecutor(
    registry: OxToolRegistry()..upsert(OxPhoneDisplayTools.spec),
  );
  String thread = 'display-thread';
  bool controlled = true;
  Uint8List image = _before;
  final inputs = <Map<Object?, Object?>>[];
  final cancellations = <int>[];
  FutureOr<Uint8List?> Function(Map<Object?, Object?> args)? onTap;

  Future<OxToolExecutionResult> call(
    Map<String, dynamic> args, {
    OxToolCancellation? cancellation,
  }) => executor.execute(
    callId: 'display-step',
    toolName: 'phone_display',
    arguments: args,
    context: (agentId: _agent, sessionId: thread),
    cancellation: cancellation,
  );

  Future<String> view() async =>
      (await call({'action': 'view'})).output.split('view_id: ').last;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('触控组完整核对参数和画面标识后才派发', () async {
    final display = _Display();
    final view = await display.view();
    final invalid = await display.call({
      'action': 'sequence',
      'view_id': view,
      'steps': [
        _tap,
        {'action': 'tap', 'x': 1.2, 'y': .4},
      ],
    });
    expect(invalid.error, contains('第 2 步参数有误'));
    final noView = await display.call({
      'action': 'sequence',
      'steps': [_tap, _next],
    });
    expect(noView.error, contains('需要最近一张副屏画面的 view_id'));
    expect(display.inputs, isEmpty);
  });

  test('顺序完成后只有末步回读，相同画面复用', () async {
    final display = _Display();
    final view = await display.view();
    display.onTap = (args) {
      if (args['observeAfter'] == true) {
        display.image = _after;
        return display.image;
      }
      return null;
    };
    final result = await display.call({
      'action': 'sequence',
      'view_id': view,
      'observe_after': true,
      'steps': [_tap, _next, _tap],
    });
    expect(result.ok, isTrue);
    expect(result.output, contains('已派发 3/3 步'));
    expect(result.image?.bytes, _after);
    expect(display.inputs.map((args) => args['y']), [.6, .8, .6]);
    expect(display.inputs.map((args) => args['observeAfter']), [
      null,
      null,
      true,
    ]);
    expect(display.inputs.map((args) => args['viewFrame']), [
      _before,
      _before,
      _before,
    ]);

    final newId = result.output.split('view_id: ').last;
    final unchanged = await display.call({'action': 'view', 'view_id': newId});
    expect(unchanged.output, contains('画面未变化'));
    expect(unchanged.image, isNull);
  });

  test('接管后停止在下一步，显示已派发的步骤', () async {
    final display = _Display();
    final view = await display.view();
    display.onTap = (_) {
      display.controlled = false;
      return null;
    };
    final result = await display.call({
      'action': 'sequence',
      'view_id': view,
      'observe_after': true,
      'steps': [_tap, _next, _tap],
    });
    expect(result.ok, isFalse);
    expect(result.error, contains('已派发 1/3 步（点按）。停在第 2 步'));
    expect(result.error, contains('副屏控制权已变更'));
    expect(display.inputs, hasLength(1));
    expect(result.image, isNull);
  });

  test('观察区域外变化复用画面，区域内单像素变化返回完整新图', () async {
    final display = _Display();
    display.image = await _scene();
    final reference = await display.view();
    final watch = {
      'action': 'view',
      'view_id': reference,
      'watch_region': {'left': .25, 'top': .5, 'right': .75, 'bottom': .9},
    };
    display.image = await _scene(headerChanged: true);
    final unchanged = await display.call(watch);
    expect(unchanged.ok, isTrue);
    expect(unchanged.output, contains('观察区域未变化'));
    expect(unchanged.image, isNull);

    display.image = await _scene(headerChanged: true, targetChanged: true);
    final changed = await display.call(watch);
    expect(changed.ok, isTrue);
    expect(changed.output.split('view_id: ').last, isNot(reference));
    expect(changed.image?.bytes, display.image);

    final stale = await display.call(watch);
    expect(stale.image?.bytes, display.image);
    final invalid = await display.call({
      ...watch,
      'watch_region': {'left': .25, 'top': .9, 'right': .75, 'bottom': .5},
    });
    expect(invalid.error, contains('正宽高'));
    expect(invalid.image, isNull);
  });

  test('停止本轮只取消进行中的原生步骤', () async {
    final display = _Display();
    final view = await display.view();
    final started = Completer<int>();
    final released = Completer<Uint8List?>();
    display.onTap = (args) {
      started.complete(args['operationId'] as int);
      return released.future;
    };
    final cancel = OxToolCancellation();
    final pending = display.call({
      'action': 'sequence',
      'view_id': view,
      'steps': [_tap, _next],
    }, cancellation: cancel);
    final active = await started.future;
    cancel.cancel();
    released.complete();
    expect((await pending).deniedReason, '本轮工具调用已结束');
    expect(display.cancellations, [active]);
    expect(display.inputs, hasLength(1));
  });

  test('回环聊天保留中断步骤，并把变化后的画面送回模型', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final display = _Display();
    display.onTap = (_) {
      if (display.inputs.length == 1) {
        display.image = _after;
        return null;
      }
      throw PlatformException(code: 'content_changed', message: '触点附近的画面已变化。');
    };
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <List<dynamic>>[];
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final messages = body['messages'] as List;
        requests.add(messages);
        Map<String, Object> action(String id, Map<String, Object> args) => {
          'tool_calls': [
            {
              'index': 0,
              'id': id,
              'type': 'function',
              'function': {
                'name': 'phone_display',
                'arguments': jsonEncode(args),
              },
            },
          ],
        };
        final delta = switch (requests.length) {
          1 => action('before', {'action': 'view'}),
          2 => action('sequence', {
            'action': 'sequence',
            'observe_after': true,
            'view_id':
                (messages.whereType<Map>().lastWhere(
                          (row) => row['role'] == 'tool',
                        )['content']
                        as String)
                    .split('view_id: ')
                    .last,
            'steps': [_tap, _next, _tap],
          }),
          _ => {'content': '已查看变化后的画面。'},
        };
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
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
          id: _agent,
          name: '副屏读者',
          providerId: 'screen-provider',
        ),
      );
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      chat.createSession('副屏连续操作', agentId: _agent);
      display.thread = chat.activeSessionId;
      await chat.sendMessageWithActiveConfig('查看两个位置');

      expect(requests, hasLength(3));
      expect(display.inputs, hasLength(2));
      final rows = requests.last;
      final failed = rows.whereType<Map>().singleWhere(
        (row) => row['tool_call_id'] == 'sequence',
      );
      expect(failed['content'], contains('已派发 1/3 步（点按）。停在第 2 步'));
      expect(failed['content'], contains('已取得当前画面。\nview_id: '));
      expect(
        jsonEncode(rows.last),
        contains('data:image/jpeg;base64,${base64Encode(_after)}'),
      );
      final message = chat.messages.last;
      final trace = message.toolChain.last;
      expect(trace.success, isFalse);
      expect(trace.outputSummary, isNot(contains('view_id')));
      expect(OxToolPresentation.forTrace(trace).title, '副屏连续操作');
      expect(
        jsonEncode(message.toJson()),
        isNot(contains(base64Encode(_after))),
      );
    }, _Loopback());
  });
}
