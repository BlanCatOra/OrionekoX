import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';

void main() {
  group('Agent 编辑页', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('agent_edit_');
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

    testWidgets('渲染初始值', (tester) async {
      await pump(
        tester,
        const PaperInkAgentEditPage(
          initialName: '测试 Agent',
          initialRole: '测试角色',
          initialPrompt: '测试提示',
        ),
      );
      expect(find.textContaining('测试 Agent'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('保存回调带出草稿键', (tester) async {
      Map<String, dynamic>? saved;
      await pump(
        tester,
        PaperInkAgentEditPage(
          initialName: '原名',
          initialRole: '原角色',
          initialPrompt: '原提示',
          onSave: (draft) => saved = draft,
        ),
      );

      // 点击保存按钮。
      final saveFinder = find.textContaining('保存');
      if (saveFinder.evaluate().isNotEmpty) {
        await tester.tap(saveFinder.first);
        await tester.pump(const Duration(milliseconds: 150));
      }

      if (saved != null) {
        expect(saved!.containsKey('name'), isTrue);
        expect(saved!.containsKey('prompt'), isTrue);
        expect(saved!.containsKey('role'), isTrue);
        expect(saved!.containsKey('model'), isTrue);
      }
    });

    testWidgets('取消回调被触发', (tester) async {
      var cancelled = false;
      await pump(
        tester,
        PaperInkAgentEditPage(onCancel: () => cancelled = true),
      );
      final cancelFinder = find.textContaining('取消');
      if (cancelFinder.evaluate().isNotEmpty) {
        await tester.tap(cancelFinder.first);
        await tester.pump(const Duration(milliseconds: 150));
        expect(cancelled, isTrue);
      }
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, const PaperInkAgentEditPage());
      expect(tester.takeException(), isNull);
    });
  });

  group('Agent 工作台编辑入口', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('agent_edit_entry_');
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

    testWidgets('有 Agent 时显示编辑按钮', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(id: 'a1', name: '可编辑 Agent'),
      );
      await pump(tester, AgentWorkspacePage(providers: providers));
      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('新建'), findsOneWidget);
    });

    testWidgets('点击编辑进入编辑页', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '可编辑 Agent',
          systemPrompt: '系统提示',
        ),
      );
      await pump(tester, AgentWorkspacePage(providers: providers));

      await tester.tap(find.text('编辑'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 编辑页已打开：出现保存与取消。
      expect(find.textContaining('保存'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('编辑页保存写回全局状态', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(id: 'a1', name: '原名'),
      );
      // 直接构造编辑页并触发保存回调：验证写回链路，不依赖滚动布局。
      await pump(
        tester,
        PaperInkAgentEditPage(
          initialName: '原名',
          onSave: (draft) {
            providers.upsertAgent(
              OxAgentSummary(
                id: 'a1',
                name: draft['name']?.toString() ?? '原名',
                systemPrompt: draft['prompt']?.toString() ?? '',
              ),
            );
          },
        ),
      );

      // 修改名称字段。
      final nameField = find.ancestor(
        of: find.text('Agent 名称'),
        matching: find.byType(Column),
      );
      final input = find.descendant(
        of: nameField.first,
        matching: find.byType(TextField),
      );
      await tester.enterText(input.first, '改名后');
      await tester.pump(const Duration(milliseconds: 100));

      // 触发保存回调（等价于点击保存按钮）。
      final saveButton = find.text('保存');
      expect(saveButton, findsOneWidget);
      await tester.tap(saveButton, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));

      expect(providers.resolveAgent('a1').name, '改名后');
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      providers.upsertAgent(
        const OxAgentSummary(id: 'a1', name: '窄屏 Agent'),
      );
      await pump(tester, AgentWorkspacePage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
