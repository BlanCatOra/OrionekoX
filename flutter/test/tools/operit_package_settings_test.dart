import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';

import '../data_migration/synthetic_keyed_vault.dart';

Future<OxOperitPackageDraft> package(
  OxOperitPackageStore store,
  Directory dir,
  String name,
  int version,
) {
  final source = File('${dir.path}/$name-$version.js')
    ..writeAsStringSync('''
/* METADATA
{"name":"$name","display_name":{"values":{"zh":"目录工具包 $name","en":"Catalog $name"}},"version":"$version","tools":[{"name":"lookup","description":"查询目录"}]}
*/
exports.lookup = () => 'found';
''');
  return store.prepare(
    OxPickedFile(
      path: source.path,
      name: '$name.js',
      sizeBytes: source.lengthSync(),
    ),
  );
}

class _LocalHttp extends HttpOverrides {}

class _PendingSave extends OxPersistenceService {
  _PendingSave(String path) : super(filePath: path);
  Completer<void>? gate;
  int saves = 0;
  bool failNext = false;

  @override
  Future<void> saveToolRegistryConfirmed(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function() registryAtCommit,
    required void Function() publish,
  }) async {
    saves++;
    if (failNext) {
      failNext = false;
      throw const FileSystemException('state unavailable');
    }
    if (gate != null) await gate!.future;
    await super.saveToolRegistryConfirmed(
      state,
      registryAtCommit: registryAtCommit,
      publish: publish,
    );
  }
}

class _Installed {
  _Installed() {
    dir = Directory.systemTemp.createTempSync('ox-package-settings-');
    svc = _PendingSave('${dir.path}/state.json');
    app = OxAppProviders(persistence: svc);
    store = app.operitChatTools!.store;
  }

  late final Directory dir;
  late final _PendingSave svc;
  late final OxAppProviders app;
  late final OxOperitPackageStore store;

  Future<OxInstalledOperitPackage> install(
    String id, {
    bool enabled = false,
  }) async {
    final draft = await package(store, dir, id, 1);
    await app.installOperitPackage(draft);
    final saved = store.find(store.keyFor(draft))!;
    if (enabled) await app.setOperitPackageEnabled(saved, enabled: true);
    return saved;
  }

  OxAppProviders reopen() {
    final state = OxAppProviders(
      persistence: OxPersistenceService(filePath: svc.filePath),
    )..restoreFromDisk();
    addTearDown(state.dispose);
    return state;
  }

  void dispose() {
    app.dispose();
    dir.deleteSync(recursive: true);
  }
}

