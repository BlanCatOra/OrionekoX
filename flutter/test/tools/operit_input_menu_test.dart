import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/tools/operit_input_menu_sheet.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';

class _Vault implements OxVaultClient {
  Completer<void>? saving, resume;
  final values = <String, String>{};
  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async {
    saving?.complete();
    if (resume != null) await resume!.future;
    final wrapped = <String, String>{};
    for (final e in entries.entries) {
      final token = 'ox1:${values.length}';
      values[token] = e.value;
      wrapped[e.key] = token;
    }
    return wrapped;
  }

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async => {
    for (final e in entries.entries)
      e.key: OxUnwrapItem(status: OxUnwrapStatus.ok, value: values[e.value]!),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const picker = MethodChannel('orionekox/file_picker');
  const scripts = MethodChannel('orionekox/operit_script');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  late _Vault vault;
  late OxOperitPackageStore store;
  late OxOperitPromptRunner runner;
  late OxInstalledOperitPackage installed;
  late List<String> calls;
  late List<Map<String, dynamic>> events;
  late List<String> hooks;
  late Object? Function(String hook, String saved) menu;
  late Map<String, dynamic> writes;
  Future<OxOperitInputMenu> open(
    String session, {
    void Function()? check,
  }) async => (await OxOperitInputMenu.open(
    runner,
    store.find(installed.key)!,
    session,
    checkCurrent: check ?? () {},
  ))!;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox-input-menu-');
    vault = _Vault();
    store = OxOperitPackageStore(statePath: '${dir.path}/state', vault: vault);
    runner = OxOperitPromptRunner(store);
    calls = [];
    events = [];
    hooks = ['reading'];
    menu = (_, saved) => {
      'toggles': [
        {'id': 'cycle', 'title': '最近 $saved 轮', 'isChecked': true},
      ],
    };
    writes = {'COUNT': '8'};
    messenger.setMockMethodCallHandler(picker, (call) async {
      final args = call.arguments as Map;
      final zip = ZipDecoder().decodeBytes(args['archive'] as Uint8List);
      return <String, Uint8List>{
        for (final key in (args['entries'] as List).cast<String>())
          if (zip.findFile(key) case final entry?) key: entry.content,
      };
    });
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'manifest.json',
          jsonEncode({
            'toolpkg_id': 'reader',
            'version': '1',
            'main': 'main.js',
            'subpackages': [],
            'env': [
              {'name': 'COUNT', 'required': false, 'defaultValue': '5'},
            ],
          }),
        ),
      )
      ..addFile(
        ArchiveFile.string('main.js', 'exports.registerToolPkg = () => {};'),
      );
    final bytes = ZipEncoder().encode(archive);
    final file = File('${dir.path}/reader.toolpkg')..writeAsBytesSync(bytes);
    final draft = await store.prepare(
      OxPickedFile(
        path: file.path,
        name: 'reader.toolpkg',
        sizeBytes: bytes.length,
      ),
    );
    await store.install(draft);
    installed = (await store.list()).single;
    messenger.setMockMethodCallHandler(scripts, (call) async {
      calls.add(call.method);
      final args = call.arguments as Map;
      final event =
          jsonDecode(args['arguments'] as String) as Map<String, dynamic>;
      if (call.method == 'discoverInputMenu') {
        expect(event, isEmpty);
        return jsonEncode(hooks);
      }
      events.add(event);
      expect(event['pluginId'], event['hookId']);
      expect(event['toolPkgId'], 'reader');
      expect(event['event'], 'toolpkg_input_menu_toggle');
      expect(event['eventName'], event['event']);
      expect(args['languageTag'], isA<String>());
      final env = jsonDecode(args['environment'] as String) as Map;
      if (call.method == 'createInputMenu') {
        return jsonEncode(
          menu(event['hookId'] as String, env['COUNT'] as String),
        );
      }
      expect(call.method, 'toggleInputMenu');
      return jsonEncode({'writes': writes});
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(scripts, null);
    messenger.setMockMethodCallHandler(picker, null);
    await dir.delete(recursive: true);
  });

  testWidgets('点击期间切离再切回原会话，过期菜单不可落盘或再次激活', (tester) async {
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state'),
    );
    app.updateAppLanguage('en');
    app.upsertAgent(OxAgentSummary(id: 'reader', name: '读者'));
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..createSession('旧书目', agentId: 'reader');
    final previous = chat.activeSessionId;
    chat.createSession('今天的书', agentId: 'reader');
    final owner = chat.activeSessionId;
    addTearDown(chat.dispose);
    addTearDown(app.dispose);
    final pending = Completer<String>();
    final entered = Completer<void>();
    messenger.setMockMethodCallHandler(scripts, (call) async {
      calls.add(call.method);
      expect((call.arguments as Map)['languageTag'], 'en');
      if (call.method == 'discoverInputMenu') return '["reading"]';
      if (call.method == 'createInputMenu') {
        return '[{"id":"cycle","title":"下一档","description":"切换阅读行数","isChecked":true}]';
      }
      entered.complete();
      return pending.future;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Material(
            child: TextButton(
              onPressed: () => showOperitInputMenu(context, chat, [installed]),
              child: const Text('聊天插件'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('聊天插件'));
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
      }
      expect(done(), isTrue);
    }

    await until(() => find.text('下一档').evaluate().isNotEmpty);
    expect(find.bySemanticsLabel(RegExp('下一档')), findsOneWidget);
    expect(find.bySemanticsLabel('下一档，切换阅读行数'), findsOneWidget);
    await tester.tap(find.text('下一档'));
    await until(() => entered.isCompleted);
    chat.switchSession(previous);
    chat.switchSession(owner);
    pending.complete('{"writes":{"COUNT":"9"}}');
    await until(() => find.text('当前会话已更改').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('下一档'), findsNothing);
    expect(find.text('重新读取'), findsNothing);
    expect(store.find(installed.key)!.environmentRevision, 0);
    expect(calls, ['discoverInputMenu', 'createInputMenu', 'toggleInputMenu']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('读取只发菜单事件，明确点击后用密存值重算菜单并可冷读', () async {
    final panel = await open('book-a');
    expect(panel.items.single.title, '最近 5 轮');
    expect(events.single['eventPayload'], {
      'action': 'create',
      'chatId': 'book-a',
      'runtime': 'main',
    });
    expect(store.find(installed.key)!.environmentRevision, 0);
    await panel.activate(panel.items.single, checkCurrent: () {});
    expect(events.last['eventPayload'], {
      'action': 'toggle',
      'toggleId': 'cycle',
      'chatId': 'book-a',
      'runtime': 'main',
    });
    store = OxOperitPackageStore(statePath: '${dir.path}/state', vault: vault);
    runner = OxOperitPromptRunner(store);
    expect((await open('book-b')).items.single.title, '最近 8 轮');
    expect(store.find(installed.key)!.environmentRevision, 1);
    expect(calls, [
      'discoverInputMenu',
      'createInputMenu',
      'toggleInputMenu',
      'discoverInputMenu',
      'createInputMenu',
    ]);
  });
  test('同名菜单项归属各自回调和本次展示', () async {
    hooks = ['summary', 'reading'];
    menu = (hook, _) => [
      {'id': 'shared', 'title': hook},
    ];
    final a = await open('book-a');
    final b = await open('book-b');
    expect(a.items.map((i) => i.title), ['summary', 'reading']);
    await expectLater(
      b.activate(a.items.first, checkCurrent: () {}),
      throwsFormatException,
    );
    await a.activate(a.items.last, checkCurrent: () {});
    expect(events.last['pluginId'], 'reading');
    expect(events.last['eventPayload']['chatId'], 'book-a');
    expect(calls.where((m) => m == 'toggleInputMenu'), hasLength(1));
  });
  test('同一回调返回重复标识或未声明的配置时保留已存值', () async {
    menu = (_, _) => [
      {'id': 'a', 'title': '甲'},
      {'id': 'a', 'title': '乙'},
    ];
    await expectLater(open('book-a'), throwsFormatException);
    menu = (_, _) => [
      {'id': 'cycle', 'title': '更换'},
    ];
    final panel = await open('book-a');
    writes = {'COUNT': '9', 'OTHER': 'extra'};
    await expectLater(
      panel.activate(panel.items.single, checkCurrent: () {}),
      throwsFormatException,
    );
    expect(store.find(installed.key)!.environmentRevision, 0);
  });
  test('加密期间关闭会话，在实际提交前丢弃迟到写回', () async {
    final panel = await open('book-a');
    vault.saving = Completer<void>();
    vault.resume = Completer<void>();
    var active = true;
    final result = expectLater(
      panel.activate(
        panel.items.single,
        checkCurrent: () {
          if (!active) throw const FormatException('会话已关闭');
        },
      ),
      throwsFormatException,
    );
    await vault.saving!.future;
    active = false;
    vault.resume!.complete();
    await result;
    expect(store.find(installed.key)!.environmentRevision, 0);
    expect((await open('book-b')).items.single.title, '最近 5 轮');
  });
  test('打开菜单后改配置或卸载，旧菜单不会执行回调', () async {
    final stale = await open('book-a');
    await store.saveEnvironment(installed, {
      installed.package.environment.single.slot: '11',
    });
    await expectLater(
      stale.activate(stale.items.single, checkCurrent: () {}),
      throwsFormatException,
    );
    final next = await open('book-a');
    await store.remove(store.find(installed.key)!);
    await expectLater(
      next.activate(next.items.single, checkCurrent: () {}),
      throwsFormatException,
    );
    expect(calls, isNot(contains('toggleInputMenu')));
  });
}
