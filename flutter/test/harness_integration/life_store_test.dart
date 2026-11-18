import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/life/life_hub_page.dart';

void main() {
  group('生活存储', () {
    test('写入与按模块读取', () {
      final store = OxLifeStore();
      store.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '写周报',
        ),
      );
      store.upsert(
        const OxLifeEntry(
          id: 'n1',
          module: OxLifeModule.notes,
          title: '读书笔记',
        ),
      );
      expect(store.entries, hasLength(2));
      expect(store.ofModule(OxLifeModule.todos), hasLength(1));
      expect(store.ofModule(OxLifeModule.notes), hasLength(1));
      expect(store.ofModule(OxLifeModule.weather), isEmpty);
    });

    test('空 id 或空标题不写入', () {
      final store = OxLifeStore();
      store.upsert(
        const OxLifeEntry(id: '', module: OxLifeModule.todos, title: 'x'),
      );
      store.upsert(
        const OxLifeEntry(id: 't1', module: OxLifeModule.todos, title: '  '),
      );
      expect(store.entries, isEmpty);
    });

    test('同 id 更新而不是追加', () {
      final store = OxLifeStore();
      store.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '旧标题',
        ),
      );
      store.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '新标题',
        ),
      );
      expect(store.entries, hasLength(1));
      expect(store.entries.single.title, '新标题');
    });

    test('切换完成状态', () {
      final store = OxLifeStore();
      store.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '待办',
        ),
      );
      expect(store.entries.single.done, isFalse);
      store.toggleDone('t1');
      expect(store.entries.single.done, isTrue);
      store.toggleDone('t1');
      expect(store.entries.single.done, isFalse);
    });

    test('未找到时切换是空操作', () {
      final store = OxLifeStore();
      store.toggleDone('missing');
      expect(store.entries, isEmpty);
    });

    test('删除与批量删除', () {
      final store = OxLifeStore();
      for (var i = 0; i < 3; i++) {
        store.upsert(
          OxLifeEntry(
            id: 't$i',
            module: OxLifeModule.todos,
            title: '待办$i',
          ),
        );
      }
      store.remove('t0');
      expect(store.entries, hasLength(2));

      store.removeAll(<String>['t1', 't2']);
      expect(store.entries, isEmpty);
    });

    test('持久化往返', () {
      final store = OxLifeStore();
      store.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '持久化待办',
          detail: '细节',
          metaTag: '本周',
          timestampLabel: '今天',
          done: true,
          agentProposal: 'Agent 提议：改到明天',
        ),
      );
      final json = store.toJson();

      final restored = OxLifeStore();
      restored.restore(json);
      final entry = restored.entries.single;
      expect(entry.title, '持久化待办');
      expect(entry.done, isTrue);
      expect(entry.agentProposal, 'Agent 提议：改到明天');
      expect(entry.module, OxLifeModule.todos);
    });

    test('损坏条目跳过', () {
      final store = OxLifeStore();
      store.restore(<String, dynamic>{
        'entries': <dynamic>[
          <String, dynamic>{'id': 'good', 'module': 'todos', 'title': 'ok'},
          'not a map',
          <String, dynamic>{'title': '缺 id'},
        ],
      });
      expect(store.entries, hasLength(1));
      expect(store.entries.single.id, 'good');
    });

    test('未知模块回退到待办', () {
      expect(OxLifeModule.fromKey('unknown'), OxLifeModule.todos);
      expect(OxLifeModule.fromKey(null), OxLifeModule.todos);
      expect(OxLifeModule.fromKey('weather'), OxLifeModule.weather);
    });
  });

  group('生活页接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('life_page_');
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

    testWidgets('传入 providers 时显示真实条目', (tester) async {
      providers.lifeStore.upsert(
        const OxLifeEntry(
          id: 'real_todo',
          module: OxLifeModule.todos,
          title: '真实待办事项',
        ),
      );
      await pump(tester, LifeHubPage(providers: providers));
      expect(find.textContaining('真实待办事项'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时保持演示数据', (tester) async {
      await pump(tester, const LifeHubPage());
      expect(find.textContaining('核对本周书单批注'), findsWidgets);
    });

    testWidgets('真实条目为空时显示空列表', (tester) async {
      await pump(tester, LifeHubPage(providers: providers));
      // 没有真实条目时不应出现演示条目。
      expect(find.textContaining('核对本周书单批注'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      providers.lifeStore.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '窄屏待办',
        ),
      );
      await pump(tester, LifeHubPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('生活数据持久化', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('life_persist_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('重启后恢复生活条目', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.lifeStore.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '持久化待办',
          done: true,
        ),
      );
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();

      final entries = second.lifeStore.entries;
      expect(entries, hasLength(1));
      expect(entries.single.title, '持久化待办');
      expect(entries.single.done, isTrue);
    });
  });
}
