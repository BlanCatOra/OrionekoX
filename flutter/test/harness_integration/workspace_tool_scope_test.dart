import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_builtin_tools.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

const _first = OxAgentSummary(id: 'agent_a', name: 'Reader');
const _second = OxAgentSummary(id: 'agent_b', name: 'Reader');
const _firstContext = (agentId: 'agent_a', sessionId: 'session_a');
const _secondContext = (agentId: 'agent_b', sessionId: 'session_b');
const _sharedNotes = OxWorkspaceFile(path: 'notes.md', content: 'Shared');
const _firstNotes = OxWorkspaceFile(
  path: 'notes.md',
  ownerId: 'agent_a',
  content: 'First',
);
const _secondNotes = OxWorkspaceFile(
  path: 'notes.md',
  ownerId: 'agent_b',
  content: 'Second',
);

class _PausedWorkspaceDisk extends OxPersistenceService {
  _PausedWorkspaceDisk(String path) : super(filePath: path);

  final entered = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<void> saveWorkspaceConfirmed(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function() workspaceAtCommit,
    required void Function() publish,
  }) async {
    entered.complete();
    await resume.future;
    await super.saveWorkspaceConfirmed(
      state,
      workspaceAtCommit: workspaceAtCommit,
      publish: publish,
    );
  }
}

OxAppProviders _app({OxPersistenceService? disk}) {
  final app = OxAppProviders(persistence: disk)
    ..upsertAgent(_first)
    ..upsertAgent(_second)
    ..setAgent(_first.id)
    ..ensureBuiltinTools();
  addTearDown(app.dispose);
  return app;
}

