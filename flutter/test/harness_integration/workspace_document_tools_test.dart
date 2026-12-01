import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _first = OxAgentSummary(id: 'agent_a', name: 'Reader');
const _second = OxAgentSummary(id: 'agent_b', name: 'Archivist');
const _firstCall = (agentId: 'agent_a', sessionId: 'session_a');
const _secondCall = (agentId: 'agent_b', sessionId: 'session_b');
const _odf = 'urn:oasis:names:tc:opendocument:xmlns';

Uint8List _zip(Map<String, List<int>> members) {
  final archive = Archive();
  for (final item in members.entries) {
    archive.add(ArchiveFile.bytes(item.key, item.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

Uint8List _deck(String first, String second) {
  String slide(String text) =>
      '<d:page><d:frame><d:text-box><x:p>$text</x:p></d:text-box></d:frame></d:page>';
  return _zip({
    'mimetype': utf8.encode('application/vnd.oasis.opendocument.presentation'),
    'content.xml': utf8.encode(
      '<o:document-content xmlns:o="$_odf:office:1.0" '
      'xmlns:x="$_odf:text:1.0" xmlns:d="$_odf:drawing:1.0">'
      '<o:body><o:presentation>${slide(first)}${slide(second)}'
      '</o:presentation></o:body></o:document-content>',
    ),
  });
}

OxAppProviders _app({OxPersistenceService? disk}) {
  final app = OxAppProviders(persistence: disk)
    ..upsertAgent(_first)
    ..upsertAgent(_second)
    ..setAgent(_second.id)
    ..ensureBuiltinTools();
  addTearDown(app.dispose);
  return app;
}

Future<Directory> _directory() async {
  final dir = await Directory.systemTemp.createTemp('ox-document-tools-');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

Future<OxWorkspaceFile> _import(
  OxAppProviders app,
  Directory dir, {
  required String owner,
  required String name,
  required List<int> bytes,
}) async {
  final input = File('${dir.path}/input-$owner-$name');
  await input.writeAsBytes(bytes);
  return app.importWorkspaceOriginal(
    path: input.path,
    name: name,
    ownerId: owner,
  );
}

Future<OxToolExecutionResult> _call(
  OxAppProviders app,
  String tool,
  Map<String, dynamic> arguments, {
  OxToolContext? context = _firstCall,
  bool confirmed = false,
  bool Function()? ownsCall,
}) => app.toolExecutor.execute(
  callId: tool,
  toolName: 'workspace_$tool',
  arguments: arguments,
  context: context,
  confirmed: confirmed,
  ownsCall: ownsCall,
);

Map<String, Object?> _json(OxToolExecutionResult result) {
  expect(result.ok, isTrue, reason: result.error);
  return (jsonDecode(result.output) as Map).cast<String, Object?>();
}

List<Map<String, Object?>> _items(Map<String, Object?> data, String key) =>
    (data[key] as List)
        .map((item) => (item as Map).cast<String, Object?>())
        .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('同一搜索定位可读文本和文件名，原有文本读取输出保持一致', () async {
    final app = _app();
    const private = OxWorkspaceFile(
      path: 'Drafts/notes.md',
      sourceName: 'Reading Notes.md',
      ownerId: 'agent_a',
      content: 'Title\r\nApproved ✦ scope snapshot\r\n',
      previousVersion: 'Unpublished replacement',
    );
    app.workspaceStore
      ..upsert(private)
      ..upsert(
        const OxWorkspaceFile(
          path: 'Drafts/notes.md',
          content: 'Shared snapshot',
        ),
      )
      ..upsert(
        const OxWorkspaceFile(
          path: 'hidden.txt',
          ownerId: 'agent_b',
          content: 'Other snapshot',
        ),
      )
      ..upsert(
        const OxWorkspaceFile(
          path: '/legacy/host.txt',
          content: 'Snapshot at an old path',
        ),
      );

    final registration = app.toolRegistry.byName('workspace_search')!;
    final properties = registration.toParametersSchema()['properties'] as Map;
    expect(properties.keys, containsAll(['query', 'scope', 'limit']));
    expect(app.toolsForAgent(_first).any((tool) => tool.name == 'workspace_search'), isTrue);

    final hits = _items(
      _json(
        await _call(app, 'search', {'query': 'snapshot', 'ownerId': 'agent_b'}),
      ),
      'hits',
    );
    expect(hits.map((row) => (row['path'], row['scope'], row['source'])), [
      (private.path, 'agent', 'text'),
      (private.path, 'shared', 'text'),
    ]);
    expect(hits.first['offset'], private.content.indexOf('snapshot'));
    expect(hits.first['snippet'], contains('Approved ✦ scope snapshot'));
    final filename = _items(
      _json(
        await _call(app, 'search', {
          'query': 'Reading Notes',
          'scope': 'agent',
        }),
      ),
      'hits',
    ).single;
    expect(filename['source'], 'filename');
    expect(filename['path'], private.path);
    expect(filename['section'], isNull);
    for (final (hit, expected) in [
      (hits.first, private.content),
      (hits.last, 'Shared snapshot'),
      (filename, private.content),
    ]) {
      final read = await _call(app, 'read', {
        for (final key in [
          'path',
          'scope',
          'section',
          'page',
          'member',
          'location',
        ])
          if (hit.containsKey(key)) key: hit[key],
      });
      expect(read.ok, isTrue, reason: read.error);
      expect(read.output, expected);
    }
    final previous = _items(
      _json(await _call(app, 'search', {'query': 'Unpublished replacement'})),
      'hits',
    );
    expect(previous, isEmpty);

    final listed = await _call(app, 'list', {});
    expect(listed.output, isNot(contains('/legacy/host.txt')));
    expect(
      (await _call(app, 'read', {'path': private.path})).output,
      private.content,
    );
    expect(
      (await _call(app, 'read', {
        'path': private.path,
        'scope': 'shared',
      })).output,
      'Shared snapshot',
    );
    expect(
      (await _call(app, 'read', {'path': '/legacy/host.txt'})).output,
      'Snapshot at an old path',
    );
    expect((await _call(app, 'search', {'query': ''})).error, contains('关键词'));
    expect(
      (await _call(app, 'search', {
        'query': 'snapshot',
        'scope': 'agent',
      }, context: null)).ok,
      isFalse,
    );
  });

  test('导入原件按真实页、成员和段定位，Agent 优先且支持共享同名', () async {
    final dir = await _directory();
    final app = _app(
      disk: OxPersistenceService(
        filePath: '${dir.path}/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    Future<OxWorkspaceFile> archive(String owner, String text) => _import(
      app,
      dir,
      owner: owner,
      name: 'review.zip',
      bytes: _zip({'agenda/Report.odp': _deck('Overview', text)}),
    );
    const marker = 'FIND0123';
    final shared = await archive('', 'Shared $marker');
    final private = await archive(_first.id, 'Private $marker');
    await archive(_second.id, 'Other $marker');

    final found = await _call(app, 'search', {
      'query': marker,
      'ownerId': _second.id,
    });
    final hits = _items(_json(found), 'hits');
    expect(
      hits.map((hit) => (hit['path'], hit['scope'])),
      unorderedEquals([(shared.path, 'shared'), (private.path, 'agent')]),
    );
    expect(found.output, isNot(contains('Other')));
    expect(found.output, isNot(contains(dir.path)));
    final hit = hits.singleWhere((row) => row['scope'] == 'agent');
    expect(hit, containsPair('source', 'original'));
    expect(hit, containsPair('page', 2));
    expect(hit, containsPair('member', 'agenda/Report.odp'));
    expect(hit, containsPair('location', 'agenda/Report.odp · 第 2 张幻灯片'));
    final preview = _items(
      _json(
        await _call(app, 'read', {
          'path': hit['path'],
          'page': hit['page'],
          'member': hit['member'],
          'location': hit['location'],
          'section': hit['section'],
        }),
      ),
      'sections',
    ).single;
    expect(preview['text'], 'Private $marker');
    expect(preview['page'], 2);
    expect(preview['member'], hit['member']);

    final sharedPage = _items(
      _json(
        await _call(app, 'read', {
          'path': private.path,
          'scope': 'shared',
          'page': 2,
        }),
      ),
      'sections',
    ).single;
    expect(sharedPage['text'], 'Shared $marker');
    final otherPage = _items(
      _json(
        await _call(app, 'read', {
          'path': private.path,
          'scope': 'agent',
          'page': 2,
        }, context: _secondCall),
      ),
      'sections',
    ).single;
    expect(otherPage['text'], 'Other $marker');

    final uiHit = (await app.workspaceDocumentIndex!.search([
      private,
    ], marker)).single;
    expect(uiHit.page, isNull);
    expect(uiHit.sourcePage, 2);
    expect(
      (await _call(app, 'read', {'path': private.path, 'page': 0})).error,
      contains('page'),
    );
    expect(
      (await _call(app, 'read', {'path': private.path, 'page': 7})).error,
      contains('未找到指定的段'),
    );
  });

  test('原件按段翻页和长段续读在索引重载后保留准确位置', () async {
    final dir = await _directory();
    final vault = SyntheticKeyedVault();
    final state = '${dir.path}/state.json';
    final app = _app(
      disk: OxPersistenceService(filePath: state, vaultClient: vault),
    );
    final text = 'Z${'🚀' * 3000}END';
    final original = await _import(
      app,
      dir,
      owner: _first.id,
      name: 'notes.zip',
      bytes: _zip({
        'short.txt': utf8.encode('Short row'),
        'long.txt': utf8.encode(text),
      }),
    );
    final fileArgs = {'path': original.path, 'scope': 'agent', 'limit': 1};
    final first = _json(await _call(app, 'read', fileArgs));
    expect(_items(first, 'sections').single['member'], 'short.txt');
    expect(first['partial'], isFalse);

    final reopened =
        OxAppProviders(
            persistence: OxPersistenceService(
              filePath: state,
              vaultClient: vault,
            ),
          )
          ..restoreFromDisk()
          ..ensureBuiltinTools();
    addTearDown(reopened.dispose);
    final next = _json(
      await _call(reopened, 'read', {
        ...fileArgs,
        'cursor': first['next_cursor'],
      }),
    );
    final prefix = _items(next, 'sections').single;
    expect(prefix['member'], 'long.txt');
    expect((prefix['text'] as String).length, 4095);
    final last = _json(
      await _call(reopened, 'read', {
        ...fileArgs,
        'cursor': next['next_cursor'],
      }),
    );
    final suffix = _items(last, 'sections').single;
    expect(suffix['section'], prefix['section']);
    expect(suffix['text_offset'], 4095);
    expect('${prefix['text']}${suffix['text']}', text);
    expect(last['next_cursor'], isNull);
    expect(
      (await _call(reopened, 'read', {
        ...fileArgs,
        'member': 'long.txt',
        'cursor': next['next_cursor'],
      })).error,
      contains('续读位置'),
    );
  });

  test('原件读取和检索在调用授权撤回或原件移除后不交付正文', () async {
    final dir = await _directory();
    final app = _app(
      disk: OxPersistenceService(
        filePath: '${dir.path}/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    final data = _zip({'notes.txt': utf8.encode('Private text KEY756')});
    final file = await _import(
      app,
      dir,
      owner: _first.id,
      name: 'record.zip',
      bytes: data,
    );
    final shared = await _import(
      app,
      dir,
      owner: '',
      name: 'record.zip',
      bytes: data,
    );
    await app.workspaceDocumentIndex!.preview(file);
    final args = {'path': file.path, 'scope': 'agent'};

    var ownsCall = true;
    final read = _call(app, 'read', args, ownsCall: () => ownsCall);
    ownsCall = false;
    final revoked = await read;
    expect(revoked.denied, isTrue, reason: revoked.error);
    expect(revoked.output, isEmpty);

    app.toolRegistry.setPolicy('workspace_search', OxToolPolicy.ask);
    final asked = await _call(app, 'search', {'query': 'KEY756'});
    expect(asked.needsConfirmation, isTrue);
    final search = _call(app, 'search', {'query': 'KEY756'}, confirmed: true);
    app.toolRegistry.setPolicy('workspace_search', OxToolPolicy.deny);
    final denied = await search;
    expect(denied.denied, isTrue);
    expect(denied.output, isEmpty);

    app.toolRegistry.setPolicy('workspace_search', OxToolPolicy.auto);
    final removedWhileReading = _call(app, 'read', args);
    app.workspaceStore.remove(file.path, ownerId: _first.id);
    final stale = await removedWhileReading;
    expect(stale.ok, isFalse);
    expect(stale.output, isEmpty);
    expect(stale.error, contains('原件已移除'));

    app.workspaceStore.upsert(file);
    await app.removeWorkspaceFile(file);
    expect((await _call(app, 'read', args)).output, '未找到文件：${file.path}');
    final hits = _items(
      _json(await _call(app, 'search', {'query': 'KEY756'})),
      'hits',
    );
    expect(hits.single['scope'], 'shared');
    expect(app.workspaceStore.byPath(shared.path), same(shared));
  });

  test('本地缓存中没有转写时，媒体工具只读取已有正文', () async {
    final dir = await _directory();
    final app = _app(
      disk: OxPersistenceService(
        filePath: '${dir.path}/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    final samples = Uint8List(44 + 3200);
    final wav = ByteData.sublistView(samples);
    samples.setAll(0, ascii.encode('RIFF'));
    wav.setUint32(4, samples.length - 8, Endian.little);
    samples.setAll(8, ascii.encode('WAVEfmt '));
    wav
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, 16000, Endian.little)
      ..setUint32(28, 32000, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    samples.setAll(36, ascii.encode('data'));
    wav.setUint32(40, samples.length - 44, Endian.little);
    final file = await _import(
      app,
      dir,
      owner: '',
      name: 'audio.wav',
      bytes: samples,
    );
    final hits = _items(
      _json(await _call(app, 'search', {'query': 'audio.wav'})),
      'hits',
    );
    expect(hits.single['source'], 'filename');
    final attempted = await _call(app, 'read', {'path': file.path});
    expect(attempted.ok, isFalse);
    expect(attempted.output, isEmpty);
    expect(attempted.error, isNot(contains(dir.path)));
  });
}