Future<void> until(WidgetTester tester, bool Function() condition) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 100 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 30));
    }
  });
  expect(condition(), isTrue);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> showPackage(
  WidgetTester tester,
  OxAppProviders app,
  String title, {
  ValueNotifier<OxAppProviders>? owner,
}) async {
  Widget page(OxAppProviders value) => ToolExecutionChainPage(
    providers: value,
    filePicker: OxFilePickerService(useDesktopPicker: false),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: owner == null
          ? page(app)
          : ValueListenableBuilder(
              valueListenable: owner,
              builder: (_, value, child) => page(value),
            ),
    ),
  );
  await tap(tester, find.text('MCP 与技能'));
  await until(tester, () => find.text(title).evaluate().isNotEmpty);
  await tap(tester, find.text(title));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('详情页保存失败时保留当前授权，可从原页重试', (tester) async {
    final dir = Directory.systemTemp.createTempSync('operit-permission-');
    final file = File('${dir.path}/state.json')
      ..writeAsStringSync(
        jsonEncode({
          'providers': [
            const OxProviderConfig(
              id: 'fixture',
              name: 'fixture',
              endpoint: 'http://127.0.0.1/v1',
              models: ['fixture'],
              selectedModel: 'fixture',
              apiKey: 'fixture-synthetic',
            ).toJson(),
          ],
        }),
      );
    final vault = SyntheticKeyedVault()..failWrap = true;
    final svc = OxPersistenceService(filePath: file.path, vaultClient: vault);
    final app = OxAppProviders(persistence: svc);
    final store = app.operitChatTools!.store;
    addTearDown(() async {
      app.dispose();
      await svc.flush();
      dir.deleteSync(recursive: true);
    });
    late OxInstalledOperitPackage saved;
    await tester.runAsync(() async {
      await svc.initializeVault();
      app.restoreFromDisk();
      final draft = await package(store, dir, 'catalog_tools', 1);
      await store.install(draft);
      saved = store.find(store.keyFor(draft))!;
    });
    await showPackage(tester, app, saved.package.name);
    expect(find.text('在对话中启用'), findsOneWidget);
    await tester.tap(find.text('在对话中启用'));
    await tester.pumpAndSettle();
    expect(app.operitChatTools!.isEnabled(saved), isFalse);
    expect(find.text('在对话中启用'), findsOneWidget);
    expect(find.text('已在对话中启用'), findsNothing);
    expect(find.text('保存失败，请重试'), findsOneWidget);
    final oldState = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: file.path,
        vaultClient: vault,
      ),
    )..restoreFromDisk();
    expect(oldState.operitChatTools!.isEnabled(saved), isFalse);
    oldState.dispose();
    vault.failWrap = false;
    await tester.tap(find.text('在对话中启用'));
    await tester.pumpAndSettle();
    expect(app.operitChatTools!.isEnabled(saved), isTrue);
    final reopened = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: file.path,
        vaultClient: vault,
      ),
    )..restoreFromDisk();
    expect(reopened.operitChatTools!.isEnabled(saved), isTrue);
    reopened.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('两个详情页确认同一启用操作，连点只提交一次', (tester) async {
    final fixture = _Installed();
    addTearDown(fixture.dispose);
    final saved = (await tester.runAsync(
      () => fixture.install('catalog_tools'),
    ))!;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 840);
    addTearDown(tester.view.reset);
    final editors = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            for (final key in editors)
              Expanded(
                child: Navigator(
                  key: key,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) =>
                        ToolExecutionChainPage(providers: fixture.app),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    for (final key in editors) {
      Finder item(String label) =>
          find.descendant(of: find.byKey(key), matching: find.text(label));
      await tap(tester, item('MCP 与技能'));
      await until(tester, () => item(saved.package.name).evaluate().isNotEmpty);
      await tap(tester, item(saved.package.name));
    }
    final gate = fixture.svc.gate = Completer<void>();
    final buttons = find.text('在对话中启用');
    expect(buttons, findsNWidgets(2));
    await tester.tap(buttons.first);
    await tester.tap(buttons.first);
    await tester.tap(buttons.last);
    await tester.pumpAndSettle();
    expect(fixture.svc.saves, 1);
    expect(fixture.app.operitChatTools!.isEnabled(saved), isFalse);
    gate.complete();
    await tester.pumpAndSettle();
    expect(fixture.svc.saves, 1);
    expect(fixture.app.operitChatTools!.isEnabled(saved), isTrue);
    expect(fixture.reopen().operitChatTools!.isEnabled(saved), isTrue);
    expect(find.text('对话已启用'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  for (final replace in [false, true]) {
    for (final changeOwner in [false, true]) {
      testWidgets(
        '详情确认${replace ? "替换" : "移除"}后${changeOwner ? "切换编辑对象" : "关闭页面"}，重启仍按版本授权',
        (tester) async {
          final fixture = _Installed();
          addTearDown(fixture.dispose);
          final saved = (await tester.runAsync(
            () => fixture.install('catalog_tools', enabled: true),
          ))!;
          final sibling = (await tester.runAsync(
            () => fixture.install('sibling', enabled: true),
          ))!;
          final old = fixture.app.operitChatTools!.entriesFor(saved).single;
          final other = fixture.app.operitChatTools!.entriesFor(sibling).single;
          await fixture.app.setOperitToolPolicy(
            other,
            policy: OxToolPolicy.deny,
          );
          final owner = ValueNotifier(fixture.app);
          addTearDown(owner.dispose);
          final otherFixture = _Installed();
          addTearDown(otherFixture.dispose);
          final otherPackage = (await tester.runAsync(
            () => otherFixture.install('catalog_tools', enabled: true),
          ))!;
          await showPackage(
            tester,
            fixture.app,
            saved.package.name,
            owner: owner,
          );
          final before = fixture.svc.saves;
          final revision = fixture.app.operitPackagesRevision;
          if (replace) {
            Navigator.of(tester.element(find.text('移除工具包'))).pop();
            await tester.pumpAndSettle();
            final next = (await tester.runAsync(
              () => package(fixture.store, fixture.dir, 'catalog_tools', 2),
            ))!;
            const picker = MethodChannel('orionekox/file_picker');
            final messenger = TestDefaultBinaryMessengerBinding
                .instance
                .defaultBinaryMessenger;
            messenger.setMockMethodCallHandler(
              picker,
              (_) async => [next.file.path],
            );
            addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
            await tap(tester, find.text('预览 Operit 工具包'));
            await until(tester, () => find.text('替换工具包').evaluate().isNotEmpty);
          }
          Future<void> submit() async {
            if (replace) {
              await tap(tester, find.text('替换工具包'));
            } else {
              await tap(tester, find.text('移除工具包'));
              await tap(tester, find.text('移除'));
            }
          }

          fixture.svc.failNext = true;
          await submit();
          await until(
            tester,
            () => find.text('保存失败，请重试').evaluate().isNotEmpty,
          );
          expect(
            fixture.store.find(saved.key)!.sourceDigest,
            saved.sourceDigest,
          );
          expect(fixture.reopen().operitChatTools!.isEnabled(saved), isTrue);
          final gate = fixture.svc.gate = Completer<void>();
          await submit();
          await until(tester, () => fixture.svc.saves == before + 2);
          expect(
            fixture.store.find(saved.key)!.sourceDigest,
            saved.sourceDigest,
          );
          expect(fixture.app.operitChatTools!.isEnabled(saved), isTrue);
          if (changeOwner) {
            owner.value = otherFixture.app;
            await tester.pumpAndSettle();
          } else {
            await tester.pumpWidget(const SizedBox());
          }
          gate.complete();
          await until(
            tester,
            () => fixture.app.operitPackagesRevision > revision,
          );
          await tester.pump();
          final current = fixture.store.find(saved.key);
          if (replace) {
            expect(current!.package.version, '2');
          } else {
            expect(current, isNull);
            await tester.runAsync(() => fixture.install('catalog_tools'));
          }
          final restored = fixture.reopen();
          expect(restored.toolRegistry.byName(old.name), isNull);
          expect(
            restored.operitChatTools!.isEnabled(fixture.store.find(saved.key)!),
            isFalse,
          );
          expect(
            restored.toolRegistry.byName(other.name)!.policy,
            OxToolPolicy.deny,
          );
          expect(
            otherFixture.reopen().operitChatTools!.isEnabled(otherPackage),
            isTrue,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('旧详情等待保存期间文件被替换，迟到的停用和移除都不动新版', (tester) async {
    final fixture = _Installed();
    addTearDown(fixture.dispose);
    final old = (await tester.runAsync(
      () => fixture.install('catalog_tools', enabled: true),
    ))!;
    await showPackage(tester, fixture.app, old.package.name);
    final gate = fixture.svc.gate = Completer<void>();
    await tap(tester, find.text('停用对话工具'));
    final next = (await tester.runAsync(() async {
      final draft = await package(
        fixture.store,
        fixture.dir,
        'catalog_tools',
        2,
      );
      await fixture.store.install(draft, replaceDigest: old.sourceDigest);
      return fixture.store.find(old.key)!;
    }))!;
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('工具包已更改，请重新打开'), findsOneWidget);
    await fixture.app.setOperitPackageEnabled(next, enabled: true);
    await tap(tester, find.text('移除工具包'));
    await tap(tester, find.text('移除'));
    expect(find.textContaining('工具包已更改'), findsOneWidget);
    expect(fixture.store.find(old.key)!.sourceDigest, next.sourceDigest);
    expect(fixture.reopen().operitChatTools!.isEnabled(next), isTrue);
    expect(tester.takeException(), isNull);
  });

  test(
    '在凭据加密期间发出的真实请求看不到待启用工具，其他工具的新策略保留到重启',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final dir = Directory.systemTemp.createTempSync('ox-operit-request-');
      final vault = SyntheticKeyedVault();
      final svc = OxPersistenceService(
        filePath: '${dir.path}/state.json',
        vaultClient: vault,
      );
      final app = OxAppProviders(persistence: svc)..ensureBuiltinTools();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        app.dispose();
        dir.deleteSync(recursive: true);
      });
      final requests = <Set<String>>[];
      server.listen((req) async {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        requests.add({
          for (final tool in body['tools'] as List? ?? const [])
            tool['function']['name'] as String,
        });
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        req.response.write(
          'data: {"choices":[{"delta":{"content":"ready"}}]}\n\ndata: [DONE]\n\n',
        );
        await req.response.close();
      });
      final config = OxProviderConfig(
        id: 'desk',
        name: 'Desk',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['desk'],
        selectedModel: 'desk',
      );
      app.upsertProvider(config);
      const agent = OxAgentSummary(
        id: 'catalog',
        name: '目录',
        providerId: 'desk',
        model: 'desk',
      );
      await app.saveAgent(agent);
      final store = app.operitChatTools!.store;
      final draft = await package(store, dir, 'catalog_tools', 1);
      await app.installOperitPackage(draft);
      final saved = store.find(store.keyFor(draft))!;
      final runtime = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      runtime.createSession('查目录', agentId: agent.id);
      Future<void> send() async {
        expect(await runtime.sendMessageWithActiveConfig('查目录'), isTrue);
        expect(runtime.messages.last.text, 'ready');
      }

      const runner = MethodChannel('orionekox/operit_script');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var handlerCalls = 0;
      messenger.setMockMethodCallHandler(runner, (call) async {
        expect(call.method, 'run');
        expect(call.arguments['tool'], 'lookup');
        handlerCalls++;
        return jsonEncode('found');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(runner, null));
      final declaration = OxOperitChatTools(store, OxToolRegistry())
        ..enable(saved);
      final oldName = declaration.entriesFor(saved).single.name;
      Future<void> callTool(String name, bool allowed) async {
        final result = await app.toolExecutor.execute(
          callId: 'check',
          toolName: name,
          confirmed: true,
          context: (sessionId: 'catalog', agentId: agent.id),
        );
        expect(result.ok, allowed);
      }

      final started = vault.wrapStarted = Completer<void>();
      final wrap = vault.wrapGate = Completer<void>();
      app.upsertProvider(config.copyWith(apiKey: 'fixture-synthetic'));
      await started.future;
      final enable = app.setOperitPackageEnabled(saved, enabled: true);
      app.toolRegistry.setPolicy('workspace_list', OxToolPolicy.deny);
      app.persistNow();
      await send();
      await callTool(oldName, false);
      wrap.complete();
      await enable;
      final old = app.operitChatTools!.entriesFor(saved).single;
      await send();
      await callTool(old.name, true);
      await app.setOperitPackageEnabled(saved, enabled: false);
      await send();
      await callTool(old.name, false);
      final update = await package(store, dir, 'catalog_tools', 2);
      await app.installOperitPackage(update, replacing: saved);
      await send();
      await callTool(old.name, false);
      final newer = store.find(saved.key)!;
      await app.setOperitPackageEnabled(newer, enabled: true);
      final next = app.operitChatTools!.entriesFor(newer).single;
      await send();
      await callTool(next.name, true);
      await app.removeOperitPackage(newer);
      await send();
      await callTool(next.name, false);
      expect(handlerCalls, 2);
      expect(requests, hasLength(6));
      expect(
        requests.map(
          (r) => r.where((name) => name.startsWith('operit_')).toList(),
        ),
        [
          [],
          [old.name],
          [],
          [],
          [next.name],
          [],
        ],
      );
      expect(requests.every((r) => !r.contains('workspace_list')), isTrue);
      final restored = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: svc.filePath,
          vaultClient: vault,
        ),
      )..restoreFromDisk();
      addTearDown(restored.dispose);
      expect(
        restored.toolRegistry.byName('workspace_list')!.policy,
        OxToolPolicy.deny,
      );
      expect(
        restored.toolRegistry.tools.where(
          (s) => s.source == OxToolSource.operit,
        ),
        isEmpty,
      );
    }, _LocalHttp()),
  );

  test('旧状态只有授权而包文件缺失，重新安装同一原件仍需用户启用', () async {
    final fixture = _Installed();
    addTearDown(fixture.dispose);
    final previous = await fixture.install('catalog_tools', enabled: true);
    await fixture.store.remove(previous);
    final recovered = fixture.reopen();
    expect(
      recovered.toolRegistry.tools.where(
        (s) => s.source == OxToolSource.operit,
      ),
      isEmpty,
    );
    final draft = await package(
      recovered.operitChatTools!.store,
      fixture.dir,
      'catalog_tools',
      1,
    );
    expect(draft.sourceDigest, previous.sourceDigest);
    await recovered.installOperitPackage(draft);
    expect(fixture.reopen().operitChatTools!.isEnabled(previous), isFalse);
  });

  test('预览后原文件发生变化，升级失败保留已有文件和版本授权', () async {
    final fixture = _Installed();
    addTearDown(fixture.dispose);
    final saved = await fixture.install('catalog_tools', enabled: true);
    final next = await package(fixture.store, fixture.dir, 'catalog_tools', 2);
    File(next.file.path).writeAsStringSync('// changed', mode: FileMode.append);
    await expectLater(
      fixture.app.installOperitPackage(next, replacing: saved),
      throwsFormatException,
    );
    expect(fixture.store.find(saved.key)!.sourceDigest, saved.sourceDigest);
    expect(fixture.reopen().operitChatTools!.isEnabled(saved), isTrue);
  });

  for (final width in [320.0, 768.0]) {
    testWidgets('工具管理在宽 ${width.round()} 和大字号显示包名与导出名，按需打开调用信息', (
      tester,
    ) async {
      final fixture = _Installed();
      addTearDown(fixture.dispose);
      final saved = (await tester.runAsync(
        () => fixture.install('catalog_tools', enabled: true),
      ))!;
      final tool = fixture.app.operitChatTools!.entriesFor(saved).single;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      Widget largeText(Widget page) => MaterialApp(
        key: ObjectKey(page),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.8)),
          child: child!,
        ),
        home: page,
      );
      await tester.pumpWidget(largeText(ToolsPage(providers: fixture.app)));
      await tester.pumpAndSettle();
      expect(find.text(tool.displayName), findsOneWidget);
      expect(find.text(saved.package.name), findsOneWidget);
      expect(find.textContaining(tool.name), findsNothing);
      expect(find.textContaining(saved.sourceDigest), findsNothing);
      await tap(tester, find.text('调用信息'));
      expect(find.text('${tool.name}\n${tool.server}'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        largeText(ToolExecutionChainPage(providers: fixture.app)),
      );
      await tap(tester, find.text('MCP 与技能'));
      await until(
        tester,
        () => find.text(saved.package.name).evaluate().isNotEmpty,
      );
      await tap(tester, find.text(saved.package.name));
      expect(find.text(tool.displayName), findsOneWidget);
      await tap(tester, find.text('停用对话工具'));
      expect(fixture.app.operitChatTools!.isEnabled(saved), isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
