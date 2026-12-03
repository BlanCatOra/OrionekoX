import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/main.dart';
import 'package:ox_chat/ox_chat.dart' show OxEditorialMarkdown;

const _session = 'shore-report';
const _first = 'shore-reply-first';
const _second = 'shore-reply-second';
const _markdown = '# 河岸观察\n\n记录显示下游水位平稳。';
const _edited = '# 修订后的观察\n\n这份副本已补充新一轮采样。';
final _save = find.byTooltip('保存为作品');
final _viewSaved = find.byTooltip('查看已保存作品');

class _Providers extends OxAppProviders {
  _Providers({required super.persistence});

  int saves = 0;

  @override
  Future<OxWorkspaceFile> saveWorkspaceFile(
    OxWorkspaceFile file, {
    OxWorkspaceFile? expected,
    bool newCopy = false,
    bool reuseArtifactSource = false,
    void Function()? checkCurrent,
  }) {
    saves++;
    return super.saveWorkspaceFile(
      file,
      expected: expected,
      newCopy: newCopy,
      reuseArtifactSource: reuseArtifactSource,
      checkCurrent: checkCurrent,
    );
  }
}

Future<_Providers> _mount(WidgetTester tester, String path) async {
  final disk = OxPersistenceService(filePath: path);
  final providers = _Providers(persistence: disk)..restoreFromDisk();
  addTearDown(providers.dispose);
  await tester.pumpWidget(OxApp(providers: providers, persistence: disk));
  await tester.pumpAndSettle();
  return providers;
}

Future<void> _preview(WidgetTester tester, String reply) async {
  final row = find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> && key.value == reply;
  });
  final menu = find.descendant(of: row, matching: find.bySemanticsLabel('更多'));
  await tester.ensureVisible(menu);
  expect(menu.hitTestable(), findsOneWidget);
  await tester.tap(menu);
  await tester.pumpAndSettle();
  final item = find.text('Markdown 预览').hitTestable();
  expect(item, findsOneWidget);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void _expectSaved() {
  expect(find.text('作品已保存'), findsOneWidget);
  expect(_viewSaved.hitTestable(), findsOneWidget);
  expect(_save, findsNothing);
}

