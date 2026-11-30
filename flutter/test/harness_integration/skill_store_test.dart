import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/main.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/tools/ox_skill_document.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';

void main() {
  group('技能存储', () {
    test('登记与按名称查询', () {
      final store = OxSkillStore();
      store.upsert(
        const OxSkillEntry(
          name: 'report-writing',
          source: OxSkillSource.local,
          version: 'v1.2',
        ),
      );
      expect(store.skills, hasLength(1));
      expect(store.byName('report-writing')?.version, 'v1.2');
      expect(store.byName('missing'), isNull);
    });

    test('空名不登记', () {
      final store = OxSkillStore();
      store.upsert(const OxSkillEntry(name: '', source: OxSkillSource.local));
      store.upsert(
        const OxSkillEntry(name: '   ', source: OxSkillSource.local),
      );
      expect(store.skills, isEmpty);
    });

    test('同名更新而不是追加', () {
      final store = OxSkillStore();
      store.upsert(
        const OxSkillEntry(
          name: 'a',
          source: OxSkillSource.local,
          version: 'v1',
        ),
      );
      store.upsert(
        const OxSkillEntry(
          name: 'a',
          source: OxSkillSource.local,
          version: 'v2',
        ),
      );
      expect(store.skills, hasLength(1));
      expect(store.skills.single.version, 'v2');
    });

    test('切换启用状态', () {
      final store = OxSkillStore();
      store.upsert(const OxSkillEntry(name: 'a', source: OxSkillSource.local));
      expect(store.byName('a')!.enabled, isTrue);
      store.setEnabled('a', false);
      expect(store.byName('a')!.enabled, isFalse);
      store.setEnabled('a', true);
      expect(store.byName('a')!.enabled, isTrue);
    });

    test('未找到时切换是空操作', () {
      final store = OxSkillStore();
      store.setEnabled('missing', false);
      expect(store.skills, isEmpty);
    });

    test('enabledSkills 只返回启用的', () {
      final store = OxSkillStore();
      store.upsert(const OxSkillEntry(name: 'on', source: OxSkillSource.local));
      store.upsert(
        const OxSkillEntry(
          name: 'off',
          source: OxSkillSource.local,
          enabled: false,
        ),
      );
      expect(store.enabledSkills.map((s) => s.name), <String>['on']);
    });

    test('移除技能', () {
      final store = OxSkillStore();
      store.upsert(const OxSkillEntry(name: 'a', source: OxSkillSource.local));
      store.remove('a');
      expect(store.skills, isEmpty);
    });

    test('持久化往返保留来源与启用状态', () {
      final store = OxSkillStore();
      store.upsert(
        const OxSkillEntry(
          name: 'google-sheets',
          source: OxSkillSource.official,
          version: 'v2.0',
          description: '表格读写',
          enabled: false,
        ),
      );
      final json = store.toJson();

      final restored = OxSkillStore();
      restored.restore(json);
      final skill = restored.byName('google-sheets')!;
      expect(skill.source, OxSkillSource.official);
      expect(skill.version, 'v2.0');
      expect(skill.description, '表格读写');
      expect(skill.enabled, isFalse);
    });

    test('损坏条目跳过', () {
      final store = OxSkillStore();
      store.restore(<String, dynamic>{
        'skills': <dynamic>[
          <String, dynamic>{'name': 'good', 'source': 'local'},
          'not a map',
          <String, dynamic>{'source': 'local'},
        ],
      });
      expect(store.skills, hasLength(1));
      expect(store.skills.single.name, 'good');
    });

    test('未知来源回退到本地', () {
      expect(OxSkillSource.fromKey('unknown'), OxSkillSource.local);
      expect(OxSkillSource.fromKey(null), OxSkillSource.local);
      expect(OxSkillSource.fromKey('official'), OxSkillSource.official);
    });
  });

  group('SKILL.md 文件', () {
    OxSkillEntry parse(String text, {String name = 'SKILL.md'}) =>
        OxSkillDocument.parse(OxWorkspaceFile(path: name, content: text));

    test('UTF-8 BOM、CRLF、中文名、折行说明和围栏正文保持原样', () {
      const body = '\r\n  # 航海日志 🌊\r\n```yaml\r\n---\r\n```\r\n';
      const file =
          '---\r\nname: 航海-笔记2\r\ndescription: >-\r\n  阅读\r\n  航路\r\n'
          'metadata:\r\n  version: "1.00"\r\nallowed-tools: Example\r\n---\r\n$body';
      final input = OxWorkspaceDocuments.decode(
        'skill.md',
        OxWorkspaceDocuments.encode(file, bom: true),
      );
      final entry = OxSkillDocument.parse(input);
      expect(entry.name, '航海-笔记2');
      expect(entry.description, '阅读 航路');
      expect(entry.version, '1.00');
      expect(entry.source, OxSkillSource.user);
      expect(entry.body, body);
      final restored = OxSkillEntry.fromJson(
        entry.copyWith(enabled: false).toJson(),
      );
      expect(restored.utf8Bom, isTrue);
      expect(
        OxWorkspaceDocuments.encode(
          OxSkillDocument.exportText(restored),
          bom: restored.utf8Bom,
        ),
        OxWorkspaceDocuments.encode(file, bom: true),
      );
      expect(
        entry.toJson().keys,
        unorderedEquals([
          'name',
          'source',
          'description',
          'version',
          'body',
          'frontmatter',
          'utf8Bom',
          'enabled',
        ]),
      );
    });

    test('只有解析字段的旧记录按原名、说明、版本及完整正文重新生成文件', () {
      final saved = OxSkillEntry.fromJson({
        'name': '007',
        'source': 'user',
        'description': '甲: "乙"\n第三行',
        'version': '1.00',
        'body': '\r\n# 正文\r\n最后一行',
        'enabled': false,
      });
      final recovered = parse(OxSkillDocument.exportText(saved));
      expect(recovered.name, saved.name);
      expect(recovered.description, saved.description);
      expect(recovered.version, saved.version);
      expect(recovered.body, saved.body);
      expect(recovered.utf8Bom, isFalse);
    });

    test('纯数字技能名沿用文件头拼写', () {
      expect(parse('---\nname: 007\ndescription: 说明\n---\n正文').name, '007');
    });

    test('普通 Markdown、错文件名、无效 YAML 或正文不能生成待导入记录', () {
      const valid = '---\nname: shore\ndescription: 说明\n---\n正文';
      expect(() => parse(valid, name: 'README.md'), throwsFormatException);
      for (final text in [
        '# 单篇 Markdown',
        valid.replaceFirst('\n---\n正文', '\n正文'),
        valid.replaceFirst('name: shore', 'name: shore\nname: tide'),
        valid.replaceFirst('name: shore', 'name: [shore]'),
        valid.replaceFirst('description: 说明', 'description: [说明]'),
        valid.replaceFirst('description: 说明', 'description: "\\x00"'),
        valid.replaceFirst('shore', 'Shore'),
        valid.replaceFirst('shore', 'a--b'),
        valid.replaceFirst('shore', '-a'),
        valid.replaceFirst('shore', 's' * 65),
        valid.replaceFirst('说明', '读' * 1025),
        valid.replaceFirst('正文', ' \t\r\n'),
        valid.replaceFirst('正文', '\x00'),
        valid.replaceFirst('name: shore', '# ${'读' * 24000}\nname: shore'),
      ]) {
        expect(() => parse(text), throwsFormatException);
      }
    });

    test('历史登记按资料区分示例同名与用户同名，重新导入成为正文条目', () {
      final store = OxSkillStore()
        ..restore({
          'skills': [
            {
              'name': 'google-sheets',
              'version': 'v2.0',
              'source': 'official',
              'description': '表格读写与公式',
              'enabled': false,
            },
            {
              'name': 'report-writing',
              'version': 'v1.2',
              'source': 'local',
              'description': '自己的报告流程',
              'enabled': true,
            },
            {'name': 'personal', 'source': 'user', 'description': '早期自留资料'},
          ],
        });
      expect(store.skills.map((s) => s.matchesLegacyExample), [
        true,
        false,
        false,
      ]);
      expect(store.enabledDocuments, isEmpty);
      expect(store.enabledSkills, hasLength(2));
      final real = store.byName('google-sheets')!.copyWith(body: '已导入的真实正文');
      store.upsert(real);
      expect(real.matchesLegacyExample, isFalse);
      store.setEnabled(real.name, true);
      expect(store.enabledDocuments.single.name, 'google-sheets');
      expect(store.skills, hasLength(3));
    });
  });

  group('Skill 页接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('skills_page_');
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

    testWidgets('传入 providers 时显示真实技能', (tester) async {
      providers.skillStore.upsert(
        const OxSkillEntry(
          name: 'real-skill',
          source: OxSkillSource.user,
          version: 'v3.0',
        ),
      );
      await pump(tester, SkillsManagePage(providers: providers));
      expect(find.text('real-skill'), findsOneWidget);
      expect(find.textContaining('v3.0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时显示真实空态', (tester) async {
      await pump(tester, const SkillsManagePage());
      expect(find.text('尚未导入技能'), findsOneWidget);
      expect(find.text('google-sheets'), findsNothing);
    });

    testWidgets('空注册表首次进入不创建记录', (tester) async {
      await pump(tester, SkillsManagePage(providers: providers));
      expect(providers.skillStore.skills, isEmpty);
      expect(find.text('导入 SKILL.md'), findsOneWidget);
      expect(find.text('report-writing'), findsNothing);
    });

    testWidgets('技能目录打开八个来源并接续本地预览导入', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      addTearDown(tester.view.reset);
      const urls = MethodChannel('plugins.flutter.io/url_launcher');
      const files = MethodChannel('orionekox/file_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      final opened = <String>[];
      messenger.setMockMethodCallHandler(urls, (call) async {
        expect(call.method, 'launch');
        expect(call.arguments['useWebView'], isFalse);
        opened.add(call.arguments['url'] as String);
        return true;
      });
      messenger.setMockMethodCallHandler(files, (call) async {
        expect(call.method, 'openWorkspaceText');
        return {
          'name': 'SKILL.md',
          'bytes': utf8.encode(
            '---\nname: harbor-notes\ndescription: 整理港口记录\n---\n核对原始资料。\n',
          ),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(urls, null));
      addTearDown(() => messenger.setMockMethodCallHandler(files, null));

      Finder button(String label) => find.byWidgetPredicate(
        (widget) => widget is OxButton && widget.semanticLabel == label,
      );
      await pump(tester, SkillsManagePage(providers: providers));
      await tester.tap(find.text('技能目录'));
      await tester.pumpAndSettle();

      const repositories = [
        'alchaincyf/nuwa-skill',
        'mvanhorn/last30days-skill',
        'ScrapeCreators/social-media-research-skills',
        'kgmkm/muse-grok-x-search',
        'D4Vinci/Scrapling',
        'jub0t/Concat',
        'jasonbitsmith/muse-skills',
        'win4r/MuseAI-Skills',
      ];
      final scrollable = find.descendant(
        of: find.byKey(const ValueKey('skill-catalog-list')),
        matching: find.byType(Scrollable),
      );
      for (final repository in repositories) {
        final project = repository.split('/').last;
        final source = button('打开 $project 的来源');
        await tester.scrollUntilVisible(source, 100, scrollable: scrollable);
        await tester.pumpAndSettle();
        await tester.tap(source);
        await tester.pumpAndSettle();
      }
      expect(opened, [
        for (final path in repositories) 'https://github.com/$path',
      ]);
      expect(providers.skillStore.skills, isEmpty);

      await tester.tap(button('从技能目录导入本地 SKILL.md'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('核对原始资料。', findRichText: true),
        findsOneWidget,
      );
      expect(providers.skillStore.skills, isEmpty);
      await tester.tap(find.text('确认添加'));
      await tester.pumpAndSettle();
      expect(providers.skillStore.byName('harbor-notes')?.body, '核对原始资料。\n');
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换启用状态写回存储', (tester) async {
      providers.skillStore.upsert(
        const OxSkillEntry(
          name: 'toggle-me',
          source: OxSkillSource.user,
          body: '正文',
        ),
      );
      await pump(tester, SkillsManagePage(providers: providers));
      expect(providers.skillStore.byName('toggle-me')!.enabled, isTrue);

      await tester.tap(find.byType(OxSwitch).first);
      await tester.pump(const Duration(milliseconds: 150));

      expect(providers.skillStore.byName('toggle-me')!.enabled, isFalse);
    });

    testWidgets('系统选单、导入预览、同名停用更新、详情与删除确认', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('orionekox/file_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      Object? selection;
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openWorkspaceText');
        ++reads;
        if (selection is PlatformException) {
          throw selection as PlatformException;
        }
        return selection;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      void select(String body, String desc) {
        selection = {
          'name': 'SKILL.md',
          'bytes': utf8.encode(
            '---\nname: tide-notes\ndescription: $desc\n---\n$body',
          ),
        };
      }

      Future<void> tap(String text) async {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await pump(tester, SkillsManagePage(providers: providers));
      await tap('导入 SKILL.md');
      expect(providers.skillStore.skills, isEmpty);
      select('第一版正文\n', '潮汐说明');
      await tap('导入 SKILL.md');
      expect(find.text('潮汐说明'), findsOneWidget);
      expect(find.text('第一版正文\n'), findsOneWidget);
      expect(providers.skillStore.skills, isEmpty);
      await tap('取消');
      expect(providers.skillStore.skills, isEmpty);

      await tap('导入 SKILL.md');
      await tap('确认添加');
      expect(providers.skillStore.enabledDocuments.single.body, '第一版正文\n');
      await tester.tap(find.byType(OxSwitch));
      await tester.pumpAndSettle();
      expect(providers.skillStore.enabledDocuments, isEmpty);

      select('第二版正文\n', '新版说明');
      await tap('导入 SKILL.md');
      expect(find.text('更新同名技能，保留当前停用状态。'), findsOneWidget);
      await tap('取消');
      expect(providers.skillStore.byName('tide-notes')!.body, '第一版正文\n');
      await tap('导入 SKILL.md');
      await tap('确认更新');
      final entry = providers.skillStore.skills.single;
      expect(entry.enabled, isFalse);
      expect(entry.body, '第二版正文\n');
      expect(reads, 5);

      final cold = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      addTearDown(cold.dispose);
      cold.restoreFromDisk();
      expect(cold.skillStore.skills.single.toJson(), entry.toJson());

      final before = File('${dir.path}/state.json').readAsStringSync();
      selection = {
        'name': 'SKILL.md',
        'bytes': utf8.encode('# 只有 Markdown 正文'),
      };
      await tap('导入 SKILL.md');
      expect(find.textContaining('填写 name 和 description'), findsOneWidget);
      expect(File('${dir.path}/state.json').readAsStringSync(), before);
      selection = PlatformException(code: 'DENIED', message: '没有读取权限');
      await tap('导入 SKILL.md');
      expect(providers.skillStore.skills.single, same(entry));
      await tap('tide-notes');
      expect(find.text('第二版正文\n'), findsOneWidget);
      await tap('删除技能');
      await tap('取消');
      expect(providers.skillStore.skills.single, same(entry));
      await tap('tide-notes');
      await tap('删除技能');
      await tap('删除');
      expect(providers.skillStore.skills, isEmpty);
      cold.restoreFromDisk();
      expect(cold.skillStore.skills, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('从技能详情导出冷启动后的停用技能，保留原始 UTF-8 文件', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('orionekox/file_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      const original =
          '---\r\n# 自定义技能\r\nname: field-notes\r\n'
          'description: >-\r\n  记录\r\n  野外观测\r\n'
          'metadata:\r\n  version: "01.00"\r\n  tags: [snow, coast]\r\n'
          'x-extra: {colors: [白, 黑]}\r\n---\r\n\r\n# 观测 🌊\r\n末行';
      final originalBytes = OxWorkspaceDocuments.encode(original, bom: true);
      final saves = <List<int>>[];
      var confirm = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'openWorkspaceText') {
          return {'name': 'SKILL.md', 'bytes': originalBytes};
        }
        expect(call.method, 'saveWorkspaceText');
        final args = call.arguments as Map;
        expect(args['name'], 'SKILL.md');
        saves.add((args['bytes'] as List<int>).toList());
        return confirm;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> tap(String text) async {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await pump(tester, SkillsManagePage(providers: providers));
      await tap('导入 SKILL.md');
      expect(find.text('导出 SKILL.md'), findsNothing);
      await tap('确认添加');
      await tester.tap(find.byType(OxSwitch));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
      disk.saveSync({
        ...disk.loadSync(),
        'onboardingCompleted': true,
        'defaultStartupRoot': 'settings',
      });
      final cold = OxAppProviders(persistence: disk);
      addTearDown(cold.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(540, 1100);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(OxApp(persistence: disk, providers: cold));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('工具与 MCP'));
      await tester.pumpAndSettle();
      await tap('工具与 MCP');
      await tap('MCP 与技能');
      await tap('Skills 技能包');
      final before = cold.skillStore.skills.single;
      expect(before.enabled, isFalse);
      await tap('field-notes');
      await tap('导出 SKILL.md');
      expect(saves, [originalBytes]);
      expect(find.text('已导出 SKILL.md'), findsNothing);
      confirm = true;
      await tap('field-notes');
      await tap('导出 SKILL.md');
      expect(saves, [originalBytes, originalBytes]);
      expect(find.text('已导出 SKILL.md'), findsOneWidget);
      expect(cold.skillStore.skills.single, same(before));
    });

    testWidgets('设置入口对照两版原文，忽略相同文件，保留并发修订', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 900);
      addTearDown(tester.view.reset);
      final head =
          '---\nname: hill-log\ndescription: 山地踏勘\nmetadata:\n  version: "1.00"\nx-horizon: 旧地平线\n---\n';
      final body = '${'松林路线记录。' * 11000}旧标记；第一处北岸${'溪谷记录。' * 900}第二处北岸。';
      final beforeText = head.replaceAll('\n', '\r\n') + body;
      final afterText =
          head.replaceFirst('1.00', '2.00').replaceFirst('旧地平线', '新地平线') +
          body.replaceFirst('旧标记', '新标记');
      final beforeBytes = OxWorkspaceDocuments.encode(beforeText, bom: true);
      final afterBytes = OxWorkspaceDocuments.encode(afterText, bom: false);
      final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
      final original = OxSkillDocument.parse(
        OxWorkspaceDocuments.decode('SKILL.md', beforeBytes),
      ).copyWith(enabled: false);
      await providers.replaceSkill(null, original);
      disk.saveSync({
        ...disk.loadSync(),
        'onboardingCompleted': true,
        'defaultStartupRoot': 'settings',
      });

      var selected = beforeBytes;
      const channel = MethodChannel('orionekox/file_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openWorkspaceText');
        return {'name': 'SKILL.md', 'bytes': selected};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> waitFor(String title) async {
        final text = find.text(title);
        for (var i = 0; i < 100 && text.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(text, findsWidgets);
        await tester.pumpAndSettle();
      }

      Future<void> tap(String title, {String? ready}) async {
        final control = find.text(title).last;
        await tester.ensureVisible(control);
        await tester.tap(control);
        if (ready != null) {
          await waitFor(ready);
        } else {
          await tester.pumpAndSettle();
        }
      }

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(OxApp(persistence: disk, providers: providers));
      await tester.pumpAndSettle();
      await tap('工具与 MCP');
      await tap('MCP 与技能');
      await tap('Skills 技能包');
      final installed = providers.skillStore.skills.single;
      final before = disk.loadSync()['skillStore'];
      await tap('导入 SKILL.md', ready: '与本机的 SKILL.md 一致');
      expect(find.text('确认更新'), findsNothing);
      expect(providers.skillStore.skills.single, same(installed));
      expect(disk.loadSync()['skillStore'], before);

      selected = afterBytes;
      await tap('导入 SKILL.md', ready: '确认更新');
      expect(find.text('版本  1.00 → 2.00'), findsOneWidget);
      expect(find.text('UTF-8 BOM  有 → 无'), findsOneWidget);
      await tap('对照 YAML 文件头');
      final lines = tester
          .widget<OxCodeDiffView>(find.byType(OxCodeDiffView))
          .lines;
      expect(
        lines.any(
          (line) =>
              line.kind == OxDiffLineKind.removed && line.text.contains('旧地平线'),
        ),
        isTrue,
      );
      expect(
        lines.any(
          (line) =>
              line.kind == OxDiffLineKind.added && line.text.contains('新地平线'),
        ),
        isTrue,
      );
      expect(find.text('换行  CRLF → LF'), findsOneWidget);
      await tap('本机原文');
      expect(find.text(head.replaceAll('\n', '\r\n')), findsOneWidget);
      await back();
      await tap('对照 Markdown 正文', ready: '本机原文');
      expect(find.textContaining('新标记', findRichText: true), findsOneWidget);
      await tap('本机原文');
      expect(find.textContaining('旧标记', findRichText: true), findsOneWidget);
      await tester.enterText(find.byType(TextField).hitTestable().last, '北岸');
      await waitFor('1 / 2');
      await tester.tap(find.byTooltip('下一处匹配'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.textContaining('第二处北岸。', findRichText: true), findsOneWidget);
      await back();

      await providers.replaceSkill(
        installed,
        installed.copyWith(body: '另存的修订'),
      );
      await tester.pumpAndSettle();
      expect(find.text('本机技能已变更，请重新导入。'), findsOneWidget);
      final save = tester.widget<OxButton>(
        find.widgetWithText(OxButton, '确认更新'),
      );
      expect(save.onPressed, isNull);
      await tap('取消');
      expect(providers.skillStore.skills.single.body, '另存的修订');
      await tap('导入 SKILL.md', ready: '确认更新');
      await tap('确认更新');
      final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
      addTearDown(cold.dispose);
      final saved = cold.skillStore.skills.single;
      expect(saved.enabled, isFalse);
      expect(
        OxWorkspaceDocuments.encode(
          OxSkillDocument.exportText(saved),
          bom: saved.utf8Bom,
        ),
        afterBytes,
      );

      selected = OxWorkspaceDocuments.encode(afterText, bom: true);
      await tap('导入 SKILL.md', ready: '确认更新');
      expect(find.text('YAML 文件头与正文一致'), findsOneWidget);
      expect(find.text('UTF-8 BOM  无 → 有'), findsOneWidget);
      await tap('取消');
      expect(providers.skillStore.skills.single.utf8Bom, isFalse);
      await tap('hill-log');
      await tester.enterText(find.byType(TextField).hitTestable().last, '北岸');
      await waitFor('1 / 2');
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      providers.skillStore.upsert(
        const OxSkillEntry(
          name: 'long-name-for-reading',
          source: OxSkillSource.user,
          description: '窄屏技能正文，查看完整说明',
          body: '# 标题\n完整正文。',
        ),
      );
      await pump(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: SkillsManagePage(providers: providers),
          ),
        ),
      );
      await tester.tap(find.text('long-name-for-reading'));
      await tester.pumpAndSettle();
      expect(find.text('删除技能'), findsOneWidget);
    });
  });

  group('技能持久化', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('skills_persist_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('两个不同名字并发添加；过时的更新和删除保留较新正文', () async {
      final app = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      addTearDown(app.dispose);
      const first = OxSkillEntry(
        name: 'first',
        source: OxSkillSource.user,
        body: '一',
      );
      const other = OxSkillEntry(
        name: 'other',
        source: OxSkillSource.user,
        body: '另一项',
      );
      await Future.wait([
        app.replaceSkill(null, first),
        app.replaceSkill(null, other),
      ]);
      final newer = first.copyWith(body: '二');
      await app.replaceSkill(first, newer);
      await expectLater(app.replaceSkill(first, null), throwsFormatException);
      await expectLater(app.replaceSkill(null, first), throwsFormatException);
      final cold = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      addTearDown(cold.dispose);
      cold.restoreFromDisk();
      expect(cold.skillStore.enabledDocuments.map((e) => e.body), ['二', '另一项']);
    });

    test('写盘失败时保留原条目', () async {
      final blocked = File('${dir.path}/regular-file')
        ..writeAsStringSync('原文件');
      final app = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: '${blocked.path}/state.json',
        ),
      );
      addTearDown(app.dispose);
      const old = OxSkillEntry(
        name: 'chart',
        source: OxSkillSource.user,
        body: '已存正文',
      );
      app.skillStore.upsert(old);
      await expectLater(
        app.replaceSkill(old, null),
        throwsA(isA<FileSystemException>()),
      );
      expect(app.skillStore.byName(old.name), same(old));
      expect(blocked.readAsStringSync(), '原文件');
    });

    test('重启后恢复技能与启用状态', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.skillStore.upsert(
        const OxSkillEntry(
          name: 'persisted',
          source: OxSkillSource.official,
          version: 'v9',
        ),
      );
      first.skillStore.setEnabled('persisted', false);
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();

      final skill = second.skillStore.byName('persisted');
      expect(skill, isNotNull);
      expect(skill!.version, 'v9');
      expect(skill.enabled, isFalse);
      expect(skill.source, OxSkillSource.official);
    });
  });
}
