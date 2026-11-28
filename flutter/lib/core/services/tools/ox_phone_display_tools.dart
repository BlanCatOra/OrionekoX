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
    description: '操作已交给当前 Agent 的手机副屏。view 获取画面，tap 点按，swipe 滑动，back 返回。type 向获得焦点的输入框发送可映射的普通键盘字符。坐标以画面左上角为原点，范围为 0 到 1。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    permissions: ['手机副屏'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['view', 'tap', 'swipe', 'back', 'type'],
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
        case 'back':
          await display.pressBack(
            session.id,
            agentId: agent,
            controlEpoch: epoch,
          );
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
          try {
            await display.typeText(
              session.id,
              text: text,
              agentId: agent,
              controlEpoch: epoch,
            );
          } on PlatformException catch (error) {
            throw OxToolExecutionError(error.message ?? '副屏未收到文字。');
          }
          return (
            text: '已向副屏「${session.label}」发送按键。',
            memorySources: null,
            image: null,
          );
        default:
          throw const OxToolExecutionError('请选择 view、tap、swipe、back 或 type。');
      }
      return (
        text: '已在副屏「${session.label}」完成操作。',
        memorySources: null,
        image: null,
      );
    });
  }
}
