import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/data_security/danger_zone_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('danger_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  });

  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('clearAllSessions', () {
    test('清空后只剩一个空会话', () {
      runtime.createSession('A');
      runtime.createSession('B');
      expect(runtime.sessions.length, greaterThan(1));

      final removed = runtime.clearAllSessions();
      expect(removed, greaterThan(1));
      expect(runtime.sessions.length, 1);
      expect(runtime.messages, isEmpty);
      expect(runtime.activeSessionId, runtime.sessions.first.id);
    });

    test('保留 Agent 与 Provider 不受影响', () {
      providers.upsertAgent(
        const OxAgentSummary(id: 'a1', name: '保留我'),
      );
      providers.setAgent('a1');
      runtime.createSession('X');
      runtime.clearAllSessions();
      expect(providers.resolveAgent('a1').name, '保留我');
    });

    test('空运行时不崩溃', () {
      final removed = runtime.clearAllSessions();
      expect(removed, greaterThanOrEqualTo(0));
      expect(runtime.sessions.length, 1);
    });
  });

  group('危险区域页', () {
    testWidgets('显示真实会话数', (tester) async {
      runtime.createSession('A');
      runtime.createSession('B');
      final count = runtime.sessions.length;
      await pump(tester, DangerZonePage(runtime: runtime));
      expect(find.textContaining('删除 $count 个会话'), findsOneWidget);
      // 旧的假数字不能出现。
      expect(find.textContaining('28 个会话'), findsNothing);
    });

    testWidgets('未传 runtime 时禁用清空并说明原因', (tester) async {
      await pump(tester, const DangerZonePage());
      expect(find.textContaining('未接入聊天运行时'), findsOneWidget);
      final button = tester.widget<OxButton>(
        find.widgetWithText(OxButton, '清空会话数据'),
      );
      expect(button.onPressed, isNull, reason: '无 runtime 时不可执行');
    });

    testWidgets('确认后真正清空会话', (tester) async {
      runtime.createSession('A');
      runtime.createSession('B');
      await pump(tester, DangerZonePage(runtime: runtime));

      await tester.tap(find.text('清空会话数据'));
      await tester.pump(const Duration(milliseconds: 200));
      // 确认对话框出现后点确认。
      final confirm = find.text('确认');
      if (confirm.evaluate().isNotEmpty) {
        await tester.tap(confirm.last);
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(runtime.sessions.length, 1, reason: '清空后只剩一个空会话');
      expect(tester.takeException(), isNull);
    });
  });
}
