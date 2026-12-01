import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _LocalHttp extends HttpOverrides {}

String _script(String id, String help) =>
    '''/* METADATA
${jsonEncode({
      'name': id,
      'tools': [
        {
          'name': 'scale',
          'description': {
            'values': {'zh': '换算单位'},
          },
          'parameters': [
            {
              'name': 'amount',
              'type': 'number',
              'required': true,
              'description': {
                'values': {'zh': help},
              },
            },
          ],
        },
      ],
    })}
*/
exports.scale = ({amount}) => amount;
''';

Future<OxInstalledOperitPackage> _legacy(
  Directory root,
  OxOperitPackageStore store,
  String id, {
  List<int>? archive,
}) async {
  final bytes = archive ?? utf8.encode(_script(id, '待换算的数量'));
  final kind = archive == null ? 'script' : 'toolpkg';
  final key = OxHarnessDigest.sha256Hex('$kind:$id');
  final tool = archive == null ? 'scale' : 'units:scale';
  final header = utf8.encode(
    jsonEncode({
      'id': id,
      'name': id,
      'version': '1',
      'filename': '$id.${archive == null ? "js" : "toolpkg"}',
      'digest': OxHarnessDigest.sha256HexBytes(Uint8List.fromList(bytes)),
      'size': bytes.length,
      'tools': [
        {
          'name': tool,
          'description': '',
          'parameters': ['amount'],
          'advice': false,
          'inputSchema': {
            'type': 'object',
            'properties': {
              'amount': {'type': 'number'},
            },
            'required': ['amount'],
          },
        },
      ],
    }),
  );
  final record = File('${root.path}/operit-packages/$key.oxpkg');
  await record.parent.create(recursive: true);
  await record.writeAsBytes([
    ...(ByteData(4)..setUint32(0, header.length)).buffer.asUint8List(),
    ...header,
    ...bytes,
  ]);
  return store.find(key)!;
}

