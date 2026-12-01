import 'dart:io';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';

void main() {
  const selected = 'archive/catalog-edition';
  const alternative = 'press/Catalog-Complete-299';
  const followDefault = '跟随默认 · $selected';
  const agent = OxAgentSummary(
    id: 'catalog',
    name: '目录助手',
    model: selected,
    systemPrompt: '整理书目时保留出版年与页码。',
  );
  final models = [for (var i = 0; i < 300; i++) 'press/Catalog-Complete-$i'];
  late Directory dir;
  late OxAppProviders providers;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('paper_ink_agent_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..upsertAgent(agent);
  });

  tearDown(() {
    providers.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> tap(WidgetTester tester, Finder target) async {
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    double scale = 1,
    bool catalog = false,
    bool persona = false,
  }) async {
    if (catalog) {
      providers.upsertProvider(
        OxProviderConfig(
          id: 'catalog-provider',
          name: 'Catalog',
          endpoint: 'http://127.0.0.1:8123/v1',
          models: [selected, ...models],
          selectedModel: selected,
        ),
      );
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('编辑'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OxThemeHost(
                    controller: providers.themeController,
                    child: persona
                        ? PersonaEditorPage(
                            providers: providers,
                            agentId: agent.id,
                          )
                        : PaperInkAgentEditPage(
                            agent: providers.resolveAgent(agent.id),
                            providers: providers,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('编辑'));
  }

  OxAgentSummary reopen() {
    final fresh = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..restoreFromDisk();
    addTearDown(fresh.dispose);
    return fresh.resolveAgent(agent.id);
  }

  Finder getModelField() => find.bySemanticsLabel('默认模型');
  Finder search() => find.descendant(
    of: find.byWidgetPredicate((w) => w is OxTextField && w.hint == '搜索模型'),
    matching: find.byType(TextField),
  );

  testWidgets('资料首屏显示身份和实际模型，头像面板返回后姓名不重新聚焦', (tester) async {
    await open(tester, catalog: true);
    expect(find.text(alternative), findsNothing);
    expect(find.text('基础系统提示词'), findsNothing);
    expect(find.text('人物设定'), findsNothing);
    expect(find.text('写作风格'), findsNothing);
    expect(tester.getSemantics(getModelField()).value, selected);
    final avatar = find.bySemanticsLabel('更换头像');
    expect(avatar, findsOneWidget);
    expect(tester.getSemantics(avatar).flagsCollection.isButton, isTrue);
    expect(
      tester
          .getSemantics(avatar)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    expect(tester.getSize(avatar).shortestSide, greaterThanOrEqualTo(48));
    final input = find.byType(EditableText).first;
    await tester.enterText(input, '目录编辑');
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
    await tap(tester, avatar);
    expect(find.text('设置智能体头像'), findsOneWidget);
    expect(find.text('从相册选择图片'), findsOneWidget);
    await tap(tester, find.text('使用此头像'));
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);
    expect(find.text('目录编辑'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('带状态栏的手机上模型首行从列表顶部排列', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 48);
    await open(tester, catalog: true);
    await tap(tester, getModelField());
    final list = find.descendant(
      of: find.byType(OxModalControllers),
      matching: find.byType(ListView),
    );
    final first = find.ancestor(
      of: find.text(followDefault),
      matching: find.byType(OxListTile),
    );
    expect(tester.getTopLeft(first).dy, closeTo(tester.getTopLeft(list).dy, 1));
  });

  testWidgets('选择模型后保存对应 Provider，切换应用默认值时保留绑定', (tester) async {
    const other = OxProviderConfig(
      id: 'collection-provider',
      name: 'Collection',
      endpoint: 'http://127.0.0.1:8124/v1',
      models: ['collection-preview', 'collection-default'],
      selectedModel: 'collection-default',
    );
    providers.upsertProvider(other);
    await open(tester, catalog: true);
    await tap(tester, find.bySemanticsLabel('Provider'));
    await tap(tester, find.text(other.name));
    await tap(tester, getModelField());
    expect(find.text(followDefault), findsNothing);
    expect(
      find.text('跟随默认 · collection-default').hitTestable(),
      findsOneWidget,
    );
    await tap(tester, find.text('collection-preview'));
    providers.setActiveProvider('catalog-provider');
    await tester.pumpAndSettle();
    await tap(tester, find.text('保存'));
    final stored = reopen();
    expect(stored.providerId, other.id);
    expect(stored.model, 'collection-preview');
    expect(stored.systemPrompt, agent.systemPrompt);
  });

  testWidgets('大字模式按模型 ID 搜索、返回与保存，支持跟随默认', (tester) async {
    await open(tester, scale: 2, catalog: true);
    await tap(tester, getModelField());
    final checked = tester.getSemantics(
      find.widgetWithText(OxListTile, selected).last,
    );
    expect(checked.flagsCollection.isSelected, Tristate.isTrue);
    expect(find.text(alternative), findsNothing);
    final choices = find.descendant(
      of: find.byType(OxModalControllers),
      matching: find.byType(ListView),
    );
    final scroller = find.descendant(
      of: choices,
      matching: find.byType(Scrollable),
    );
    final middle = find.text('press/Catalog-Complete-18');
    await tester.scrollUntilVisible(middle, 180, scrollable: scroller);
    await tester.pumpAndSettle();
    expect(middle.hitTestable(), findsOneWidget);
    await tester.enterText(search(), '找不到的模型');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的模型'), findsOneWidget);
    await tap(tester, find.bySemanticsLabel('关闭面板'));
    expect(tester.getSemantics(getModelField()).value, selected);

    await tap(tester, getModelField());
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    await tester.enterText(search(), 'CATALOG-COMPLETE-299');
    await tester.pumpAndSettle();
    expect(find.text(alternative).hitTestable(), findsOneWidget);
    await tap(tester, find.text(alternative));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.getSemantics(getModelField()).value, alternative);
    expect(reopen().model, selected);
    await tap(tester, find.text('保存'));
    expect(reopen().model, alternative);
    await tap(tester, find.text('编辑'));
    await tap(tester, getModelField());
    await tap(tester, find.text(followDefault));
    await tap(tester, find.bySemanticsLabel('返回'));
    expect(reopen().model, alternative);
    await tap(tester, find.text('编辑'));
    await tap(tester, getModelField());
    await tap(tester, find.text(followDefault));
    await tap(tester, find.text('保存'));
    expect(reopen().model, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('大字编辑风格可取消，保存后预览显示生效指令', (tester) async {
    await open(tester, scale: 1.8, persona: true);
    Future<void> option(OxWritingStyle style, String text) => tap(
      tester,
      find.descendant(
        of: find.byKey(ValueKey(style.key)),
        matching: find.text(text),
      ),
    );
    await tap(tester, find.text('写作风格'));
    await option(OxWritingStyle.lowInfo, '强');
    await tap(tester, find.text('取消'));
    expect(reopen().promptModules, isEmpty);
    await tap(tester, find.text('写作风格'));
    await option(OxWritingStyle.lowInfo, '强');
    await option(OxWritingStyle.highInfo, '强');
    expect(find.text(OxWritingStyle.densityNote), findsOneWidget);
    await tap(tester, find.text('保存风格'));
    expect(OxPromptModule.writingLevels(reopen().promptModules), {
      OxWritingStyle.lowInfo: OxStyleLevel.strong,
      OxWritingStyle.highInfo: OxStyleLevel.strong,
    });
    await tap(tester, find.text('预览'));
    expect(find.text(OxWritingStyle.densityNote), findsOneWidget);
    final output = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    expect(output, contains(OxWritingStyle.lowInfo.medium));
    expect(output, contains(OxWritingStyle.highInfo.medium));
    expect(tester.takeException(), isNull);
  });

  Finder input(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is OxTextField && w.label == label),
    matching: find.byType(TextField),
  );

  testWidgets('正文预览使用预算，关闭保留原文，旧窗口不会覆盖较新的正文', (tester) async {
    final original = OxPromptModule.persona(
      title: '馆藏索引',
      content: '甲乙丙丁{{missing}}',
    );
    await providers.saveAgentPromptModule(agent.id, original);
    await open(tester, scale: 1.7, persona: true);
    Future<void> changeBudget() async {
      await tap(tester, find.text('馆藏索引'));
      await tap(tester, find.text('模块选项'));
      final field = input('正文 token 预算');
      await tester.ensureVisible(field);
      await tester.enterText(field, '2');
      await tester.pumpAndSettle();
    }

    await changeBudget();
    await tap(tester, find.text('预览正文'));
    expect(find.textContaining('未提供 {{missing}}'), findsOneWidget);
    expect(find.textContaining('按 2 的预算'), findsOneWidget);
    final preview = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    expect(preview, equals('甲乙'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(reopen().promptModules.single.tokenBudget, 0);

    await changeBudget();
    await tester.runAsync(
      () => providers.saveAgentPromptModule(
        agent.id,
        original.copyWith(content: '书目修订'),
      ),
    );
    await tap(tester, find.text('保存模块'));
    expect(reopen().promptModules.single.content, '书目修订');
    expect(reopen().promptModules.single.tokenBudget, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await changeBudget();
    await tap(tester, find.text('保存模块'));
    final saved = reopen().promptModules.single;
    expect(saved.content, '书目修订');
    expect(saved.tokenBudget, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('人设模板可以改名和调整正文，保存后在同一 Agent 的指令中生效', (tester) async {
    await open(tester, persona: true);
    await tap(tester, find.text('添加模块'));
    await tap(tester, find.text('回复风格'));
    final name = input('模块名称');
    final body = input('提示词内容');
    expect(tester.widget<TextField>(name).controller!.text, '回复风格');
    expect(tester.widget<TextField>(body).controller!.text.trim(), isNotEmpty);
    await tester.enterText(name, '索引格式');
    await tester.enterText(body, '将页码写在条目末尾。');
    expect(reopen().promptModules, isEmpty);
    await tap(tester, find.text('保存模块'));
    final saved = reopen();
    expect(saved.systemPrompt, agent.systemPrompt);
    expect(saved.promptModules.single.title, '索引格式');
    expect(saved.promptModules.single.content, '将页码写在条目末尾。');
    expect(providers.composeModularSystemPrompt(saved), contains('将页码写在条目末尾。'));
  });
}
