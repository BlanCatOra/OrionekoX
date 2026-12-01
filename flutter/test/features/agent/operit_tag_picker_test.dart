import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

import '../../data_migration/synthetic_keyed_vault.dart';
import '../chat/reply_split_page_test.dart' show wrap;

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

const tag = {
  'name': '校订条目',
  'description': '参考手册',
  'tagType': '资料',
  'promptContent': 'TAG {{char}} TAG_TAIL',
};
const extras = {'name': '未选择的条目', 'promptContent': 'UNSELECTED_TAG'};
const library = {
  '__operit_preferences_schema_version': 2,
  'record_note': tag,
  'record_extra': extras,
};
const picker = MethodChannel('orionekox/file_picker');

Finder field(String name) => find.descendant(
  of: find.widgetWithText(OxTextField, name),
  matching: find.byType(EditableText),
);
Future<void> tap(WidgetTester tester, String label) async {
  final item = find.text(label).last;
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 160 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
  expect(ready(), isTrue);
  await tester.pumpAndSettle();
}

Future<(OxAppProviders, OxPersistenceService, List<String>)> fixture(
  WidgetTester tester,
) async {
  final dir = Directory.systemTemp.createTempSync('ox-tag-import-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final disk = OxPersistenceService(
    filePath: '${dir.path}/state.json',
    vaultClient: SyntheticKeyedVault(),
  );
  final app = OxAppProviders(persistence: disk);
  addTearDown(app.dispose);
  final server = (await tester.runAsync(
    () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  ))!;
  addTearDown(() => server.close(force: true));
  final requests = <String>[];
  await tester.runAsync(() async {
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      final system = (body['messages'] as List)
          .where((m) => m['role'] == 'system')
          .map((m) => m['content'])
          .join('\n');
      requests.add(system);
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"完成"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
  });
  await tester.runAsync(
    () => app.saveProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['sample'],
        selectedModel: 'sample',
        apiKey: 'example-only',
      ),
    ),
  );
  for (final (id, name) in [('a', 'Aster'), ('b', 'Birch')]) {
    app.upsertAgent(
      OxAgentSummary(id: id, name: name, providerId: 'local', model: 'sample'),
    );
  }
  return (app, disk, requests);
}