class _ArchiveReader {
  _ArchiveReader(String id) {
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readOperitToolPackage');
      final entries = call.arguments['entries'] as List;
      final version = (call.arguments['archive'] as Uint8List).first;
      if (entries.contains('manifest.json')) {
        manifestReads++;
        if (version == 1) {
          if (!started.isCompleted) started.complete();
          await resume.future;
        }
        return {
          'manifest.json': utf8.encode(
            jsonEncode({
              'toolpkg_id': id,
              'version': '$version',
              'subpackages': [
                {'id': 'units', 'entry': 'packages/units.js'},
              ],
            }),
          ),
        };
      }
      scriptReads++;
      return {
        'packages/units.js': utf8.encode(_script('units', '数量 v$version')),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  final started = Completer<void>();
  final resume = Completer<void>();
  int manifestReads = 0;
  int scriptReads = 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Linux 首轮读取所选各旧包索引，保留 Agent 停用包的旧索引', () async {
    final root = await Directory.systemTemp.createTemp(
      'ox-linux-legacy-tools-',
    );
    addTearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      await root.delete(recursive: true);
    });
    final store = OxOperitPackageStore(statePath: '${root.path}/state.json');
    final tools = OxOperitChatTools(store, OxToolRegistry());
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final first = await _legacy(root, store, 'metric');
    final second = await _legacy(root, store, 'paper');
    final hidden = await _legacy(root, store, 'bound');
    for (final p in [first, second, hidden]) {
      tools.enable(p);
    }
    final disabled = tools.entriesFor(hidden).single.name;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await tools.prepareDeclarations({disabled});
    expect(store.find(first.key)!.needsIndexUpdate, isFalse);
    expect(store.find(second.key)!.needsIndexUpdate, isFalse);
    expect(store.find(hidden.key)!.needsIndexUpdate, isTrue);
  });

  test(
    '旧包冷启动后的首个 Provider 请求含参数说明，只补当前 Agent 可用的包',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final root = await Directory.systemTemp.createTemp('ox-operit-cold-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        await root.delete(recursive: true);
      });
      final statePath = '${root.path}/state.json';
      final previous = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      final before = previous.operitChatTools!;
      final active = await _legacy(root, before.store, 'metric');
      final hidden = await _legacy(
        root,
        before.store,
        'hidden',
        archive: [1, 1],
      );
      final interrupted = await _legacy(
        root,
        before.store,
        'interrupt',
        archive: [1, 1],
      );
      before.enable(active);
      before.enable(hidden);
      before.enable(interrupted);
      String nameFor(OxInstalledOperitPackage saved) => previous
          .toolRegistry
          .tools
          .singleWhere((spec) => spec.server.startsWith('${saved.key}:'))
          .name;
      final hiddenName = nameFor(hidden);
      final activeName = nameFor(active);
      final interruptedName = nameFor(interrupted);
      previous.upsertProvider(
        OxProviderConfig(
          id: 'fixture',
          name: 'Fixture',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['fixture'],
          selectedModel: 'fixture',
        ),
      );
      previous.upsertAgent(
        OxAgentSummary(
          id: 'runner',
          name: 'Runner',
          providerId: 'fixture',
          model: 'fixture',
          disabledTools: {hiddenName, interruptedName},
        ),
      );
      previous.persistNow();
      previous.dispose();

      final reopened = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      await reopened.restoreFromDiskAsync();
      reopened.ensureBuiltinTools();
      for (final tool in reopened.toolRegistry.tools) {
        if (tool.source == OxToolSource.builtin) {
          reopened.toolRegistry.setEnabled(tool.name, false);
        }
      }
      final runtime = OxChatRuntimeController(
        appProviders: reopened,
        seedInitialDemo: false,
      );
      addTearDown(() {
        runtime.dispose();
        reopened.dispose();
      });
      runtime.updateActiveSessionBinding(agentId: 'runner');
      final store = reopened.operitChatTools!.store;
      expect(store.find(active.key)!.indexVersion, 0);
      final bodies = <Map<String, dynamic>>[];
      server.listen((request) async {
        bodies.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"OK"}}]}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      expect(await runtime.sendMessageWithActiveConfig('换算单位'), isTrue);
      final tools = (bodies.single['tools'] as List)
          .map((t) => t['function'] as Map)
          .where((t) => (t['name'] as String).startsWith('operit_'));
      final function = tools.single;
      expect(function['name'], activeName);
      expect(
        function['parameters']['properties']['amount']['description'],
        '待换算的数量',
      );
      expect(function['description'], '换算单位');
      final system = (bodies.single['messages'] as List)
          .singleWhere((message) => message['role'] == 'system')['content'] as String;
      expect(system, contains('# OX.md'));
      expect(system, isNot(contains('`$activeName`')));
      expect(system, isNot(contains(function['description'] as String)));
      expect(store.find(active.key)!.indexVersion, greaterThan(0));
      expect(store.find(hidden.key)!.indexVersion, 0);
      expect(
        reopened.toolRegistry.byName(activeName)!.policy,
        OxToolPolicy.ask,
      );

      final agent = reopened.activeAgentById('runner')!;
      final skipped = _ArchiveReader('hidden')..resume.complete();
      reopened.upsertAgent(
        agent.copyWith(
          toolPolicy: 'never',
          disabledTools: {activeName, interruptedName},
        ),
      );
      expect(await runtime.sendMessageWithActiveConfig('关闭工具'), isTrue);
      expect(skipped.manifestReads, 0);
      expect(store.find(hidden.key)!.indexVersion, 0);

      final reader = _ArchiveReader('hidden');
      reopened.upsertAgent(
        agent.copyWith(disabledTools: {activeName, interruptedName}),
      );
      final sending = runtime.sendMessageWithActiveConfig('再次换算');
      await reader.started.future;
      reopened.upsertAgent(
        agent.copyWith(
          disabledTools: {activeName, hiddenName, interruptedName},
        ),
      );
      reader.resume.complete();
      await sending;
      expect(bodies.length, 3);
      expect(bodies.last, isNot(contains('tools')));

      final lastReader = _ArchiveReader('interrupt');
      reopened.upsertAgent(
        agent.copyWith(disabledTools: {activeName, hiddenName}),
      );
      final interruptedSend = runtime.sendMessageWithActiveConfig('停止换算');
      await lastReader.started.future;
      runtime.stopStream();
      lastReader.resume.complete();
      await interruptedSend;
      expect(bodies.length, 3);
      expect(runtime.messages.last.deliveryState, 'interrupted');
    }, _LocalHttp()),
  );

  group('旧索引并发更新', () {
    late Directory root;
    late OxOperitChatTools chat;
    late OxInstalledOperitPackage old;
    late String name;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('ox-operit-index-');
      addTearDown(() => root.delete(recursive: true));
      chat = OxOperitChatTools(
        OxOperitPackageStore(statePath: '${root.path}/state.json'),
        OxToolRegistry(),
      );
      old = await _legacy(root, chat.store, 'metric', archive: [1, 1]);
      chat.enable(old);
      chat.prune();
      name = chat.registry.tools.single.name;
    });

    test('只更新可声明的工具，两轮对话与列表共用一次解包', () async {
      final reader = _ArchiveReader('metric');
      expect(chat.prepareDeclarations({name}), isNull);
      chat.registry.setEnabled(name, false);
      expect(chat.prepareDeclarations({}), isNull);
      chat.registry.setEnabled(name, true);
      chat.registry.setPolicy(name, OxToolPolicy.deny);
      expect(chat.prepareDeclarations({}), isNull);
      expect(reader.manifestReads, 0);
      chat.registry.setPolicy(name, OxToolPolicy.auto);
      final first = chat.prepareDeclarations({})!;
      final second = chat.prepareDeclarations({})!;
      final listing = chat.listPackages();
      await reader.started.future;
      reader.resume.complete();
      await Future.wait([first, second, listing]);
      final spec = chat.registry.byName(name)!;
      expect(
        spec.toParametersSchema()['properties']['amount']['description'],
        '数量 v1',
      );
      expect(spec.policy, OxToolPolicy.auto);
      expect(chat.prepareDeclarations({}), isNull);
      expect((await chat.listPackages()).single.needsIndexUpdate, isFalse);
      expect(reader.manifestReads, 1);
      expect(reader.scriptReads, 1);
    });

    test('解包期间删除的版本保持删除，旧工具撤下', () async {
      final reader = _ArchiveReader('metric');
      final preparing = chat.prepareDeclarations({})!;
      await reader.started.future;
      await chat.store.remove(old);
      reader.resume.complete();
      await preparing;
      expect(chat.store.find(old.key), isNull);
      expect(chat.registry.byName(name), isNull);
    });

    test('解包期间替换文件由新版本保留，旧授权撤下', () async {
      final reader = _ArchiveReader('metric');
      chat.registry.setPolicy(name, OxToolPolicy.auto);
      final preparing = chat.prepareDeclarations({})!;
      await reader.started.future;
      final imported = File('${root.path}/metric.toolpkg');
      await imported.writeAsBytes([2, 2]);
      final newer = await chat.store.prepare(
        OxPickedFile(path: imported.path, name: 'metric.toolpkg', sizeBytes: 2),
      );
      await chat.store.install(newer, replaceDigest: old.sourceDigest);
      reader.resume.complete();
      await preparing;
      final stored = chat.store.find(old.key)!;
      expect(stored.sourceDigest, newer.sourceDigest);
      expect(stored.package.version, '2');
      expect(chat.registry.tools, isEmpty);
      chat.enable(stored);
      expect(chat.registry.tools.single.policy, OxToolPolicy.ask);
    });

    test('已登记摘要与文件内容不符时撤下旧声明', () async {
      final reader = _ArchiveReader('metric');
      final record = File('${root.path}/operit-packages/${old.key}.oxpkg');
      final bytes = await record.readAsBytes();
      bytes[bytes.length - 1] ^= 1;
      await record.writeAsBytes(bytes);
      await chat.prepareDeclarations({})!;
      expect(reader.manifestReads, 0);
      expect(chat.registry.byName(name), isNull);
      expect(await record.readAsBytes(), bytes);
    });

    test('解包期间原始字节被改写时，旧索引不覆盖现有文件', () async {
      final reader = _ArchiveReader('metric');
      final preparing = chat.prepareDeclarations({})!;
      await reader.started.future;
      final record = File('${root.path}/operit-packages/${old.key}.oxpkg');
      final bytes = await record.readAsBytes();
      bytes[bytes.length - 1] ^= 1;
      await record.writeAsBytes(bytes);
      await record.setLastModified(DateTime.utc(2020));
      reader.resume.complete();
      await preparing;
      expect(await record.readAsBytes(), bytes);
      expect(chat.registry.byName(name), isNull);
    });
  });
}
