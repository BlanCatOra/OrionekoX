import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

const _draft = '原会话已有的草稿。';
const _newName = '所选资料.txt';
const _saveFailure = '所选附件未保存，请检查存储空间后重试。';
const _channel = MethodChannel('orionekox/file_picker');
final _android = TargetPlatformVariant.only(TargetPlatform.android);

enum _WriteFailure { none, rejected, deferred }

class _Storage extends OxPersistenceService {
  _Storage({required super.filePath});

  _WriteFailure failure = _WriteFailure.none;
  bool blockWrites = false;
  final attempts = <Map<String, dynamic>>[];

  @override
  void saveSync(Map<String, dynamic> state) {
    if (blockWrites) throw const FileSystemException('存储不可写夹具');
    final files = state['chatPendingAttachments'];
    final draft = files is Map
        ? files.values.whereType<List>().expand((rows) => rows.whereType<Map>())
        : const <Map>[];
    final candidate = draft.where((row) => row['name'] == _newName).firstOrNull;
    if (candidate != null && failure != _WriteFailure.none) {
      attempts.add(Map<String, dynamic>.from(candidate));
      if (failure == _WriteFailure.rejected) {
        throw const FileSystemException('草稿写入失败夹具');
      }
      return;
    }
    super.saveSync(state);
  }
}

