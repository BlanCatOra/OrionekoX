import 'dart:io';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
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
                    child: PaperInkAgentEditPage(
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
  Finder moduleFields() => find.descendant(
    of: find.byType(OxModalControllers),
    matching: find.byType(TextField),
  );

  testWidgets('手机首屏显示身份、当前模型和人设模块', (tester) async {
    await open(tester, catalog: true);
    expect(find.text(alternative), findsNothing);
    expect(find.text('基础系统提示词'), findsNothing);
    expect(find.text('人物设定'), findsOneWidget);
    expect(find.text('添加').hitTestable(), findsOneWidget);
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
    await tap(tester, avatar);
    expect(find.text('设置智能体头像'), findsOneWidget);
    expect(find.text('从相册选择图片'), findsOneWidget);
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

  testWidgets('大字编辑风格可取消，冲突降档显示在草稿预览，保存后重启可恢复', (tester) async {
    await open(tester, scale: 1.8);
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
    expect(reopen().promptModules, isEmpty);
    await tap(tester, find.text('预览'));
    expect(find.text(OxWritingStyle.densityNote), findsOneWidget);
    final output = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    expect(output, contains(OxWritingStyle.lowInfo.medium));
    expect(output, contains(OxWritingStyle.highInfo.medium));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('保存'));
    final levels = OxPromptModule.writingLevels(reopen().promptModules);
    expect(levels, {
      OxWritingStyle.lowInfo: OxStyleLevel.strong,
      OxWritingStyle.highInfo: OxStyleLevel.strong,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('草稿预览显示预算和缺值，返回编辑后才决定是否保存', (tester) async {
    final original = OxPromptModule.persona(
      title: '馆藏索引',
      content: '甲乙丙丁{{missing}}',
    );
    await providers.saveAgentPromptModule(agent.id, original);
    await open(tester, scale: 1.7);
    Future<void> changeBudget() async {
      await tap(tester, find.text('馆藏索引'));
      await tester.enterText(moduleFields().at(2), '2');
      await tap(tester, find.text('保存模块'));
    }

    await changeBudget();
    await tap(tester, find.text('预览'));
    expect(find.textContaining('未提供 {{missing}}'), findsOneWidget);
    expect(find.textContaining('按 2 的预算'), findsOneWidget);
    final body = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    expect(body, contains('## 馆藏索引\n甲乙'));
    expect(body, isNot(contains('甲乙丙')));
    expect(reopen().promptModules.single.tokenBudget, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.bySemanticsLabel('返回'));
    expect(reopen().promptModules.single.tokenBudget, 0);
    await tap(tester, find.text('编辑'));
    await changeBudget();
    await tester.runAsync(
      () => providers.saveAgentPromptModule(
        agent.id,
        original.copyWith(content: '书目修订'),
      ),
    );
    await tap(tester, find.text('保存'));
    final saved = reopen().promptModules.singleWhere((m) => m.id == original.id);
    expect(saved.tokenBudget, 2);
    expect(saved.content, '书目修订');
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换人设预设更新名称和正文，保存后可作为指令使用', (tester) async {
    await open(tester);
    await tap(tester, find.text('添加'));
    await tap(tester, find.text('性格特质'));
    final before = tester
        .widget<TextField>(moduleFields().at(1))
        .controller!
        .text;
    await tap(tester, find.text('表达风格'));
    final body = tester
        .widget<TextField>(moduleFields().at(1))
        .controller!
        .text;
    expect(body, isNot(equals(before)));
    expect(body, isNot(contains('例如')));
    expect(body.trim(), isNotEmpty);
    await tap(tester, find.text('保存模块'));
    await tap(tester, find.text('保存'));
    final saved = reopen();
    expect(saved.promptModules.first.content, agent.systemPrompt);
    expect(saved.promptModules.last.title, '表达风格');
    expect(saved.promptModules.last.content, body);
    expect(providers.composeModularSystemPrompt(saved), contains(body));
  });

  testWidgets('切换预设保留手工编辑的名称与正文', (tester) async {
    await open(tester);
    await tap(tester, find.text('添加'));
    await tap(tester, find.text('性格特质'));
    await tester.enterText(moduleFields().at(1), '将页码写在条目末尾。');
    await tap(tester, find.text('表达风格'));
    expect(
      tester.widget<TextField>(moduleFields().first).controller!.text,
      '表达风格',
    );
    await tester.enterText(moduleFields().first, '索引格式');
    await tap(tester, find.text('陪伴语气'));
    expect(
      tester.widget<TextField>(moduleFields().first).controller!.text,
      '索引格式',
    );
    expect(
      tester.widget<TextField>(moduleFields().at(1)).controller!.text,
      '将页码写在条目末尾。',
    );
    await tap(tester, find.text('保存模块'));
    await tap(tester, find.text('保存'));
    expect(reopen().promptModules.last.content, '将页码写在条目末尾。');
  });
}
