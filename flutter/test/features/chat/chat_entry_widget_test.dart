import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/main.dart';

void main() {
  group('聊天入口首装空态、单处错误提示与会话模型设置 Widget 测试', () {
    late Directory tempDir;
    late String stateFilePath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ox_chat_widget_test_');
      stateFilePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('首装空态渲染、未配置单处错误反馈保留草稿、会话设置绑定真实可选模型并落盘', (WidgetTester tester) async {
      final persistence = OxPersistenceService(filePath: stateFilePath);
      await tester.pumpWidget(OxApp(persistence: persistence));
      await tester.pumpAndSettle();

      // 1) 首装空态正确渲染
      expect(find.text('当前会话暂无消息'), findsOneWidget);

      // 2) 输入草稿并点击发送，校验未配置模型提示仅出现一处（无重复 Toast），且草稿保留
      final inputField = find.byType(TextField).first;
      await tester.enterText(inputField, '未配置密钥时的草稿内容');
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.bySemanticsLabel('发送'));
      await tester.pumpAndSettle();

      expect(find.textContaining('尚未配置可用的服务商或模型'), findsOneWidget);
      final textFieldWidget = tester.widget<TextField>(inputField);
      expect(textFieldWidget.controller?.text, equals('未配置密钥时的草稿内容'));

      // 3) 通过顶栏更多菜单进入会话设置页，从当前绑定 Provider 实际可用模型（default activeProvider 为 openai_compatible: gpt-6.2-sol / gpt-6.2-astra）选择 gpt-6.2-astra
      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('会话设置'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionSettingsPage), findsOneWidget);

      expect(find.text('gpt-6.2-astra'), findsOneWidget);
      await tester.tap(find.text('gpt-6.2-astra'));
      await tester.pumpAndSettle();

      // 4) 校验持久化文件中准确写入实际所选 modelOverride
      final reloaded = OxPersistenceService(filePath: stateFilePath).loadSync();
      final savedSessions = reloaded['chatSessions'] as List<dynamic>;
      expect(savedSessions.first['modelOverride'], equals('gpt-6.2-astra'));
    });
  });
}