Future<OxToolExecutionResult> _execute(
  OxAppProviders app,
  String operation, {
  Map<String, dynamic> arguments = const {},
  OxToolContext? context,
  bool confirmed = false,
  bool Function()? ownsCall,
}) => app.toolExecutor.execute(
  callId: operation,
  toolName: 'workspace_$operation',
  arguments: arguments,
  context: context,
  confirmed: confirmed,
  ownsCall: ownsCall,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('文件列表与读取使用发起调用的 Agent 和显式范围', () async {
    final app = _app()..setAgent(_second.id);
    app.workspaceStore
      ..upsert(_sharedNotes)
      ..upsert(_firstNotes)
      ..upsert(_secondNotes)
      ..upsert(const OxWorkspaceFile(path: 'common.md', content: 'Common'))
      ..upsert(
        const OxWorkspaceFile(path: 'second-only.md', ownerId: 'agent_b'),
      );

    final listed = await _execute(app, 'list', context: _firstContext);
    expect(listed.ok, isTrue);
    expect(
      (jsonDecode(listed.output) as List).map(
        (row) => (row['path'], row['scope']),
      ),
      unorderedEquals([
        ('notes.md', 'agent'),
        ('notes.md', 'shared'),
        ('common.md', 'shared'),
      ]),
    );
    final private = await _execute(
      app,
      'list',
      context: _firstContext,
      arguments: {'scope': 'agent', 'ownerId': 'agent_b'},
    );
    expect(jsonDecode(private.output), [
      {
        'path': 'notes.md',
        'scope': 'agent',
        'kind': 'code',
        'status': 'ready',
        'chars': 5,
      },
    ]);
    final shared = await _execute(app, 'list', arguments: {'scope': 'shared'});
    expect((jsonDecode(shared.output) as List).map((row) => row['path']), [
      'notes.md',
      'common.md',
    ]);

    Future<String> read(
      Map<String, dynamic> arguments, [
      OxToolContext? owner,
    ]) async => (await _execute(
      app,
      'read',
      context: owner,
      arguments: arguments,
    )).output;
    expect(await read({'path': 'notes.md'}, _firstContext), 'First');
    expect(await read({'path': 'notes.md'}, _secondContext), 'Second');
    expect(await read({'path': 'common.md'}, _firstContext), 'Common');
    expect(
      await read({'path': 'notes.md', 'scope': 'shared'}, _firstContext),
      'Shared',
    );
    expect(await read({'path': 'notes.md', 'ownerId': 'agent_b'}), 'Shared');
    expect(
      await read({
        'path': 'second-only.md',
        'ownerId': 'agent_b',
      }, _firstContext),
      '未找到文件：second-only.md',
    );
    final unowned = await _execute(
      app,
      'read',
      arguments: {'path': 'notes.md', 'scope': 'agent', 'ownerId': 'agent_b'},
    );
    expect(unowned.ok, isFalse);
    final invalid = await _execute(
      app,
      'list',
      context: _firstContext,
      arguments: {'scope': 'agent_b'},
    );
    expect(invalid.ok, isFalse);
  });

  test('确认后写入发起方的同名文档，重载保留归属与上一版', () async {
    final dir = await Directory.systemTemp.createTemp('ox_workspace_tools_');
    addTearDown(() => dir.delete(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final app = _app(disk: disk);
    app.workspaceStore
      ..upsert(_sharedNotes)
      ..upsert(_secondNotes);

    final draft = {
      'path': 'notes.md',
      'scope': 'agent',
      'content': 'First',
      'ownerId': 'agent_b',
    };
    final ask = await _execute(
      app,
      'write',
      context: _firstContext,
      arguments: draft,
    );
    expect(ask.needsConfirmation, isTrue);
    expect(app.workspaceStore.filesForOwner(_first.id), isEmpty);
    app.setAgent(_second.id);

    final saved = await _execute(
      app,
      'write',
      context: _firstContext,
      arguments: draft,
      confirmed: true,
    );
    expect(saved.ok, isTrue, reason: saved.error);
    final revised = await _execute(
      app,
      'write',
      context: _firstContext,
      confirmed: true,
      arguments: {'path': 'notes.md', 'content': 'Revised'},
    );
    expect(revised.ok, isTrue, reason: revised.error);
    final shared = await _execute(
      app,
      'write',
      context: _secondContext,
      confirmed: true,
      arguments: {
        'path': 'notes.md',
        'scope': 'shared',
        'content': 'Shared revision',
      },
    );
    expect(shared.ok, isTrue, reason: shared.error);
    final newShared = await _execute(
      app,
      'write',
      context: _firstContext,
      confirmed: true,
      arguments: {'path': 'common.md', 'content': 'Common'},
    );
    expect(newShared.ok, isTrue, reason: newShared.error);

    final restored = OxWorkspaceStore()
      ..restore(disk.loadSync()['workspaceStore']);
    addTearDown(restored.dispose);
    final latest = restored.byPath('notes.md', ownerId: _first.id)!;
    expect(latest.ownerId, _first.id);
    expect(latest.content, 'Revised');
    expect(latest.previousVersion, 'First');
    expect(latest.hasPreviousVersion, isTrue);
    expect(restored.byPath('notes.md', ownerId: _second.id)!.content, 'Second');
    expect(restored.byPath('notes.md')!.content, 'Shared revision');
    expect(restored.byPath('common.md')!.content, 'Common');
    expect(restored.byPath('common.md', ownerId: _first.id), isNull);
  });

  test('调用授权在落盘前撤销时保留原版本', () async {
    final dir = await Directory.systemTemp.createTemp(
      'ox_workspace_tools_revoke_',
    );
    addTearDown(() => dir.delete(recursive: true));
    final disk = _PausedWorkspaceDisk('${dir.path}/state.json');
    addTearDown(() {
      if (!disk.resume.isCompleted) disk.resume.complete();
    });
    final app = _app(disk: disk);
    app.workspaceStore
      ..upsert(_firstNotes)
      ..upsert(_secondNotes);
    app.persistNow();

    var ownsCall = true;
    final pending = _execute(
      app,
      'write',
      context: _firstContext,
      confirmed: true,
      arguments: {'path': 'notes.md', 'content': 'Cancelled'},
      ownsCall: () => ownsCall,
    );
    await disk.entered.future.timeout(const Duration(seconds: 5));
    app.setAgent(_second.id);
    ownsCall = false;
    disk.resume.complete();
    final result = await pending.timeout(const Duration(seconds: 5));
    expect(result.denied, isTrue);
    expect(
      app.workspaceStore.byPath(_firstNotes.path, ownerId: _first.id),
      same(_firstNotes),
    );
    expect(
      app.workspaceStore.byPath(_secondNotes.path, ownerId: _second.id),
      same(_secondNotes),
    );
    final restored = OxWorkspaceStore()
      ..restore(disk.loadSync()['workspaceStore']);
    addTearDown(restored.dispose);
    expect(
      restored.byPath(_firstNotes.path, ownerId: _first.id)!.content,
      _firstNotes.content,
    );
    expect(
      restored.byPath(_secondNotes.path, ownerId: _second.id)!.content,
      _secondNotes.content,
    );
  });

  test('仅有原件的记录只提供文件元数据', () async {
    final app = _app();
    const original = OxWorkspaceFile(
      path: 'report.pdf',
      ownerId: 'agent_a',
      kind: OxWorkspaceFileKind.pdf,
      original: OxWorkspaceOriginal(
        sourceAgentId: 'legacy_agent',
        relativePath: 'archive/scan.pdf',
        byteCount: 65,
      ),
    );
    app.workspaceStore.upsert(original);
    final listed = await _execute(app, 'list', context: _firstContext);
    expect(jsonDecode(listed.output), [
      {
        'path': 'report.pdf',
        'scope': 'agent',
        'kind': 'pdf',
        'status': 'ready',
        'original_only': true,
        'bytes': 65,
      },
    ]);
    final read = await _execute(
      app,
      'read',
      context: _firstContext,
      arguments: {'path': original.path},
    );
    expect(read.ok, isFalse);
    expect(read.error, contains('65 字节'));
    expect(read.error, isNot(contains('archive/scan.pdf')));
    final written = await _execute(
      app,
      'write',
      context: _firstContext,
      confirmed: true,
      arguments: {'path': original.path, 'content': 'Text'},
    );
    expect(written.ok, isFalse);
    expect(written.error, contains('只读原件'));
    expect(
      app.workspaceStore.byPath(original.path, ownerId: original.ownerId),
      same(original),
    );
  });

  test('刷新已保存的内置工具范围参数时保留授权设置', () {
    final registry = OxToolRegistry()
      ..upsert(
        const OxToolSpec(
          name: 'workspace_write',
          description: 'Saved description',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.deny,
          enabled: false,
          permissions: ['write'],
        ),
      );
    OxBuiltinTools.registerMissingSpecs(registry);
    for (final name in [
      'workspace_list',
      'workspace_search',
      'workspace_read',
      'workspace_write',
    ]) {
      final properties =
          registry.byName(name)!.toParametersSchema()['properties'] as Map;
      expect((properties['scope'] as Map)['enum'], ['agent', 'shared']);
    }
    final write = registry.byName('workspace_write')!;
    expect(write.policy, OxToolPolicy.deny);
    expect(write.enabled, isFalse);
    expect(write.permissions, ['write']);
  });
}
