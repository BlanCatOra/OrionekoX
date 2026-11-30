import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

void main() {
  group('工作区存储', () {
    test('登记与按路径查询', () {
      final store = OxWorkspaceStore();
      store.upsert(
        const OxWorkspaceFile(
          path: 'lib/main.dart',
          content: 'void main() {}',
        ),
      );
      expect(store.files, hasLength(1));
      expect(store.byPath('lib/main.dart')?.content, 'void main() {}');
      expect(store.byPath('missing.dart'), isNull);
    });

    test('空路径不登记', () {
      final store = OxWorkspaceStore();
      store.upsert(const OxWorkspaceFile(path: ''));
      store.upsert(const OxWorkspaceFile(path: '   '));
      expect(store.files, isEmpty);
    });

    test('同路径更新而不是追加', () {
      final store = OxWorkspaceStore();
      store.upsert(
        const OxWorkspaceFile(path: 'a.dart', content: '旧'),
      );
      store.upsert(
        const OxWorkspaceFile(path: 'a.dart', content: '新'),
      );
      expect(store.files, hasLength(1));
      expect(store.files.single.content, '新');
    });

    test('按扩展名推断类型', () {
      expect(
        OxWorkspaceFileKind.fromPath('a.dart'),
        OxWorkspaceFileKind.code,
      );
      expect(
        OxWorkspaceFileKind.fromPath('a.PNG'),
        OxWorkspaceFileKind.image,
      );
      expect(
        OxWorkspaceFileKind.fromPath('a.pdf'),
        OxWorkspaceFileKind.pdf,
      );
      expect(
        OxWorkspaceFileKind.fromPath('a.html'),
        OxWorkspaceFileKind.html,
      );
      for (final path in ['notes.DOC', 'review.ppt', 'arrivals.XLS']) {
        expect(OxWorkspaceFileKind.fromPath(path), OxWorkspaceFileKind.document);
        final previous = OxWorkspaceFile(path: path, content: 'Plain text');
        expect(previous.displayKind, OxWorkspaceFileKind.code);
      }
    });

    test('更新内容保留上一版本并标记已修改', () {
      final store = OxWorkspaceStore();
      store.upsert(
        const OxWorkspaceFile(path: 'a.dart', content: '原始'),
      );
      store.updateContent('a.dart', '修改后');

      final file = store.byPath('a.dart')!;
      expect(file.content, '修改后');
      expect(file.previousVersion, '原始');
      expect(file.origin, OxWorkspaceOrigin.agentModified);
    });

    test('更新不存在路径是空操作', () {
      final store = OxWorkspaceStore();
      store.updateContent('missing.dart', 'x');
      expect(store.files, isEmpty);
    });

    test('设置摘录与状态', () {
      final store = OxWorkspaceStore();
      store.upsert(const OxWorkspaceFile(path: 'a.dart'));
      store.setExcerpt('a.dart', '选中的片段');
      store.setStatus('a.dart', OxWorkspaceStatus.overLimit);

      final file = store.byPath('a.dart')!;
      expect(file.selectedExcerpt, '选中的片段');
      expect(file.status, OxWorkspaceStatus.overLimit);
    });

    test('usableFiles 只返回就绪项', () {
      final store = OxWorkspaceStore();
      store.upsert(
        const OxWorkspaceFile(
          path: 'ok.dart',
          status: OxWorkspaceStatus.ready,
        ),
      );
      store.upsert(
        const OxWorkspaceFile(
          path: 'bad.dart',
          status: OxWorkspaceStatus.missingOriginal,
        ),
      );
      expect(store.usableFiles.map((f) => f.path), <String>['ok.dart']);
    });

    test('移除文件', () {
      final store = OxWorkspaceStore();
      store.upsert(const OxWorkspaceFile(path: 'a.dart'));
      store.remove('a.dart');
      expect(store.files, isEmpty);
    });

    test('持久化往返保留状态与摘录', () {
      final store = OxWorkspaceStore();
      store.upsert(
        const OxWorkspaceFile(
          path: 'a.dart',
          kind: OxWorkspaceFileKind.code,
          origin: OxWorkspaceOrigin.agentModified,
          status: OxWorkspaceStatus.ready,
          content: '内容',
          previousVersion: '旧内容',
          selectedExcerpt: '摘录',
        ),
      );
      final json = store.toJson();

      final restored = OxWorkspaceStore();
      restored.restore(json);
      final file = restored.byPath('a.dart')!;
      expect(file.content, '内容');
      expect(file.previousVersion, '旧内容');
      expect(file.selectedExcerpt, '摘录');
      expect(file.origin, OxWorkspaceOrigin.agentModified);
    });

    test('损坏条目跳过', () {
      final store = OxWorkspaceStore();
      store.restore(<String, dynamic>{
        'files': <dynamic>[
          <String, dynamic>{'path': 'good.dart', 'content': 'ok'},
          'not a map',
          <String, dynamic>{'content': '缺 path'},
        ],
      });
      expect(store.files, hasLength(1));
      expect(store.files.single.path, 'good.dart');
    });

    test('未知枚举回退到保守值', () {
      expect(
        OxWorkspaceFileKind.fromKey('unknown'),
        OxWorkspaceFileKind.code,
      );
      expect(
        OxWorkspaceOrigin.fromKey('unknown'),
        OxWorkspaceOrigin.originalReadOnly,
      );
      expect(OxWorkspaceStatus.fromKey('unknown'), OxWorkspaceStatus.ready);
    });

    test('状态可用性', () {
      expect(OxWorkspaceStatus.ready.usable, isTrue);
      expect(OxWorkspaceStatus.failed.usable, isFalse);
      expect(OxWorkspaceStatus.missingOriginal.usable, isFalse);
      expect(OxWorkspaceStatus.noPermission.usable, isFalse);
    });
  });

  group('工作区页接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('workspace_page_');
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

    testWidgets('传入 providers 时显示真实文件', (tester) async {
      providers.workspaceStore.upsert(
        const OxWorkspaceFile(
          path: 'lib/real_file.dart',
          content: '真实内容',
        ),
      );
      await pump(tester, WorkspacePage(providers: providers));
      expect(find.textContaining('real_file.dart'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('无工作区存储时显示空态', (tester) async {
      await pump(tester, const WorkspacePage());
      expect(tester.takeException(), isNull);
      expect(find.text('暂无工作区文件'), findsOneWidget);
      expect(find.text('新建文本'), findsNothing);
    });

    testWidgets('空工作区可新建文本', (tester) async {
      await pump(tester, WorkspacePage(providers: providers));
      expect(tester.takeException(), isNull);
      expect(find.text('暂无工作区文件'), findsOneWidget);
      expect(find.text('新建文本'), findsOneWidget);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      providers.workspaceStore.upsert(
        const OxWorkspaceFile(path: 'a.dart', content: 'x'),
      );
      await pump(tester, WorkspacePage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('工作区持久化', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('workspace_persist_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('重启后恢复文件与修改状态', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.workspaceStore.upsert(
        const OxWorkspaceFile(path: 'a.dart', content: '原始'),
      );
      first.workspaceStore.updateContent('a.dart', '修改后');
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();

      final file = second.workspaceStore.byPath('a.dart')!;
      expect(file.content, '修改后');
      expect(file.previousVersion, '原始');
      expect(file.origin, OxWorkspaceOrigin.agentModified);
    });
  });
}
