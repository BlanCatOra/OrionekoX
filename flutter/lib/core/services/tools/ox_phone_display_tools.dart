import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../phone_display/ox_phone_display_service.dart';
import 'ox_local_tool_output.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

typedef _PhoneDisplayView = ({String id, String scope, Uint8List image});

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

  static const spec = OxToolSpec(
    name: 'phone_display',
    description: '操作已授权给当前对话的手机副屏。view 获取画面，tap 点按，long_press 长按，swipe 滑动，pinch 双指缩放，back 返回。根据画面操作时带上最近一张画面的 view_id。触点附近的画面变化时，先用 view 重新定位。点按、长按、滑动、缩放、返回和键盘动作可设置 observe_after 以回读画面。回执提示已派发但暂未取得新画面时，先用 view 查看当前状态，再决定下一步。经授权后，apps 列出可切换的副屏应用，switch_app 切换到仍在运行的任务。pinch 的 from 和 to 各包含两个按相同次序排列的触点。type 输入可映射的普通键盘字符，press_key 发送方向键、退格或回车。坐标以画面左上角为原点，范围为 0 到 1。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    permissions: ['手机副屏'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': [
            'view',
            'apps',
            'switch_app',
            'tap',
            'long_press',
            'swipe',
            'pinch',
            'back',
            'type',
            'press_key',
          ],
        },
        'x': _coordinate,
        'y': _coordinate,
        'to_x': _coordinate,
        'to_y': _coordinate,
        'view_id': {
          'type': 'string',
          'description': '根据副屏画面输入时，原样传入最近一张画面附带的标识。',
        },
        'observe_after': {
          'type': 'boolean',
          'description': '动作派发后等待副屏的新画面。需要当前模型支持视觉。',
        },
        'from': _contacts,
        'to': _contacts,
        'app_id': {
          'type': 'string',
          'description': 'switch_app 使用 apps 返回的应用 ID。',
        },
        'text': {
          'type': 'string',
          'description': 'type 所需的键盘字符，如英文字母、数字和符号。先用 tap 点选副屏输入框。',
          'minLength': 1,
          'maxLength': OxPhoneDisplayService.maxTextLength,
        },
        'key': {
          'type': 'string',
          'description': 'press_key 所需的按键。enter 由目标应用处理，可用于换行或确认。',
          'enum': ['left', 'right', 'up', 'down', 'backspace', 'enter'],
        },
      },
      'required': ['action'],
    },
  );

  static void bind(
    OxToolExecutor executor, {
    OxPhoneDisplayService display = const OxPhoneDisplayService(),
  }) {
    executor.registerCancellableLocalHandler(spec.name, (args, context, cancellation, checkCurrent) async {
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

      final action = args['action'];
      final observeAfter = args['observe_after'] == true;
      if (!session.hasForegroundApp &&
          action != 'apps' &&
          action != 'switch_app') {
        throw const OxToolExecutionError('副屏暂未打开应用。');
      }
      final reference = args['view_id'];
      final latest = _latestView[executor];
      if (reference != null && reference != latest?.id) {
        throw const OxToolExecutionError('副屏画面已变更。请先调用 view 重新定位。');
      }
      final viewFrame = reference == null ? null : latest?.image;
      final operationId = cancellation == null ? null : ++_nextOperation;
      if (operationId != null) {
        cancellation?.onCancel = () => unawaited(display.cancelOperation(
          session.id,
          conversation: context,
          controlEpoch: epoch,
          operationId: operationId,
        ));
      }
      String operation;
      Uint8List? observed;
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
            final selected = (await display.switchOpenedApp(
              session.id,
              controlEpoch: epoch,
              conversation: context,
              appId: app.id!,
              operationId: operationId,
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
            final image = await display.capture(
              session.id,
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
            );
            if (image == null || image.isEmpty) {
              throw const OxToolExecutionError('副屏画面还未就绪。');
            }
            final summary =
                '副屏 ${session.label} · ${session.width}×${session.height}';
            return _frameOutput(executor, display, session, context, scope, image, summary);
          case 'tap':
            observed = await display.tap(
              session.id,
              x: coordinate(args['x']),
              y: coordinate(args['y']),
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
              observeAfter: observeAfter,
              viewFrame: viewFrame,
            );
            operation = '点按';
          case 'long_press':
            observed = await display.longPress(
              session.id,
              x: coordinate(args['x']),
              y: coordinate(args['y']),
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
              observeAfter: observeAfter,
              viewFrame: viewFrame,
            );
            operation = '长按';
          case 'swipe':
            observed = await display.swipe(
              session.id,
              x: coordinate(args['x']),
              y: coordinate(args['y']),
              toX: coordinate(args['to_x']),
              toY: coordinate(args['to_y']),
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
              observeAfter: observeAfter,
              viewFrame: viewFrame,
            );
            operation = '滑动';
          case 'pinch':
            observed = await display.pinch(
              session.id,
              from: contacts(args['from']),
              to: contacts(args['to']),
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
              observeAfter: observeAfter,
              viewFrame: viewFrame,
            );
            operation = '双指缩放';
          case 'back':
            observed = await display.pressBack(
              session.id,
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
              observeAfter: observeAfter,
            );
            operation = '返回';
          case 'type':
            if (!status.textInputAvailable) {
              throw const OxToolExecutionError('当前副屏暂不支持键盘输入。');
            }
            final text = args['text'];
            if (text is! String ||
                text.isEmpty ||
                text.length > OxPhoneDisplayService.maxTextLength) {
              throw const OxToolExecutionError('请提供要输入的文字。长文可分段发送。');
            }
            observed = await display.typeText(
              session.id,
              text: text,
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
              observeAfter: observeAfter,
            );
            operation = '文字按键';
          case 'press_key':
            if (!status.textInputAvailable) {
              throw const OxToolExecutionError('当前副屏暂不支持键盘输入。');
            }
            final key = OxPhoneDisplayKey.values
                .where((key) => key.name == args['key'])
                .firstOrNull;
            if (key == null) {
              throw const OxToolExecutionError('请选择方向键、退格或回车。');
            }
            observed = await display.pressKey(
              session.id,
              key: key,
              conversation: context,
              controlEpoch: epoch,
              foregroundEpoch: session.foregroundEpoch,
              operationId: operationId,
              observeAfter: observeAfter,
            );
            operation = key.label;
          default:
            throw const OxToolExecutionError('请选择工具所支持的副屏动作。');
        }
      } on PlatformException catch (error) {
        throw OxToolExecutionError(error.message ?? '副屏未收到此次操作。');
      } finally {
        cancellation?.onCancel = null;
      }
      if (observeAfter) {
        final dispatched = '已向副屏「${session.label}」派发$operation';
        if (observed != null && observed.isNotEmpty) {
          return _frameOutput(
            executor,
            display,
            session,
            context,
            scope,
            observed,
            '$dispatched，已取得新画面。',
          );
        }
        return (
          text: '$dispatched，暂未取得新画面。可调用 view 查看当前状态。',
          memorySources: null,
          image: null,
        );
      }
      final text = action == 'type' || action == 'press_key'
          ? '已向副屏「${session.label}」发送$operation。'
          : '已在副屏「${session.label}」$operation。';
      return (text: text, memorySources: null, image: null);
    });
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
    final digest = sha256.convert(utf8.encode('$scope:${sha256.convert(image)}'));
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
          final allowed = live != null &&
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

  static String _viewScope(OxPhoneDisplaySession session, OxToolContext context) =>
    jsonEncode([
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
