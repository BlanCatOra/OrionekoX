import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/migration/ox_legacy_workspaces.dart';

const _aliases = {
  'legacy-a': 'a',
  'legacy-b': 'b',
  'legacy-deleted': 'deleted',
};
const _agents = [
  {'id': 'a'},
  {'id': 'b', 'archived': true},
];

Future<File> _write(Directory root, String relative, List<int> bytes) async {
  final file = File('${root.path}/$relative');
  await file.parent.create(recursive: true);
  return file.writeAsBytes(bytes, flush: true);
}

OxWorkspaceStore _load(Map<String, dynamic> state) =>
    OxWorkspaceStore()
      ..restore(state['workspaceStore'] as Map<String, dynamic>? ?? const {});

void main() {
  test('工作区的同路径文件独立保存、替换和移除', () {
    const fileA = OxWorkspaceFile(
      path: 'docs/a.md',
      ownerId: 'a',
      content: 'a',
    );
    const fileB = OxWorkspaceFile(
      path: 'docs/a.md',
      ownerId: 'b',
      content: 'b',
    );
    final store = OxWorkspaceStore()
      ..upsert(fileA)
      ..upsert(fileB);
    addTearDown(store.dispose);
    expect(store.hasFiles, isFalse);
    expect(store.files, isEmpty);
    expect(store.usableFiles, isEmpty);
    expect(store.availablePath(fileA.path), fileA.path);
    expect(store.availablePath(fileA.path, ownerId: 'a'), 'docs/a (2).md');

    const shared = OxWorkspaceFile(path: 'docs/a.md', content: 'shared');
    store.upsert(shared);
    store.updateContent(fileA.path, 'edit', ownerId: fileA.ownerId);
    store.setExcerpt(fileA.path, 'excerpt', ownerId: fileA.ownerId);
    store.setStatus(
      fileA.path,
      OxWorkspaceStatus.processing,
      ownerId: fileB.ownerId,
    );
    final edited = store.byPath(fileA.path, ownerId: fileA.ownerId)!;
    expect(
      [edited.content, edited.previousVersion, edited.selectedExcerpt],
      ['edit', 'a', 'excerpt'],
    );
    expect(store.hasFiles, isTrue);
    expect(store.usableFiles, [shared]);
    expect(store.filesForOwner('b').single.content, fileB.content);
    expect(
      store.filesForOwner('b').single.status,
      OxWorkspaceStatus.processing,
    );

    final replacing = edited.copyWith(content: 'persisted');
    expect(replacing.ownerId, fileA.ownerId);
    final restored = OxWorkspaceStore()
      ..restore(store.toJson(replacing: replacing));
    addTearDown(restored.dispose);
    expect(restored.allFiles.map((file) => file.content), [
      'persisted',
      'b',
      'shared',
    ]);
    restored.remove(fileA.path);
    expect(restored.hasFiles, isFalse);
    restored.remove(fileA.path, ownerId: 'b');
    expect(restored.filesForOwner('a').single.content, 'persisted');
    expect(restored.filesForOwner('b'), isEmpty);
  });

  test('损坏的归属与缺少归属的原件不会出现在共享工作区', () {
    final store = OxWorkspaceStore()
      ..restore({
        'files': [
          {'path': 'shared.txt', 'content': 'legacy shared'},
          for (final badOwner in [
            null,
            42,
            false,
            'a/b',
            ' ',
            ' a',
            '..',
            'a\n',
          ])
            {
              'path': 'private-$badOwner.txt',
              'ownerId': badOwner,
              'content': 'private',
            },
          {
            'path': 'original.bin',
            'original': {
              'sourceAgentId': 'legacy-a',
              'relativePath': 'original.bin',
              'byteCount': 1,
            },
          },
          {
            'path': 'invalid.bin',
            'ownerId': 'a',
            'original': {
              'sourceAgentId': 'legacy-a',
              'relativePath': '../invalid.bin',
              'byteCount': 1,
            },
          },
          {'path': 'shared.txt', 'content': 'duplicate'},
          {'path': 'shared.txt', 'ownerId': 'a', 'content': 'private a'},
        ],
      });
    addTearDown(store.dispose);
    expect(store.files.single.content, 'legacy shared');
    expect(store.filesForOwner('a').single.content, 'private a');
    expect(store.allFiles, hasLength(2));
  });

  group('旧版工作区迁移', () {
    late Directory files;

    setUp(() async {
      files = await Directory.systemTemp.createTemp('ox-legacy-workspaces-');
    });

    tearDown(() => files.delete(recursive: true));

    test('保留原始字节和嵌套路径，重名文件按归属独立保存', () async {
      const text = '示例 🧪\r\n下一行\n第三行\r';
      final bytes = OxWorkspaceDocuments.encode(text, bom: true);
      final original = await _write(
        files,
        'oxworkspace/legacy-a/docs/文档 #%.md',
        bytes,
      );
      await _write(
        files,
        'oxworkspace/legacy-a/docs/文档 #% (2).md',
        utf8.encode('自然文件名'),
      );
      await _write(
        files,
        'oxworkspace/legacy-b/docs/文档 #%.md',
        utf8.encode('另一个归属'),
      );
      await _write(
        files,
        'oxworkspace/legacy-a/docs/waifu.md',
        utf8.encode('普通嵌套文件'),
      );
      await _write(
        files,
        'oxworkspace/legacy-a/waifu.md.invalid-notes',
        utf8.encode('普通文件'),
      );
      await _write(
        files,
        'oxworkspace/legacy-deleted/docs/a.md',
        utf8.encode('已删除归属'),
      );
      const attachment =
          'attachments/4d5a009a-50d7-4588-ada4-105ab94f47e7_note.txt';
      const skipped = [
        'waifu.md',
        'waifu.md.new',
        'waifu.md.bak',
        'waifu.md.invalid-123456-dab176',
        'waifu.md.invalid-123456-dab176.bak',
        '.oxcache/preview.jpg',
        '$attachment.part',
        'removed.txt',
      ];
      await _write(
        files,
        'oxworkspace/legacy-a/$attachment',
        utf8.encode('已保存附件'),
      );
      for (final path in skipped) {
        await _write(files, 'oxworkspace/legacy-a/$path', utf8.encode('保留源文件'));
      }
      await _write(files, 'unmanaged.txt', utf8.encode('未迁移内容'));
      await Link('${files.path}/oxworkspace/legacy-a/shared-link.txt')
          .create('${files.path}/unmanaged.txt');
      await Link('${files.path}/oxworkspace/legacy-a/link-dir')
          .create('${files.path}/oxworkspace/legacy-b');

      final result = await oxPlanLegacyWorkspaces(
        files: files,
        current: {
          'agents': _agents,
          'workspaceStore': {
            'otherSetting': 3,
            'files': [
              {'path': 'docs/文档 #%.md', 'content': '共享文件'},
              {'path': 'docs/文档 #%.md', 'ownerId': 'a', 'content': '现有文件'},
            ],
          },
        },
        agentIds: _aliases,
        completedPaths: const {
          'legacy-a': ['removed.txt'],
        },
      );
      final store = _load(result.state);
      addTearDown(store.dispose);
      expect(result.hasPending, isFalse);
      expect(result.state['workspaceStore']['otherSetting'], 3);
      expect(store.files.single.content, '共享文件');
      expect(store.byPath('docs/文档 #%.md', ownerId: 'a')?.content, '现有文件');
      expect(store.byPath('docs/文档 #% (2).md', ownerId: 'a')?.content, '自然文件名');
      final migrated = store.byPath('docs/文档 #% (3).md', ownerId: 'a')!;
      expect(migrated.content, text);
      expect(migrated.utf8Bom, isTrue);
      expect(
        OxWorkspaceDocuments.encode(migrated.content, bom: migrated.utf8Bom),
        bytes,
      );
      expect(await original.readAsBytes(), bytes);
      expect(store.filesForOwner('b').single.content, '另一个归属');
      expect(store.filesForOwner('deleted'), isEmpty);
      expect(store.byPath('docs/waifu.md', ownerId: 'a')?.content, '普通嵌套文件');
      expect(
        store.byPath('waifu.md.invalid-notes', ownerId: 'a')?.content,
        '普通文件',
      );
      expect(store.byPath(attachment, ownerId: 'a')?.content, '已保存附件');
      for (final path in [
        ...skipped,
        'shared-link.txt',
        'link-dir/docs/文档 #%.md',
      ]) {
        expect(store.byPath(path, ownerId: 'a'), isNull);
      }
      expect(result.completedPaths['legacy-a'], contains('removed.txt'));
      expect(result.completedPaths['legacy-deleted'], isNull);

      final retry = await oxPlanLegacyWorkspaces(
        files: files,
        current: result.state,
        agentIds: _aliases,
        completedPaths: result.completedPaths,
      );
      expect(retry.state, same(result.state));
      expect(retry.completedPaths, result.completedPaths);
      expect(retry.hasPending, isFalse);
    });

    test('原件索引保留实际字节，可验证摘要、时间、大小与角色归属', () async {
      const raw = [0x00, 0xff, 0x05, 0x16];
      final original = await _write(
        files,
        'oxworkspace/legacy-a/docs/data.dat',
        raw,
      );
      await _write(files, 'oxworkspace/legacy-a/image.png', [
        0x89,
        0x50,
        0x4e,
        0x47,
      ]);
      final large = Uint8List(512 * 1024 + 1)
        ..fillRange(0, 512 * 1024 + 1, 0x41);
      await _write(files, 'oxworkspace/legacy-a/large.txt', large);
      final migrated = await oxPlanLegacyWorkspaces(
        files: files,
        current: {'agents': _agents},
        agentIds: _aliases,
        completedPaths: const {},
      );
      final store = _load(migrated.state);
      addTearDown(store.dispose);
      final binary = store.byPath('docs/data.dat', ownerId: 'a')!;
      final metadata = binary.original!;
      expect(binary.status, OxWorkspaceStatus.ready);
      expect(binary.origin, OxWorkspaceOrigin.originalReadOnly);
      expect(metadata.relativePath, 'docs/data.dat');
      expect(metadata.sourceAgentId, 'legacy-a');
      expect(metadata.byteCount, raw.length);
      expect(metadata.sha256, sha256.convert(raw).toString());
      expect(
        metadata.modifiedAt,
        (await original.lastModified()).millisecondsSinceEpoch,
      );
      expect(store.byPath('image.png', ownerId: 'a')!.original?.byteCount, 4);
      expect(
        store.byPath('large.txt', ownerId: 'a')!.original?.byteCount,
        large.length,
      );
      store.updateContent(binary.path, '虚假文本', ownerId: 'a');
      store.setExcerpt(binary.path, '虚假摘录', ownerId: 'a');
      expect(store.byPath(binary.path, ownerId: 'a'), same(binary));
      final attempted = binary.copyWith(
        content: '虚假文本',
        previousVersion: '虚假历史',
      );
      expect(attempted.content, isEmpty);
      expect(attempted.hasPreviousVersion, isFalse);

      Future<File?> resolve(OxWorkspaceFile document) =>
          oxResolveLegacyWorkspaceOriginal(
            files: files,
            document: document,
            agentIds: _aliases,
          );
      expect(await (await resolve(binary))!.readAsBytes(), raw);
      expect(
        await (await resolve(store.byPath('large.txt', ownerId: 'a')!))!
            .readAsBytes(),
        large,
      );
      expect(
        await resolve(
          OxWorkspaceFile(path: binary.path, ownerId: 'b', original: metadata),
        ),
        isNull,
      );
      expect(
        await resolve(
          OxWorkspaceFile(
            path: binary.path,
            ownerId: 'a',
            original: const OxWorkspaceOriginal(
              sourceAgentId: 'legacy-a',
              relativePath: 'docs/data.dat',
              byteCount: 3,
            ),
          ),
        ),
        isNull,
      );
      await original.setLastModified(
        DateTime.fromMillisecondsSinceEpoch(metadata.modifiedAt! - 2000),
      );
      expect(await resolve(binary), isNull);
      await original.writeAsBytes([0x00, 0xfe, 0x05, 0x16]);
      await original.setLastModified(
        DateTime.fromMillisecondsSinceEpoch(metadata.modifiedAt!),
      );
      expect(
        (await original.lastModified()).millisecondsSinceEpoch,
        metadata.modifiedAt,
      );
      expect(await resolve(binary), isNull);
      await original.writeAsBytes(raw);
      await original.setLastModified(
        DateTime.fromMillisecondsSinceEpoch(metadata.modifiedAt!),
      );
      final moved = await original.parent.rename('${files.path}/moved');
      await Link(original.parent.path).create(moved.path);
      expect(await resolve(binary), isNull);
    });

    test('内联正文的总量有界，其余文本可导出原件', () async {
      const textSize = 512 * 1024;
      final chunk = Uint8List(textSize)..fillRange(0, textSize, 0x41);
      for (var i = 0; i < 9; i++) {
        await _write(files, 'oxworkspace/legacy-a/$i.txt', chunk);
      }
      final result = await oxPlanLegacyWorkspaces(
        files: files,
        current: {'agents': _agents},
        agentIds: _aliases,
        completedPaths: const {},
      );
      final store = _load(result.state);
      addTearDown(store.dispose);
      final imported = store.filesForOwner('a');
      expect(result.hasPending, isFalse);
      expect(
        imported.where((file) => file.content.length == textSize),
        hasLength(8),
      );
      final indexed = imported.singleWhere((file) => file.original != null);
      expect(indexed.original!.byteCount, textSize);
      expect(indexed.content, isEmpty);
      final file = await oxResolveLegacyWorkspaceOriginal(
        files: files,
        document: indexed,
        agentIds: _aliases,
      );
      expect(await file!.readAsBytes(), chunk);
    });

    test('分批续迁，已删除的目录项保留收据且不会重新登记', () async {
      const directory = 'oxworkspace/legacy-a';
      for (var i = 0; i < 515; i++) {
        await _write(files, '$directory/$i.txt', [0x41]);
      }
      final first = await oxPlanLegacyWorkspaces(
        files: files,
        current: {'agents': _agents},
        agentIds: _aliases,
        completedPaths: const {},
      );
      expect(first.hasPending, isTrue);
      expect(first.completedPaths['legacy-a'], hasLength(512));
      final removedPath = first.completedPaths['legacy-a']!.first;
      final firstStore = _load(first.state)..remove(removedPath, ownerId: 'a');
      addTearDown(firstStore.dispose);
      final next = await oxPlanLegacyWorkspaces(
        files: files,
        current: {...first.state, 'workspaceStore': firstStore.toJson()},
        agentIds: _aliases,
        completedPaths: first.completedPaths,
      );
      final nextStore = _load(next.state);
      addTearDown(nextStore.dispose);
      expect(next.hasPending, isFalse);
      expect(next.completedPaths['legacy-a'], hasLength(515));
      expect(nextStore.filesForOwner('a'), hasLength(514));
      expect(nextStore.byPath(removedPath, ownerId: 'a'), isNull);
      expect(
        await File('${files.path}/$directory/$removedPath').readAsString(),
        'A',
      );
    });
  });
}
