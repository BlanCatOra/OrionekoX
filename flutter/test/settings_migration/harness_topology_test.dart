import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

/// 配置页的后端拓扑判断必须与服务层的桥接后端集合一致。
///
/// 缺陷：`_isBridgeBackend => _harness != 'api'` 把 oxlinux / device / lan
/// 三个非桥接后端误判为桥接，导致它们显示「宿主桥接」标签与全部桥接配置卡片。
/// 正确依据是 `oxHarnessBridgeBackends` 集合（harness_types.dart:172）。
void main() {
  Widget wrap(Widget child) => OxThemeHost(
        controller: OxThemeController(),
        child: MaterialApp(home: child),
      );

  Future<void> pumpFor(WidgetTester tester, String harness) async {
    final providers = OxAppProviders();
    providers.upsertAgent(
      OxAgentSummary(
        id: 'a1',
        name: '测试 Agent',
        model: 'm1',
        systemPrompt: 'p',
        harness: harness,
      ),
    );
    await tester.pumpWidget(
      wrap(
        HarnessConnectionPage(
          providers: providers,
          agentId: 'a1',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('后端拓扑集合定义', () {
    test('oxHarnessBridgeBackends 集合不含 oxlinux/device/lan/api', () {
      expect(oxHarnessBridgeBackends.contains('oxlinux'), isFalse);
      expect(oxHarnessBridgeBackends.contains('device'), isFalse);
      expect(oxHarnessBridgeBackends.contains('lan'), isFalse);
      expect(oxHarnessBridgeBackends.contains('api'), isFalse);
    });

    test('oxHarnessSupports 对四个非桥接后端返回 false', () {
      for (final h in ['api', 'oxlinux', 'device', 'lan']) {
        expect(oxHarnessSupports(h), isFalse, reason: '$h 不应被判为桥接后端');
      }
    });

    test('oxHarnessSupports 对十个桥接后端返回 true', () {
      for (final h in oxHarnessBridgeBackends) {
        expect(oxHarnessSupports(h), isTrue, reason: '$h 应被判为桥接后端');
      }
    });
  });

  group('页面拓扑渲染（核对发现）', () {
    testWidgets('oxlinux 不显示「宿主桥接」标签', (tester) async {
      await pumpFor(tester, 'oxlinux');
      expect(find.text('宿主桥接'), findsNothing);
    });

    testWidgets('device 不显示「宿主桥接」标签', (tester) async {
      await pumpFor(tester, 'device');
      expect(find.text('宿主桥接'), findsNothing);
    });

    testWidgets('lan 不显示「宿主桥接」标签', (tester) async {
      await pumpFor(tester, 'lan');
      expect(find.text('宿主桥接'), findsNothing);
    });

    testWidgets('api 不显示「宿主桥接」标签', (tester) async {
      await pumpFor(tester, 'api');
      expect(find.text('宿主桥接'), findsNothing);
    });

    testWidgets('claude 显示「宿主桥接」标签', (tester) async {
      await pumpFor(tester, 'claude');
      expect(find.text('宿主桥接'), findsWidgets);
    });

    testWidgets('opencode 显示「宿主桥接」标签', (tester) async {
      await pumpFor(tester, 'opencode');
      expect(find.text('宿主桥接'), findsWidgets);
    });

    testWidgets('oxlinux 不显示桥接地址字段', (tester) async {
      await pumpFor(tester, 'oxlinux');
      expect(find.text('桥接地址'), findsNothing);
    });

    testWidgets('lan 不显示桥接地址字段', (tester) async {
      await pumpFor(tester, 'lan');
      expect(find.text('桥接地址'), findsNothing);
    });

    testWidgets('claude 显示桥接地址字段', (tester) async {
      await pumpFor(tester, 'claude');
      expect(find.text('桥接地址'), findsWidgets);
    });

    testWidgets('oxlinux 不显示连接状态卡片', (tester) async {
      await pumpFor(tester, 'oxlinux');
      expect(find.text('连接状态'), findsNothing);
    });

    testWidgets('claude 显示连接状态卡片', (tester) async {
      await pumpFor(tester, 'claude');
      await tester.dragUntilVisible(
        find.text('连接状态'),
        find.byType(CustomScrollView),
        const Offset(0, -300),
      );
      expect(find.text('连接状态'), findsWidgets);
    });
  });
}