class _Room {
  _Room() {
    final folder = Directory.systemTemp.createTempSync('ox-attachment-commit-');
    final picked = Directory('${folder.path}/picked')..createSync();
    final first = Directory('${picked.path}/selection-old')..createSync();
    final second = Directory('${picked.path}/selection-new')..createSync();
    old = File('${first.path}/先前资料.txt')..writeAsStringSync('先前资料');
    source = File('${folder.path}/来源原件.txt')..writeAsStringSync('这次读取的资料');
    selected = source.copySync('${second.path}/$_newName');
    store = _Storage(filePath: '${folder.path}/state.json');
    providers = OxAppProviders(persistence: store);
    runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: store,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    runtime.saveDraft(_draft);
    runtime.flushDraftNow();
    owner = runtime.activeSessionId;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) {
      if (call.method == 'pickFiles') {
        final result = Completer<List<Object>?>();
        selections.add(result);
        return result.future;
      }
      expect(call.method, 'releaseAttachmentCopies');
      final paths = (call.arguments as Map)['paths'] as List;
      final copies = paths.cast<String>();
      releases.add(copies);
      for (final path in copies) {
        expect(path, startsWith('${picked.path}/selection-'));
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      }
      return Future<Object?>.value();
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
      for (final result in selections) {
        if (!result.isCompleted) result.complete(null);
      }
      runtime.dispose();
      providers.dispose();
      folder.deleteSync(recursive: true);
    });
  }

  late final File old, source, selected;
  late final _Storage store;
  late final OxAppProviders providers;
  late OxChatRuntimeController runtime;
  late final String owner;
  final selections = <Completer<List<Object>?>>[];
  final releases = <List<String>>[];

  List<String> get livePaths =>
      runtime.pendingAttachments.map((file) => file.path).toList();

  List<String> coldPaths() {
    final cold = OxChatRuntimeController(
      persistence: OxPersistenceService(filePath: store.filePath),
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    try {
      expect(cold.activeSessionId, owner);
      expect(cold.currentDraft, _draft);
      return cold.pendingAttachments.map((file) => file.path).toList();
    } finally {
      cold.dispose();
    }
  }

  Future<void> mount(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 860);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: Scaffold(
              resizeToAvoidBottomInset: false,
              body: ChatWorkbenchPage(
                providers: providers,
                runtime: runtime,
                filePicker: OxFilePickerService(useDesktopPicker: false),
                showTopBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, List<String>? paths) async {
    if (find.text('文件').evaluate().isEmpty) {
      await tester.tap(find.bySemanticsLabel('添加附件'));
      await tester.pumpAndSettle();
    }
    final previous = selections.length;
    await tester.tap(find.text('文件'));
    await tester.pumpAndSettle();
    expect(selections, hasLength(previous + 1));
    selections.last.complete(paths);
  }
}

Future<void> _waitFor(WidgetTester tester, bool Function() complete) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!complete() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await tester.pump();
  }
  expect(complete(), isTrue);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('草稿写盘失败时保留会话选择，销毁收尾可继续', () {
    final room = _Room();
    final other = room.runtime.createSession('另一会话', select: false).id;
    final sessions = room.runtime.sessions.map((row) => row.id).toList();
    room.store.blockWrites = true;

    final rejected = throwsA(isA<FileSystemException>());
    expect(() => room.runtime.switchSession(other), rejected);
    expect(() => room.runtime.createSession('未保存的会话'), rejected);
    expect(room.runtime.activeSessionId, room.owner);
    expect(room.runtime.sessions.map((row) => row.id), sessions);
    expect(room.runtime.currentDraft, _draft);
    expect(() => room.runtime.flushDraftNow(bestEffort: true), returnsNormally);
    expect(room.coldPaths(), isEmpty);
  });

  testWidgets('缓存清理后重开，取消或写盘失败保留原附件，重试只替换失效项', (tester) async {
    final room = _Room();
    room.runtime.addPendingAttachments([
      for (final file in [room.old, room.source])
        OxChatAttachment.local(
          id: file.path, path: file.path, bytes: file.lengthSync(),
          name: file.uri.pathSegments.last,
        ),
    ], session: room.runtime.activeSession);
    room.runtime.dispose();
    room.old.deleteSync();
    room.runtime = OxChatRuntimeController(
      appProviders: room.providers,
      persistence: room.store,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    await room.mount(tester);
    final invalid = find.text('原件丢失 · 重选');
    await _waitFor(tester, () => invalid.evaluate().isNotEmpty);
    expect(invalid.hitTestable(), findsOneWidget);
    final send = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == '发送',
    );
    expect(tester.widget<Semantics>(send).properties.enabled, isFalse);
    expect(room.livePaths, [room.old.path, room.source.path]);
    final retained = room.runtime.pendingAttachments.last;
    await tester.tap(invalid);
    await tester.pumpAndSettle();
    room.selections.last.complete(null);
    await tester.pumpAndSettle();
    expect(invalid, findsOneWidget);
    expect(room.coldPaths(), room.livePaths);
    room.store.failure = _WriteFailure.rejected;
    await tester.tap(invalid);
    await tester.pumpAndSettle();
    room.selections.last.complete([{'path': room.selected.path, 'mime': 'text/plain'}]);
    await _waitFor(tester, () => find.text('重试保存').evaluate().isNotEmpty);
    expect(room.coldPaths(), [room.old.path, room.source.path]);
    room.store.failure = _WriteFailure.none;
    await tester.tap(find.text('重试保存'));
    await _waitFor(tester, () => invalid.evaluate().isEmpty);
    expect(room.livePaths, [room.selected.path, room.source.path]);
    expect(room.runtime.pendingAttachments.last, same(retained));
    expect(tester.widget<Semantics>(send).properties.enabled, isTrue);
    final changed = room.runtime.pendingAttachments.first;
    expect(changed.mime, 'text/plain');
    expect(changed.sha256, sha256.convert(room.selected.readAsBytesSync()).toString());
    expect(changed.bytes, room.selected.lengthSync());
    expect(room.coldPaths(), room.livePaths);
    expect(room.runtime.currentDraft, _draft);
    expect(room.source.readAsStringSync(), '这次读取的资料');
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.linux}));

  testWidgets('选件失败可在原处重选，返回原会话可移除缺失项', (tester) async {
    final room = _Room();
    await room.mount(tester);
    await tester.tap(find.bySemanticsLabel('添加附件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件'));
    await tester.pumpAndSettle();
    room.selections.last.completeError(PlatformException(code: 'PERMISSION_DENIED'));
    final retry = find.text('重新选择');
    await _waitFor(tester, () => retry.evaluate().isNotEmpty);
    expect(retry.hitTestable(), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    room.selections.last.complete([room.old.path, room.selected.path]);
    await _waitFor(tester, () => room.livePaths.length == 2);
    expect(retry, findsNothing);
    final peer = room.runtime.createSession('其他会话');
    await tester.pumpAndSettle();
    room.old.deleteSync();
    room.runtime.switchSession(room.owner);
    await tester.pumpAndSettle();
    final invalid = find.text('原件丢失 · 重选');
    await _waitFor(tester, () => invalid.evaluate().isNotEmpty);
    await tester.tap(find.bySemanticsLabel('移除附件 先前资料.txt'));
    await tester.pumpAndSettle();
    expect(invalid, findsNothing);
    expect(room.coldPaths(), [room.selected.path]);
    expect(room.runtime.currentDraft, _draft);
    room.runtime.switchSession(peer.id);
    await tester.pumpAndSettle();
    expect(room.livePaths, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('重选期间切换会话，迟到的结果只更新原草稿', (tester) async {
    final room = _Room();
    final attachment = OxChatAttachment.local(
      id: 'missing', path: room.old.path, bytes: room.old.lengthSync(), name: '先前资料.txt',
    );
    room.runtime.addPendingAttachment(attachment);
    room.old.deleteSync();
    await room.mount(tester);
    final invalid = find.text('原件丢失 · 重选');
    await _waitFor(tester, () => invalid.evaluate().isNotEmpty);
    await tester.tap(invalid);
    await tester.pumpAndSettle();
    final peer = room.runtime.createSession('另一会话');
    room.runtime.saveDraft('另一份草稿');
    await tester.pumpAndSettle();
    expect(invalid, findsNothing);
    room.selections.last.complete([room.selected.path]);
    await _waitFor(tester, () {
      final files = room.store.loadSync()['chatPendingAttachments'] as Map;
      return (files[room.owner] as List).single['path'] == room.selected.path;
    });
    expect(room.runtime.activeSessionId, peer.id);
    expect(room.runtime.currentDraft, '另一份草稿');
    expect(room.livePaths, isEmpty);
    room.runtime.switchSession(room.owner);
    await tester.pumpAndSettle();
    expect(room.runtime.currentDraft, _draft);
    expect(room.coldPaths(), [room.selected.path]);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('文件已读但草稿写入失败时只显示已保存附件，可用同一副本重试', (tester) async {
    final room = _Room();
    await room.mount(tester);
    await room.pick(tester, [room.old.path]);
    await _waitFor(tester, () => room.livePaths.length == 1);
    final prior = room.runtime.pendingAttachments.single;
    expect(room.coldPaths(), [room.old.path]);

    room.store.failure = _WriteFailure.rejected;
    await room.pick(tester, [room.selected.path]);
    await _waitFor(tester, () => find.text(_saveFailure).evaluate().isNotEmpty);
    expect(
      room.store.attempts.single['sha256'],
      sha256.convert(room.selected.readAsBytesSync()).toString(),
    );
    expect(room.runtime.pendingAttachments.single, same(prior));
    expect(room.coldPaths(), [room.old.path]);
    expect(room.runtime.currentDraft, _draft);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      _draft,
    );
    expect(find.text(_newName), findsNothing);
    expect(find.text('无法读取所选附件，请重新选择。'), findsNothing);
    expect(find.text('重试保存').hitTestable(), findsOneWidget);
    expect(room.selected.readAsBytesSync(), room.source.readAsBytesSync());
    expect(room.releases, isEmpty);

    final secondSession = room.runtime.createSession('其他会话').id;
    await tester.pumpAndSettle();
    expect(room.runtime.activeSessionId, secondSession);
    expect(find.text(_saveFailure), findsNothing);
    expect(room.livePaths, isEmpty);
    room.runtime.switchSession(room.owner);
    await tester.pumpAndSettle();
    expect(find.text(_saveFailure), findsOneWidget);
    expect(room.runtime.currentDraft, _draft);

    await tester.tap(find.text('重试保存'));
    await _waitFor(tester, () => room.store.attempts.length == 2);
    expect(find.text(_saveFailure), findsOneWidget);
    expect(room.coldPaths(), [room.old.path]);
    expect(room.selections, hasLength(2));

    room.store.failure = _WriteFailure.none;
    await tester.tap(find.text('重试保存'));
    await _waitFor(tester, () => room.livePaths.length == 2);
    expect(find.text(_saveFailure), findsNothing);
    expect(find.text(_newName), findsOneWidget);
    expect(room.livePaths, [room.old.path, room.selected.path]);
    expect(room.runtime.pendingAttachments.first, same(prior));
    expect(
      room.runtime.pendingAttachments.last.id,
      room.store.attempts.first['id'],
    );
    expect(room.coldPaths(), room.livePaths);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(room.releases, isEmpty);
    expect(room.selected.existsSync(), isTrue);
    expect(tester.takeException(), isNull);
  }, variant: _android);

  testWidgets('延迟写盘的选件可放弃，只释放未被草稿接管的临时副本', (tester) async {
    final room = _Room();
    await room.mount(tester);
    await room.pick(tester, [room.old.path]);
    await _waitFor(tester, () => room.livePaths.length == 1);

    room.store.failure = _WriteFailure.deferred;
    await room.pick(tester, [room.old.path, room.selected.path]);
    await _waitFor(tester, () => find.text(_saveFailure).evaluate().isNotEmpty);
    expect(room.store.attempts, hasLength(1));
    expect(room.livePaths, [room.old.path]);
    expect(room.coldPaths(), [room.old.path]);
    expect(room.selected.existsSync(), isTrue);
    await tester.tap(find.text('放弃所选附件'));
    await _waitFor(tester, () => room.releases.isNotEmpty);
    expect(room.releases.single, [room.selected.path]);
    expect(room.selected.existsSync(), isFalse);
    expect(room.old.readAsStringSync(), '先前资料');
    expect(room.source.readAsStringSync(), '这次读取的资料');
    expect(find.text(_saveFailure), findsNothing);
    expect(room.coldPaths(), [room.old.path]);

    await room.pick(tester, null);
    await tester.pumpAndSettle();
    expect(room.selections, hasLength(3));
    expect(room.livePaths, [room.old.path]);
    expect(room.runtime.currentDraft, _draft);
    expect(room.releases, hasLength(1));
    expect(tester.takeException(), isNull);

    room.source.copySync(room.selected.path);
    await room.pick(tester, [room.selected.path]);
    await _waitFor(tester, () => find.text(_saveFailure).evaluate().isNotEmpty);
    room.store.blockWrites = true;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(room.releases, [
      [room.selected.path],
      [room.selected.path],
    ]);
    expect(room.old.existsSync(), isTrue);
    expect(room.source.existsSync(), isTrue);
    expect(tester.takeException(), isNull);
  }, variant: _android);

  test('已经写入磁盘的附件即使尚未出现在当前控制器中也不会被释放', () {
    final room = _Room();
    final other = OxPersistenceService(filePath: room.store.filePath);
    final state = other.loadSync();
    state['chatPendingAttachments'] = {
      room.owner: [
        OxChatAttachment.local(
          id: 'committed',
          name: _newName,
          path: room.selected.path,
          bytes: room.selected.lengthSync(),
        ).toJson(),
      ],
    };
    state['chatMessages'] = {
      room.owner: [
        OxChatMessage(
          id: 'history',
          isUser: true,
          text: '已有发送记录',
          attachments: [
            OxChatAttachment.local(
              id: 'history-file',
              name: room.old.uri.pathSegments.last,
              path: room.old.path,
              bytes: room.old.lengthSync(),
            ),
          ],
        ).toJson(),
      ],
    };
    other.saveSync(state);
    expect(room.livePaths, isEmpty);
    expect(
      room.runtime.unreferencedPickedAttachments([
        room.selected.path,
        room.old.path,
        room.source.path,
      ]),
      [room.source.path],
    );
  });
}
