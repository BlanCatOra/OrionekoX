import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dshub_');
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

  testWidgets('未传依赖时用演示数据', (tester) async {
    await pump(tester, const DataSecurityHubPage());
    expect(find.textContaining('4.8'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('存储切片用真实会话与消息计数', (tester) async {
    runtime.createSession('A');
    final sessions = runtime.sessions.length;
    var messages = 0;
    for (final s in runtime.sessions) {
      messages += runtime.messagesOf(s.id).length;
    }
    await pump(
      tester,
      DataSecurityHubPage(providers: providers, runtime: runtime),
    );
    expect(find.textContaining('$sessions 个会话'), findsOneWidget);
    expect(find.textContaining('$messages 条消息'), findsOneWidget);
    // 旧的假数字不能出现。
    expect(find.textContaining('28 个会话'), findsNothing);
    expect(find.textContaining('640 条消息'), findsNothing);
  });

  testWidgets('记忆条数来自真实存储', (tester) async {
    providers.memoryStore.upsert(
      OxMemoryRecord(
        id: 'm1',
        layer: OxMemoryLayer.l2,
        content: 'x',
        agentId: providers.currentAgentId,
        updatedAt: '2026-11-16T10:00:00',
      ),
    );
    await pump(
      tester,
      DataSecurityHubPage(providers: providers, runtime: runtime),
    );
    expect(find.textContaining('1 条记忆'), findsOneWidget);
    // 旧的假数字不能出现。
    expect(find.textContaining('64 条 L0'), findsNothing);
  });

  testWidgets('凭据来自真实 Provider 并脱敏', (tester) async {
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'p1',
        name: '我的 Gemini',
        endpoint: 'https://example.test',
        models: <String>['m1'],
        selectedModel: 'm1',
        apiKey: 'AIzaSyD1234567890abcd7F2A',
      ),
    );
    await pump(
      tester,
      DataSecurityHubPage(providers: providers, runtime: runtime),
    );
    await tester.tap(find.text('隐私与凭据'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('我的 Gemini'), findsWidgets);
    expect(find.textContaining('AIza••••7F2A'), findsWidgets);
    // 完整密钥不能出现。
    expect(find.textContaining('AIzaSyD1234567890abcd7F2A'), findsNothing);
  });

  testWidgets('权限范围来自真实 Agent 与开关', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    providers.updatePermFsWrite(true);
    await pump(
      tester,
      DataSecurityHubPage(providers: providers, runtime: runtime),
    );
    await tester.tap(find.text('权限范围'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('工作区文件：可写'), findsWidgets);
    // 旧的假 Agent 名不能出现。
    expect(find.textContaining('architect'), findsNothing);
  });

  testWidgets('备份冲突无真实来源时为空', (tester) async {
    await pump(
      tester,
      DataSecurityHubPage(providers: providers, runtime: runtime),
    );
    // 旧的假冲突不能出现。
    expect(find.textContaining('请求超时设置'), findsNothing);
    expect(find.textContaining('architect'), findsNothing);
  });
}
