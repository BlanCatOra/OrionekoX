import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late File source;
  late OxOperitPackageStore store;
  OxPickedFile selected() => OxPickedFile(
    path: source.path,
    name: 'units.js',
    sizeBytes: source.lengthSync(),
  );

  String script(String version) =>
      '''
/* METADATA
{
  "name": "units",
  "version": "$version",
  "tools": [{"name": "convert", "parameters":[{"name":"value"}]}]
}
*/
exports.convert = ({value}) => value * 100;
''';

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-operit-store-');
    source = File('${root.path}/units.js')..writeAsStringSync(script('1.0'));
    store = OxOperitPackageStore(statePath: '${root.path}/state.json');
  });

  tearDown(() => root.delete(recursive: true));

  test('保存原始脚本，重启后读取并移除', () async {
    final draft = await store.prepare(selected());
    expect(await store.list(), isEmpty);
    await store.install(draft);
    final bytes = source.readAsBytesSync();
    final directory = Directory('${root.path}/operit-packages');
    final artifact = directory
        .listSync()
        .whereType<File>()
        .single
        .readAsBytesSync();
    expect(artifact.sublist(artifact.length - bytes.length), bytes);
    await source.delete();

    final reopened = OxOperitPackageStore(statePath: '${root.path}/state.json');
    final entry = (await reopened.list()).single;
    expect(entry.package.id, 'units');
    expect(entry.package.version, '1.0');
    expect(entry.package.tools.single.parameters, ['value']);
    await reopened.remove(entry);
    expect(await reopened.list(), isEmpty);
  });

  test('替换校验原版本，来源改动后需重新预览', () async {
    final first = await store.prepare(selected());
    await store.install(first);
    await source.writeAsString(script('2.0'));
    await expectLater(store.install(first), throwsFormatException);

    final update = await store.prepare(selected());
    await expectLater(store.install(update), throwsFormatException);
    final previous = (await store.list()).single;
    await store.install(update, replaceDigest: previous.sourceDigest);
    await expectLater(store.remove(previous), throwsFormatException);
    expect((await store.list()).single.package.version, '2.0');
  });

  test('执行时传入已保存的原始脚本与参数，拒绝过期条目', () async {
    const channel = MethodChannel('orionekox/operit_script');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      expect(call.method, 'run');
      expect(call.arguments['source'], script('1.0'));
      expect(call.arguments['tool'], 'convert');
      expect(call.arguments['arguments'], '{"value":2}');
      return '200';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await store.install(await store.prepare(selected()));
    final saved = (await store.list()).single;
    final runner = OxOperitScriptRunner(store);
    final tool = saved.package.tools.single;
    expect(await runner.run(saved, tool, {'value': 2}), '200');

    await source.writeAsString(script('2.0'));
    await store.install(
      await store.prepare(selected()),
      replaceDigest: saved.sourceDigest,
    );
    await expectLater(
      runner.run(saved, tool, {'value': 2}),
      throwsFormatException,
    );
    expect(calls, 1);
  });
}
