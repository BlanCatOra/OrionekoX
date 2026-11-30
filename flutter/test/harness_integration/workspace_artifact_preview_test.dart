import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

const _north = OxAgentSummary(id: 'north', name: '北岸助手');
const _south = OxAgentSummary(id: 'south', name: '南岸助手');
const _northSource = (
  agentId: 'north',
  sessionId: 'north-session',
  messageId: 'north-reply',
  digest: 'north-version',
);
const _southSource = (
  agentId: 'south',
  sessionId: 'south-session',
  messageId: 'south-reply',
  digest: 'south-version',
);

OxWorkspaceFile _artifact(
  String path,
  String content, {
  OxWorkspaceArtifactSource source = _northSource,
  String? id,
  bool bom = false,
}) {
  return OxWorkspaceFile(
    path: path,
    kind: OxWorkspaceFileKind.fromPath(path),
    origin: OxWorkspaceOrigin.snapshotReadOnly,
    isArtifact: true,
    artifactSource: source,
    publication: id == null
        ? null
        : OxWorkspacePublication(
            id: id,
            publishedAtMs: 1795968000000,
            versionDigest: 'c' * 64,
          ),
    content: content,
    utf8Bom: bom,
  );
}

void _narrowScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 750);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _pump(
  WidgetTester tester,
  OxAppProviders app,
  Widget home, {
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeHost(controller: app.themeController, child: home),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  late OxAppProviders app;

  setUp(() {
    app = OxAppProviders();
    app.upsertAgent(_north);
    app.upsertAgent(_south);
  });

  tearDown(() => app.dispose());

  testWidgets('Agent 作品库随工作区更新，并保留打开时的 Agent', (tester) async {
    _narrowScreen(tester);
    app.workspaceStore
      ..upsert(_artifact('北岸方案.md', '# 北岸方案', id: 'a' * 64))
      ..upsert(_artifact('北岸旧笔记.md', '旧笔记'))
      ..upsert(_artifact('南岸方案.md', '# 南岸方案', source: _southSource))
      ..upsert(const OxWorkspaceFile(path: '共享记录.txt', content: '共享文件'));
    app.setAgent(_north.id);
    await _pump(
      tester,
      app,
      AgentWorkspacePage(providers: app),
      textScale: 2.0,
    );

    Future<void> openLibrary(String name) async {
      final title = find.text(name);
      await tester.scrollUntilVisible(
        title,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      final card = find
          .ancestor(of: title, matching: find.byType(OxCard))
          .first;
      await _tap(tester, find.descendant(of: card, matching: find.text('配置')));
      await _tap(tester, find.text('作品库'));
    }

    await openLibrary(_north.name);
    expect(find.text('北岸方案.md'), findsOneWidget);
    expect(find.text('北岸旧笔记.md'), findsOneWidget);
    expect(find.text('南岸方案.md'), findsNothing);
    expect(find.text('共享记录.txt'), findsNothing);
    app.setAgent(_south.id);
    app.workspaceStore.remove('北岸方案.md');
    await tester.pumpAndSettle();
    expect(find.text('北岸方案.md'), findsNothing);
    expect(find.text('北岸旧笔记.md'), findsOneWidget);
    expect(find.text('南岸方案.md'), findsNothing);
    await _back(tester);

    await openLibrary(_south.name);
    expect(find.text('南岸方案.md'), findsOneWidget);
    expect(find.text('北岸旧笔记.md'), findsNothing);
    await _tap(tester, find.text('南岸方案.md'));
    expect(find.text('南岸方案', findRichText: true), findsOneWidget);
    await _back(tester);
    expect(find.text('南岸方案.md'), findsOneWidget);
    expect(app.currentAgentId, _south.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Agent 详情作品库使用详情页的 Agent', (tester) async {
    app.setAgent(_north.id);
    app.workspaceStore
      ..upsert(_artifact('北岸方案.md', '# 北岸方案'))
      ..upsert(_artifact('南岸方案.md', '# 南岸方案', source: _southSource));
    await _pump(
      tester,
      app,
      AgentDetailPage(providers: app, agentId: _south.id),
    );
    final entry = find.text('作品库');
    await tester.scrollUntilVisible(
      entry,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await _tap(tester, entry);
    expect(find.text('南岸方案.md'), findsOneWidget);
    expect(find.text('北岸方案.md'), findsNothing);
  });

  testWidgets('作品身份绑定发布 ID 与来源，原路径复用后不展示替换内容', (tester) async {
    final file = _artifact('巡检说明.md', '# 巡检说明', id: 'a' * 64);
    app.workspaceStore.upsert(file);
    await _pump(
      tester,
      app,
      Scaffold(
        body: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => showOxWorkspaceArtifact(
                context,
                providers: app,
                path: file.path,
                publicationId: file.publication!.id,
                expectedSource: file.artifactSource,
              ),
              child: const Text('打开作品'),
            );
          },
        ),
      ),
    );
    await _tap(tester, find.text('打开作品'));
    expect(find.text('巡检说明', findRichText: true), findsOneWidget);
    app.workspaceStore.updateContent(file.path, '# 当前巡检说明');
    await tester.pumpAndSettle();
    expect(find.text('当前巡检说明', findRichText: true), findsOneWidget);

    app.workspaceStore.remove(file.path);
    await tester.pumpAndSettle();
    expect(find.text('作品已移除。'), findsOneWidget);
    app.workspaceStore.upsert(
      _artifact(file.path, '# 其他来源', source: _southSource, id: 'a' * 64),
    );
    await tester.pumpAndSettle();
    expect(find.text('作品已移除。'), findsOneWidget);
    expect(find.text('其他来源', findRichText: true), findsNothing);
    expect(find.text('在工作区编辑'), findsNothing);
    await _back(tester);

    app.workspaceStore.upsert(_artifact(file.path, '# 后续发布', id: 'b' * 64));
    await _tap(tester, find.text('打开作品'));
    expect(find.text('作品已移除。'), findsOneWidget);
    expect(find.text('后续发布', findRichText: true), findsNothing);
  });

  testWidgets('打开的上一版本被替换时显示移除状态', (tester) async {
    final file = _artifact(
      '巡检说明.md',
      '# 当前说明',
      id: 'a' * 64,
    ).copyWith(previousVersion: '# 原始说明', previousUtf8Bom: true);
    app.workspaceStore.upsert(file);
    await _pump(tester, app, WorkspacePage(providers: app));
    await _tap(tester, find.text('上一版本'));
    await _tap(tester, find.text('阅读作品'));
    expect(find.text('原始说明', findRichText: true), findsOneWidget);

    app.workspaceStore.setExcerpt(file.path, '原始');
    await tester.pumpAndSettle();
    expect(find.text('原始说明', findRichText: true), findsOneWidget);
    app.workspaceStore.updateContent(file.path, '# 新说明');
    await tester.pumpAndSettle();
    expect(find.text('上一版本已移除。'), findsOneWidget);
    expect(find.text('在工作区编辑'), findsNothing);
  });

  testWidgets('共享工作区作品可阅读、导出并进入实际工作区编辑器', (tester) async {
    _narrowScreen(tester);
    final file = _artifact(
      '巡检表.csv',
      '点位,记录,状态\r\n"北,岸","第一行\r\n第二行","等待""复核"\r\n',
      id: 'a' * 64,
      bom: true,
    );
    app.workspaceStore.upsert(file);
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('orionekox/file_picker');
    Map<dynamic, dynamic>? saved;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveWorkspaceText');
      saved = call.arguments as Map;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _pump(tester, app, WorkspacePage(providers: app), textScale: 2.0);
    await _tap(tester, find.text('作品'));
    final tile = find.descendant(
      of: find.byType(OxListTile),
      matching: find.text(file.path),
    );
    await _tap(tester, tile);
    expect(find.text('北,岸'), findsOneWidget);
    expect(find.text('第一行\r\n第二行'), findsOneWidget);
    expect(find.text('等待"复核'), findsOneWidget);
    final actions = find
        .ancestor(of: find.text('在工作区编辑'), matching: find.byType(ListView))
        .first;
    final save = find.descendant(of: actions, matching: find.text('保存到文件'));
    await _tap(tester, save);
    expect(saved?['name'], file.path);
    expect(
      saved?['bytes'],
      orderedEquals([0xef, 0xbb, 0xbf, ...utf8.encode(file.content)]),
    );
    expect(find.text('文件已保存'), findsOneWidget);

    await _tap(tester, find.text('在工作区编辑'));
    expect(find.text('编辑工作区副本 · ${file.path}'), findsOneWidget);
    final editor = find.byType(TextField).first;
    await tester.enterText(editor, '点位,记录\n南岸,完成\n');
    await tester.pumpAndSettle();
    await _back(tester);
    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    await _tap(tester, find.text('继续编辑'));
    await _tap(tester, find.text('保存版本'));
    final edited = app.workspaceStore.byPath(file.path)!;
    expect(edited.content, '点位,记录\r\n南岸,完成\r\n');
    expect(edited.publication?.id, file.publication?.id);
    expect(edited.previousVersion, file.content);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('独立 HTML 作品预览使用静态正文，代码和旧作品仍可阅读原文', (tester) async {
    final sections = List.generate(
      9,
      (index) => '<p>记录 ${index + 1}</p>',
    ).join();
    app.workspaceStore
      ..upsert(
        _artifact(
          '检查结果.html',
          '<h1>检查结果</h1><p>可读内容</p><script>隐藏脚本</script>'
              '<img src="https://example.test/static.png" alt="区域示意">$sections',
          id: 'a' * 64,
        ),
      )
      ..upsert(_artifact('样例脚本.py', 'print("巡检完成")'));
    await _pump(tester, app, WorkspacePage(providers: app));
    await _tap(tester, find.text('作品'));

    Finder row(String name) =>
        find.descendant(of: find.byType(OxListTile), matching: find.text(name));
    await _tap(tester, row('检查结果.html'));
    expect(find.text('检查结果', findRichText: true), findsOneWidget);
    expect(find.text('可读内容', findRichText: true), findsOneWidget);
    expect(find.text('区域示意', findRichText: true), findsOneWidget);
    expect(find.text('记录 9', findRichText: true), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.text('隐藏脚本', findRichText: true), findsNothing);
    await _tap(tester, find.text('原文'));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            widget.textSpan?.toPlainText().contains('<script>隐藏脚本</script>') ==
                true,
      ),
      findsWidgets,
    );
    await _back(tester);

    final script = row('样例脚本.py');
    await _tap(tester, script);
    expect(find.text('在工作区编辑'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            widget.textSpan?.toPlainText() == 'print("巡检完成")',
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });
}
