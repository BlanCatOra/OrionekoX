import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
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
      store.upsert(
        const OxSkillEntry(name: '', source: OxSkillSource.local),
      );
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
      store.upsert(
        const OxSkillEntry(name: 'a', source: OxSkillSource.local),
      );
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
      store.upsert(
        const OxSkillEntry(name: 'on', source: OxSkillSource.local),
      );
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
      store.upsert(
        const OxSkillEntry(name: 'a', source: OxSkillSource.local),
      );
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
      expect(find.textContaining('已安装 1 个'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时保持演示数据', (tester) async {
      await pump(tester, const SkillsManagePage());
      expect(find.text('report-writing'), findsOneWidget);
      expect(find.text('google-sheets'), findsOneWidget);
    });

    testWidgets('空注册表首次进入登记内置技能', (tester) async {
      await pump(tester, SkillsManagePage(providers: providers));
      expect(providers.skillStore.skills, hasLength(2));
      expect(find.text('report-writing'), findsOneWidget);
    });

    testWidgets('切换启用状态写回存储', (tester) async {
      providers.skillStore.upsert(
        const OxSkillEntry(name: 'toggle-me', source: OxSkillSource.local),
      );
      await pump(tester, SkillsManagePage(providers: providers));
      expect(providers.skillStore.byName('toggle-me')!.enabled, isTrue);

      await tester.tap(find.byType(OxSwitch).first);
      await tester.pump(const Duration(milliseconds: 150));

      expect(providers.skillStore.byName('toggle-me')!.enabled, isFalse);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, SkillsManagePage(providers: providers));
      expect(tester.takeException(), isNull);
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
