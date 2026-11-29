import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_capture_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

const _notes = OxPhoneDisplayCaptureSource(
  appId: 'test.notes',
  appLabel: '备忘样本',
  kind: OxPhoneDisplayCaptureKind.view,
);
const _board = OxPhoneDisplayCaptureSource(
  appId: 'test.board',
  appLabel: '画板样本',
  kind: OxPhoneDisplayCaptureKind.relocation,
);

void main() {
  final firstJpeg = File('test/fixtures/avatars/orientation-2.jpg')
      .readAsBytesSync();
  final otherJpeg = File('test/fixtures/avatars/orientation-6.jpg')
      .readAsBytesSync();
  late Directory root;
  late String state;

  setUp(() {
    root = Directory.systemTemp.createTempSync('phone-display-captures-');
    state = '${root.path}/state.json';
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('截图仅写入应用工作区，重复保存一份且重新打开可读取', () async {
    final store = OxPhoneDisplayCaptureStore.fromStatePath(state);
    expect(await store.list(), isEmpty);
    expect(root.listSync(), isEmpty);
    await Future.wait([
      store.save(firstJpeg),
      store.save(firstJpeg),
      store.save(firstJpeg),
    ]);

    final digest = sha256.convert(firstJpeg).toString();
    final expectedPath = '${root.path}/workspace/phone-display/$digest.jpg';
    final filePaths = root
        .listSync(recursive: true)
        .whereType<File>()
        .map((file) => file.path);
    expect(
      filePaths,
      unorderedEquals([
        expectedPath,
        '${root.path}/workspace/phone-display/.nomedia',
      ]),
    );
    final reopened = OxPhoneDisplayCaptureStore.fromStatePath(state);
    final shot = (await reopened.list()).single;
    expect(shot.id, digest);
    expect(shot.file.path, expectedPath);
    expect(shot.size, firstJpeg.length);
    expect(await shot.file.readAsBytes(), firstJpeg);

    await reopened.remove(shot.id);
    expect(await store.list(), isEmpty);
    expect(await shot.file.exists(), isFalse);
  });

  test('保存和清空按同一工作区的调用顺序生效', () async {
    final store = OxPhoneDisplayCaptureStore.fromStatePath(state);
    final reopened = OxPhoneDisplayCaptureStore.fromStatePath(state);
    await Future.wait([
      store.save(firstJpeg),
      reopened.clear(),
      store.save(otherJpeg),
    ]);
    expect(await (await reopened.list()).single.file.readAsBytes(), otherJpeg);

    final neighbor = File('${root.path}/workspace/notes.md')
      ..writeAsStringSync('仍保留的共享文件');
    final pending = Directory(
      '${root.path}/workspace/phone-display/.pending-interrupted',
    )..createSync();
    File('${pending.path}/capture.tmp').writeAsBytesSync(firstJpeg);
    await reopened.clear();
    expect(await store.list(), isEmpty);
    expect(await pending.exists(), isFalse);
    expect(await neighbor.readAsString(), '仍保留的共享文件');
    expect(
      await File('${root.path}/workspace/phone-display/.nomedia').exists(),
      isTrue,
    );
  });

  test('重开后保留首次来源，按应用清空图片及元数据', () async {
    final store = OxPhoneDisplayCaptureStore.fromStatePath(state);
    await store.save(firstJpeg, source: _notes);
    await store.save(firstJpeg, source: _board);
    await store.save(otherJpeg);
    final reopened = OxPhoneDisplayCaptureStore.fromStatePath(state);
    final shots = await reopened.list();
    expect(shots, hasLength(2));
    final tagged = shots.singleWhere((shot) => shot.source != null);
    expect(tagged.source?.appId, _notes.appId);
    expect(tagged.source?.appLabel, _notes.appLabel);
    expect(tagged.source?.kind, OxPhoneDisplayCaptureKind.view);
    final metadata = File('${tagged.file.parent.path}/${tagged.id}.json');
    expect(await metadata.exists(), isTrue);
    await reopened.clear(appId: _board.appId);
    expect(await reopened.list(), hasLength(2));
    await reopened.clear(appId: _notes.appId);
    expect(await metadata.exists(), isFalse);
    expect(await tagged.file.exists(), isFalse);
    expect((await reopened.list()).single.source, isNull);
    expect(await (await reopened.list()).single.file.readAsBytes(), otherJpeg);
  });

  testWidgets('工作区内可以打开原图、单张删除与清空', (tester) async {
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: state),
    );
    addTearDown(app.dispose);
    final service = app.phoneDisplayCaptures!;
    await tester.runAsync(() async {
      await service.save(firstJpeg);
      await service.save(otherJpeg);
    });
    expect(app.workspaceStore.files, isEmpty);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: WorkspacePage(providers: app),
        ),
      ),
    );

    final shots = find.byWidgetPredicate(
      (widget) =>
          widget is OxListTile && widget.subtitle?.endsWith(' KiB') == true,
    );
    Future<void> tap(Finder finder) async {
      await tester.runAsync(() async {
        await tester.tap(finder);
        await tester.pump();
        await service.list();
        await tester.pump(const Duration(milliseconds: 300));
        await service.list();
        await tester.pumpAndSettle();
      });
    }

    await tap(find.text('副屏截图'));
    expect(shots, findsNWidgets(2));
    await tap(shots.first);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == '副屏截图',
      ),
      findsOneWidget,
    );
    await tap(find.text('删除截图'));
    await tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('删除截图')),
    );
    expect(shots, findsOneWidget);

    await tap(find.text('清空截图'));
    await tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('清空截图')),
    );
    expect(find.text('暂无副屏截图'), findsOneWidget);
    expect(await tester.runAsync(service.list), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('工作区可按应用检索来源并只清空所选应用', (tester) async {
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: state),
    );
    addTearDown(app.dispose);
    final service = app.phoneDisplayCaptures!;
    await tester.runAsync(() async {
      await service.save(firstJpeg, source: _notes);
      await service.save(otherJpeg, source: _board);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: WorkspacePage(providers: app),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.runAsync(() async {
        await tester.tap(finder);
        await tester.pump();
        await service.list();
        await tester.pump(const Duration(milliseconds: 300));
        await service.list();
        await tester.pumpAndSettle();
      });
    }

    Finder row(String label) => find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title == label,
    );
    await tap(find.text('副屏截图'));
    expect(row(_notes.appLabel), findsOneWidget);
    expect(row(_board.appLabel), findsOneWidget);
    await tap(
      find.descendant(
        of: find.byType(OxChoiceChipGroup<String?>),
        matching: find.text(_notes.appLabel),
      ),
    );
    expect(row(_board.appLabel), findsNothing);
    await tap(find.text('清空此应用截图'));
    expect(find.text('将永久删除「备忘样本」的副屏截图。'), findsOneWidget);
    await tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('清空截图')),
    );
    expect(row(_notes.appLabel), findsNothing);
    expect(row(_board.appLabel), findsOneWidget);
    final remaining = await tester.runAsync(service.list);
    expect(
      remaining?.single.source?.kind,
      OxPhoneDisplayCaptureKind.relocation,
    );
    expect(tester.takeException(), isNull);
  });
}
