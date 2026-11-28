import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../phone_display/ox_phone_display_service.dart';
import 'ox_local_tool_output.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

abstract final class OxPhoneDisplayTools {
  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static const spec = OxToolSpec(
    name: 'phone_display',
    description: '操作已交给当前 Agent 的手机副屏。view 获取画面，tap 点按，long_press 长按，swipe 滑动，back 返回。type 输入可映射的普通键盘字符，press_key 向所选应用发送方向键、退格或回车。坐标以画面左上角为原点，范围为 0 到 1。',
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
            'tap',
            'long_press',
            'swipe',
            'back',
            'type',
            'press_key',
          ],
        },
        'x': {'type': 'number', 'minimum': 0, 'maximum': 1},
        'y': {'type': 'number', 'minimum': 0, 'maximum': 1},
        'to_x': {'type': 'number', 'minimum': 0, 'maximum': 1},
        'to_y': {'type': 'number', 'minimum': 0, 'maximum': 1},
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
    executor.registerLocalHandler(spec.name, (args, context) async {
      final agent = context?.agentId;
      if (agent == null || agent.isEmpty) {
        throw const OxToolExecutionError('请在 Agent 对话中使用手机副屏。');
      }
      final status = await display.status();
      final session = status.session;
      if (session == null ||
          session.owner != OxPhoneDisplayOwner.agent ||
          session.agentId != agent) {
        throw const OxToolExecutionError('请在「手机副屏」中打开应用并交给当前 Agent。');
      }
      final epoch = session.controlEpoch;
      double coordinate(String key) {
        final value = args[key];
        if (value is! num || !value.isFinite || value < 0 || value > 1) {
          throw const OxToolExecutionError('请给出 0 到 1 之间的画面坐标。');
        }
        return value.toDouble();
      }

      final action = args['action'];
      String operation;
      try {
        switch (action) {
          case 'view':
            final image = await display.capture(
              session.id,
              agentId: agent,
              controlEpoch: epoch,
            );
            if (image == null || image.isEmpty) {
              throw const OxToolExecutionError('副屏画面还未就绪。');
            }
            return (
              text: '副屏 ${session.label} · ${session.width}×${session.height}',
              memorySources: null,
              image: OxToolImage(
                bytes: image,
                mime: 'image/jpeg',
                stillAuthorized: () async {
                  final live = (await display.status()).session;
                  return live?.id == session.id &&
                      live?.displayId == session.displayId &&
                      live?.owner == OxPhoneDisplayOwner.agent &&
                      live?.agentId == agent &&
                      live?.controlEpoch == epoch;
                },
              ),
            );
          case 'tap':
            await display.tap(
              session.id,
              x: coordinate('x'),
              y: coordinate('y'),
              agentId: agent,
              controlEpoch: epoch,
            );
            operation = '点按';
          case 'long_press':
            await display.longPress(
              session.id,
              x: coordinate('x'),
              y: coordinate('y'),
              agentId: agent,
              controlEpoch: epoch,
            );
            operation = '长按';
          case 'swipe':
            await display.swipe(
              session.id,
              x: coordinate('x'),
              y: coordinate('y'),
              toX: coordinate('to_x'),
              toY: coordinate('to_y'),
              agentId: agent,
              controlEpoch: epoch,
            );
            operation = '滑动';
          case 'back':
            await display.pressBack(
              session.id,
              agentId: agent,
              controlEpoch: epoch,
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
            await display.typeText(
              session.id,
              text: text,
              agentId: agent,
              controlEpoch: epoch,
            );
            return (
              text: '已向副屏「${session.label}」发送文字按键。',
              memorySources: null,
              image: null,
            );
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
            await display.pressKey(
              session.id,
              key: key,
              agentId: agent,
              controlEpoch: epoch,
            );
            return (
              text: '已向副屏「${session.label}」发送${key.label}。',
              memorySources: null,
              image: null,
            );
          default:
            throw const OxToolExecutionError('请选择工具所支持的副屏动作。');
        }
      } on PlatformException catch (error) {
        throw OxToolExecutionError(error.message ?? '副屏未收到此次操作。');
      }
      return (
        text: '已在副屏「${session.label}」$operation。',
        memorySources: null,
        image: null,
      );
    });
  }
}
