import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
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
  test('Linux 读取 HJSON 根清单和子包，保存后可从原始字节重建清单', () async {
    const manifest = """
# 根对象可省略花括号
toolpkg_id: catalog
display_name: 书目核对
version: '1.2'
subpackages: [
  {
    id: shelf
    entry: packages/cards.js
  }
]
""";
    const script = """/* METADATA
{
  name: cards
  tools: [
    {
      name: list_cards
      description: {
        zh: '''
          仅显示书名
          保留 # 和引号 "。
          '''
      }
      parameters: [
        { name: "page", type: "number", required: true }
      ]
    }
  ]
}
*/
throw new Error("只读取声明");
""";
    final zip = Archive()
      ..addFile(ArchiveFile.string('manifest.hjson', '\uFEFF$manifest'))
      ..addFile(ArchiveFile.string('packages/cards.js', script));
    final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
    final dir = await Directory.systemTemp.createTemp('ox-hjson-library-');
    addTearDown(() => dir.delete(recursive: true));
    final source = File('${dir.path}/catalog.toolpkg')..writeAsBytesSync(bytes);
    final file = OxPickedFile(
      name: 'catalog.toolpkg',
      path: source.path,
      sizeBytes: bytes.length,
    );
    final path = '${dir.path}/state.json';
    final store = OxOperitPackageStore(statePath: path);
    final draft = await store.prepare(file);
    final preview = draft.package;
    expect(preview.name, '书目核对');
    expect(preview.version, '1.2');
    final tool = preview.tools.single;
    expect(tool.name, 'shelf:list_cards');
    expect(tool.description, '仅显示书名\n保留 # 和引号 "。');
    expect(tool.inputSchema['required'], ['page']);
    await store.install(draft);
    await source.delete();
    final cold = OxOperitPackageStore(statePath: path);
    final record = (await cold.list()).single;
    final restored = await OxOperitToolPackageReader().read(
      file,
      sourceBytes: await cold.readSource(record),
    );
    expect(record.package.tools.single.name, tool.name);
    expect(restored.tools.single.description, tool.description);
    expect(restored.tools.single.inputSchema, tool.inputSchema);
  }, skip: !Platform.isLinux);

  test('Linux 独立脚本支持 HJSON；清单有语法错误时给出位置', () async {
    const file = OxPickedFile(name: 'index.ts', path: '', sizeBytes: 0);
    Future<OxOperitToolPackage> read(String header) =>
        OxOperitToolPackageReader().read(
          file,
          sourceBytes: Uint8List.fromList(
            utf8.encode('/* METADATA\n$header\n*/'),
          ),
        );
    expect((await read('name: cards\r\n# 工具包')).id, 'cards');
    await expectLater(
      read('{\nname: cards\nbroken: [\n}'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          '行列',
          matches(r'^HJSON 清单在第 [0-9]+ 行、第 [0-9]+ 列附近无法解析$'),
        ),
      ),
    );
    await expectLater(
      read('[1, 2]'),
      throwsA(
        isA<FormatException>().having((e) => e.message, '根类型', contains('对象')),
      ),
    );
  }, skip: !Platform.isLinux);
  test('Android 的 HJSON 仍经原有原生解析通道读取', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return '{"name":"native","tools":[]}';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final package = await OxOperitToolPackageReader().read(
      const OxPickedFile(name: 'native.js', path: '', sizeBytes: 0),
      sourceBytes: Uint8List.fromList(
        utf8.encode('/* METADATA\nname: native\n*/'),
      ),
    );
    expect(package.id, 'native');
    expect(calls.single.method, 'decodeOperitHjson');
    expect(calls.single.arguments['source'], '\nname: native\n');
  });
}
