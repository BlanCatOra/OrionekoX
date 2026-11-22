import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

/// 两个含「确认框后 setState」路径的页面能正常渲染。
///
/// 说明：确认框关闭期间页面被销毁的缺陷路径**无法在此测试环境触发**——
/// 「已配对设备」列表与工具目录都依赖 providers 的真实数据，测试里为空，
/// 撤销配对按钮与工具开关都不渲染。因此本文件只验证页面可正常挂载与切换，
/// 缺陷修复本身由代码审查 + 静态检查确认（见 result.json 的
/// untestable_paths 字段）。
void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mounted_guard_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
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

  group('跨平台页', () {
    testWidgets('正常挂载无异常', (tester) async {
      await pump(tester, CrossPlatformPage(providers: providers));
      expect(find.byType(CrossPlatformPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('三个页签可切换且无异常', (tester) async {
      await pump(tester, CrossPlatformPage(providers: providers));

      for (final label in ['已配对设备', '远程会话', '局域网发现']) {
        final tab = find.textContaining(label);
        expect(tab, findsWidgets, reason: '页签「$label」应存在');
        await tester.tap(tab.first);
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: '切到「$label」不应抛异常');
      }
    });

    testWidgets('已配对设备为空时显示空态而非崩溃', (tester) async {
      await pump(tester, CrossPlatformPage(providers: providers));
      await tester.tap(find.textContaining('已配对设备').first);
      await tester.pump(const Duration(milliseconds: 100));

      // 空态下不应出现撤销入口，也不应崩溃
      expect(find.textContaining('撤销配对'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('工具执行链页', () {
    testWidgets('正常挂载无异常', (tester) async {
      await pump(tester, ToolExecutionChainPage(providers: providers));
      expect(find.byType(ToolExecutionChainPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('三个视图页签可切换且无异常', (tester) async {
      await pump(tester, ToolExecutionChainPage(providers: providers));

      for (final label in ['内置工具', 'MCP 与技能', '调用记录']) {
        final tab = find.textContaining(label);
        expect(tab, findsWidgets, reason: '页签「$label」应存在');
        await tester.tap(tab.first);
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: '切到「$label」不应抛异常');
      }
    });
  });
}
