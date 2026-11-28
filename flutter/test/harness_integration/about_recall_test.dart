import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/memory/recall_test_page.dart';

import '../features/memory/pump_memory_recall.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('aboutrecall_');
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

  group('关于页', () {
    testWidgets('显示真实版本', (tester) async {
      await pump(tester, const AboutPage());
      expect(find.textContaining(oxAppVersionLabel), findsWidgets);
      expect(find.textContaining('v0.1.0'), findsNothing);
    });

    testWidgets('不宣称未使用的状态管理或无效标签', (tester) async {
      await pump(tester, const AboutPage());
      expect(find.textContaining('Riverpod'), findsNothing);
      expect(find.textContaining('离线可读'), findsNothing);
      expect(find.textContaining('AGPL-3.0-or-later'), findsOneWidget);
    });

    testWidgets('组件清单只列真实使用的包', (tester) async {
      await pump(tester, const AboutPage());
      expect(find.textContaining('material_ui'), findsOneWidget);
      // 零引用的包不能出现。
      expect(find.textContaining('cupertino_ui'), findsNothing);
      expect(find.textContaining('xterm3'), findsNothing);
      expect(find.textContaining('drift'), findsNothing);
      expect(find.textContaining('go_router'), findsNothing);
      // 不存在的内部模块不能出现。
      expect(find.textContaining('ox_glass'), findsNothing);
    });
  });

  group('召回测试页', () {
    testWidgets('未传 providers 时禁用并说明', (tester) async {
      await pump(tester, const RecallTestPage());
      expect(find.text('未接入记忆库，无法执行检索。'), findsOneWidget);
      final button = tester.widget<OxButton>(
        find.widgetWithText(OxButton, '检索'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('未输入关键词时禁用检索', (tester) async {
      await pump(tester, RecallTestPage(providers: providers));
      final button = tester.widget<OxButton>(
        find.widgetWithText(OxButton, '检索'),
      );
      expect(button.onPressed, isNull, reason: '空关键词不可检索');
    });

    testWidgets('无命中时如实说明', (tester) async {
      await pump(tester, RecallTestPage(providers: providers));
      await tester.enterText(find.byType(TextField).first, '不存在的词');
      await tester.pump(const Duration(milliseconds: 100));
      await pumpMemoryRecall(tester);
      expect(find.text('未命中相关记忆'), findsOneWidget);
      // 旧的写死示例结果不能出现。
      expect(find.textContaining('相关度 0.94'), findsNothing);
      expect(find.textContaining('360dp 窄屏布局规则'), findsNothing);
    });

    testWidgets('有命中时显示真实片段', (tester) async {
      providers.memoryStore.upsert(
        OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l2,
          content: '窄屏顶栏标题用 18sp',
          agentId: providers.currentAgentId,
          updatedAt: '2026-11-16T10:00:00',
          sourceSession: 's_abc',
        ),
      );
      await pump(tester, RecallTestPage(providers: providers));
      await tester.enterText(find.byType(TextField).first, '窄屏');
      await tester.pump(const Duration(milliseconds: 100));
      await pumpMemoryRecall(tester);
      expect(find.textContaining('命中'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未安装 BGE 时，对照仍显示当前 Agent 的关键词匹配和原因', (tester) async {
      providers.setEmbeddingModel(OxBgePackage.model);
      providers.memoryStore.upsert(
        OxMemoryRecord(
          id: 'note',
          agentId: providers.currentAgentId,
          layer: OxMemoryLayer.l2,
          content: '轮渡从东码头出发。',
        ),
      );
      await pump(tester, RecallTestPage(providers: providers));
      await tester.enterText(find.byType(TextField).first, '码头');
      await pumpMemoryRecall(tester);
      await tester.tap(find.text('查看检索对照'));
      await tester.pumpAndSettle();
      expect(find.text('BGE 与关键词对照'), findsOneWidget);
      expect(find.text('关键词 · 1 条'), findsOneWidget);
      expect(find.textContaining('BGE 不可用。'), findsOneWidget);
      expect(find.textContaining('低于召回阈值'), findsNothing);
    });
  });
}
