import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_edit_variants_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';

class _ProfileStorage extends OxPersistenceService {
  _ProfileStorage({required super.filePath});

  bool rejectNext = false;
  Completer<void>? nextWrite;

  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) async {
    if (rejectNext) {
      rejectNext = false;
      throw const FileSystemException('写盘失败');
    }
    final write = nextWrite;
    nextWrite = null;
    if (write != null) await write.future;
    await super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

void main() {
  const legacy = '  整理馆藏。\n\n## 旧目录\n逐项登记。\n';
  const imported = OxPromptModule(
    id: 'catalog_rule',
    title: '目录顺序',
    category: 'FUNCTION',
    content: '按藏品编号排序。',
    description: '导入的索引规则。',
  );
  const source = OxAgentSummary(
    id: 'catalog',
    name: '目录助手',
    systemPrompt: legacy,
    promptModules: [imported],
    model: 'library-model',
    temperature: 1.35,
  );
  late Directory dir;
  late _ProfileStorage storage;
  late OxAppProviders state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox_agent_profile_');
    storage = _ProfileStorage(filePath: '${dir.path}/state.json');
    state = OxAppProviders(persistence: storage)
      ..upsertAgent(source)
      ..setAgent(source.id);
  });

  tearDown(() {
    state.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1500);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(controller: state.themeController, child: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    expect(finder, findsOneWidget);
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder moduleSwitch(String title) =>
      find.byWidgetPredicate((w) => w is OxSwitch && w.semanticLabel == title);

  OxPromptModule module(OxAgentSummary agent, String id) =>
      agent.promptModules.singleWhere((item) => item.id == id);

  OxAppProviders reopen() {
    final fresh = OxAppProviders(
      persistence: OxPersistenceService(filePath: storage.filePath),
    )..restoreFromDisk();
    addTearDown(fresh.dispose);
    return fresh;
  }

  Future<void> openPersona(WidgetTester tester) async {
    await pump(tester, AgentWorkspacePage(providers: state));
    final card = find.widgetWithText(OxCard, source.name).first;
    await tap(tester, find.descendant(of: card, matching: find.text('配置')));
    await tap(tester, find.text('人设与资料'));
  }

  testWidgets('工作区停用和恢复模块，保留原始人物设定与 Markdown', (tester) async {
    await openPersona(tester);
    expect(find.text('人物设定'), findsOneWidget);
    expect(moduleSwitch('启用 旧目录'), findsNothing);
    await tap(tester, moduleSwitch('启用 ${imported.title}'));

    final fresh = reopen();
    var agent = fresh.resolveAgent(source.id);
    expect(agent.systemPrompt, legacy);
    expect(agent.promptModules, hasLength(1));
    expect(
      module(agent, imported.id).toJson(),
      imported.copyWith(enabled: false).toJson(),
    );
    expect(
      fresh.composeModularSystemPrompt(agent),
      isNot(contains(imported.content)),
    );
    expect(fresh.promptModules.any((m) => m.id == imported.id), isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await pump(tester, PersonaEditorPage(providers: fresh, agentId: source.id));
    final switcher = moduleSwitch('启用 ${imported.title}');
    expect(tester.widget<OxSwitch>(switcher).value, isFalse);
    await tap(tester, switcher);
    await tap(tester, find.text('预览'));
    agent = fresh.resolveAgent(source.id);
    final preview = fresh.composeModularSystemPrompt(agent);
    expect(preview.split(imported.content), hasLength(2));
    expect(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == preview),
      findsOneWidget,
    );
    expect(
      module(reopen().resolveAgent(source.id), imported.id).enabled,
      isTrue,
    );
  });

  testWidgets('人设与资料新增模块，返回未保存的修改不覆盖已启用版本', (tester) async {
    await openPersona(tester);
    await tap(tester, find.text('添加模块'));
    await tap(tester, find.text('新建空白模块'));
    Finder field(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is OxTextField && w.label == label),
      matching: find.byType(TextField),
    );
    await tester.enterText(field('模块名称'), '摘要格式');
    await tester.enterText(field('提示词内容'), '{{assistant_name}} 使用三行摘要。');
    expect(state.resolveAgent(source.id).promptModules, hasLength(1));
    await tap(tester, find.text('保存模块'));

    final updated = reopen().resolveAgent(source.id);
    expect(updated.systemPrompt, legacy);
    expect(module(updated, imported.id).toJson(), imported.toJson());
    final saved = updated.promptModules.singleWhere((m) => m.title == '摘要格式');
    expect(saved.content, '{{assistant_name}} 使用三行摘要。');
    expect(state.composeModularSystemPrompt(updated), contains('目录助手 使用三行摘要。'));
    await tap(tester, find.text('摘要格式'));
    await tester.enterText(field('提示词内容'), '未保存的正文');
    await tap(tester, find.bySemanticsLabel('关闭面板'));
    expect(
      module(reopen().resolveAgent(source.id), saved.id).toJson(),
      saved.toJson(),
    );
  });

  testWidgets('人物设定写盘失败保留草稿，重试后以原有位置组装', (tester) async {
    await openPersona(tester);
    await tap(tester, find.text('人物设定'));
    final editor = find.descendant(
      of: find.byWidgetPredicate((w) => w is OxTextField && w.label == '正文'),
      matching: find.byType(TextField),
    );
    const newText = '按原文编号整理材料。';
    await tester.enterText(editor, newText);
    storage.rejectNext = true;
    await tap(tester, find.text('保存'));
    expect(tester.widget<TextField>(editor).controller!.text, newText);
    expect(reopen().resolveAgent(source.id).systemPrompt, legacy);

    await tap(tester, find.text('保存'));
    final saved = reopen().resolveAgent(source.id);
    expect(saved.systemPrompt, newText);
    expect(saved.promptModules.single.toJson(), imported.toJson());
    final originalPrompt = state.composeModularSystemPrompt(
      saved.copyWith(systemPrompt: legacy),
    );
    expect(
      state.composeModularSystemPrompt(saved),
      originalPrompt.replaceFirst(legacy.trim(), newText),
    );
  });

  for (final variant in [('深色玻璃', '保存'), ('深色终端', 'COMMIT')]) {
    testWidgets('${variant.$1} 清空基础提示并保留专用模块与模型参数', (tester) async {
      await pump(
        tester,
        AgentEditVariantsPage(providers: state, agentId: source.id),
      );
      await tap(tester, find.text(variant.$1));
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == legacy,
      );
      await tester.enterText(field, '');
      await tap(tester, find.text(variant.$2));

      final saved = reopen().resolveAgent(source.id);
      expect(saved.systemPrompt, isEmpty);
      expect(saved.promptModules.single.toJson(), imported.toJson());
      expect(saved.model, source.model);
      expect(saved.temperature, source.temperature);

      await tap(tester, find.text(variant.$1));
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller?.text,
        '',
      );
    });
  }

  test('编辑期间独立保存的模块和配置保留在已确认写入中', () async {
    const extra = OxPromptModule(
      id: 'tags',
      title: '行内标签',
      category: '资料',
      content: '标明馆藏地。',
    );
    final updated = imported.copyWith(content: '按年代排序。', description: '书目规则。');
    await state.saveAgentPromptModule(source.id, updated);
    await state.saveAgentPromptModule(source.id, extra);
    await state.saveAgent(
      state.resolveAgent(source.id).copyWith(model: 'alternate'),
    );
    final edited = source.copyWith(
      promptModules: [imported.copyWith(enabled: false)],
    );
    final write = Completer<void>();
    storage.nextWrite = write;
    final pending = state.saveAgentProfile(source, edited);
    state.upsertAgent(state.resolveAgent(source.id).copyWith(maxTokens: 2048));
    write.complete();
    expect(await pending, isTrue);
    final fresh = reopen().resolveAgent(source.id);
    expect(fresh.model, 'alternate');
    expect(fresh.maxTokens, 2048);
    expect(
      fresh.promptModules.first.toJson(),
      updated.copyWith(enabled: false).toJson(),
    );
    expect(fresh.promptModules.last.toJson(), extra.toJson());
  });
}
