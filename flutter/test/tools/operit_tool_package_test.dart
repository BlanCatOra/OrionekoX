import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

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

  test('读取多语言名称、参数和说明工具', () {
    final preview = OxOperitToolPackageReader.parseScript('\uFEFF$script');
    expect(preview.name, '单位换算');
    expect(preview.version, '1.2.0');
    expect(preview.tools.first.parameters, ['fahrenheit']);
    expect(preview.tools.first.description, '换算为摄氏度');
    expect(preview.tools.last.advice, isTrue);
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
  "display_name": "换算工具",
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
