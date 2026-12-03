import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

class _DelayedDisk extends OxPersistenceService {
  _DelayedDisk(String path) : super(filePath: path);
  Completer<void>? waiting;
  Completer<void>? entered;
  bool failNext = false;

  @override
  Future<void> saveWorkspaceConfirmed(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function() workspaceAtCommit,
    required void Function() publish,
  }) async {
    entered?.complete();
    await waiting?.future;
    if (failNext) {
      failNext = false;
      throw const FileSystemException('write failed');
    }
    await super.saveWorkspaceConfirmed(
      state,
      workspaceAtCommit: workspaceAtCommit,
      publish: publish,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('orionekox/file_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('撤销发布后，排队中的确认写入不会增加作品', () async {
    final dir = await Directory.systemTemp.createTemp('ox_artifact_cancel_');
    addTearDown(() => dir.delete(recursive: true));
    final disk = _DelayedDisk(dir.uri.resolve('state.json').toFilePath());
    final providers = OxAppProviders(persistence: disk)
      ..upsertAgent(const OxAgentSummary(id: 'catalog', name: '目录'))
      ..ensureBuiltinTools();
    addTearDown(providers.dispose);
    var active = true;
    disk.entered = Completer<void>();
    disk.waiting = Completer<void>();
    final pending = providers.toolExecutor.execute(
      callId: 'write',
      toolName: OxWorkspacePublish.name,
      arguments: {'name': 'Catalog.md', 'content': '# Catalog'},
      context: (agentId: 'catalog', sessionId: 'session'),
      chatInvocation: const OxChatToolInvocation(
        turnId: 'question',
        messageId: 'reply',
        callId: 'write',
        sourceMessageDigest: 'prompt',
        replayId: 'write',
        previousWrites: [],
        workflow: false,
      ),
      confirmed: true,
      ownsCall: () => active,
    );
    await disk.entered!.future.timeout(const Duration(seconds: 5));
    final activity = providers.agentPresence.activitiesFor('catalog').single;
    expect(activity.kind, OxAgentActivityKind.publishing);
    expect(activity.task?.session, 'session');
    expect(providers.agentPresence.activitiesFor('ox'), isEmpty);
    active = false;
    disk.waiting!.complete();
    final result = await pending.timeout(const Duration(seconds: 5));
    expect(providers.agentPresence.activitiesFor('catalog'), isEmpty);
    expect(result.denied, isTrue);
    expect(result.workspaceArtifact, isNull);
    expect(providers.workspaceStore.files, isEmpty);
    final saved = disk.loadSync()['workspaceStore'] as Map?;
    expect(saved?['files'] ?? const [], isEmpty);
  });

  test(
    'UTF-8 retains BOM, mixed endings, trailing whitespace and zero bytes',
    () {
      for (final text in ['', 'a \r\nb\nc\r', '汉字\t', 'new\n\n']) {
        for (final bom in [false, true]) {
          final bytes = Uint8List.fromList([
            if (bom) ...[0xef, 0xbb, 0xbf],
            ...utf8.encode(text),
          ]);
          final loaded = OxWorkspaceDocuments.decode('hidden | text', bytes);
          expect(loaded.name, 'hidden | text');
          expect(loaded.content, text);
          expect(
            OxWorkspaceDocuments.encode(loaded.content, bom: loaded.utf8Bom),
            bytes,
          );
          expect(OxWorkspaceDocuments.fromEditor(text, text), text);
        }
      }
      expect(
        OxWorkspaceDocuments.fromEditor('a\r\nb\nc\r', 'a\r\nx\nb\nc\r'),
        'a\r\nx\nb\nc\r',
      );
      expect(
        OxWorkspaceDocuments.fromEditor('a\r\nb\r\n', 'a\nb\nnew\n'),
        'a\r\nb\r\nnew\r\n',
      );
      for (final data in [
        [0xff],
        [0, 1],
        [0xef, 0xbb, 0xbf, 0],
      ]) {
        expect(
          () => OxWorkspaceDocuments.decode('x.txt', Uint8List.fromList(data)),
          throwsFormatException,
        );
      }
      expect(
        () => OxWorkspaceDocuments.decode('/private/source', Uint8List(0)),
        throwsFormatException,
      );
      expect(
        () => OxWorkspaceDocuments.decode('x.pdf', utf8.encode('%PDF-1.4')),
        throwsFormatException,
      );
      expect(
        () => OxWorkspaceDocuments.decode(
          'big',
          Uint8List(OxWorkspaceDocuments.maxBytes + 1),
        ),
        throwsFormatException,
      );
    },
  );

  test('imports do not collide; an authorized Agent write invalidates a pending edit at commit', () async {
    final dir = await Directory.systemTemp.createTemp('ox-workspace-');
    addTearDown(() => dir.delete(recursive: true));
    final disk = _DelayedDisk('${dir.path}/state.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    const name = ' note |.txt ';
    final doc = OxWorkspaceDocuments.decode(name, Uint8List(0));
    final first = await app.saveWorkspaceFile(doc, newCopy: true);
    final second = await app.saveWorkspaceFile(doc, newCopy: true);
    expect(first.path, name);
    expect(second.path, ' note | (2).txt ');
    expect(second.name, name);
    app.ensureBuiltinTools();
    disk.waiting = Completer();
    final pending = app.saveWorkspaceFile(
      first.copyWith(content: 'old window'),
      expected: first,
    );
    final checked = expectLater(pending, throwsA(isA<OxWorkspaceConflict>()));
    final args = {'path': name, 'content': 'from agent\r\n'};
    final ask = await app.toolExecutor.execute(
      callId: 'ask',
      toolName: 'workspace_write',
      arguments: args,
    );
    expect(ask.needsConfirmation, isTrue);
    expect(app.workspaceStore.byPath(name)!.content, isEmpty);
    final wrote = await app.toolExecutor.execute(
      callId: 'ok',
      toolName: 'workspace_write',
      arguments: args,
      confirmed: true,
    );
    expect(wrote.ok, isTrue);
    final read = await app.toolExecutor.execute(
      callId: 'r',
      toolName: 'workspace_read',
      arguments: {'path': name},
      confirmed: true,
    );
    expect(read.output, 'from agent\r\n');
    disk.waiting!.complete();
    await checked;
    disk.waiting = null;
    final current = app.workspaceStore.byPath(name)!;
    expect(current.hasPreviousVersion, isTrue);
    expect(current.previousVersion, '');
    disk.failNext = true;
    await expectLater(
      app.saveWorkspaceFile(
        current.copyWith(content: 'draft'),
        expected: current,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(app.workspaceStore.byPath(name), same(current));
    final copy = OxWorkspaceStore()..restore(disk.loadSync()['workspaceStore']);
    expect(copy.byPath(name)!.content, 'from agent\r\n');
    expect(copy.byPath(name)!.hasPreviousVersion, isTrue);
    expect(copy.byPath(second.path)!.name, name);
  });

  test('Linux 按各条同名导入记录的名称建议保存原件', () async {
    final platform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = platform);
    final root = await Directory.systemTemp.createTemp('ox-original-export-');
    addTearDown(() => root.delete(recursive: true));
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${root.path}/state.json'),
    );
    addTearDown(app.dispose);
    const name = 'recording.wav';
    // 单声道 PCM 的最后两个字节是一个采样点。
    final unmodifiedWave = base64Decode(
      'UklGRiYAAABXQVZFZm10IBAAAAABAAEAQB8AAIA+AAACABAAZGF0YQIAAAAAAA==',
    );
    final firstBytes = Uint8List.fromList(unmodifiedWave)..[44] = 12;
    final secondBytes = Uint8List.fromList(unmodifiedWave)..[44] = 34;
    final firstInput = File('${root.path}/first/$name')
      ..parent.createSync()
      ..writeAsBytesSync(firstBytes);
    final secondInput = File('${root.path}/second/$name')
      ..parent.createSync()
      ..writeAsBytesSync(secondBytes);
    final first = await app.importWorkspaceOriginal(
      path: firstInput.path,
      name: name,
      ownerId: '',
    );
    final second = await app.importWorkspaceOriginal(
      path: secondInput.path,
      name: name,
      ownerId: '',
    );
    expect(app.workspaceStore.files.map((file) => file.path), [
      name,
      'recording (2).wav',
    ]);
    expect(second.name, name);
    expect(second.original?.sha256, isNot(first.original?.sha256));

    final output = Directory('${root.path}/exported')..createSync();
    final suggestions = <String>[];
    final committed = <String>[];
    String? selectedPath;
    var cancelled = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'saveFile') {
        final suggestedName = (call.arguments as Map)['suggestedName'] as String;
        suggestions.add(suggestedName);
        return cancelled
            ? null
            : selectedPath ?? '${output.path}/$suggestedName';
      }
      expect(call.method, 'commitPreparedFile');
      final target = (call.arguments as Map)['path'] as String;
      final staged = File((call.arguments as Map)['stagedPath'] as String);
      await staged.rename(target);
      committed.add(target);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final firstExport = File('${output.path}/${first.path}');
    final secondExport = File('${output.path}/${second.path}');
    expect(await app.exportWorkspaceOriginal(first), isTrue);
    expect(await firstExport.readAsBytes(), firstBytes);
    cancelled = true;
    selectedPath = firstExport.path;
    expect(await app.exportWorkspaceOriginal(second), isFalse);
    expect(committed, [firstExport.path]);
    expect(await firstExport.readAsBytes(), firstBytes);
    expect(await secondExport.exists(), isFalse);

    cancelled = false;
    selectedPath = null;
    expect(await app.exportWorkspaceOriginal(second), isTrue);
    expect(await firstExport.readAsBytes(), firstBytes);
    expect(await secondExport.readAsBytes(), secondBytes);
    final namedByUser = File('${root.path}/manual/$name')..parent.createSync();
    selectedPath = namedByUser.path;
    expect(await app.exportWorkspaceOriginal(second), isTrue);
    expect(await namedByUser.readAsBytes(), secondBytes);
    expect(suggestions, [first.path, second.path, second.path, second.path]);
    expect(committed, [firstExport.path, secondExport.path, namedByUser.path]);
    expect(await firstInput.readAsBytes(), firstBytes);
    expect(await secondInput.readAsBytes(), secondBytes);
  }, skip: !Platform.isLinux);

  testWidgets(
    'system recovery only publishes readable input; old binary entries are records',
    (tester) async {
      final app = OxAppProviders();
      addTearDown(app.dispose);
      const base = OxWorkspaceFile(
        path: 'lost/notes.txt',
        status: OxWorkspaceStatus.missingOriginal,
        content: '旧索引',
      );
      app.workspaceStore.upsert(base);
      app.workspaceStore.upsert(
        const OxWorkspaceFile(
          path: 'missing.png',
          status: OxWorkspaceStatus.missingOriginal,
        ),
      );
      Object? result;
      Map? saved;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'saveWorkspaceText') {
          saved = call.arguments as Map;
          return true;
        }
        expect(call.method, 'openWorkspaceText');
        return result;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(MaterialApp(home: WorkspacePage(providers: app)));
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final target = find.text(text).first;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('重新定位原件');
      expect(app.workspaceStore.byPath(base.path), same(base));
      result = {
        'name': 'notes.txt',
        'bytes': Uint8List.fromList([0xff]),
      };
      await tap('重新定位原件');
      expect(app.workspaceStore.byPath(base.path), same(base));
      result = {'name': 'other.txt', 'bytes': Uint8List(0)};
      await tap('重新定位原件');
      await tap('取消');
      expect(app.workspaceStore.byPath(base.path), same(base));
      result = {'name': 'notes.txt', 'bytes': Uint8List(0)};
      await tap('重新定位原件');
      expect(
        app.workspaceStore.byPath(base.path)!.status,
        OxWorkspaceStatus.ready,
      );
      expect(app.workspaceStore.byPath(base.path)!.content, '');
      await tap('保存到文件');
      expect(saved!['name'], 'notes.txt');
      expect(saved!['bytes'], isEmpty);
      await tap('missing.png');
      expect(find.text('重新定位原件'), findsNothing);
      expect(find.text('保存到文件'), findsNothing);
      expect(find.textContaining('图片文件记录'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'draft stays with the original path when a different row takes its place',
    (tester) async {
      final app = OxAppProviders();
      addTearDown(app.dispose);
      const base = OxWorkspaceFile(path: 'first.txt', content: 'one');
      const other = OxWorkspaceFile(path: 'other.txt', content: 'two');
      app.workspaceStore.upsert(base);
      app.workspaceStore.upsert(other);
      await tester.pumpWidget(MaterialApp(home: WorkspacePage(providers: app)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑副本'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'my draft');
      app.workspaceStore.remove(base.path);
      await app.saveWorkspaceFile(
        other.copyWith(content: 'other latest'),
        expected: other,
      );
      await tester.pumpAndSettle();
      final save = find.text('另存草稿副本');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(app.workspaceStore.byPath(other.path)!.content, 'other latest');
      expect(app.workspaceStore.byPath(base.path)!.content, 'my draft');
    },
  );

  testWidgets('新建文本保留同名文件，可预览草稿并移除已保存文件', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    const existing = OxWorkspaceFile(path: 'existing.md', content: '# Saved');
    app.workspaceStore.upsert(existing);
    await tester.pumpWidget(MaterialApp(home: WorkspacePage(providers: app)));
    await tester.pumpAndSettle();

    Future<void> tap(Finder control) async {
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tap(find.text('新建文本'));
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, existing.path);
    await tester.enterText(fields.last, '# Workspace notes');
    await tap(find.text('保存文件'));
    expect(find.text('已存在同名文件。'), findsOneWidget);
    expect(app.workspaceStore.byPath(existing.path), same(existing));

    const path = 'notes.md';
    await tester.enterText(fields.first, path);
    await tap(find.text('保存文件'));
    expect(app.workspaceStore.byPath(path)?.content, '# Workspace notes');
    await tap(find.text('Markdown 预览'));
    expect(find.text('Workspace notes', findRichText: true), findsOneWidget);
    await tap(find.bySemanticsLabel('关闭面板'));

    await tap(find.text('编辑副本'));
    await tester.enterText(fields, '# Draft revision');
    await tap(find.text('Markdown 预览'));
    expect(find.text('Draft revision', findRichText: true), findsOneWidget);
    expect(app.workspaceStore.byPath(path)?.content, '# Workspace notes');
    await tap(find.bySemanticsLabel('关闭面板'));
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );
    await tap(find.text('保存版本'));
    expect(
      app.workspaceStore.byPath(path)?.previousVersion,
      '# Workspace notes',
    );

    await tap(find.byTooltip('移除文件'));
    await tap(find.text('移除文件'));
    expect(app.workspaceStore.byPath(path), isNull);
    expect(app.workspaceStore.byPath(existing.path), same(existing));
  });
}
