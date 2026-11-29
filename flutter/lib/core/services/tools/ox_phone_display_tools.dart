import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../phone_display/ox_phone_display_capture_store.dart';
import '../phone_display/ox_phone_display_service.dart';
import 'ox_local_tool_output.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

typedef _PhoneDisplayView = ({String id, String scope, Uint8List image});
typedef _DispatchPhoneStep = Future<Uint8List?> Function(int? id, bool observe);
typedef _PhoneDisplayStep = ({
  String label,
  bool positioned,
  bool keyboard,
  _DispatchPhoneStep dispatch,
});

abstract final class OxPhoneDisplayTools {
  static int _nextOperation = 0;
  static final _latestView = Expando<_PhoneDisplayView>();

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static const _coordinate = {'type': 'number', 'minimum': 0, 'maximum': 1};
  static const _contacts = {
    'type': 'array',
    'minItems': 2,
    'maxItems': 2,
    'items': {
      'type': 'object',
      'properties': {'x': _coordinate, 'y': _coordinate},
      'required': ['x', 'y'],
    },
  };
  static const _maxSteps = 4;
  static const _maxWaitMillis = 5000;
  static const _inputActions = [
    'tap',
    'long_press',
    'swipe',
    'pinch',
    'back',
    'type',
    'press_key',
  ];
  static const _inputProperties = {
    'x': _coordinate,
    'y': _coordinate,
    'to_x': _coordinate,
    'to_y': _coordinate,
    'from': _contacts,
    'to': _contacts,
    'text': {
      'type': 'string',
      'description':
          'type 所需的单行文字。请先用 tap 点选副屏输入框。支持 Android 虚拟键盘可映射的字符，如英文字母、数字和键盘符号。',
      'minLength': 1,
      'maxLength': OxPhoneDisplayService.maxTextLength,
    },
    'key': {
      'type': 'string',
      'description': 'press_key 所需的按键。enter 由目标应用处理，可用于换行或确认。',
      'enum': ['left', 'right', 'up', 'down', 'backspace', 'enter'],
    },
  };

