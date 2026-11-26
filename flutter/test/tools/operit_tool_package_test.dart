import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

const script = '''
/* METADATA
{
  "name": "unit_conversion",
  "display_name": {"en": "Unit conversion", "zh": "单位换算"},
  "version": "1.2.0",
  "tools": [
    {"name": "to_celsius", "description": {"zh": "换算为摄氏度"}, "parameters": [{"name": "fahrenheit"}]},
    {"name": "guide", "advice": true}
  ]
}
*/
throw new Error('Only metadata is read');
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('已保存的归档仅运行所选子包的同名导出', () async {
    final dir = await Directory.systemTemp.createTemp('ox-toolpkg-execution-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/conversion.toolpkg');
    final archive = Uint8List.fromList([1, 2, 3]);
    await file.writeAsBytes(archive);
    const fileChannel = MethodChannel('orionekox/file_picker');
    const runner = MethodChannel('orionekox/operit_script');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final executionEntries = <List<String>>[];
    Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));
    messenger.setMockMethodCallHandler(fileChannel, (call) async {
      final names = List<String>.from(call.arguments['entries'] as List);
      final input = call.arguments['archive'];
      if (input != null) {
        expect(input, archive);
        executionEntries.add(names);
      }
      if (names.contains('manifest.json')) {
        return {
          'manifest.json': bytes(
            jsonEncode({
              'toolpkg_id': 'units',
              'main': 'main.js',
              'subpackages': [
                {'id': 'temp', 'entry': 'packages/temp.js'},
                {'id': 'other', 'entry': 'packages/other.js'},
              ],
            }),
          ),
        };
      }
      return {for (final name in names) name: bytes('$script\n// $name')};
    });
    messenger.setMockMethodCallHandler(runner, (call) async {
      expect(call.arguments['tool'], 'to_celsius');
      expect(call.arguments['source'], endsWith('// packages/other.js'));
      expect(call.arguments['entry'], 'packages/other.js');
      expect(call.arguments['archive'], archive);
      return '0';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(fileChannel, null);
      messenger.setMockMethodCallHandler(runner, null);
    });
    final store = OxOperitPackageStore(statePath: '${dir.path}/state.json');
    await store.install(
      await store.prepare(
        OxPickedFile(
          path: file.path,
          name: 'conversion.toolpkg',
          sizeBytes: archive.length,
        ),
      ),
    );
    await file.delete();
    executionEntries.clear();
    final registry = OxToolRegistry();
    final tools = OxOperitChatTools(store, registry);
    tools.enable((await store.list()).single);
    expect(registry.tools, hasLength(2));
    final selected = registry.tools.singleWhere(
      (spec) => spec.name.startsWith('operit_other_'),
    );
    expect(await tools.execute(selected, {'fahrenheit': 32}), '0');
    expect(executionEntries, [
      ['manifest.json', 'manifest.hjson'],
      ['packages/other.js'],
    ]);
  });

  test('读取多语言名称、参数和说明工具', () {
    final preview = OxOperitToolPackageReader.parseScript('\uFEFF$script');
    expect(preview.name, '单位换算');
    expect(preview.version, '1.2.0');
    expect(preview.tools.first.parameters, ['fahrenheit']);
    expect(preview.tools.first.description, '换算为摄氏度');
    expect(preview.tools.last.advice, isTrue);
  });

  test('安装和旧清单恢复均保留 values 内的名称、工具说明和参数说明', () async {
    final dir = await Directory.systemTemp.createTemp('ox-package-labels-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/units.js');
    await file.writeAsString('''/* METADATA
{
  "name": "units",
  "display_name": {"values": {"en": "Units", "zh": "单位换算"}},
  "tools": [{
    "name": "scale",
    "description": {"values": {"zh": " ", "en": "Scale a quantity"}},
    "parameters": [{
      "name": "amount", "type": "number", "required": true,
      "description": {"values": {"en": "Quantity", "zh": "待换算的数量"}}
    }]
  }]
}
*/
''');
    final store = OxOperitPackageStore(statePath: '${dir.path}/state.json');
    final draft = await store.prepare(
      OxPickedFile(
        path: file.path,
        name: 'units.js',
        sizeBytes: file.lengthSync(),
      ),
    );
    expect(draft.package.name, '单位换算');
    await store.install(draft);
    final saved = (await store.list()).single;
    expect(saved.package.name, draft.package.name);
    final registry = OxToolRegistry();
    OxOperitChatTools(store, registry).enable(saved);
    final spec = registry.tools.single;
    expect(spec.description, 'Scale a quantity');
    expect(spec.inputSchema['properties']['amount']['description'], '待换算的数量');
    expect(spec.inputSchema['required'], ['amount']);
    expect(spec.policy, OxToolPolicy.ask);

    final record = File('${dir.path}/operit-packages/${saved.key}.oxpkg');
    final bytes = await record.readAsBytes();
    final offset = 4 + ByteData.sublistView(bytes).getUint32(0);
    final old = jsonDecode(utf8.decode(bytes.sublist(4, offset))) as Map;
    old.remove('indexVersion');
    old['name'] = 'units';
    final oldTool = (old['tools'] as List).single;
    oldTool['description'] = '';
    oldTool['inputSchema']['properties']['amount'].remove('description');
    final oldHeader = utf8.encode(jsonEncode(old));
    await record.writeAsBytes([
      ...(ByteData(4)..setUint32(0, oldHeader.length)).buffer.asUint8List(),
      ...oldHeader,
      ...bytes.sublist(offset),
    ]);
    await file.delete();
    registry.upsert(
      spec.copyWith(
        description: 'scale',
        inputSchema: oldTool['inputSchema'],
        enabled: false,
        policy: OxToolPolicy.deny,
      ),
    );
    final reopened = OxOperitPackageStore(statePath: '${dir.path}/state.json');
    expect(reopened.find(saved.key)!.package.name, 'units');
    final restored = (await OxOperitChatTools(
      reopened,
      registry,
    ).listPackages()).single;
    expect(restored.package.name, '单位换算');
    expect(reopened.find(saved.key)!.package.name, restored.package.name);
    expect(restored.sourceDigest, saved.sourceDigest);
    expect(await reopened.readSource(restored), bytes.sublist(offset));
    final restoredSpec = registry.tools.single;
    expect(restoredSpec.server, spec.server);
    expect(restoredSpec.enabled, isFalse);
    expect(restoredSpec.policy, OxToolPolicy.deny);
    expect(restoredSpec.description, spec.description);
    expect(restoredSpec.inputSchema, spec.inputSchema);
  });

  test('缺少头部声明和重复工具名时报错', () {
    expect(
      () => OxOperitToolPackageReader.parseScript('let x = 1;\n$script'),
      throwsFormatException,
    );
    expect(
      () => OxOperitToolPackageReader.parseScript(
        script.replaceFirst('guide', 'to_celsius'),
      ),
      throwsFormatException,
    );
  });

  test('按 manifest 读取 ZIP 子包并展示命名空间', () async {
    final channel = const MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final requested = <List<String>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final entries = call.arguments['entries'].cast<String>() as List<String>;
      requested.add(entries);
      Uint8List bytes(String value) => Uint8List.fromList(utf8.encode(value));
      if (entries.contains('manifest.json')) {
        return {
          'manifest.json': bytes('''
{
  "toolpkg_id": "org.example.conversion",
  "display_name": {"values": {"en": "Conversion", "zh": "换算工具"}},
  "subpackages": [{"id": "temp", "entry": "packages/temp.js"}],
  "main": "main.js"
}
'''),
        };
      }
      return {'packages/temp.js': bytes(script)};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final preview = await OxOperitToolPackageReader().read(
      const OxPickedFile(
        path: 'conversion.toolpkg',
        name: 'conversion.toolpkg',
        sizeBytes: 0,
      ),
    );
    expect(preview.name, '换算工具');
    expect(preview.tools.first.name, 'temp:to_celsius');
    expect(requested, [
      ['manifest.json', 'manifest.hjson'],
      ['packages/temp.js'],
    ]);
  });
}
