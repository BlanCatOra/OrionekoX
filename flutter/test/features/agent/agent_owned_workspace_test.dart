import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_search.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

const _north = OxAgentSummary(id: 'north', name: '北岸助手');
const _south = OxAgentSummary(id: 'south', name: '南岸助手');
const _name = 'notes.txt';
const _sharedFile = OxWorkspaceFile(path: _name, content: '共享正文');
const _northFile = OxWorkspaceFile(
  path: _name,
  ownerId: 'north',
  content: '北岸正文',
);
const _southFile = OxWorkspaceFile(
  path: _name,
  ownerId: 'south',
  content: '南岸正文',
);

class _ExportRecorder extends OxAppProviders {
  OxWorkspaceFile? exported;

  @override
  Future<bool> exportWorkspaceOriginal(OxWorkspaceFile file) async {
    exported = file;
    return true;
  }
}

Future<void> _mount(
  WidgetTester tester,
  OxAppProviders app,
  Widget page,
) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeHost(controller: app.themeController, child: child!),
      ),
      home: page,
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

Finder _row(String title) =>
    find.descendant(of: find.byType(OxListTile), matching: find.text(title));

Finder _body(String text) => find.byWidgetPredicate(
  (widget) =>
      widget is SelectableText && widget.textSpan?.toPlainText() == text,
);

void main() {
  testWidgets('详情入口保留打开时的 Agent，导入、编辑和移除都使用专属工作区', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = OxAppProviders()
      ..upsertAgent(_north)
      ..upsertAgent(_south)
      ..setAgent(_north.id);
    addTearDown(app.dispose);
    final store = app.workspaceStore
      ..upsert(_sharedFile)
      ..upsert(_northFile)
      ..upsert(_southFile);
    const channel = MethodChannel('orionekox/file_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'openWorkspaceFile');
      return {'name': _name, 'bytes': Uint8List.fromList(utf8.encode('导入正文'))};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await _mount(tester, app, AgentDetailPage(providers: app));
    await tester.scrollUntilVisible(_row('专属文件'), 160);
    await _tap(tester, _row('专属文件'));
    expect(find.text(_north.name), findsOneWidget);
    app.setAgent(_south.id);
    await tester.pumpAndSettle();
    expect(find.text(_north.name), findsOneWidget);
    expect(_row(_name), findsOneWidget);
    expect(_body(_northFile.content), findsOneWidget);
    expect(_body(_sharedFile.content), findsNothing);
    expect(_body(_southFile.content), findsNothing);

    await _tap(tester, find.text('导入文件'));
    const imported = 'notes (2).txt';
    expect(store.byPath(imported, ownerId: _north.id)?.content, '导入正文');
    expect(store.byPath(imported), isNull);
    expect(store.byPath(imported, ownerId: _south.id), isNull);

    await _tap(tester, _row(_name));
    await _tap(tester, find.text('编辑副本'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '北岸已编辑');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('保存版本'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    final edited = store.byPath(_name, ownerId: _north.id)!;
    expect(edited.content, '北岸已编辑');
    expect(edited.previousVersion, _northFile.content);
    expect(store.byPath(_name), same(_sharedFile));
    expect(store.byPath(_name, ownerId: _south.id), same(_southFile));

    await _tap(tester, find.text('上一版本'));
    expect(_body(_northFile.content), findsOneWidget);
    await _tap(tester, find.byTooltip('移除文件'));
    expect(find.text('移除工作区文件？'), findsOneWidget);
    await _tap(tester, find.text('移除文件'));
    expect(store.byPath(_name, ownerId: _north.id), isNull);
    expect(store.byPath(_name), same(_sharedFile));
    expect(store.byPath(_name, ownerId: _south.id), same(_southFile));
    expect(_row(_name), findsNothing);
    expect(_row(imported), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AgentDetailPage), findsOneWidget);
    await _mount(tester, app, WorkspacePage(providers: app));
    expect(_row(_name), findsOneWidget);
    expect(_row(imported), findsNothing);
    expect(_body(_sharedFile.content), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('只读原件显示文件名和大小，导出使用当前 Agent 的记录', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final app = _ExportRecorder()
      ..upsertAgent(_north)
      ..upsertAgent(_south)
      ..setAgent(_south.id);
    addTearDown(app.dispose);
    const original = OxWorkspaceFile(
      path: 'archive/bundle.zip',
      ownerId: 'north',
      original: OxWorkspaceOriginal(
        sourceAgentId: 'legacy-north',
        relativePath: 'library/original-bundle.zip',
        byteCount: 24 * 1024 * 1024,
      ),
    );
    app.workspaceStore
      ..upsert(
        const OxWorkspaceFile(
          path: 'archive/bundle.zip',
          ownerId: 'south',
          content: '南岸副本',
        ),
      )
      ..upsert(original);

    await _mount(
      tester,
      app,
      WorkspacePage(providers: app, agentId: _north.id),
    );
    final page = tester.element(find.byType(WorkspacePage));
    expect(OxThemeScope.of(page).brightness, Brightness.dark);
    expect(_row('bundle.zip'), findsOneWidget);
    expect(find.text('25165824 字节 · 只读原件'), findsOneWidget);
    expect(find.text(original.path), findsNothing);
    expect(find.text(original.original!.relativePath), findsNothing);
    expect(find.text('编辑副本'), findsNothing);
    await _tap(tester, find.text('导出原件'));
    expect(app.exported, same(original));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('文件搜索命中仅在对应工作区聚焦文件', (tester) async {
    final app = OxAppProviders()
      ..upsertAgent(_north)
      ..upsertAgent(_south);
    addTearDown(app.dispose);
    app.workspaceStore
      ..upsert(_sharedFile)
      ..upsert(_northFile)
      ..upsert(_southFile);
    final hit = OxWorkspaceSearchHit(
      _northFile,
      _name,
      '专属文件',
      _northFile.content,
      true,
      0,
      2,
      query: '北岸',
    );

    await _mount(
      tester,
      app,
      WorkspacePage(providers: app, agentId: _south.id, searchHit: hit),
    );
    expect(find.text('此文件在当前工作区不可用。'), findsOneWidget);
    expect(_body(_southFile.content), findsNothing);
    expect(_body(_northFile.content), findsNothing);

    await _mount(
      tester,
      app,
      WorkspacePage(providers: app, agentId: _north.id, searchHit: hit),
    );
    expect(_body(_northFile.content), findsOneWidget);
    expect(_body(_southFile.content), findsNothing);
    expect(_body(_sharedFile.content), findsNothing);
  });
}
