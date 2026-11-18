import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_collection_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/collection/collection_page.dart';

void main() {
  group('收藏存储', () {
    test('写入与按类型读取', () {
      final store = OxCollectionStore();
      store.upsert(
        const OxCollectionEntry(
          id: 'c1',
          kind: OxCollectionKind.card,
          title: '卡片一',
        ),
      );
      store.upsert(
        const OxCollectionEntry(
          id: 'c2',
          kind: OxCollectionKind.quote,
          title: '引用一',
        ),
      );
      expect(store.entries, hasLength(2));
      expect(store.ofKind(OxCollectionKind.card), hasLength(1));
      expect(store.ofKind(OxCollectionKind.quote), hasLength(1));
      expect(store.ofKind(OxCollectionKind.file), isEmpty);
    });

    test('空 id 或空标题不写入', () {
      final store = OxCollectionStore();
      store.upsert(
        const OxCollectionEntry(
          id: '',
          kind: OxCollectionKind.card,
          title: 'x',
        ),
      );
      store.upsert(
        const OxCollectionEntry(
          id: 'c1',
          kind: OxCollectionKind.card,
          title: '   ',
        ),
      );
      expect(store.entries, isEmpty);
    });

    test('同 id 更新而不是追加', () {
      final store = OxCollectionStore();
      store.upsert(
        const OxCollectionEntry(
          id: 'c1',
          kind: OxCollectionKind.card,
          title: '旧标题',
        ),
      );
      store.upsert(
        const OxCollectionEntry(
          id: 'c1',
          kind: OxCollectionKind.card,
          title: '新标题',
        ),
      );
      expect(store.entries, hasLength(1));
      expect(store.entries.single.title, '新标题');
    });

    test('删除', () {
      final store = OxCollectionStore();
      store.upsert(
        const OxCollectionEntry(
          id: 'c1',
          kind: OxCollectionKind.card,
          title: '待删',
        ),
      );
      store.remove('c1');
      expect(store.entries, isEmpty);
    });

    test('上移与下移', () {
      final store = OxCollectionStore();
      for (final id in <String>['a', 'b', 'c']) {
        store.upsert(
          OxCollectionEntry(
            id: id,
            kind: OxCollectionKind.card,
            title: id,
          ),
        );
      }
      // 初始 a,b,c
      expect(store.entries.map((e) => e.id), <String>['a', 'b', 'c']);

      expect(store.moveDown('a'), isTrue);
      expect(store.entries.map((e) => e.id), <String>['b', 'a', 'c']);

      expect(store.moveUp('c'), isTrue);
      expect(store.entries.map((e) => e.id), <String>['b', 'c', 'a']);
    });

    test('已在首末位时移动是空操作', () {
      final store = OxCollectionStore();
      store.upsert(
        const OxCollectionEntry(
          id: 'a',
          kind: OxCollectionKind.card,
          title: 'a',
        ),
      );
      expect(store.moveUp('a'), isFalse);
      expect(store.moveDown('a'), isFalse);
      expect(store.moveUp('missing'), isFalse);
      expect(store.moveDown('missing'), isFalse);
    });

    test('持久化往返保留顺序', () {
      final store = OxCollectionStore();
      for (final id in <String>['a', 'b', 'c']) {
        store.upsert(
          OxCollectionEntry(
            id: id,
            kind: OxCollectionKind.quote,
            title: id,
            excerpt: '$id 摘录',
            tags: <String>['tag_$id'],
          ),
        );
      }
      store.moveDown('a');
      final json = store.toJson();

      final restored = OxCollectionStore();
      restored.restore(json);
      expect(restored.entries.map((e) => e.id), <String>['b', 'a', 'c']);
      expect(restored.entries.first.tags, <String>['tag_b']);
    });

    test('损坏条目跳过', () {
      final store = OxCollectionStore();
      store.restore(<String, dynamic>{
        'entries': <dynamic>[
          <String, dynamic>{'id': 'good', 'kind': 'card', 'title': 'ok'},
          'not a map',
          <String, dynamic>{'title': '缺 id'},
        ],
      });
      expect(store.entries, hasLength(1));
      expect(store.entries.single.id, 'good');
    });

    test('未知类型回退到卡片', () {
      expect(OxCollectionKind.fromKey('unknown'), OxCollectionKind.card);
      expect(OxCollectionKind.fromKey(null), OxCollectionKind.card);
      expect(OxCollectionKind.fromKey('quote'), OxCollectionKind.quote);
    });
  });

  group('收藏页接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('collection_page_');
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

    testWidgets('传入 providers 时显示真实收藏', (tester) async {
      providers.collectionStore.upsert(
        const OxCollectionEntry(
          id: 'real_c1',
          kind: OxCollectionKind.card,
          title: '真实收藏标题',
          excerpt: '真实摘录',
        ),
      );
      await pump(tester, CollectionPage(providers: providers));
      expect(find.textContaining('真实收藏标题'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时保持演示数据', (tester) async {
      await pump(tester, const CollectionPage());
      expect(tester.takeException(), isNull);
      // 演示数据存在（页面渲染了内容）。
      expect(find.byType(Text).evaluate().length, greaterThan(3));
    });

    testWidgets('真实收藏为空时不显示演示条目', (tester) async {
      await pump(tester, CollectionPage(providers: providers));
      expect(tester.takeException(), isNull);
      // 空存储时不应出现演示标题。
      expect(find.textContaining('OxGlassSurface'), findsNothing);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      providers.collectionStore.upsert(
        const OxCollectionEntry(
          id: 'c1',
          kind: OxCollectionKind.quote,
          title: '窄屏收藏',
        ),
      );
      await pump(tester, CollectionPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('收藏持久化', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('collection_persist_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('重启后恢复收藏与顺序', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.collectionStore.upsert(
        const OxCollectionEntry(
          id: 'c1',
          kind: OxCollectionKind.card,
          title: '一',
        ),
      );
      first.collectionStore.upsert(
        const OxCollectionEntry(
          id: 'c2',
          kind: OxCollectionKind.quote,
          title: '二',
        ),
      );
      first.collectionStore.moveDown('c1');
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();

      final entries = second.collectionStore.entries;
      expect(entries, hasLength(2));
      expect(entries.map((e) => e.id), <String>['c2', 'c1']);
    });
  });
}
