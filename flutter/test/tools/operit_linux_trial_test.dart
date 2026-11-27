import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';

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
  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    dir = await Directory.systemTemp.createTemp('ox-operit-trial-');
    store = OxOperitPackageStore(statePath: '${dir.path}/state');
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

  test('Linux 对话过滤必填包配置，手动试运行仍可使用包内默认值', () async {
    final saved = await install(
      'catalog.js',
      utf8.encode(
        '/* METADATA\n{"name":"catalog","env":[{"name":"LABEL","required":true}],'
        '"tools":[{"name":"label"}]}\n*/\nexports.label = () => "本轮默认";',
      ),
    );
    expect(OxOperitChatTools.supports(saved), isTrue);
    expect(OxOperitChatTools.supportsChat(saved), isFalse);
    final registry = OxToolRegistry();
    final tools = OxOperitChatTools(store, registry);
    expect(() => tools.enable(saved), throwsFormatException);
    expect(registry.tools, isEmpty);
    final text = await OxOperitScriptRunner(store).run(
      saved,
      saved.package.tools.single,
      {},
      linuxRun: OxOperitLinuxTrial.forExecutable(worker),
    );
    expect(text, '本轮默认');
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
      5,
    );
    await expectLater(run("() => getEnv('APP_TOKEN')"), reason('配置'));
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
