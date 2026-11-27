import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';

const _picker = MethodChannel('orionekox/file_picker');
const _local = OxPromptProfiles(
  profiles: [
    OxPromptProfile(id: 'catalog', name: '本地校订', version: 3),
    OxPromptProfile(id: 'extra', name: '本地后备'),
  ],
  rules: [OxProfileRule(profileId: 'extra')],
);

OxPromptProfiles _catalog() => const OxPromptProfiles().importText(
  File('test/fixtures/prompt_profiles/catalog-v3.json').readAsStringSync(),
);

Future<void> _enter(WidgetTester tester, OxAppProviders app, String id) async {
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(1.5)),
        child: OxThemeHost(controller: app.themeController, child: child!),
      ),
      home: PersonaEditorPage(providers: app, agentId: id),
    ),
  );
  await tester.pumpAndSettle();
  await _tap(tester, '高级提示词配置');
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _profileMenu(WidgetTester tester, String name) async {
  final target = find.byWidgetPredicate(
    (w) => w is OxIconButton && w.semanticLabel == '$name的配置操作',
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  late File document;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-profile-doc-');
    document = File('${dir.path}/校订.json');
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(_picker, null);
    dir.deleteSync(recursive: true);
  });

  testWidgets('两份资料从人设页导出未存草稿，确认文件还原后保存并冷开', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 940);
    addTearDown(tester.view.reset);
    final source = OxAppProviders();
    addTearDown(source.dispose);
    source.upsertProvider(
      const OxProviderConfig(
        id: 'local',
        name: '本机服务',
        endpoint: 'http://127.0.0.1/private-endpoint',
        models: ['catalog-A'],
        selectedModel: 'catalog-A',
        apiKey: 'synthetic-credential-only',
      ),
    );
    final original = _catalog();
    source.upsertAgent(
      OxAgentSummary(
        id: 'a',
        name: '资料来源',
        systemPrompt: '原资料私有人设',
        providerId: 'local',
        disabledTools: const {'tool-private-denial'},
        promptProfiles: original,
      ),
    );
    final disk = OxPersistenceService(filePath: '${dir.path}/destination.json');
    final target = OxAppProviders(persistence: disk);
    addTearDown(target.dispose);
    target.upsertAgent(
      const OxAgentSummary(
        id: 'b',
        name: '新编目员',
        systemPrompt: '目标私有人设',
        disabledTools: {'target-local-tool'},
        promptProfiles: _local,
      ),
    );
    target.upsertAgent(
      const OxAgentSummary(id: 'other', name: '另一人', promptProfiles: _local),
    );

    var cancel = true, fail = false, commits = 0;
    messenger.setMockMethodCallHandler(_picker, (call) async {
      switch (call.method) {
        case 'saveFile':
          expect(
            call.arguments['suggestedName'],
            'orionekox-prompt-profiles.json',
          );
          return cancel ? null : document.path;
        case 'commitPreparedFile':
          if (fail) throw PlatformException(code: 'WRITE_FAILED');
          File(call.arguments['stagedPath'] as String)
              .renameSync(call.arguments['path'] as String);
          commits++;
          return null;
        case 'pickFiles':
          expect(call.arguments['allowMultiple'], false);
          return [document.path];
        default:
          throw TestFailure('Unexpected document action ${call.method}');
      }
    });

    await _enter(tester, source, 'a');
    await _profileMenu(tester, '馆藏编目');
    await _tap(tester, '设为后备');
    for (final label in ['使用匹配规则', '允许请求附带召回摘要']) {
      final control = find.byWidgetPredicate(
        (w) => w is OxSwitch && w.semanticLabel == label,
      );
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }
    document.writeAsStringSync('原文件');
    await _tap(tester, '导出 JSON');
    expect(document.readAsStringSync(), '原文件');
    cancel = false;
    fail = true;
    await _tap(tester, '导出 JSON');
    await _wait(
      tester,
      () => find.textContaining('导出失败').evaluate().isNotEmpty,
    );
    expect(document.readAsStringSync(), '原文件');
    fail = false;
    await _tap(tester, '导出 JSON');
    await _wait(tester, () => commits == 1);
    final exported = document.readAsStringSync();
    final expected = original
        .setFallback('catalog')
        .change(enabled: true, includeRecall: true);
    expect(jsonDecode(exported), expected.toJson());
    for (final private in [
      '原资料私有人设',
      'tool-private-denial',
      'synthetic-credential-only',
      'private-endpoint',
    ]) {
      expect(exported, isNot(contains(private)));
    }
    expect(source.resolveAgent('a').promptProfiles.toJson(), original.toJson());

    await _enter(tester, target, 'b');
    Future<void> pickBundle() async {
      await _tap(tester, '选择文件');
      await _wait(tester, () => find.text('预览配置集').evaluate().isNotEmpty);
    }

    await _tap(tester, '导入配置');
    await pickBundle();
    expect(find.text('导入到「新编目员」'), findsOneWidget);
    expect(find.textContaining('1 份配置 · 11 个块 · 1 条规则'), findsOneWidget);
    expect(find.textContaining('按导入设置，当前对话匹配「馆藏编目」'), findsOneWidget);
    await _tap(tester, '馆藏编目');
    expect(find.text('块 memory_top {{char}}'), findsOneWidget);
    expect(find.text('此 Agent 的后备 · 优先级 100'), findsOneWidget);
    await _tap(tester, '馆藏编目');
    expect(find.textContaining('与本地 v3 有冲突'), findsOneWidget);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '合并到草稿')).onPressed,
      isNull,
    );
    await _tap(tester, '取消');
    expect(target.resolveAgent('b').promptProfiles.toJson(), _local.toJson());
    await pickBundle();
    await _tap(tester, '整套还原到草稿');
    expect(find.text('本地校订'), findsNothing);
    expect(target.resolveAgent('b').promptProfiles.toJson(), _local.toJson());
    await _tap(tester, '预览匹配与请求');
    await _tap(tester, '生成预览');
    await _tap(tester, '请求上下文');
    expect(
      find.byWidgetPredicate(
        (w) => w is SelectableText && (w.data ?? '').contains('块 system 新编目员'),
      ),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, '保存');
    final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(cold.dispose);
    final restored = cold.resolveAgent('b');
    expect(restored.promptProfiles.toJson(), expected.toJson());
    expect(restored.systemPrompt, '目标私有人设');
    expect(restored.disabledTools, {'target-local-tool'});
    expect(cold.resolveAgent('other').promptProfiles.toJson(), _local.toJson());
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('粘贴完整配置集可取消、核对冲突和整套还原，保存后沿用导入开关', (tester) async {
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    app.upsertAgent(
      const OxAgentSummary(id: 'b', name: '资料室', promptProfiles: _local),
    );
    final bundle = _catalog()
        .setFallback('catalog')
        .change(enabled: true, includeRecall: true);
    final input = jsonEncode(bundle.toJson());
    await _enter(tester, app, 'b');
    await _tap(tester, '导入配置');
    final field = find.byType(EditableText).last;
    await tester.enterText(field, input);
    await _tap(tester, '应用到草稿');
    expect(find.text('导入到「资料室」'), findsOneWidget);
    expect(find.textContaining('与本地 v3 有冲突'), findsOneWidget);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '合并到草稿')).onPressed,
      isNull,
    );
    await _tap(tester, '取消');
    expect(tester.widget<EditableText>(field).controller.text, input);
    expect(app.resolveAgent('b').promptProfiles.toJson(), _local.toJson());
    await _tap(tester, '应用到草稿');
    await _tap(tester, '整套还原到草稿');
    expect(find.text('本地后备'), findsNothing);
    expect(app.resolveAgent('b').promptProfiles.toJson(), _local.toJson());
    await _tap(tester, '保存');
    final reopened = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(reopened.dispose);
    expect(reopened.resolveAgent('b').promptProfiles.toJson(), bundle.toJson());
  });

  testWidgets('按块编辑、暂停和添加指令，取消保留原版、保存后应用同一组规则', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    const profile = OxPromptProfile(
      id: 'catalog',
      name: '馆藏',
      version: 3,
      contextBudget: 800,
      blocks: [
        OxProfileBlock(key: 'system', content: '使用旧目录'),
        OxProfileBlock(
          key: 'examples',
          content: '优先旧版',
          role: 'developer',
          budget: 100,
          position: 'before_user',
        ),
        OxProfileBlock(key: 'memory_core', content: '导入原文'),
      ],
    );
    final bundle = const OxPromptProfiles(profiles: [profile])
        .setFallback('catalog')
        .change(enabled: true);
    app.upsertAgent(
      OxAgentSummary(id: 'a', name: '馆员', promptProfiles: bundle),
    );
    await _enter(tester, app, 'a');
    Future<void> write(String value) async {
      final field = find.byType(EditableText).last;
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, value);
      await tester.pumpAndSettle();
    }

    await _tap(tester, '编辑提示词');
    await write('取消的改动');
    await _tap(tester, '取消');
    await _tap(tester, '编辑提示词');
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).last)
          .controller
          .text,
      '使用旧目录',
    );
    await write('按索书号排列');
    await _tap(tester, '写作风格');
    await write('每册一行');
    await _tap(tester, '示例');
    final toggle = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '启用此块',
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await _tap(tester, '系统');
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).last)
          .controller
          .text,
      '按索书号排列',
    );
    await _tap(tester, '应用到草稿');
    expect(app.resolveAgent('a').promptProfiles.profiles.single.version, 3);
    await _tap(tester, '预览匹配与请求');
    await _tap(tester, '生成预览');
    await _tap(tester, '请求上下文');
    final request = tester
        .widget<SelectableText>(find.byType(SelectableText).last)
        .data!;
    expect(request, contains('按索书号排列'));
    expect(request, contains('每册一行'));
    expect(request, isNot(contains('优先旧版')));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, '保存');
    final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(cold.dispose);
    final saved = cold.resolveAgent('a').promptProfiles;
    expect(saved.rules.single.toJson(), bundle.rules.single.toJson());
    expect(saved.enabled, isTrue);
    final catalog = saved.profiles.single;
    expect(catalog.id, profile.id);
    expect(catalog.version, 4);
    expect(catalog.contextBudget, 800);
    final byKey = {for (final block in catalog.blocks) block.key: block};
    expect(byKey['examples']!.toJson(), {
      ...profile.blocks[1].toJson(),
      'enabled': false,
    });
    expect(byKey['memory_core']!.toJson(), profile.blocks[2].toJson());
    expect(byKey['system']!.content, '按索书号排列');
    expect(byKey['style']!.content, '每册一行');
  });

  testWidgets('从当前草稿复制配置，手动添加匹配后才改变命中', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    final disk = OxPersistenceService(filePath: '${dir.path}/copies.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    app.upsertProvider(
      const OxProviderConfig(
        id: 'local',
        name: '目录服务',
        endpoint: 'http://127.0.0.1',
        models: ['catalog-A'],
        selectedModel: 'catalog-A',
      ),
    );
    final original = _catalog().profiles.single;
    final bundle = OxPromptProfiles(
      enabled: true,
      includeRecall: true,
      profiles: [original],
      rules: const [
        OxProfileRule(profileId: 'catalog'),
        OxProfileRule(
          profileId: 'catalog',
          provider: 'local',
          providerDefault: true,
        ),
        OxProfileRule(
          profileId: 'catalog',
          provider: 'local',
          model: 'catalog-A',
          priority: 10,
        ),
      ],
    );
    app.upsertAgent(
      OxAgentSummary(
        id: 'a',
        name: '馆员',
        providerId: 'local',
        promptProfiles: bundle,
      ),
    );
    await _enter(tester, app, 'a');
    Future<void> write(String label, String text) async {
      final target = find.descendant(
        of: find.byWidgetPredicate((w) => w is OxTextField && w.label == label),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(target);
      await tester.enterText(target, text);
      await tester.pumpAndSettle();
    }

    const commands = ['添加匹配', '复制配置', '编辑 JSON', '设为后备', '移除'];
    for (final action in commands) {
      expect(find.text(action), findsNothing);
    }
    await _tap(tester, '编辑提示词');
    await write('提示词正文', '按新版索书号排列');
    await _tap(tester, '示例');
    final enabled = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '启用此块',
    );
    await tester.ensureVisible(enabled);
    await tester.pumpAndSettle();
    await tester.tap(enabled);
    await tester.pumpAndSettle();
    await _tap(tester, '应用到草稿');

    await _profileMenu(tester, '馆藏编目');
    for (final action in commands) {
      expect(find.text(action), findsOneWidget);
    }
    await _tap(tester, '复制配置');
    expect(find.text('馆藏编目 副本'), findsOneWidget);
    await write('配置名称', '取消的副本');
    await _tap(tester, '取消');
    expect(find.text('取消的副本'), findsNothing);
    expect(find.byTooltip('配置操作'), findsOneWidget);

    await _profileMenu(tester, '馆藏编目');
    await _tap(tester, '复制配置');
    await write('配置名称', '  馆藏试用  ');
    await _tap(tester, '添加');
    expect(find.text('馆藏试用'), findsOneWidget);
    expect(app.resolveAgent('a').promptProfiles.toJson(), bundle.toJson());
    await _tap(tester, '预览匹配与请求');
    await _tap(tester, '生成预览');
    expect(find.text('草稿 · 馆藏编目 · v4 · 匹配规则'), findsOneWidget);
    expect(find.text('已保存 · 馆藏编目 · v3 · 匹配规则'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await _profileMenu(tester, '馆藏试用');
    await _tap(tester, '添加匹配');
    await write('服务商 ID', 'local');
    await write('模型模式', 'catalog-A');
    await write('优先级', '1');
    await _tap(tester, '应用匹配');
    await _tap(tester, '预览匹配与请求');
    await _tap(tester, '生成预览');
    expect(find.text('草稿 · 馆藏试用 · v4 · 匹配规则'), findsOneWidget);
    expect(find.text('已保存 · 馆藏编目 · v3 · 匹配规则'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, '保存');

    final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(cold.dispose);
    final saved = cold.resolveAgent('a').promptProfiles;
    final [source, copy] = saved.profiles;
    expect(source.id, 'catalog');
    expect(copy.id, isNot(source.id));
    expect(copy.name, '馆藏试用');
    expect(copy.toJson(), {
      ...source.toJson(),
      'id': copy.id,
      'name': copy.name,
    });
    expect(copy.blocks.first.content, '按新版索书号排列');
    final example = copy.blocks.singleWhere((block) => block.key == 'examples');
    expect((example.enabled, example.budget), (false, 18));
    expect(
      saved.rules.take(3).map((r) => r.toJson()),
      bundle.rules.map((r) => r.toJson()),
    );
    final match = saved.rules.where((r) => r.profileId == copy.id).single;
    expect(
      (match.priority, match.model, match.providerDefault),
      (1, 'catalog-A', false),
    );
    expect(saved.enabled && saved.includeRecall, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('文件取消、编码、大小与并发变更均保留原草稿', (tester) async {
    final disk = OxPersistenceService(filePath: '${dir.path}/app.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    const local = OxPromptProfiles(
      profiles: [OxPromptProfile(id: 'local', name: '目标原配置')],
    );
    app.upsertAgent(
      const OxAgentSummary(id: 'b', name: '修订员', promptProfiles: local),
    );
    var cancel = true;
    messenger.setMockMethodCallHandler(_picker, (call) async {
      expect(call.method, 'pickFiles');
      return cancel ? null : [document.path];
    });
    await _enter(tester, app, 'b');
    await _tap(tester, '导入配置');
    await _tap(tester, '选择文件');
    expect(find.text('预览配置集'), findsNothing);
    cancel = false;
    document.writeAsBytesSync([0xff]);
    await _tap(tester, '选择文件');
    await _wait(
      tester,
      () => find.textContaining('UTF-8 JSON 文件').evaluate().isNotEmpty,
    );
    final oversized = document.openSync(mode: FileMode.write);
    oversized.truncateSync(OxFilePickerService.maxAttachmentBytes + 1);
    oversized.closeSync();
    await _tap(tester, '选择文件');
    expect(find.textContaining('16 MB 上限'), findsOneWidget);
    final bundle = _catalog()
        .setFallback('catalog')
        .change(enabled: true, includeRecall: true);
    document.writeAsBytesSync([
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode(jsonEncode(bundle.toJson())),
    ]);
    await _tap(tester, '选择文件');
    await _wait(tester, () => find.text('预览配置集').evaluate().isNotEmpty);
    await _tap(tester, '合并到草稿');
    expect(find.text('目标原配置'), findsOneWidget);
    expect(find.text('馆藏编目'), findsOneWidget);
    expect(
      tester
          .widget<OxSwitch>(
            find.byWidgetPredicate(
              (w) => w is OxSwitch && w.semanticLabel == '使用匹配规则',
            ),
          )
          .value,
      isFalse,
    );
    final editedElsewhere = local.setFallback('local').change(enabled: true);
    expect(await app.savePromptProfiles('b', local, editedElsewhere), isTrue);
    await _tap(tester, '保存');
    expect(find.textContaining('保存失败'), findsOneWidget);
    final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(cold.dispose);
    expect(
      cold.resolveAgent('b').promptProfiles.toJson(),
      editedElsewhere.toJson(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('完整配置从人设页对照草稿、规则、块属性和超长原文，保留冲突版本', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(510, 1040);
    addTearDown(tester.view.reset);
    final disk = OxPersistenceService(filePath: '${dir.path}/review.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    final shared = '字' * 7000;
    OxPromptProfile profile(bool incoming) => OxPromptProfile(
      id: 'shared',
      name: incoming ? '新编本' : '旧编本',
      version: incoming ? 2 : 4,
      params: {'temperature': incoming ? '0.7' : '0.1'},
      blocks: [
        OxProfileBlock(
          key: 'system',
          content: '$shared\n${incoming ? '新' : '旧'}定位词\n\n末尾定位词',
          role: incoming ? 'developer' : 'system',
          budget: incoming ? 128 : 256,
        ),
        if (!incoming) const OxProfileBlock(key: 'examples', content: '旧示例'),
        if (incoming) const OxProfileBlock(key: 'tools', content: '新工具'),
      ],
    );
    final local = OxPromptProfiles(
      profiles: [
        profile(false),
        const OxPromptProfile(id: 'local', name: '留本'),
      ],
      rules: const [
        OxProfileRule(profileId: 'shared', model: 'local-*', priority: 10),
      ],
    );
    final bundle = OxPromptProfiles(
      includeRecall: true,
      profiles: [profile(true)],
      rules: const [
        OxProfileRule(profileId: 'shared', model: 'new-*', priority: 2),
      ],
    );
    app.upsertAgent(OxAgentSummary(id: 'a', name: '校订', promptProfiles: local));
    app.upsertAgent(
      OxAgentSummary(id: 'b', name: '另一位', promptProfiles: local),
    );
    await _enter(tester, app, 'a');
    final enabled = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '使用匹配规则',
    );
    await tester.ensureVisible(enabled);
    await tester.tap(enabled);
    await tester.pumpAndSettle();
    await _tap(tester, '导入配置');
    await tester.enterText(
      find.byType(EditableText).last,
      jsonEncode(bundle.toJson()),
    );
    await _tap(tester, '应用到草稿');
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '合并到草稿')).onPressed,
      isNull,
    );
    await _tap(tester, '对照当前草稿');
    expect(find.text('合并'), findsNothing);
    expect(find.text('使用匹配规则  开启 → 关闭'), findsOneWidget);
    expect(find.text('允许请求附带召回摘要  关闭 → 开启'), findsOneWidget);
    expect(find.text('移除 · local'), findsOneWidget);
    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    Finder original(String includes) => find.byWidgetPredicate(
      (w) => w is SelectableText && (w.data ?? '').contains(includes),
    );
    await _tap(tester, '匹配规则');
    await _tap(tester, '当前草稿');
    expect(original('local-*'), findsOneWidget);
    await _tap(tester, '还原结果');
    expect(original('new-*'), findsOneWidget);
    await back();
    await _tap(tester, '新编本');
    expect(find.text('新增块'), findsOneWidget);
    expect(find.text('移除块'), findsOneWidget);
    await _tap(tester, '配置属性');
    await _tap(tester, '当前草稿');
    expect(original('"temperature": "0.1"'), findsOneWidget);
    await _tap(tester, '还原结果');
    expect(original('"temperature": "0.7"'), findsOneWidget);
    await back();
    await _tap(tester, '系统 · 块属性');
    await _tap(tester, '还原结果');
    expect(original('"token_budget": 128'), findsOneWidget);
    expect(original('"role": "developer"'), findsOneWidget);
    await back();
    await _tap(tester, '系统 · 正文');
    await _tap(tester, '当前草稿');
    await tester.enterText(find.byType(EditableText).hitTestable().last, '定位词');
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('下一处匹配'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await _tap(tester, '还原结果');
    await tester.enterText(
      find.byType(EditableText).hitTestable().last,
      '新定位词',
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);
    await back();
    await back();
    await back();
    await _tap(tester, '整套还原到草稿');
    expect(app.resolveAgent('a').promptProfiles.toJson(), local.toJson());
    await _tap(tester, '保存');
    final reopened = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(reopened.dispose);
    expect(reopened.resolveAgent('a').promptProfiles.toJson(), bundle.toJson());
    expect(reopened.resolveAgent('b').promptProfiles.toJson(), local.toJson());
  });

  testWidgets('合并对照保留草稿中的其他配置和开关，顺序变化能核对', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    const a = OxPromptProfile(id: 'a', name: '第一份'),
        b = OxPromptProfile(id: 'b', name: '第二份');
    const ar = OxProfileRule(profileId: 'a'),
        br = OxProfileRule(profileId: 'b');
    const local = OxPromptProfiles(
      enabled: true,
      profiles: [a, b],
      rules: [ar, br],
    );
    const incoming = OxPromptProfiles(profiles: [b, a], rules: [br, ar]);
    app.upsertAgent(
      const OxAgentSummary(id: 'other', name: '编目', promptProfiles: local),
    );
    await _enter(tester, app, 'other');
    await tester.scrollUntilVisible(
      find.text('导入配置'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await _tap(tester, '导入配置');
    final raw = jsonEncode(incoming.toJson());
    await tester.enterText(find.byType(EditableText).last, raw);
    await _tap(tester, '应用到草稿');
    await _tap(tester, '对照当前草稿');
    expect(find.text('使用匹配规则  开启 → 关闭'), findsOneWidget);
    expect(find.text('匹配规则'), findsOneWidget);
    await _tap(tester, '配置列表顺序');
    await _tap(tester, '还原结果');
    expect(find.text('"b"\n"a"'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, '合并');
    expect(find.text('与当前草稿一致'), findsOneWidget);
    expect(find.text('配置列表顺序'), findsNothing);
    expect(find.text('使用匹配规则  开启 → 关闭'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, '取消');
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).last)
          .controller
          .text,
      raw,
    );
    expect(app.resolveAgent('other').promptProfiles.toJson(), local.toJson());
  });

  testWidgets('旧文件可按原文合并，大于 16 MiB 的多字节草稿留在编辑页', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    app.upsertAgent(const OxAgentSummary(id: 'a', name: '资料'));
    final profile = _catalog().profiles.single;
    final oldFile = jsonEncode({
      'profiles': [profile.toJson()],
    });
    document.writeAsStringSync(oldFile);
    messenger.setMockMethodCallHandler(_picker, (call) async {
      expect(call.method, 'pickFiles');
      return [document.path];
    });
    await _enter(tester, app, 'a');
    await _tap(tester, '导入配置');
    await _tap(tester, '选择文件');
    await _wait(
      tester,
      () => tester
          .widgetList<EditableText>(find.byType(EditableText))
          .any((w) => w.controller.text == oldFile),
    );
    expect(find.text('整套还原到草稿'), findsNothing);
    await _tap(tester, '应用到草稿');
    expect(find.text(profile.name), findsOneWidget);
    expect(app.resolveAgent('a').promptProfiles.isEmpty, isTrue);

    final big = OxPromptProfiles(
      profiles: [
        OxPromptProfile(
          id: 'long',
          name: '长文',
          blocks: [
            OxProfileBlock(
              key: 'system',
              content: '书' * (OxFilePickerService.maxAttachmentBytes ~/ 3 + 1),
            ),
          ],
        ),
      ],
    );
    app.upsertAgent(OxAgentSummary(id: 'b', name: '长文资料', promptProfiles: big));
    await _enter(tester, app, 'b');
    await _tap(tester, '导出 JSON');
    expect(find.textContaining('文本文件超过 16 MiB'), findsOneWidget);
    expect(app.resolveAgent('b').promptProfiles, same(big));
    expect(document.readAsStringSync(), oldFile);
  });

  testWidgets('Android 保存将当前配置字节交给 SAF，取消后仍可再次导出', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    app.upsertAgent(
      const OxAgentSummary(id: 'a', name: '资料', promptProfiles: _local),
    );
    var calls = 0;
    messenger.setMockMethodCallHandler(_picker, (call) async {
      expect(call.method, 'saveWorkspaceText');
      expect(call.arguments['name'], 'orionekox-prompt-profiles.json');
      expect(
        jsonDecode(utf8.decode(call.arguments['bytes'] as Uint8List)),
        _local.toJson(),
      );
      calls++;
      return calls == 1 ? null : true;
    });
    await _enter(tester, app, 'a');
    await _tap(tester, '导出 JSON');
    expect(find.text('已导出当前草稿'), findsNothing);
    await _tap(tester, '导出 JSON');
    expect(calls, 2);
    expect(find.text('已导出当前草稿'), findsOneWidget);
    expect(app.resolveAgent('a').promptProfiles.toJson(), _local.toJson());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