Future<void> _saveArtifact(WidgetTester tester) async {
  expect(_save.hitTestable(), findsOneWidget);
  await tester.runAsync(() => tester.tap(_save));
  for (var count = 0; count < 80 && _viewSaved.evaluate().isEmpty; count++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
  _expectSaved();
}

Future<void> _viewArtifact(WidgetTester tester, OxWorkspaceFile file) async {
  _expectSaved();
  await tester.tap(_viewSaved);
  await tester.pumpAndSettle();
  expect(find.text(file.path).hitTestable(), findsOneWidget);
  final edit = find.text('在工作区编辑').hitTestable();
  expect(edit, findsOneWidget);
  final route = ModalRoute.of(tester.element(edit));
  expect(route?.isCurrent, isTrue);
  final body = find.byElementPredicate(
    (element) =>
        element.widget is OxEditorialMarkdown &&
        (element.widget as OxEditorialMarkdown).text == file.content &&
        ModalRoute.of(element) == route,
  );
  expect(body, findsOneWidget);
  final paragraph = find.descendant(
    of: body,
    matching: find.text('记录显示下游水位平稳。', findRichText: true),
  );
  expect(paragraph, findsOneWidget);
  await tester.ensureVisible(paragraph);
  final readingArea = find.ancestor(of: body, matching: find.byType(ListView));
  expect(
    tester.getRect(readingArea.first).overlaps(tester.getRect(paragraph)),
    isTrue,
  );
  final close = find
      .byElementPredicate(
        (element) =>
            element.widget is OxIconButton &&
            (element.widget as OxIconButton).semanticLabel == '关闭面板' &&
            ModalRoute.of(element) == route,
      )
      .hitTestable();
  expect(close, findsOneWidget);
  await tester.tap(close);
  await tester.pumpAndSettle();
  expect(find.text(file.path).hitTestable(), findsNothing);
  _expectSaved();
}

void main() {
  testWidgets('整轮预览冷开可查看对应作品，改文和删除后按实际状态显示', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 930);
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('ox-saved-work-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/state.json';
    OxPersistenceService(filePath: path).saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': _session,
      'sessionId': _session,
      'chatSessions': [
        {'id': _session, 'title': '水位摘要', 'agentId': 'ox'},
      ],
      'chatMessages': {
        _session: [
          for (final (question, id, prompt) in [
            ('query-1', _first, '简述第一次观察。'),
            ('query-2', _second, '简述第二次观察。'),
          ]) ...[
            {'id': question, 'isUser': true, 'text': prompt},
            {'id': id, 'turnId': question, 'isUser': false, 'text': _markdown},
          ],
        ],
      },
    });
    final original = await _mount(tester, path);
    await _preview(tester, _first);
    expect(_save.hitTestable(), findsOneWidget);
    expect(original.saves, 0);
    await _saveArtifact(tester);
    final firstFile = original.workspaceStore.files.single;
    expect(firstFile.content, _markdown);
    expect(firstFile.artifactSource?.sessionId, _session);
    expect(firstFile.artifactSource?.messageId, _first);
    await _viewArtifact(tester, firstFile);
    await _back(tester);
    await _preview(tester, _second);
    expect(_viewSaved, findsNothing);
    expect(_save.hitTestable(), findsOneWidget);
    expect(original.saves, 1);
    await _saveArtifact(tester);
    final secondFile = original.workspaceStore.files.singleWhere(
      (file) => file.artifactSource?.messageId == _second,
    );
    expect(secondFile.content, firstFile.content);
    expect(secondFile.path, isNot(firstFile.path));
    expect(original.saves, 2);
    expect(original.workspaceStore.files, hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());

    final reopened = await _mount(tester, path);
    final firstAgain = reopened.workspaceStore.byPath(firstFile.path)!;
    await _preview(tester, _first);
    await _viewArtifact(tester, firstAgain);
    expect(reopened.saves, 0);
    expect(reopened.workspaceStore.files, hasLength(2));

    await tester.runAsync(
      () => reopened.saveWorkspaceFile(
        firstAgain.copyWith(content: _edited),
        expected: firstAgain,
      ),
    );
    await tester.pumpAndSettle();
    expect(_viewSaved, findsNothing);
    expect(_save.hitTestable(), findsOneWidget);
    expect(
      reopened.workspaceStore.byPath(firstFile.path)?.artifactSource,
      firstAgain.artifactSource,
    );
    await _back(tester);
    await _preview(tester, _first);
    expect(_save.hitTestable(), findsOneWidget);
    expect(reopened.saves, 1);
    expect(reopened.workspaceStore.files, hasLength(2));

    await _saveArtifact(tester);
    final restoredFile = reopened.workspaceStore.files.singleWhere(
      (file) =>
          file.artifactSource?.messageId == _first && file.content == _markdown,
    );
    expect(restoredFile.path, isNot(firstAgain.path));
    expect(reopened.workspaceStore.byPath(firstAgain.path)?.content, _edited);
    expect(reopened.workspaceStore.files, hasLength(3));
    expect(reopened.saves, 2);
    await _viewArtifact(tester, restoredFile);

    await tester.runAsync(() => reopened.removeWorkspaceFile(restoredFile));
    await tester.pumpAndSettle();
    expect(_viewSaved, findsNothing);
    expect(_save.hitTestable(), findsOneWidget);
    await _back(tester);
    await tester.pumpWidget(const SizedBox.shrink());

    final afterDeletion = await _mount(tester, path);
    await _preview(tester, _first);
    expect(_save.hitTestable(), findsOneWidget);
    expect(_viewSaved, findsNothing);
    await _back(tester);
    await _preview(tester, _second);
    await _viewArtifact(
      tester,
      afterDeletion.workspaceStore.byPath(secondFile.path)!,
    );
    expect(afterDeletion.saves, 0);
    expect(afterDeletion.workspaceStore.files.map((file) => file.path), [
      firstFile.path,
      secondFile.path,
    ]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
