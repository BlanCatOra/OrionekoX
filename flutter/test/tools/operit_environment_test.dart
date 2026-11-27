import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

class _Vault implements OxVaultClient {
  final values = <String, String>{};
  Completer<void>? entered, unlock;
  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async => {
    for (final entry in entries.entries)
      entry.key: () {
        final id = 'ox1:${values.length + 1}';
        values[id] = entry.value;
        return id;
      }(),
  };

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async {
    entered?.complete();
    if (unlock != null) await unlock!.future;
    return {
      for (final entry in entries.entries)
        entry.key: values.containsKey(entry.value)
            ? OxUnwrapItem(
                status: OxUnwrapStatus.ok,
                value: values[entry.value]!,
              )
            : const OxUnwrapItem(status: OxUnwrapStatus.corrupted),
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late OxOperitPackageStore store;
  late OxInstalledOperitPackage installed;
  late OxPickedFile selected;
  late _Vault vault;
  const source = '''
"use strict";
/* METADATA
{"name":"catalog","env":["LABEL",{"name":"TURNS","required":"false","defaultValue":5}],
 "tools":[{"name":"read","description":"Read the configured catalog"}]} */
exports.read = () => getEnv("LABEL");
''';
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox-operit-catalog-');
    vault = _Vault();
    store = OxOperitPackageStore(statePath: '${dir.path}/state', vault: vault);
    final file = File('${dir.path}/catalog.js')..writeAsStringSync(source);
    selected = OxPickedFile(
      path: file.path,
      name: 'catalog.js',
      sizeBytes: file.lengthSync(),
    );
    await store.install(await store.prepare(selected));
    installed = (await store.list()).single;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('编译器前导、旧版字符串声明、选填默认和子包配置归属', () {
    expect(
      () => OxOperitToolPackageReader.parseScript('call();\n$source'),
      throwsFormatException,
    );
    final fields = installed.package.environmentFor('read');
    expect(fields['LABEL']!.required, isTrue);
    expect(fields['TURNS']!.required, isFalse);
    expect(fields['TURNS']!.defaultValue, '5');
    final sub = OxOperitToolPackage(
      id: 'books',
      name: 'Books',
      version: '1',
      tools: [],
      environment: [
        ...fields.values,
        const OxOperitEnvironmentField(
          name: 'LABEL',
          scope: 'binder',
          description: '',
          required: false,
        ),
        const OxOperitEnvironmentField(
          name: 'OTHER',
          scope: 'binder',
          description: '',
          required: false,
        ),
      ],
    );
    expect(sub.environmentFor('binder:read')['LABEL']!.scope, 'binder');
    expect(
      sub.environmentFor('other:read').keys,
      unorderedEquals(['LABEL', 'TURNS']),
    );
  });

  test('密文配置限定本次安装，编辑、卸载重装和内容升级均处理过期表单', () async {
    final fields = installed.package.environmentFor('read');
    final slot = fields['LABEL']!.slot;
    const text = 'paper-catalog-sample';
    await store.saveEnvironment(installed, {slot: text});
    final saved = store.find(installed.key)!;
    expect(saved.environmentRevision, 1);
    expect(saved.sealedEnvironment[slot], startsWith('ox1:'));
    final packageFile = File(
      '${dir.path}/operit-packages/${installed.key}.oxpkg',
    );
    expect(
      utf8.decode(packageFile.readAsBytesSync(), allowMalformed: true),
      isNot(contains(text)),
    );
    final reloaded = OxOperitPackageStore(
      statePath: '${dir.path}/state',
      vault: vault,
    );
    expect(
      await reloaded.environmentForRun(reloaded.find(saved.key)!, fields),
      {'LABEL': text, 'TURNS': '5'},
    );
    await expectLater(
      store.saveEnvironment(installed, {slot: 'stale'}),
      throwsFormatException,
    );
    await expectLater(
      store.saveEnvironment(saved, {'OTHER': 'secret'}),
      throwsFormatException,
    );
    vault.values.clear();
    await expectLater(
      store.environmentForRun(saved, fields),
      throwsFormatException,
    );
    await store.remove(saved);
    await store.install(await store.prepare(selected));
    var next = store.find(installed.key)!;
    expect(next.installation, isNot(installed.installation));
    expect(next.sealedEnvironment, isEmpty);
    await expectLater(
      store.saveEnvironment(saved, {slot: 'stale'}),
      throwsFormatException,
    );
    await store.saveEnvironment(next, {slot: 'new'});
    final file = File(selected.path)
      ..writeAsStringSync('$source\n// second edition');
    await store.install(
      await store.prepare(
        OxPickedFile(
          path: file.path,
          name: selected.name,
          sizeBytes: file.lengthSync(),
        ),
      ),
      replaceDigest: next.sourceDigest,
    );
    next = store.find(installed.key)!;
    expect(next.sealedEnvironment, isEmpty);
  });

  test('同一配置表单并发写入只接受一次，未配置时不向模型声明受影响的工具', () async {
    final tools = OxOperitChatTools(store, OxToolRegistry());
    expect(() => tools.enable(installed), throwsFormatException);
    final f = installed.package.environment.first;
    final outcomes = await Future.wait([
      for (final value in ['4', '7'])
        store
            .saveEnvironment(installed, {f.slot: value})
            .then((_) => true, onError: (Object e) => false),
    ]);
    expect(outcomes.where((v) => v), hasLength(1));
    final current = store.find(installed.key)!;
    tools.enable(current);
    expect(tools.configured(tools.registry.tools), hasLength(1));
    await store.saveEnvironment(current, {f.slot: ''});
    expect(tools.configured(tools.registry.tools), isEmpty);
  });

  test('用户在解封期间清除配置，旧值不会进入解释器', () async {
    final slot = installed.package.environment.first.slot;
    await store.saveEnvironment(installed, {slot: 'temporary-catalog'});
    final saved = store.find(installed.key)!;
    vault.entered = Completer<void>();
    vault.unlock = Completer<void>();
    const channel = MethodChannel('orionekox/operit_script');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      calls++;
      return 'true';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final rejected = expectLater(
      OxOperitScriptRunner(store).run(saved, saved.package.tools.single, {}),
      throwsFormatException,
    );
    await vault.entered!.future;
    await store.saveEnvironment(saved, {slot: ''});
    vault.unlock!.complete();
    await rejected;
    expect(calls, 0);
  });

  test('原生成功结果确认后提交选中工具声明的写入，迟到覆盖与未声明项均被拒绝', () async {
    final f = installed.package.environment.first;
    await store.saveEnvironment(installed, {f.slot: 'paper'});
    final runner = OxOperitScriptRunner(store);
    final tool = installed.package.tools.single;
    const channel = MethodChannel('orionekox/operit_script');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(jsonDecode(call.arguments['environment']), {
        'LABEL': 'paper',
        'TURNS': '5',
      });
      return {'output': '{"success":true}', 'writes': '{"TURNS":"13"}'};
    });
    expect(jsonDecode(await runner.run(installed, tool, {})), {
      'success': true,
    });
    final fields = installed.package.environmentFor('read');
    expect(
      (await store.environmentForRun(
        store.find(installed.key)!,
        fields,
      ))['TURNS'],
      '13',
    );
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'output': 'true', 'writes': '{"UNDECLARED":"unrelated"}'},
    );
    await expectLater(runner.run(installed, tool, {}), throwsFormatException);
    messenger.setMockMethodCallHandler(channel, (_) async {
      await store.saveEnvironment(store.find(installed.key)!, {
        fields['TURNS']!.slot: '17',
      });
      return {'output': 'true', 'writes': '{"TURNS":"19"}'};
    });
    await expectLater(runner.run(installed, tool, {}), throwsFormatException);
    expect(
      (await store.environmentForRun(
        store.find(installed.key)!,
        fields,
      ))['TURNS'],
      '17',
    );
  });
}
