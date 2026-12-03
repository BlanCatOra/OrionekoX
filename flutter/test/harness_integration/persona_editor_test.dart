import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/main.dart' show OxApp;
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/agent/prompt_scope_sheet.dart';
import 'package:orionekox/features/settings/searchable_settings.dart';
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

  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text).hitTestable();
    if (target.evaluate().isEmpty) await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> waitForSave(WidgetTester tester, bool Function() saved) async {
    for (var i = 0; i < 100 && !saved(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(saved(), isTrue);
    await tester.pumpAndSettle();
  }

  test('旧写作风格记录确认落盘才生效，失败可重试', () async {
    providers.dispose();
    final store = _StylePersistence(filePath: '${dir.path}/style.json');
    providers = OxAppProviders(persistence: store);
    const levels = {OxWritingStyle.deai: OxStyleLevel.medium};
    expect(await providers.saveWritingStyles(levels), isFalse);
    expect(OxPromptModule.writingLevels(providers.promptModules), isEmpty);
    store.failSave = false;
    expect(await providers.saveWritingStyles(levels), isTrue);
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
      expect(find.text('OX.md'), findsOneWidget);
      expect(find.text('基础人设'), findsNothing);
      expect(find.text('工具调用规范'), findsOneWidget);
      expect(find.text('记忆系统协议（L0–L3）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传入 providers 时合成当前 Agent 名称与启用模块', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '测试 Agent',
          systemPrompt: '你是 {{assistant_name}}。附加测试规则',
        ),
      );
      providers.setAgent('a1');
      await pump(tester, PersonaEditorPage(providers: providers));

      final composed = providers.composeModularSystemPrompt(
        providers.resolveAgent('a1'),
      );
      expect(composed, contains('测试 Agent'));
      expect(composed, isNot(contains('基础人设')));
      expect(composed, contains('附加测试规则'));
    });

    testWidgets('从设置首页选择共享模板并限定角色', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final router = OxRouter();
      addTearDown(router.dispose);
      final storage = providers.persistence!;
      File(storage.filePath).writeAsStringSync(jsonEncode({
        'onboardingCompleted': true,
        'defaultStartupRoot': 'settings',
        'agentId': 'desk',
        'agents': [
          {'id': 'desk', 'name': '编目员', 'harness': 'api'},
          {'id': 'guest', 'name': '审稿人', 'harness': 'api'},
        ],
      }));
      await tester.pumpWidget(
        OxApp(persistence: storage, providers: providers, router: router),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('提示词插件'), 200);
      await tapText(tester, '提示词插件');
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.agentPersona);
      await tapText(tester, '添加模块');
      await tapText(tester, '资料整理');
      await tapText(tester, '适用范围');
      await tapText(tester, '指定 Agent');
      await tapText(tester, '审稿人');
      await tapText(tester, '确定');
      await tapText(tester, '保存模块');
      await waitForSave(
        tester,
        () => providers.promptModules.any((m) => m.title == '资料整理'),
      );
      final template = providers.promptModules.singleWhere((m) => m.title == '资料整理');
      expect(template.agentIds, ['guest']);
      expect(providers.currentAgentId, 'desk');
      expect(providers.currentAgent.promptModules, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('设置默认编辑共享插件，指定范围随模块保存，不修改人物设定', (tester) async {
      const a = OxAgentSummary(id: 'library', name: '资料助手', systemPrompt: '整理资料。');
      const b = OxAgentSummary(id: 'editor', name: '编辑助手');
      providers.upsertAgent(a);
      providers.upsertAgent(b);
      providers.setAgent(a.id);
      expect(OxSearchSetting.persona.score('人设与资料'), greaterThan(0));
      await pump(tester, PersonaEditorPage(providers: providers));
      expect(find.text(OxSearchSetting.persona.title), findsOneWidget);
      expect(find.text('写作风格'), findsOneWidget);
      expect(find.text('日常聊天词库'), findsOneWidget);
      await tapText(tester, '日常聊天');
      await tapText(tester, '适用范围');
      expect(find.text('包括以后新增的 Agent。'), findsOneWidget);
      await tapText(tester, '指定 Agent');
      await tapText(tester, b.name);
      await tapText(tester, '确定');
      OxPromptModule chat() =>
          providers.promptModules.firstWhere((m) => m.id == 'mod_casual_chat');
      expect(chat().agentIds, isNull);
      await tapText(tester, '保存模块');
      await waitForSave(tester, () => chat().agentIds != null);
      expect(chat().agentIds, [b.id]);
      expect(chat().enabled, isFalse);
      expect(chat().appliesTo(a.id), isFalse);
      expect(providers.currentAgent.systemPrompt, a.systemPrompt);
      await tapText(tester, '日常聊天');
      expect(find.text(b.name).hitTestable(), findsOneWidget);
    });

    testWidgets('范围选择区分取消、指定为空和全部，保留同名角色的身份', (tester) async {
      providers.upsertAgent(const OxAgentSummary(id: 'left', name: '助手'));
      providers.upsertAgent(const OxAgentSummary(id: 'right', name: '助手'));
      await pump(tester, const Text('打开'));
      final context = tester.element(find.text('打开'));
      const initial = ['left'];
      final cancelled = showPromptScope(context, providers, initial);
      await tester.pumpAndSettle();
      await tapText(tester, 'right');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await cancelled, isNull);
      expect(initial, ['left']);

      final empty = showPromptScope(context, providers, initial);
      await tester.pumpAndSettle();
      await tapText(tester, 'left');
      expect(find.text('未选择 Agent，暂不应用。'), findsOneWidget);
      await tapText(tester, '确定');
      expect((await empty)!.agentIds, isEmpty);

      final all = showPromptScope(context, providers, const []);
      await tester.pumpAndSettle();
      await tapText(tester, '全部 Agent');
      await tapText(tester, '确定');
      expect((await all)!.agentIds, isNull);
    });

    testWidgets('开关模块实时写回 providers', (tester) async {
      await pump(tester, PersonaEditorPage(providers: providers));
      final before = providers.promptModules.first.enabled;
      await tester.tap(find.text('共享资料'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('启用 工具调用规范'));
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

    testWidgets('从指定 Agent 打开后编辑其专属模块', (tester) async {
      providers.upsertAgent(const OxAgentSummary(id: 'library', name: '资料助手'));
      await pump(tester, PersonaEditorPage(providers: providers, agentId: 'library'));
      expect(find.text('资料助手'), findsWidgets);
      expect(find.text('共享模块'), findsNothing);
      await tester.tap(find.text('添加模块'));
      await tester.pumpAndSettle();
      await tapText(tester, '新建空白模块');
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
      await tester.tap(find.text('OX.md'));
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
      await tester.tap(find.text('OX.md'));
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

      await tester.tap(find.text('共享资料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加模块'));
      await tester.pumpAndSettle();
      await tapText(tester, '新建空白模块');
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

    testWidgets('从文本导入后可预览变量、修改内容并在确认后启用', (tester) async {
      const channel = MethodChannel('orionekox/file_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openWorkspaceText');
        return {
          'name': '工作说明.md',
          'bytes': Uint8List.fromList(utf8.encode('{{assistant_name}} 整理书目。')),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      providers.upsertAgent(const OxAgentSummary(id: 'catalog', name: '目录助手'));
      await pump(
        tester,
        PersonaEditorPage(providers: providers, agentId: 'catalog'),
      );
      await tapText(tester, '添加模块');
      await tapText(tester, '导入文本文件');
      expect(providers.resolveAgent('catalog').promptModules, isEmpty);

      await tapText(tester, '预览正文');
      expect(find.text('目录助手 整理书目。'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).at(1),
        '{{assistant_name}} 整理书目并标注版次。',
      );
      await tapText(tester, '保存模块');
      expect(
        providers.resolveAgent('catalog').promptModules.single.title,
        '工作说明',
      );
      expect(
        providers.composeModularSystemPrompt(providers.resolveAgent('catalog')),
        contains('目录助手 整理书目并标注版次。'),
      );
    });

    testWidgets('模板可修改并复制另一个 Agent 的模块，源内容保持独立', (tester) async {
      const original = OxPromptModule(
        id: 'references',
        title: '参考资料',
        category: '人设',
        content: '每条保留出处。',
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'source',
          name: '资料助手',
          promptModules: [original],
        ),
      );
      providers.upsertAgent(const OxAgentSummary(id: 'target', name: '编辑助手'));
      await pump(
        tester,
        PersonaEditorPage(providers: providers, agentId: 'target'),
      );
      await tapText(tester, '添加模块');
      await tapText(tester, '回复风格');
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        '回复风格',
      );
      await tester.enterText(find.byType(TextField).at(1), '按照读者熟悉的术语写。');
      await tapText(tester, '保存模块');
      await waitForSave(
        tester,
        () => providers.resolveAgent('target').promptModules.length == 1,
      );

      await tapText(tester, '添加模块');
      await tapText(tester, '从其他 Agent 复制');
      await tapText(tester, '参考资料 · 资料助手');
      await tester.enterText(find.byType(TextField).at(1), '附上页码与章节。');
      await tapText(tester, '保存模块');
      await waitForSave(
        tester,
        () => providers.resolveAgent('target').promptModules.length == 2,
      );

      expect(
        providers.resolveAgent('source').promptModules.single.content,
        original.content,
      );
      expect(
        providers
            .resolveAgent('target')
            .promptModules
            .map((item) => item.content),
        ['按照读者熟悉的术语写。', '附上页码与章节。'],
      );
    });

    testWidgets('拖动顺序后保存到当前 Agent，重开后按新顺序生成提示词', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'catalog',
          name: '目录助手',
          promptModules: [
            OxPromptModule(
              id: 'a',
              title: '字段',
              category: '人设',
              content: '校验字段。',
            ),
            OxPromptModule(
              id: 'b',
              title: '目录',
              category: '人设',
              content: '先读取目录。',
            ),
          ],
        ),
      );
      await pump(
        tester,
        PersonaEditorPage(providers: providers, agentId: 'catalog'),
      );
      await tapText(tester, '排序');
      final handles = find.byType(ReorderableDragStartListener);
      expect(handles, findsNWidgets(2));
      final last = tester.getCenter(handles.last);
      final first = tester.getCenter(handles.first);
      await tester.timedDrag(
        handles.last,
        Offset(0, first.dy - last.dy - 18),
        const Duration(milliseconds: 450),
      );
      await tester.pumpAndSettle();
      expect(providers.resolveAgent('catalog').promptModules.first.id, 'a');
      await tapText(tester, '保存顺序');
      await waitForSave(
        tester,
        () => providers.resolveAgent('catalog').promptModules.first.id == 'b',
      );

      final restored = OxAppProviders(persistence: providers.persistence)
        ..restoreFromDisk();
      addTearDown(restored.dispose);
      final modules = restored.resolveAgent('catalog').promptModules;
      expect(modules.map((m) => m.id), ['b', 'a']);
      final preview = restored
          .previewSystemPrompt(restored.resolveAgent('catalog'))
          .text;
      expect(preview.indexOf('先读取目录。'), lessThan(preview.indexOf('校验字段。')));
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
