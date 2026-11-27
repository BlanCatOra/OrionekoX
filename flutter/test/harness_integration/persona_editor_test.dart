import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';

class _StylePersistence extends OxPersistenceService {
  _StylePersistence({required super.filePath});
  bool failSave = true;
  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) {
    if (failSave) throw const FileSystemException('无法保存测试文件');
    return super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('persona_editor_');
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

  testWidgets('全局写作风格确认落盘才生效，失败保留选择可重试', (tester) async {
    providers.dispose();
    final store = _StylePersistence(filePath: '${dir.path}/style.json');
    providers = OxAppProviders(persistence: store);
    await pump(tester, PersonaEditorPage(providers: providers));
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('全局写作风格'));
    await tap(
      find.descendant(
        of: find.byKey(const ValueKey('deai')),
        matching: find.text('中'),
      ),
    );
    await tap(find.text('保存风格'));
    expect(find.text('写作风格保存失败，请重试'), findsOneWidget);
    expect(OxPromptModule.writingLevels(providers.promptModules), isEmpty);
    store.failSave = false;
    await tap(find.text('保存风格'));
    expect(find.text('保存风格'), findsNothing);
    final fresh = OxAppProviders(persistence: store)..restoreFromDisk();
    addTearDown(fresh.dispose);
    expect(OxPromptModule.writingLevels(fresh.promptModules), {
      OxWritingStyle.deai: OxStyleLevel.medium,
    });
  });

  group('人设与资料（插件化系统提示词）', () {
    testWidgets('未传 providers 时展示默认内置模块与 OX.md 入口', (tester) async {
      await pump(tester, const PersonaEditorPage());
      expect(find.text('人设与资料'), findsOneWidget);
      expect(find.text('OX.md 实时协议文档'), findsOneWidget);
      expect(find.text('基础人设'), findsOneWidget);
      expect(find.text('工具调用规范'), findsOneWidget);
      expect(find.text('记忆系统协议（L0–L3）'), findsOneWidget);
      expect(find.text('应用操控协议（OX.md）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传入 providers 时合成当前 Agent 名称与启用模块', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '测试 Agent',
          systemPrompt: '附加测试规则',
        ),
      );
      providers.setAgent('a1');
      await pump(tester, PersonaEditorPage(providers: providers));

      final composed = providers.composeModularSystemPrompt(
        providers.resolveAgent('a1'),
      );
      expect(composed, contains('测试 Agent'));
      expect(composed, contains('基础人设'));
      expect(composed, contains('附加测试规则'));
    });

    testWidgets('开关模块实时写回 providers', (tester) async {
      await pump(tester, PersonaEditorPage(providers: providers));
      final before = providers.promptModules.first.enabled;
      await tester.tap(find.bySemanticsLabel('启用 基础人设'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(providers.promptModules.first.enabled, !before);
    });

    testWidgets('从 Agent 资料进入时预览该 Agent 的提示词', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(id: 'main', name: '默认助手', systemPrompt: '默认内容。'),
      );
      providers.upsertAgent(
        const OxAgentSummary(id: 'library', name: '资料助手', systemPrompt: '资料整理规则。'),
      );
      providers.setAgent('main');
      await pump(tester, PersonaEditorPage(providers: providers, agentId: 'library'));
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();

      expect(find.text('系统提示词 · 资料助手'), findsOneWidget);
      expect(find.textContaining('资料整理规则。'), findsOneWidget);
      expect(find.textContaining('默认内容。'), findsNothing);
      expect(providers.currentAgentId, 'main');
    });

    testWidgets('从指定 Agent 打开时，专属模块和添加入口排在全局模块之前', (tester) async {
      providers.upsertAgent(const OxAgentSummary(id: 'library', name: '资料助手'));
      await pump(tester, PersonaEditorPage(providers: providers, agentId: 'library'));
      final own = find.text('资料助手 的模块');
      expect(tester.getTopLeft(own).dy, lessThan(tester.getTopLeft(find.text('全局模块')).dy));
      await tester.tap(find.text('添加模块'));
      await tester.pumpAndSettle();
      expect(find.text('新增模块 · 资料助手'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '馆藏资料');
      await tester.enterText(find.byType(TextField).at(1), '保留馆藏编号。');
      await tester.ensureVisible(find.text('保存模块'));
      await tester.tap(find.text('保存模块'));
      await tester.pumpAndSettle();
      expect(providers.activeAgentById('library')!.promptModules.single.title, '馆藏资料');
      expect(providers.promptModules.any((m) => m.title == '馆藏资料'), isFalse);
    });

    testWidgets('停用本机工具时协议预览有真实空态，归档后关闭原档案的编辑入口', (tester) async {
      const agent = OxAgentSummary(id: 'library', name: '资料助手', toolPolicy: 'never');
      providers.upsertAgent(agent);
      providers.ensureBuiltinTools();
      await pump(tester, PersonaEditorPage(providers: providers, agentId: agent.id));
      await tester.tap(find.text('OX.md 实时协议文档'));
      await tester.pumpAndSettle();
      expect(find.text('此 Agent 当前没有可用的本机工具'), findsOneWidget);
      expect(find.text('复制 OX.md'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      providers.upsertAgent(agent.copyWith(archived: true));
      await tester.pumpAndSettle();
      expect(find.text('此 Agent 已归档或移除'), findsOneWidget);
      expect(find.text('新增'), findsNothing);
      expect(find.text('预览'), findsNothing);
    });

    testWidgets('Harness 预览显示工具来源', (tester) async {
      const agent = OxAgentSummary(id: 'remote', name: '远端', harness: 'codex');
      providers.upsertAgent(agent);
      providers.ensureBuiltinTools();
      expect(providers.buildAgentOxMdContext(agent), isEmpty);
      await pump(tester, PersonaEditorPage(providers: providers, agentId: agent.id));
      await tester.tap(find.text('OX.md 实时协议文档'));
      await tester.pumpAndSettle();
      expect(find.text('此会话的工具由 Harness 提供'), findsOneWidget);
      expect(find.text('复制 OX.md'), findsNothing);
    });

    testWidgets('分段查找长提示词时复制整份原文，并保留当前 Agent', (tester) async {
      final long = '卷首藏书签。\n${'逐页阅读。\n' * 750}卷末藏书签。';
      final agent = OxAgentSummary(id: 'library', name: '书房', systemPrompt: long);
      providers.upsertAgent(agent);
      final expected = providers.composeModularSystemPrompt(agent);
      final messenger = tester.binding.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pump(tester, PersonaEditorPage(providers: providers, agentId: agent.id));
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      final reader = find.byType(OxExcerptReader);
      await tester.enterText(
        find.descendant(of: reader, matching: find.byType(TextField)),
        '藏书签',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.textContaining('卷末', findRichText: true), findsNothing);
      await tester.tap(find.byTooltip('下一处匹配'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.textContaining('卷末', findRichText: true), findsWidgets);
      final copy = find.text('复制合成提示词');
      expect(copy.hitTestable(), findsOneWidget);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(copied, expected);
      expect(tester.takeException(), isNull);
    });

    testWidgets('系统完成剪贴板写入后才显示结果', (tester) async {
      const agent = OxAgentSummary(id: 'local', name: '写作', systemPrompt: '写作测试。');
      providers.upsertAgent(agent);
      final messenger = tester.binding.defaultBinaryMessenger;
      var response = Completer<void>();
      final writes = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          writes.add((call.arguments as Map)['text'] as String);
          await response.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pump(tester, PersonaEditorPage(providers: providers, agentId: agent.id));
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      final copy = find.text('复制合成提示词');
      await tester.ensureVisible(copy);
      await tester.tap(copy);
      await tester.pump();
      expect(writes.single, contains('写作测试。'));
      expect(find.text('已复制系统提示词'), findsNothing);
      response.completeError(PlatformException(code: 'clipboard_unavailable'));
      await tester.pumpAndSettle();
      expect(find.text('无法写入剪贴板'), findsOneWidget);
      expect(find.text('已复制系统提示词'), findsNothing);
      response = Completer<void>();
      await tester.tap(copy);
      response.complete();
      await tester.pumpAndSettle();
      expect(find.text('已复制系统提示词'), findsOneWidget);
    });

    testWidgets('新增模块写回 providers 且保留 Agent 其他字段', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '保留名',
          model: 'm1',
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:9000',
        ),
      );
      providers.setAgent('a1');
      await pump(tester, PersonaEditorPage(providers: providers));

      await tester.tap(find.text('新增'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '代码风格资料');
      await tester.enterText(fields.at(1), '优先返回极简可编译实现');
      await tester.ensureVisible(find.text('保存模块'));
      await tester.tap(find.text('保存模块'));
      await tester.pumpAndSettle();

      expect(
        providers.promptModules.any((m) => m.title == '代码风格资料'),
        isTrue,
      );
      final agent = providers.resolveAgent('a1');
      expect(agent.name, '保留名');
      expect(agent.model, 'm1');
      expect(agent.harness, 'claude');
      expect(agent.harnessEndpoint, 'http://127.0.0.1:9000');
    });

    testWidgets('编辑导入的模块后仅修改所属 Agent', (tester) async {
      const rule = OxPromptModule(
        id: 'rules',
        title: '引用规则',
        category: 'FUNCTION',
        content: '列出资料来源。',
        description: '用于编制参考资料。',
      );
      final state = OxAppProviders()
        ..upsertAgent(const OxAgentSummary(
          id: 'library',
          name: '资料助手',
          promptModules: <OxPromptModule>[rule],
        ));
      addTearDown(state.dispose);
      await pump(tester, PersonaEditorPage(providers: state, agentId: 'library'));

      await tester.scrollUntilVisible(
        find.text('引用规则'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.bySemanticsLabel('启用 引用规则'));
      await tester.pumpAndSettle();

      expect(state.resolveAgent('library').promptModules.single.enabled, isFalse);
      expect(state.resolveAgent('library').promptModules.single.category, 'FUNCTION');
      expect(state.currentAgent.promptModules, isEmpty);
      expect(state.promptModules.every((module) => module.id != rule.id), isTrue);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, PersonaEditorPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
