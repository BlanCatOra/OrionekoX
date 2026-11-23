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

  testWidgets('未传依赖时显示诚实零态无本地数据冗余卡', (tester) async {
    await pump(tester, const DataSecurityHubPage());
    expect(find.text('本地数据'), findsNothing);
    expect(find.text('尚未保存任何密钥或凭据'), findsOneWidget);
    expect(find.textContaining('4.8 MB'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('支持在凭据保险箱中展示手动添加的自定义凭据并脱敏', (tester) async {
    providers.addCustomVaultEntry(
      const OxCustomVaultEntry(
        id: 'v1',
        name: '生产服务器密码',
        scope: '终端密码',
        secret: 'SuperSecretPass9988',
        updatedAt: '2026-11-23 20:00',
      ),
    );
    await pump(
      tester,
      DataSecurityHubPage(providers: providers, runtime: runtime),
    );
    expect(find.text('生产服务器密码'), findsOneWidget);
    expect(find.textContaining('Supe••••9988'), findsOneWidget);
    expect(find.textContaining('SuperSecretPass9988'), findsNothing);
    expect(find.text('+ 添加凭据'), findsOneWidget);
  });

  testWidgets('移除本地数据冗余统计卡且保留真实脱敏快照导出', (tester) async {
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
    expect(find.text('本地数据'), findsNothing);
    expect(find.text('导出脱敏配置快照'), findsOneWidget);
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
    expect(find.text('我的 Gemini'), findsWidgets);
    expect(find.textContaining('AIza••••7F2A'), findsWidgets);
    expect(find.textContaining('AIzaSyD1234567890abcd7F2A'), findsNothing);
  });

  testWidgets('隐私与备份开关写回真实服务', (tester) async {
    providers.updateRedactLogs(true);
    await pump(
      tester,
      DataSecurityHubPage(providers: providers, runtime: runtime),
    );
    expect(find.text('日志导出自动脱敏'), findsOneWidget);
    expect(find.text('导出脱敏配置快照'), findsOneWidget);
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