  static const spec = OxToolSpec(
    name: 'phone_display',
    description: '操作已授权给当前对话的手机副屏。view 获取画面，带上最近的 view_id 时可复用相同画面。可指定 watch_region 只关注画面的一部分，并设置 wait_for_change_ms，在一次请求中等待该区域变化。tap 点按，long_press 长按，swipe 滑动，pinch 双指缩放，back 返回。根据画面操作时带上最近一张画面的 view_id。sequence 按顺序派发 2 到 4 项输入，触控步骤共用本组的 view_id。触点附近变化或副屏前台、控制权变化时，本组停在受影响的步骤。把返回的已派发步骤用于判断后续动作。单项输入和 sequence 可设置 observe_after 回读画面。apps 列出获准切换的副屏应用，switch_app 切换已打开的任务。pinch 的 from 和 to 各有两个按相同次序排列的触点。type 仅派发可映射的普通键盘字符，出现不可映射的字符时整段未派发。用画面核对文字是否进入输入框。press_key 发送方向键、退格或回车。坐标以画面左上角为原点，范围为 0 到 1。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    permissions: ['手机副屏'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['view', 'apps', 'switch_app', 'sequence', ..._inputActions],
        },
        ..._inputProperties,
        'steps': {
          'type': 'array',
          'description': 'sequence 的输入步骤。数字坐标都来自本组 view_id 对应的画面。',
          'minItems': 2,
          'maxItems': _maxSteps,
          'items': {
            'type': 'object',
            'properties': {
              'action': {'type': 'string', 'enum': _inputActions},
              ..._inputProperties,
            },
            'required': ['action'],
            'additionalProperties': false,
          },
        },
        'view_id': {
          'type': 'string',
          'description': '根据副屏画面输入时，原样传入最近一张画面附带的标识。',
        },
        'watch_region': {
          'type': 'object',
          'description': '搭配 view 和 view_id，指定需要关注的副屏矩形。该区域像素变化时返回当前完整画面。',
          'properties': {
            'left': _coordinate,
            'top': _coordinate,
            'right': _coordinate,
            'bottom': _coordinate,
          },
          'required': ['left', 'top', 'right', 'bottom'],
          'additionalProperties': false,
        },
        'wait_for_change_ms': {
          'type': 'integer',
          'minimum': 1,
          'maximum': _maxWaitMillis,
          'description':
              '搭配 view 和最近的 view_id，等待画面或 watch_region 内发生变化。到时仍相同则只返回文字。',
        },
        'observe_after': {
          'type': 'boolean',
          'description': '动作派发后等待副屏的新画面。需要当前模型支持视觉。',
        },
        'app_id': {
          'type': 'string',
          'description': 'switch_app 使用 apps 返回的应用 ID。',
        },
      },
      'required': ['action'],
    },
  );

  static void bind(
    OxToolExecutor executor, {
    OxPhoneDisplayService display = const OxPhoneDisplayService(),
    OxPhoneDisplayCaptureStore? captureStore,
  }) {
    executor.registerCancellableLocalHandler(spec.name, (
      args,
      context,
      cancellation,
      checkCurrent,
      _,
    ) async {
      if (context == null ||
          context.agentId.trim().isEmpty ||
          context.sessionId.trim().isEmpty) {
        throw const OxToolExecutionError('请在 Agent 对话中使用手机副屏。');
      }
      final status = await display.status();
      checkCurrent();
      final session = status.session;
      if (session == null || session.owner == OxPhoneDisplayOwner.user) {
        _latestView[executor] = null;
        throw const OxToolExecutionError('请在「手机副屏」中打开应用，授权当前对话。');
      }
      if (!session.isGrantedTo(context)) {
        throw const OxToolExecutionError('请在此对话打开「手机副屏」，接管后授权当前对话。');
      }
      if (session.changing) {
        throw const OxToolExecutionError('正在切换副屏应用。请稍后查看。');
      }
      final epoch = session.controlEpoch;
      final scope = _viewScope(session, context);
      if (_latestView[executor]?.scope != scope) _latestView[executor] = null;

      final action = args['action'];
      final observeAfter = args['observe_after'] == true;
      if (!session.hasForegroundApp &&
          action != 'apps' &&
          action != 'switch_app') {
        throw const OxToolExecutionError('副屏暂未打开应用。');
      }
      final reference = args['view_id'];
      final region = _watchRegion(action, reference, args['watch_region']);
      final waitMillis = _waitMillis(
        action,
        reference,
        args['wait_for_change_ms'],
      );
      final latest = _latestView[executor];
      if (action != 'view' && reference != null && reference != latest?.id) {
        throw const OxToolExecutionError('副屏画面已变更。请先调用 view 重新定位。');
      }
      final viewFrame = reference == null ? null : latest?.image;
      Future<T> invoke<T>(Future<T> Function(int? id) send) async {
        checkCurrent();
        final id = cancellation == null ? null : ++_nextOperation;
        if (id != null) {
          cancellation?.onCancel = () => unawaited(
            display.cancelOperation(
              session.id,
              conversation: context,
              controlEpoch: epoch,
              operationId: id,
            ),
          );
        }
        try {
          final result = await send(id);
          checkCurrent();
          return result;
        } finally {
          cancellation?.onCancel = null;
        }
      }

      Future<Uint8List?> capture() => invoke(
        (id) => display.capture(
          session.id,
          conversation: context,
          controlEpoch: epoch,
          foregroundEpoch: session.foregroundEpoch,
          operationId: id,
        ),
      );

      Future<OxLocalToolOutput> frameOutput(
        Uint8List image,
        String summary,
        OxPhoneDisplayCaptureKind kind,
      ) async {
        if (captureStore != null) {
          try {
            await captureStore.save(
              image,
              source: OxPhoneDisplayCaptureSource(
                appId:
                    session.component?.split('/').first ??
                    'label:${session.label}',
                appLabel: session.label,
                kind: kind,
              ),
            );
          } on Exception {
            summary = '$summary 工作区截图保存未完成。';
          }
        }
        checkCurrent();
        return _frameOutput(
          executor,
          display,
          session,
          context,
          scope,
          image,
          summary,
        );
      }

      _PhoneDisplayStep prepare(Map<String, dynamic> input) =>
          _prepareStep(display, session, context, input, viewFrame);

      try {
        switch (action) {
          case 'apps':
            if (!session.agentCanSwitchApps) {
              throw const OxToolExecutionError('请在授权副屏时允许 Agent 切换应用。');
            }
            return (
              text: jsonEncode([
                for (final app in session.openedApps)
                  if (app.id != null)
                    {
                      'id': app.id,
                      'label': app.label,
                      'current': app.component == session.component,
                    },
              ]),
              memorySources: null,
              image: null,
            );
          case 'switch_app':
            if (!session.agentCanSwitchApps) {
              throw const OxToolExecutionError('请在授权副屏时允许 Agent 切换应用。');
            }
            final id = args['app_id'];
            final app = id is String && id.isNotEmpty
                ? session.openedApps.where((app) => app.id == id).firstOrNull
                : null;
            if (app == null) {
              throw const OxToolExecutionError('请从 apps 的结果中选择副屏应用。');
            }
            final selected = (await invoke(
              (id) => display.switchOpenedApp(
                session.id,
                controlEpoch: epoch,
                conversation: context,
                appId: app.id!,
                operationId: id,
              ),
            )).session;
            if (selected == null ||
                selected.id != session.id ||
                selected.component != app.component ||
                !selected.isGrantedTo(context) ||
                selected.controlEpoch <= epoch) {
              throw const OxToolExecutionError('副屏控制权已变更。请确认当前状态。');
            }
            return (
              text: '副屏已切换至「${selected.label}」。',
              memorySources: null,
              image: null,
            );
          case 'view':
            final summary =
                '副屏 ${session.label} · ${session.width}×${session.height}';
            Uint8List? image;
            if (latest != null && reference == latest.id) {
              image = await invoke(
                (id) => display.watchFrame(
                  session.id,
                  conversation: context,
                  controlEpoch: epoch,
                  foregroundEpoch: session.foregroundEpoch,
                  operationId: id,
                  reference: latest.image,
                  region: region,
                  waitMillis: waitMillis,
                ),
              );
              final unchanged =
                  image == null || listEquals(image, latest.image);
              if (unchanged && _latestView[executor]?.id == latest.id) {
                final note = region == null
                    ? '画面未变化。可继续使用请求中的 view_id。'
                    : '观察区域未变化。可在该区域复用请求中的 view_id。查看其他位置时请重新取图。';
                return (
                  text: '$summary，$note',
                  memorySources: null,
                  image: null,
                );
              }
            }
            image ??= await capture();
            if (image == null || image.isEmpty) {
              throw const OxToolExecutionError('副屏画面还未就绪。');
            }
            return await frameOutput(
              image,
              summary,
              OxPhoneDisplayCaptureKind.view,
            );
          case 'sequence':
            final rawSteps = args['steps'];
            if (rawSteps is! List ||
                rawSteps.length < 2 ||
                rawSteps.length > _maxSteps) {
              throw const OxToolExecutionError('请提供 2 到 4 个连续操作步骤。');
            }
            final steps = <_PhoneDisplayStep>[];
            for (final (index, input) in rawSteps.indexed) {
              try {
                if (input is! Map<String, dynamic>) {
                  throw const OxToolExecutionError('请输入一个动作和对应参数。');
                }
                steps.add(prepare(input));
              } on OxToolExecutionError catch (error) {
                throw OxToolExecutionError(
                  '第 ${index + 1} 步参数有误。${error.message}',
                );
              }
            }
            if (viewFrame == null && steps.any((step) => step.positioned)) {
              throw const OxToolExecutionError('连续触控需要最近一张副屏画面的 view_id。');
            }
            if (!status.textInputAvailable &&
                steps.any((step) => step.keyboard)) {
              throw const OxToolExecutionError('当前副屏暂不支持键盘输入。');
            }
            String progress(int count) {
              final labels = steps
                  .take(count)
                  .map((step) => step.label)
                  .join(' → ');
              return '副屏「${session.label}」已派发 $count/${steps.length} 步'
                  '${labels.isEmpty ? '' : '（$labels）'}';
            }

            Uint8List? image;
            for (final (index, step) in steps.indexed) {
              final stopped =
                  '${progress(index)}。停在第 ${index + 1} 步（${step.label}）';
              try {
                final current = index == 0 ? status : await display.status();
                checkCurrent();
                final live = current.session;
                if (live == null || !live.isGrantedTo(context)) {
                  throw const OxToolExecutionError('副屏控制权已变更。');
                }
                if (!live.hasForegroundApp ||
                    live.changing ||
                    _viewScope(live, context) != scope) {
                  throw const OxToolExecutionError('副屏前台已变化。请调用 view 查看当前状态。');
                }
                if (reference != null &&
                    _latestView[executor]?.id != reference) {
                  throw const OxToolExecutionError('副屏画面已更新。请使用最近一张画面重新定位。');
                }
                if (step.keyboard && !current.textInputAvailable) {
                  throw const OxToolExecutionError('当前副屏暂不支持键盘输入。');
                }
                image = await invoke(
                  (id) => step.dispatch(
                    id,
                    observeAfter && index == steps.length - 1,
                  ),
                );
              } on PlatformException catch (error) {
                if (observeAfter && error.code == 'content_changed') {
                  Uint8List? updated;
                  try {
                    updated = await capture();
                  } on PlatformException {
                    // 画面或控制权可能在停止操作后继续变化。
                  }
                  if (updated != null && updated.isNotEmpty) {
                    final frame = await frameOutput(
                      updated,
                      '$stopped。触点附近的画面已变化，已取得当前画面。',
                      OxPhoneDisplayCaptureKind.relocation,
                    );
                    throw OxToolExecutionError(frame.text, image: frame.image);
                  }
                }
                throw OxToolExecutionError(
                  '$stopped。${error.message ?? '副屏未确认本步。'}',
                );
              } on OxToolExecutionError catch (error) {
                throw OxToolExecutionError('$stopped。${error.message}');
              }
            }
            final completed = progress(steps.length);
            if (image != null && image.isNotEmpty) {
              return await frameOutput(
                image,
                '$completed。已取得新画面。',
                OxPhoneDisplayCaptureKind.readback,
              );
            }
            return (
              text: observeAfter
                  ? '$completed。暂未取得新画面。可调用 view 查看当前状态。'
                  : '$completed。',
              memorySources: null,
              image: null,
            );
          default:
            final step = prepare(args);
            if (step.keyboard && !status.textInputAvailable) {
              throw const OxToolExecutionError('当前副屏暂不支持键盘输入。');
            }
            final image = await invoke((id) => step.dispatch(id, observeAfter));
            if (observeAfter) {
              final dispatched = '已向副屏「${session.label}」派发${step.label}';
              if (image != null && image.isNotEmpty) {
                return await frameOutput(
                  image,
                  '$dispatched，已取得新画面。',
                  OxPhoneDisplayCaptureKind.readback,
                );
              }
              return (
                text: '$dispatched，暂未取得新画面。可调用 view 查看当前状态。',
                memorySources: null,
                image: null,
              );
            }
            final text = step.keyboard
                ? '已向副屏「${session.label}」发送${step.label}。'
                : '已在副屏「${session.label}」${step.label}。';
            return (text: text, memorySources: null, image: null);
        }
      } on PlatformException catch (error) {
        throw OxToolExecutionError(error.message ?? '副屏未收到此次操作。');
      }
    });
  }

  static int _waitMillis(Object? action, Object? reference, Object? value) {
    if (value == null) return 0;
    if (action != 'view' || reference is! String || reference.isEmpty) {
      throw const OxToolExecutionError('请在 view 中同时提供 view_id 和等待时间。');
    }
    if (value is int && value >= 1 && value <= _maxWaitMillis) return value;
    throw const OxToolExecutionError('请使用 1 到 5000 毫秒的整数等待时间。');
  }

  static Rect? _watchRegion(Object? action, Object? reference, Object? value) {
    if (value == null) return null;
    if (action != 'view' || reference is! String || reference.isEmpty) {
      throw const OxToolExecutionError('请在 view 中同时提供 view_id 和 watch_region。');
    }
    if (value
        case {
          'left': num left,
          'top': num top,
          'right': num right,
          'bottom': num bottom,
        }
        when left >= 0 &&
            top >= 0 &&
            right <= 1 &&
            bottom <= 1 &&
            left < right &&
            top < bottom) {
      return Rect.fromLTRB(
        left.toDouble(),
        top.toDouble(),
        right.toDouble(),
        bottom.toDouble(),
      );
    }
    throw const OxToolExecutionError('请提供 0 到 1 之间、具有正宽高的观察区域。');
  }

  static _PhoneDisplayStep _prepareStep(
    OxPhoneDisplayService display,
    OxPhoneDisplaySession session,
    OxPhoneDisplayConversation conversation,
    Map<String, dynamic> args,
    Uint8List? viewFrame,
  ) {
    double coordinate(Object? value) {
      if (value is! num || !value.isFinite || value < 0 || value > 1) {
        throw const OxToolExecutionError('请给出 0 到 1 之间的画面坐标。');
      }
      return value.toDouble();
    }

    OxPhoneDisplayContacts contacts(Object? value) {
      if (value case [
        {'x': final x, 'y': final y},
        {'x': final secondX, 'y': final secondY},
      ]) {
        final first = Offset(coordinate(x), coordinate(y));
        final second = Offset(coordinate(secondX), coordinate(secondY));
        if (first != second) return (first: first, second: second);
      }
      throw const OxToolExecutionError('请给出两个分开的触点坐标。');
    }

    final id = session.id;
    final epoch = session.controlEpoch;
    final foreground = session.foregroundEpoch;
    _PhoneDisplayStep step(
      String label,
      _DispatchPhoneStep dispatch, {
      bool positioned = false,
      bool keyboard = false,
    }) => (
      label: label,
      positioned: positioned,
      keyboard: keyboard,
      dispatch: dispatch,
    );

    switch (args['action']) {
      case 'tap':
        final x = coordinate(args['x']), y = coordinate(args['y']);
        return step(
          '点按',
          (operation, observe) => display.tap(
            id,
            x: x,
            y: y,
            conversation: conversation,
            controlEpoch: epoch,
            foregroundEpoch: foreground,
            operationId: operation,
            observeAfter: observe,
            viewFrame: viewFrame,
          ),
          positioned: true,
        );
      case 'long_press':
        final x = coordinate(args['x']), y = coordinate(args['y']);
        return step(
          '长按',
          (operation, observe) => display.longPress(
            id,
            x: x,
            y: y,
            conversation: conversation,
            controlEpoch: epoch,
            foregroundEpoch: foreground,
            operationId: operation,
            observeAfter: observe,
            viewFrame: viewFrame,
          ),
          positioned: true,
        );
      case 'swipe':
        final x = coordinate(args['x']), y = coordinate(args['y']);
        final toX = coordinate(args['to_x']), toY = coordinate(args['to_y']);
        return step(
          '滑动',
          (operation, observe) => display.swipe(
            id,
            x: x,
            y: y,
            toX: toX,
            toY: toY,
            conversation: conversation,
            controlEpoch: epoch,
            foregroundEpoch: foreground,
            operationId: operation,
            observeAfter: observe,
            viewFrame: viewFrame,
          ),
          positioned: true,
        );
      case 'pinch':
        final from = contacts(args['from']), to = contacts(args['to']);
        return step(
          '双指缩放',
          (operation, observe) => display.pinch(
            id,
            from: from,
            to: to,
            conversation: conversation,
            controlEpoch: epoch,
            foregroundEpoch: foreground,
            operationId: operation,
            observeAfter: observe,
            viewFrame: viewFrame,
          ),
          positioned: true,
        );
      case 'back':
        return step(
          '返回',
          (operation, observe) => display.pressBack(
            id,
            conversation: conversation,
            controlEpoch: epoch,
            foregroundEpoch: foreground,
            operationId: operation,
            observeAfter: observe,
          ),
        );
      case 'type':
        final text = args['text'];
        if (text is! String) {
          throw const OxToolExecutionError('请输入要送到副屏的文字。');
        }
        if (OxPhoneDisplayService.textInputProblem(text) case final problem?) {
          throw OxToolExecutionError(problem);
        }
        return step(
          '文字按键（${text.runes.length} 个字符）',
          (operation, observe) => display.typeText(
            id,
            text: text,
            conversation: conversation,
            controlEpoch: epoch,
            foregroundEpoch: foreground,
            operationId: operation,
            observeAfter: observe,
          ),
          keyboard: true,
        );
      case 'press_key':
        final key = OxPhoneDisplayKey.values
            .where((key) => key.name == args['key'])
            .firstOrNull;
        if (key == null) {
          throw const OxToolExecutionError('请选择方向键、退格或回车。');
        }
        return step(
          key.label,
          (operation, observe) => display.pressKey(
            id,
            key: key,
            conversation: conversation,
            controlEpoch: epoch,
            foregroundEpoch: foreground,
            operationId: operation,
            observeAfter: observe,
          ),
          keyboard: true,
        );
      default:
        throw const OxToolExecutionError('请选择工具所支持的副屏动作。');
    }
  }

  static OxLocalToolOutput _frameOutput(
    OxToolExecutor executor,
    OxPhoneDisplayService display,
    OxPhoneDisplaySession session,
    OxToolContext context,
    String scope,
    Uint8List image,
    String summary,
  ) {
    final digest = sha256.convert(
      utf8.encode('$scope:${sha256.convert(image)}'),
    );
    final id = base64UrlEncode(digest.bytes.sublist(0, 15));
    final view = (id: id, scope: scope, image: image);
    _latestView[executor] = view;
    return (
      text: '$summary\nview_id: $id',
      memorySources: null,
      image: OxToolImage(
        bytes: image,
        mime: 'image/jpeg',
        traceSummary: summary,
        stillAuthorized: () async {
          final live = (await display.status()).session;
          final allowed =
              live != null &&
              live.isGrantedTo(context) &&
              live.hasForegroundApp &&
              !live.changing &&
              _viewScope(live, context) == scope;
          if (!allowed && _latestView[executor] == view) {
            _latestView[executor] = null;
          }
          return allowed;
        },
      ),
    );
  }

  static String _viewScope(
    OxPhoneDisplaySession session,
    OxToolContext context,
  ) => jsonEncode([
    context.agentId,
    context.sessionId,
    session.id,
    session.displayId,
    session.controlEpoch,
    session.foregroundEpoch,
    session.width,
    session.height,
  ]);
}