Future<String> sendFromChat(
  WidgetTester tester,
  OxAppProviders providers,
  OxChatRuntimeController runtime,
  List<String> requests,
) async {
  final index = requests.length;
  await tester.pumpWidget(
    wrap(
      ChatWorkbenchPage(
        providers: providers,
        runtime: runtime,
        showTopBar: false,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(EditableText), '记录');
  await tester.pump();
  await tester.tap(find.bySemanticsLabel('发送'));
  await waitFor(
    tester,
    () =>
        requests.length > index &&
        runtime.messages.last.deliveryState == 'sent',
  );
  return requests.last;
}

void main() {
  _HttpBinding();
  test('同一标签在共享库和嵌入角色中去重，冲突和超限文件保留明确结果', () {
    final entry = {...tag, 'id': 'note'};
    final root = {
      'characterCards': [
        {
          'name': '标签载体',
          'characterSetting': 'ROLE_ONLY',
          'attachedTags': [entry],
        },
      ],
      'promptTags': [entry],
    };
    final modules = OxOperitRoleImporter.parsePromptTags(jsonEncode(root));
    expect(modules.single.id, 'operit_tag_note');
    expect(modules.single.content, tag['promptContent']);
    expect(
      OxOperitRoleImporter.parsePromptTags('\uFEFF${jsonEncode(library)}'),
      hasLength(2),
    );
    root['promptTags'] = [
      {...entry, 'promptContent': '不同版本'},
    ];
    expect(
      () => OxOperitRoleImporter.parsePromptTags(jsonEncode(root)),
      throwsFormatException,
    );
    expect(
      () => OxOperitRoleImporter.parsePromptTags('{"api_key":"ignored"}'),
      throwsFormatException,
    );
    expect(
      () => OxOperitRoleImporter.parsePromptTags('x' * (4 * 1024 * 1024 + 1)),
      throwsFormatException,
    );
  });

  testWidgets('人设页按需导入单个标签，保留草稿、预算和目标 Agent，真实发送随启停变化', (tester) async {
    final (app, disk, requests) = await fixture(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    Object? selected;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'openWorkspaceText');
      return selected;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await tester.pumpWidget(
      wrap(PersonaEditorPage(providers: app, agentId: 'a')),
    );
    await tap(tester, '添加模块');
    await tester.enterText(field('模块名称'), '原草稿');
    await tap(tester, '从 Operit 标签导入');
    expect(tester.widget<EditableText>(field('模块名称')).controller.text, '原草稿');
    selected = {
      'name': 'tags.preferences.json',
      'bytes': utf8.encode('\uFEFF${jsonEncode(library)}'),
    };
    Future<void> choose() async {
      await tap(tester, '从 Operit 标签导入');
      await tester.enterText(find.byType(EditableText).last, '校订');
      await tester.pumpAndSettle();
      expect(find.text('未选择的条目'), findsNothing);
      await tap(tester, '校订条目');
    }

    await choose();
    await tap(tester, '取消');
    expect(tester.widget<EditableText>(field('模块名称')).controller.text, '原草稿');
    await choose();
    await tap(tester, '替换草稿');
    await tap(tester, '模块选项');
    expect(tester.widget<EditableText>(field('模块说明')).controller.text, '参考手册');
    expect(
      tester.widget<EditableText>(field('提示词内容')).controller.text,
      tag['promptContent'],
    );
    expect(app.resolveAgent('a').promptModules, isEmpty);
    await tester.enterText(field('正文 token 预算'), '3');
    await tester.enterText(field('提示词内容'), 'NOTE');
    await tap(tester, '选择变量');
    expect(find.text('{{assistant_name}}'), findsNothing);
    await tap(tester, '{{char}}');
    final withVariable = tester
        .widget<EditableText>(field('提示词内容'))
        .controller
        .text;
    expect(withVariable, 'NOTE {{char}}');
    await tester.enterText(field('提示词内容'), '$withVariable TRAILING_WORDS');
    final off = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '保存后启用',
    );
    await tester.ensureVisible(off);
    await tester.tap(off);
    await tester.pumpAndSettle();
    await tap(tester, '保存模块');
    await waitFor(tester, () => app.resolveAgent('a').promptModules.isNotEmpty);
    final module = app.resolveAgent('a').promptModules.single;
    expect(
      (module.id, module.category, module.tokenBudget, module.enabled),
      ('operit_tag_note', '资料', 3, false),
    );
    expect(app.resolveAgent('b').promptModules, isEmpty);
    await tap(tester, '添加模块');
    await tap(tester, '从 Operit 标签导入');
    expect(find.text('已添加 · 资料'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(cold.dispose);
    final runtime = OxChatRuntimeController(
      appProviders: cold,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    runtime.createSession('编目', agentId: 'a');
    Future<String> send() => sendFromChat(tester, cold, runtime, requests);

    expect(await send(), isNot(contains('NOTE Aster')));
    await tester.pumpWidget(
      wrap(PersonaEditorPage(providers: cold, agentId: 'a')),
    );
    await tester.pumpAndSettle();
    final enable = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '启用 校订条目',
    );
    await tester.ensureVisible(enable);
    await tester.tap(enable);
    await waitFor(
      tester,
      () => cold.resolveAgent('a').promptModules.single.enabled,
    );
    final enabled = await send();
    expect(enabled, contains('NOTE Aster'));
    expect(enabled, isNot(contains('TRAILING_WORDS')));
    expect(enabled, isNot(contains('UNSELECTED_TAG')));
    runtime.createSession('另一本', agentId: 'b');
    expect(await send(), isNot(contains('NOTE Aster')));
    expect(cold.promptModules.any((m) => m.id == module.id), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('组合角色包按绑定顺序选用多个标签，独立预算与开关用于下次对话', (tester) async {
    final (app, disk, requests) = await fixture(tester);
    const original = OxPromptModule(
      id: 'operit_tag_saved',
      title: '本地版本',
      category: '资料',
      content: 'LOCAL_EDIT',
      enabled: false,
      tokenBudget: 9,
    );
    await tester.runAsync(() => app.addAgentPromptModule('a', original));
    final bundle = {
      'characterCards': [
        {
          'name': '组合角色',
          'characterSetting': 'PRIVATE_ROLE',
          'marks': 'PRIVATE_NOTE',
          'attachedTagIds': ['first', 'second', 'off', 'saved'],
        },
      ],
      'promptTags': [
        {'id': 'off', 'name': '归档', 'promptContent': 'INACTIVE_BODY'},
        {'id': 'second', 'name': '复核', 'promptContent': 'SECOND {{char}}'},
        {'id': 'saved', 'name': '原包版本', 'promptContent': 'SOURCE_REVISION'},
        {'id': 'ignore', 'name': '排版', 'promptContent': 'UNSELECTED_BODY'},
        {
          'id': 'first',
          'name': '编目',
          'description': '第一步骤',
          'promptContent': 'FIRST123 BUDGET_TAIL',
        },
      ],
      'privateSettings': 'PRIVATE_SETTING',
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      picker,
      (call) async => {
        'name': 'collection.json',
        'bytes': utf8.encode(jsonEncode(bundle)),
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await tester.pumpWidget(
      wrap(PersonaEditorPage(providers: app, agentId: 'a')),
    );
    await tap(tester, '添加模块');
    await tester.enterText(field('模块名称'), '保留的草稿');
    await tap(tester, '从 Operit 标签导入');
    await tap(tester, '多选');
    await tap(tester, '复核');
    final previous = app.currentAgentId;
    app.setChatSelection('换到新会话', 'b');
    app.setChatSelection('', previous);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OxButton>(find.widgetWithText(OxButton, '导入所选（1）'))
          .onPressed,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      app.resolveAgent('a').promptModules.single.content,
      original.content,
    );
    expect(tester.widget<EditableText>(field('模块名称')).controller.text, '保留的草稿');

    await tap(tester, '从 Operit 标签导入');
    await tap(tester, '多选');
    await tap(tester, '复核');
    Future<void> options(String title) async {
      final button = find.byWidgetPredicate(
        (w) => w is OxIconButton && w.semanticLabel == '预览与设置 $title',
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await options('编目');
    expect(find.text('FIRST123 BUDGET_TAIL'), findsOneWidget);
    await tester.enterText(field('模块正文预算').last, '-1');
    await tap(tester, '选用此标签');
    expect(find.textContaining('请输入非负整数预算'), findsOneWidget);
    await tester.enterText(field('模块正文预算').last, '2');
    await tap(tester, '选用此标签');
    await options('归档');
    final enabled = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '导入后启用',
    );
    await tester.ensureVisible(enabled);
    await tester.tap(enabled);
    await tester.pumpAndSettle();
    await tap(tester, '选用此标签');
    await tester.enterText(find.byType(EditableText).last, '复核');
    await tester.pumpAndSettle();
    await tap(tester, '导入所选（3）');
    await waitFor(
      tester,
      () => app.resolveAgent('a').promptModules.length == 4,
    );
    expect(tester.widget<EditableText>(field('模块名称')).controller.text, '保留的草稿');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(cold.dispose);
    final modules = cold.resolveAgent('a').promptModules;
    expect(modules.map((m) => (m.id, m.enabled, m.tokenBudget)), [
      ('operit_tag_saved', false, 9),
      ('operit_tag_first', true, 2),
      ('operit_tag_second', true, 0),
      ('operit_tag_off', false, 0),
    ]);
    expect(modules.first.content, original.content);
    expect(cold.resolveAgent('b').promptModules, isEmpty);
    final runtime = OxChatRuntimeController(
      appProviders: cold,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    runtime.createSession('角色包', agentId: 'a');
    final wire = await sendFromChat(tester, cold, runtime, requests);
    expect(wire, contains('FIRST123'));
    expect(wire.indexOf('SECOND Aster'), greaterThan(wire.indexOf('FIRST123')));
    for (final private in [
      'BUDGET_TAIL',
      'INACTIVE_BODY',
      'SOURCE_REVISION',
      'UNSELECTED_BODY',
      'PRIVATE_ROLE',
      'PRIVATE_NOTE',
      'PRIVATE_SETTING',
      'LOCAL_EDIT',
    ]) {
      expect(wire, isNot(contains(private)));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('同 ID 并发新增只提交一次，保留已停用的本地修订', () async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final item = OxOperitRoleImporter.parsePromptTags(jsonEncode(library))
        .first;
    final edited = item.copyWith(content: '本地正文', enabled: false);
    expect(
      await Future.wait([
        app.addAgentPromptModule('ox', edited),
        app.addAgentPromptModule('ox', item),
      ]),
      [true, false],
    );
    expect(app.resolveAgent('ox').promptModules.single.content, '本地正文');
    expect(app.resolveAgent('ox').promptModules.single.enabled, isFalse);
    expect(await app.addAgentPromptModule('missing', item), isFalse);
    final extra = OxOperitRoleImporter.parsePromptTags(jsonEncode(library))
        .last;
    expect(await app.addAgentPromptModules('ox', [extra, item]), isFalse);
    expect(
      await app.addAgentPromptModules('ox', [extra], canCommit: () => false),
      isFalse,
    );
    expect(app.resolveAgent('ox').promptModules.single.content, '本地正文');
  });
}
