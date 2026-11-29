import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';

import '../data_migration/synthetic_keyed_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final arch = Abi.current() == Abi.linuxArm64 ? 'arm64' : 'x64';
  final executable =
      Platform.environment['OX_TEST_OPERIT_WORKER'] ??
      'build/linux/$arch/release/bundle/libexec/ox-operit-worker';
  final hasWorker = Platform.isLinux && File(executable).existsSync();
  final worker = File(executable).absolute.path;
  late Directory dir;
  late OxOperitPackageStore store;
  late SyntheticKeyedVault vault;
  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    dir = await Directory.systemTemp.createTemp('ox-operit-trial-');
    vault = SyntheticKeyedVault();
    store = OxOperitPackageStore(statePath: '${dir.path}/state', vault: vault);
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await dir.delete(recursive: true);
  });
  Future<OxInstalledOperitPackage> install(String name, List<int> bytes) async {
    final file = File('${dir.path}/$name')..writeAsBytesSync(bytes);
    final picked = OxPickedFile(
      path: file.path,
      name: name,
      sizeBytes: bytes.length,
    );
    await store.install(await store.prepare(picked));
    await file.delete();
    return (await store.list()).single;
  }

  const header =
      '/* METADATA\n{"name":"paper","tools":[{"name":"count",'
      '"parameters":[{"name":"n","type":"number","required":true}]}]}\n*/\n';
  const args = {'n': 7};
  Matcher reason(String text) => throwsA(
    isA<FormatException>().having(
      (value) => value.message,
      '原因',
      contains(text),
    ),
  );

  test('Linux 原始 runner 需显式传入一次隔离执行实例', () async {
    final installed = await install(
      'paper.js',
      utf8.encode('${header}throw Error()'),
    );
    expect(installed.package.tools.single.name, 'count');
    await expectLater(
      OxOperitScriptRunner(store)
          .run(installed, installed.package.tools.single, args),
      reason('手动'),
    );
  }, skip: !Platform.isLinux);

  test('Linux 配置按用途与当前安装解封，撤销后迟到结果不进入聊天', () async {
    const source = '''
/* METADATA
{"name":"pilot","env":["FACTOR",{"name":"PRIVATE_NOTE","required":false},{"name":"OPTION","required":false,"defaultValue":"packaged"}],
 "tools":[{"name":"scale"}]}
*/
exports.scale = async ({n=21, wait=false}) => {
  if (wait) await Tools.System.sleep(.3);
  return {value: n * Number(getEnv(' FACTOR ')), note: getEnv('PRIVATE_NOTE'),
    unset: getEnv('OPTION'), unrelated: getEnv('PATH'), inherited: getEnv('constructor')};
};
''';
    final saved = await install('pilot.js', utf8.encode(source));
    final fields = saved.package.environmentFor('scale');
    final factor = fields['FACTOR']!.slot;
    final note = fields['PRIVATE_NOTE']!.slot;
    expect(OxOperitChatTools.supportsChat(saved), isTrue);
    final tool = saved.package.tools.single;
    final runner = OxOperitScriptRunner(store);
    Future<String> trial() => runner.run(
      saved,
      tool,
      {},
      manualLinuxTrial: true,
      linuxRun: OxOperitLinuxTrial.forExecutable(worker),
    );
    await expectLater(trial(), reason('FACTOR'));
    await store.saveEnvironment(saved, {factor: '6', note: 'local annotation'});
    expect(jsonDecode(await trial()), {
      'value': 126,
      'note': 'local annotation',
      'unset': '',
      'unrelated': '',
      'inherited': '',
    });
    await expectLater(
      runner.run(
        saved,
        tool,
        {},
        linuxRun: OxOperitLinuxTrial.forExecutable(worker),
      ),
      reason('允许聊天工具读取'),
    );
    final registry = OxToolRegistry();
    final chat = OxOperitChatTools(store, registry);
    // 测试宿主的解释器通过显式路径传入。复原已安装包的注册项。
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    chat.enable(store.find(saved.key)!);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final spec = registry.tools.single;
    final executor = OxToolExecutor(
      registry: registry,
      operitHandler: chat.execute,
    );
    Future<OxToolExecutionResult> call({bool wait = false}) => executor.execute(
      callId: 'scale',
      toolName: spec.name,
      arguments: {'wait': wait},
      confirmed: true,
      linuxOperitRun: OxOperitLinuxTrial.forExecutable(worker),
    );
    expect((await call()).error, contains('允许聊天工具读取'));
    final before = store.find(saved.key)!;
    await store.saveEnvironment(before, {}, chatReadable: {factor});
    await expectLater(
      store.saveEnvironment(before, {}, chatReadable: {note}),
      reason('已更改'),
    );
    final current = OxOperitPackageStore(
      statePath: '${dir.path}/state',
      vault: vault,
    ).find(saved.key)!;
    expect(current.chatReadableEnvironment, {factor});
    final state = await call();
    expect(jsonDecode(state.output), {
      'value': 126,
      'note': '',
      'unset': '',
      'unrelated': '',
      'inherited': '',
    });
    expect(state.traceOutput, '已按授权传入包配置');
    final pending = call(wait: true);
    await Future<void>.delayed(const Duration(milliseconds: 70));
    await store.saveEnvironment(current, {}, chatReadable: {});
    final revoked = await pending;
    expect(revoked.ok, isFalse);
    expect(revoked.output, isEmpty);
    expect(revoked.error, isNot(contains('local annotation')));
    expect((await call()).error, contains('允许聊天工具读取'));
    final latest = store.find(saved.key)!;
    await store.saveEnvironment(latest, {}, chatReadable: {factor});
    await store.saveEnvironment(store.find(saved.key)!, {factor: ''});
    expect(store.find(saved.key)!.chatReadableEnvironment, isEmpty);
    await store.saveEnvironment(
      store.find(saved.key)!,
      {factor: '8'},
      chatReadable: {factor},
    );
    await store.remove(store.find(saved.key)!);
    final newCopy = await install('pilot.js', utf8.encode(source));
    expect(newCopy.installation, isNot(saved.installation));
    expect(newCopy.chatReadableEnvironment, isEmpty);
    expect(newCopy.sealedEnvironment, isEmpty);
  }, skip: !hasWorker);

  test('Linux 聊天配置写回遵守字段授权与取消', () async {
    final installed = await install(
      'settings.js',
      utf8.encode('''
/* METADATA
{"name":"settings","env":[{"name":"COUNT","required":false},{"name":"NOTE","required":false}],
 "tools":[{"name":"revise"}]}
*/
exports.revise = async ({value, extra}) => {
  if (extra === 'return') return {writes: {COUNT: value}};
  const write = Tools.SoftwareSettings.writeEnvironmentVariable;
  const result = await write('COUNT', value);
  if (extra) {
    try { await write(extra, 'replacement'); } catch (_) {}
  }
  return result.value === getEnv('COUNT') && getEnv('NOTE') === '';
};
'''),
    );
    final fields = installed.package.environmentFor('revise');
    final count = fields['COUNT']!.slot, note = fields['NOTE']!.slot;
    await store.saveEnvironment(
      installed,
      {count: '5', note: '本机校对备注'},
      chatReadable: {count},
    );
    final registry = OxToolRegistry();
    final chat = OxOperitChatTools(store, registry);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    chat.enable(installed);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final tool = registry.tools.single;
    final executor = OxToolExecutor(
      registry: registry,
      operitHandler: chat.execute,
    );
    Future<OxToolExecutionResult> call(
      String value, {
      String? extra,
      bool approved = true,
      OxOperitLinuxTrial? run,
    }) => executor.execute(
      callId: 'settings',
      toolName: tool.name,
      arguments: {'value': value, 'extra': ?extra},
      confirmed: approved,
      linuxOperitRun: run ?? OxOperitLinuxTrial.forExecutable(worker),
    );
    OxInstalledOperitPackage latest() => store.currentInstallation(installed);
    Future<Map<String, String>> saved() =>
        store.environmentForRun(latest(), fields);

    expect((await call('7', approved: false)).needsConfirmation, isTrue);
    expect((await saved())['COUNT'], '5');
    final revised = await call('7');
    expect(revised.ok, isTrue, reason: revised.error);
    expect(revised.output, 'true');
    expect(revised.traceOutput, '已按授权传入包配置');
    final changed = latest();
    expect(await saved(), {'COUNT': '7', 'NOTE': '本机校对备注'});
    await expectLater(
      OxOperitScriptRunner(store).run(
        changed,
        installed.package.tools.single,
        {'value': '9'},
        linuxRun: OxOperitLinuxTrial.forExecutable(worker),
        manualLinuxTrial: true,
      ),
      reason('仅支持读取'),
    );
    final reported = await call('9', extra: 'return');
    expect(jsonDecode(reported.output), {
      'writes': {'COUNT': '9'},
    });
    expect(latest().environmentRevision, changed.environmentRevision);
    for (final extra in ['NOTE', 'PATH']) {
      final denied = await call('9', extra: extra);
      expect(denied.ok, isFalse);
      expect(denied.output, isEmpty);
      expect(denied.error, contains('允许聊天工具读取'));
      expect(latest().environmentRevision, changed.environmentRevision);
    }

    Future<OxToolExecutionResult> whileSaving(
      FutureOr<void> Function(OxOperitLinuxTrial) onWrite,
    ) async {
      final wrapStarted = vault.wrapStarted = Completer<void>();
      final wrapGate = vault.wrapGate = Completer<void>();
      final run = OxOperitLinuxTrial.forExecutable(worker);
      final pending = call('9', run: run);
      try {
        await wrapStarted.future.timeout(const Duration(seconds: 5));
        await onWrite(run);
      } finally {
        wrapGate.complete();
        vault.wrapGate = null;
      }
      return pending;
    }

    final revoked = await whileSaving(
      (_) => store.saveEnvironment(changed, {}, chatReadable: {}),
    );
    expect(revoked.error, contains('配置已更改'));
    expect((await call('9')).ok, isFalse);
    expect((await saved())['COUNT'], '7');
    await store.saveEnvironment(latest(), {}, chatReadable: {count});

    final beforeSave = latest().environmentRevision;
    final disabled = await whileSaving(
      (_) => registry.setEnabled(tool.name, false),
    );
    expect(disabled.denied, isTrue);
    registry.setEnabled(tool.name, true);
    final cancelled = await whileSaving((run) => run.cancel());
    expect(cancelled.error, contains('已取消'));
    vault.failWrap = true;
    final failed = await call('9');
    expect(failed.error, contains('系统密钥存储暂时无法保存工具包配置'));
    expect(failed.output, isEmpty);
    expect(latest().environmentRevision, beforeSave);
    expect(await saved(), {'COUNT': '7', 'NOTE': '本机校对备注'});
  }, skip: !hasWorker);

  test('实际 Linux 计算沿用审批、Agent 授权、撤销和包替换', () async {
    final current = await install(
      'paper.js',
      utf8.encode(
        '${header}exports.count = async ({n}) => { await Tools.System.sleep(.35); return n * 6; };',
      ),
    );
    final registry = OxToolRegistry();
    final chat = OxOperitChatTools(store, registry);
    // 复原同一包的已保存对话授权。测试 runner 的 worker 位于独立构建目录。
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    chat.enable(current);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final spec = registry.tools.single;
    final executor = OxToolExecutor(
      registry: registry,
      operitHandler: chat.execute,
      agentDenyReason: (_, ctx) =>
          ctx?.agentId == 'paper' ? null : '此 Agent 已停用工具',
    );
    Future<OxToolExecutionResult> call({
      bool approved = true,
      String agent = 'paper',
      OxOperitLinuxTrial? run,
    }) => executor.execute(
      callId: 'sample',
      toolName: spec.name,
      arguments: args,
      confirmed: approved,
      context: (agentId: agent, sessionId: agent),
      linuxOperitRun: run ?? OxOperitLinuxTrial.forExecutable(worker),
    );

    expect((await call(approved: false)).needsConfirmation, isTrue);
    expect((await call(agent: 'other')).denied, isTrue);
    expect((await call()).output, '42');
    final run = OxOperitLinuxTrial.forExecutable(worker);
    final stopped = call(run: run);
    await Future<void>.delayed(const Duration(milliseconds: 55));
    run.cancel();
    expect((await stopped).error, contains('取消'));
    final revoked = call();
    await Future<void>.delayed(const Duration(milliseconds: 65));
    registry.setEnabled(spec.name, false);
    final denied = await revoked;
    expect(denied.denied, isTrue);
    expect(denied.output, isEmpty);

    registry.setEnabled(spec.name, true);
    final replaced = call();
    await Future<void>.delayed(const Duration(milliseconds: 65));
    final next = File('${dir.path}/paper.js')
      ..writeAsStringSync('${header}exports.count = () => 84;');
    final draft = await store.prepare(
      OxPickedFile(
        path: next.path,
        name: 'paper.js',
        sizeBytes: next.lengthSync(),
      ),
    );
    await store.install(draft, replaceDigest: current.sourceDigest);
    final stale = await replaced;
    expect(stale.ok, isFalse);
    expect(stale.output, isEmpty);
    chat.prune();
    expect(registry.byName(spec.name), isNull);
  }, skip: !hasWorker);

  test('旧混合包显式授予字段后仅补原先缺失的可用工具，保留原授权和 Agent 偏好', () async {
    final manifest = {
      'toolpkg_id': 'catalog',
      'subpackages': [
        for (final id in ['paper', 'volume', 'binder'])
          {'id': id, 'entry': '$id.js'},
      ],
    };
    String module(String id, List<String> tools, List<String> env) =>
        '/* METADATA\n${jsonEncode({
          'name': id,
          'tools': [
            for (final n in tools) {'name': n},
          ],
          'env': env,
        })}\n*/';
    final archive = Archive()
      ..addFile(ArchiveFile.string('manifest.json', jsonEncode(manifest)))
      ..addFile(
        ArchiveFile.string(
          'paper.js',
          module('paper', ['count', 'draft', 'stamp'], []),
        ),
      )
      ..addFile(
        ArchiveFile.string('volume.js', module('volume', ['read'], ['FACTOR'])),
      )
      ..addFile(
        ArchiveFile.string('binder.js', module('binder', ['read'], ['NOTE'])),
      );
    final saved = await install(
      'catalog.toolpkg',
      ZipEncoder().encode(archive),
    );
    final fields = saved.package.environment;
    final factor = fields.firstWhere((f) => f.name == 'FACTOR').slot;
    final note = fields.firstWhere((f) => f.name == 'NOTE').slot;
    await store.saveEnvironment(saved, {factor: '6', note: 'private'});
    final path = '${dir.path}/state';
    final persistence = OxPersistenceService(
      filePath: path,
      vaultClient: vault,
    );
    final app = OxAppProviders(persistence: persistence);
    addTearDown(app.dispose);
    final tools = OxOperitChatTools(store, app.toolRegistry);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tools.enable(store.find(saved.key)!);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    OxToolSpec spec(String name) =>
        tools.entriesFor(saved).singleWhere((e) => e.server.endsWith(':$name'));
    final volume = spec('volume:read'), binder = spec('binder:read');
    final stopped = spec('paper:draft'), denied = spec('paper:stamp');
    app.toolRegistry.remove(volume.name);
    app.toolRegistry.remove(binder.name);
    app.toolRegistry.upsert(stopped.copyWith(enabled: false));
    app.toolRegistry.upsert(denied.copyWith(policy: OxToolPolicy.deny));
    app.upsertAgent(
      OxAgentSummary(id: 'editor', name: '校稿', disabledTools: {volume.name}),
    );
    app.persistNow();
    await app.flushPersistence(throwOnError: true);
    await app.registerGrantedOperitTools(saved);
    expect(app.toolRegistry.byName(volume.name), isNull);
    await store.saveEnvironment(
      store.find(saved.key)!,
      {},
      chatReadable: {factor},
    );
    await app.registerGrantedOperitTools(saved);
    await app.registerGrantedOperitTools(saved);
    final cold = OxAppProviders(
      persistence: OxPersistenceService(filePath: path, vaultClient: vault),
    )..restoreFromDisk();
    addTearDown(cold.dispose);
    expect(cold.toolRegistry.byName(volume.name)!.policy, OxToolPolicy.ask);
    expect(cold.toolRegistry.byName(volume.name)!.enabled, isTrue);
    expect(
      volume.disabledFor(cold.activeAgentById('editor')!.disabledTools),
      isTrue,
    );
    expect(cold.toolRegistry.byName(stopped.name)!.enabled, isFalse);
    expect(cold.toolRegistry.byName(denied.name)!.policy, OxToolPolicy.deny);
    expect(cold.toolRegistry.byName(binder.name), isNull);
    expect(cold.operitChatTools!.entriesFor(saved), hasLength(4));
    await cold.setOperitPackageEnabled(saved, enabled: false);
    await store.saveEnvironment(
      store.find(saved.key)!,
      {},
      chatReadable: {factor, note},
    );
    await cold.registerGrantedOperitTools(saved);
    expect(
      cold.operitChatTools!.entriesFor(saved).where((s) => s.enabled),
      isEmpty,
    );
    expect(cold.toolRegistry.byName(binder.name), isNull);
  });

  test('真实 ToolPkg 子工具只获得本作用域的值，共用字段按原覆盖顺序读取', () async {
    String module(String name, List<String> fields) =>
        '/* METADATA\n${jsonEncode({
          'name': name,
          'env': fields,
          'tools': [
            {'name': 'read'},
          ],
        })}\n*/\n'
        "exports.read = () => ['BASE','COLOR','SIDE'].map(n => getEnv(n));";
    final manifest = {
      'toolpkg_id': 'paint',
      'env': ['BASE', 'COLOR'],
      'subpackages': [
        {'id': 'left', 'entry': 'left.js'},
        {'id': 'right', 'entry': 'right.js'},
      ],
    };
    final archive = Archive()
      ..addFile(ArchiveFile.string('manifest.json', jsonEncode(manifest)))
      ..addFile(ArchiveFile.string('left.js', module('left', ['COLOR'])))
      ..addFile(ArchiveFile.string('right.js', module('right', ['SIDE'])));
    final saved = await install('paint.toolpkg', ZipEncoder().encode(archive));
    final values = {
      for (final f in saved.package.environment)
        f.slot: '${f.scope.isEmpty ? 'shared' : f.scope}-${f.name}',
    };
    await store.saveEnvironment(
      saved,
      values,
      chatReadable: values.keys.toSet(),
    );
    final runner = OxOperitScriptRunner(store);
    for (final tool in saved.package.tools) {
      final raw = await runner.run(
        saved,
        tool,
        {},
        linuxRun: OxOperitLinuxTrial.forExecutable(worker),
      );
      expect(
        jsonDecode(raw),
        tool.name == 'left:read'
            ? ['shared-BASE', 'left-COLOR', '']
            : ['shared-BASE', 'shared-COLOR', 'right-SIDE'],
      );
    }
  }, skip: !hasWorker);

  test('已保存的 ToolPkg 按需加载相对模块与 JSON，校验输入并只显示结果', () async {
    final manifest = jsonEncode({
      'toolpkg_id': 'paper',
      'subpackages': [
        {'id': 'page', 'entry': 'page/main.js'},
      ],
    });
    final archive = Archive()
      ..addFile(ArchiveFile.string('manifest.json', manifest))
      ..addFile(
        ArchiveFile.string(
          'page/main.js',
          header +
              r'''
exports.count = async ({n}) => {
  const a = require('../shared');
  const b = require('../shared/index');
  await Tools.System.sleep(.01);
  complete({total: n * a.factor, cached: a === b});
};
''',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'shared/index.js',
          "module.exports = require('./units.json')",
        ),
      )
      ..addFile(ArchiveFile.string('shared/units.json', '{"factor":6}'))
      ..addFile(ArchiveFile.string('unused.js', ' ' * (97 * 1024)));
    final installed = await install(
      'paper.toolpkg',
      ZipEncoder().encode(archive),
    );
    final tool = installed.package.tools.single;
    expect(tool.name, 'page:count');
    final cold = OxOperitScriptRunner(
      OxOperitPackageStore(statePath: '${dir.path}/state'),
    );
    Future<String> run(Map<String, dynamic> values) => cold.run(
      installed,
      tool,
      values,
      linuxRun: OxOperitLinuxTrial.forExecutable(worker),
    );
    await expectLater(run({}), reason('缺少参数'));
    expect(jsonDecode(await run(args)), {'total': 42, 'cached': true});
  }, skip: !hasWorker);

  test('深层 JSON 保留可复制的紧凑原值', () async {
    final installed = await install(
      'paper.js',
      utf8.encode(
        '${header}exports.count = ({n}) => {'
        'for(let i = 0; i < 80; ++i) n = [n]; return n; }',
      ),
    );
    final text = await OxOperitScriptRunner(store).run(
      installed,
      installed.package.tools.single,
      args,
      linuxRun: OxOperitLinuxTrial.forExecutable(worker),
    );
    expect(text, '${'[' * 80}7${']' * 80}');
  }, skip: !hasWorker);

  Future<String> run(String body, {OxOperitLinuxTrial? trial, String? entry}) =>
      (trial ?? OxOperitLinuxTrial.forExecutable(worker)).run(
        source: 'exports.count = $body',
        tool: 'count',
        arguments: args,
        entry: entry,
        readModule: (name, remaining) async => null,
      );

  test('Linux 能力边界、模块失败、异步拒绝、堆与返回值上限', () async {
    final raw = await run(
      '() => [typeof process, typeof fetch, typeof std, typeof os, typeof require]',
    );
    expect(jsonDecode(raw), List.filled(5, 'undefined'));
    expect(
      jsonDecode(
        await run("() => typeof getEnv === 'function' ? getEnv('value') : 5"),
      ),
      '',
    );
    expect(jsonDecode(await run("() => getEnv('APP_TOKEN')")), '');
    await expectLater(
      run(
        "async () => Tools.SoftwareSettings.writeEnvironmentVariable('x','y')",
      ),
      reason('配置'),
    );
    await expectLater(
      run("() => require('../../outside')", entry: 'dir/tool.js'),
      reason('引用路径'),
    );
    await expectLater(
      run("() => require('node:fs')", entry: 'tool.js'),
      reason('引用路径'),
    );
    await expectLater(
      run("async () => { throw Error('failed') }"),
      reason('Promise'),
    );
    await expectLater(
      run("() => new ArrayBuffer(32 * 1024 * 1024)"),
      reason('内存'),
    );
    await expectLater(run("() => 'x'.repeat(24 * 1024)"), reason('24 KiB'));
  }, skip: !hasWorker);

  test('隔离初始化失败会保留实际原因', () async {
    final refused = File('${dir.path}/refused')
      ..writeAsStringSync('#!/bin/sh\nexit 7\n');
    expect((await Process.run('chmod', ['700', refused.path])).exitCode, 0);
    await expectLater(
      OxOperitLinuxTrial.forExecutable(refused.path)
          .run(source: ' ' * (95 * 1024), tool: 'count', arguments: args),
      reason('无法建立工具隔离环境'),
    );
  }, skip: !Platform.isLinux);

  test('无限循环和悬空 Promise 在限时内终止，可取消并重新运行', () async {
    await expectLater(run('() => { while (true) {} }'), reason('超时'));
    await expectLater(run('() => new Promise(() => {})'), reason('超时'));
    final trial = OxOperitLinuxTrial.forExecutable(worker);
    final running = expectLater(
      run('() => Tools.System.sleep(8)', trial: trial),
      reason('取消'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));
    trial.cancel();
    await running;
    final cancelled = OxOperitLinuxTrial.forExecutable(worker)..cancel();
    await expectLater(run('() => 1', trial: cancelled), reason('取消'));
    expect(jsonDecode(await run('({n}) => n * 6')), 42);
  }, skip: !hasWorker);
}
