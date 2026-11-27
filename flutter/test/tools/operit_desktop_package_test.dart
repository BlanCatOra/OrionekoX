import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

Uint8List toolPackage(
  Map<String, String> scripts, {
  bool includeNotes = false,
}) {
  final zip = Archive()
    ..addFile(
      ArchiveFile.string(
        'manifest.json',
        jsonEncode({
          'toolpkg_id': 'proofreading',
          'display_name': '校样清单',
          'version': '1',
          'subpackages': [
            for (final path in scripts.keys)
              {'id': path.split('/').first, 'entry': path},
          ],
        }),
      ),
    );
  for (final script in scripts.entries) {
    zip.addFile(ArchiveFile.string(script.key, script.value));
  }
  if (includeNotes) {
    zip.addFile(
      ArchiveFile.string('reference.txt', 'a' * (2 * 1024 * 1024 + 1)),
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(zip));
}

const script = '''/* METADATA
{"name":"pages","tools":[{"name":"count","description":{"zh":"统计页码"}}]}
*/
throw new Error("只读取声明");
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
  tearDown(() => debugDefaultTargetPlatformOverride = null);
  test('Linux 从文件和已保存字节读取声明；移走原文件后仍保留子包归属', () async {
    final dir = await Directory.systemTemp.createTemp('ox-package-library-');
    addTearDown(() => dir.delete(recursive: true));
    final bytes = toolPackage({
      'pages/entry.js': script,
      'proof/entry.js': script,
    }, includeNotes: true);
    final source = File('${dir.path}/proof.toolpkg')..writeAsBytesSync(bytes);
    final file = OxPickedFile(
      path: source.path,
      name: 'proof.toolpkg',
      sizeBytes: bytes.length,
    );
    final preview = await OxOperitToolPackageReader().read(file);
    expect(preview.id, 'proofreading');
    expect(preview.tools.map((tool) => tool.name), [
      'pages:count',
      'proof:count',
    ]);
    final state = '${dir.path}/state.json';
    final store = OxOperitPackageStore(statePath: state);
    final draft = await store.prepare(file);
    await store.install(draft);
    await source.delete();
    final cold = OxOperitPackageStore(statePath: state);
    final installed = (await cold.list()).single;
    expect(installed.package.name, '校样清单');
    expect(installed.package.tools.map((tool) => tool.description), [
      '统计页码',
      '统计页码',
    ]);
    expect(installed.sourceDigest, draft.sourceDigest);
    expect(await cold.readSource(installed), bytes);
  }, skip: !Platform.isLinux);
  test('Linux 为整批所选入口共用 2 MiB，缺少根清单可重选', () async {
    final reader = OxOperitToolPackageReader();
    const file = OxPickedFile(
      path: 'unused',
      name: 'proof.toolpkg',
      sizeBytes: 0,
    );
    final large = script + ' ' * (1024 * 1024);
    await expectLater(
      reader.read(
        file,
        sourceBytes: toolPackage({'pages/a.js': large, 'proof/b.js': large}),
      ),
      throwsA(
        isA<FormatException>().having((e) => e.message, '原因', contains('过大')),
      ),
    );
    final hjson = Archive()
      ..addFile(ArchiveFile.string('manifest.hjson', '{toolpkg_id: limits}'));
    await expectLater(
      reader.read(
        file,
        sourceBytes: Uint8List.fromList(ZipEncoder().encode(hjson)),
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '原因',
          contains('HJSON'),
        ),
      ),
    );
    final empty = ZipEncoder().encode(
      Archive()..addFile(ArchiveFile.string('notes.txt', '原文')),
    );
    await expectLater(
      reader.read(file, sourceBytes: Uint8List.fromList(empty)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '原因',
          contains('缺少 manifest'),
        ),
      ),
    );
  }, skip: !Platform.isLinux);
}
