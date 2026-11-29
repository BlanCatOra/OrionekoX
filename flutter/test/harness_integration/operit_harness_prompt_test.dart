import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_pipeline.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';

import '../data_migration/synthetic_keyed_vault.dart';

typedef _Json = Map<String, dynamic>;

const _guidance = 'thinking_guidance_prompt';
const _compose = OxOperitPromptFamily.compose;
const _english = 'THINKING PROCESS GUIDELINES:';
const _chinese = '思考过程指南：';
const _profileText = '优先核对条目编号。';

class _Loopback extends HttpOverrides {}

class _PauseTurn extends HttpOverrides {
  final opened = Completer<void>();
  final release = Completer<void>();

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _PausedHttpClient(super.createHttpClient(context), this);
}

class _PausedHttpClient implements HttpClient {
  _PausedHttpClient(this.delegate, this.pause);

  final HttpClient delegate;
  final _PauseTurn pause;

  @override
  set connectionTimeout(Duration? value) => delegate.connectionTimeout = value;

  @override
  set findProxy(String Function(Uri)? callback) =>
      delegate.findProxy = callback;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = await delegate.openUrl(method, url);
    if (method == 'POST' && url.path.endsWith('/turns')) {
      pause.opened.complete();
      await pause.release.future;
    }
    return request;
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LinuxProviders extends OxAppProviders {
  _LinuxProviders({required super.persistence, required this.worker});

  final String worker;
  void Function()? onWorker;

  late final _pipeline = OxOperitPromptPipeline(
    OxOperitPromptGrants(persistence!.filePath),
    OxOperitPromptRunner.forLinuxWorker(operitChatTools!.store, () {
      onWorker?.call();
      return OxOperitLinuxTrial.forExecutable(worker);
    }, readAppLanguage: () => appLanguage),
  );

  @override
  OxOperitPromptPipeline get operitPromptPipeline => _pipeline;
}

// 由真正的 Host 调起，记录 CLI 收到的提示词文件和会话参数。
const _claude = r'''
#!/usr/bin/env python3
import json
from pathlib import Path
import sys
import time

args = sys.argv[1:]
resumed = '--resume' in args
mode = '--resume' if resumed else '--session-id'
native = args[args.index(mode) + 1]
append = '--append-system-prompt-file'
system = Path(args[args.index(append) + 1]).read_text() if append in args else ''
text = args[-1]
with Path('requests.ndjson').open('a', encoding='utf-8') as log:
    print(json.dumps(dict(native=native, resumed=resumed, system=system, text=text)), file=log)
print(json.dumps(dict(type='system', subtype='init', session_id=native)), flush=True)
if '等待续收' in text:
    limit = time.monotonic() + 10
    while time.monotonic() < limit and not Path('finish').exists():
        time.sleep(0.02)
print(json.dumps(dict(type='result', session_id=native, result='已核对条目。')), flush=True)
''';

Future<void> _waitFor(bool Function() ready, {String? reason}) async {
  final limit = DateTime.now().add(const Duration(seconds: 6));
  while (!ready() && DateTime.now().isBefore(limit)) {
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
  expect(ready(), isTrue, reason: reason);
}

class _HostChat {
  _HostChat(this.root, this.app) : chat = _runtime(app);

  final Directory root;
  final _LinuxProviders app;
  OxChatRuntimeController chat;
  OxOperitPromptGrants get grants => app.operitPromptPipeline.grants;
  OxOperitPromptRunner get runner => app.operitPromptPipeline.runner;

  static OxChatRuntimeController _runtime(_LinuxProviders app) =>
      OxChatRuntimeController(appProviders: app, seedInitialDemo: false);

  static Future<_HostChat> open(String worker) async {
    final root = await Directory.systemTemp.createTemp('ox-harness-prompt-');
    addTearDown(() => root.deleteSync(recursive: true));
    final bin = Directory('${root.path}/bin')..createSync();
    final executable = File('${bin.path}/claude')
      ..writeAsStringSync(_claude.trimLeft());
    expect((await Process.run('chmod', ['700', executable.path])).exitCode, 0);
    final token = File('${root.path}/token')
      ..writeAsStringSync('fixture-host-token');
    final bridge = File('../tools/ox-harness-bridge.py').absolute.path;
    final host = await Process.start(
      'python3',
      [
        bridge,
        '--port',
        '0',
        '--announce-stdio',
        '--state-dir',
        '${root.path}/host',
        '--token-file',
        token.path,
        '--workdir',
        root.path,
        '--allow-root',
        root.path,
      ],
      workingDirectory: root.path,
      includeParentEnvironment: false,
      environment: {'PATH': '${bin.path}:/usr/bin:/bin'},
    );
    final errors = host.stderr.transform(utf8.decoder).join();
    addTearDown(() async {
      host.kill();
      await host.exitCode;
      await errors;
    });
    final ready = jsonDecode(
      await host.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 5)),
    ) as _Json;
    final persistence = await OxPersistenceService.create(
      overrideFilePath: '${root.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    final app = _LinuxProviders(persistence: persistence, worker: worker);
    addTearDown(app.dispose);
    app.updateAppLanguage('en');
    for (final agent in ['a', 'b']) {
      expect(
        await app.saveAgent(
          OxAgentSummary(
            id: agent,
            name: '目录 $agent',
            systemPrompt: '核对目录 $agent。',
            harness: 'claude',
            harnessEndpoint: 'http://127.0.0.1:${ready['port']}',
            harnessToken: token.readAsStringSync(),
            harnessCwd: root.path,
            promptProfiles: OxPromptProfiles.fromJson({
              'enabled': true,
              'profiles': [
                {
                  'id': 'catalog',
                  'name': '目录核验',
                  'version': 4,
                  'blocks': [
                    {'key': 'system', 'content': _profileText},
                  ],
                },
              ],
              'rules': [
                {
                  'profile_id': 'catalog',
                  'provider': 'claude',
                  'source': 'chat',
                },
              ],
            }),
          ),
        ),
        isTrue,
      );
    }
    final fixture = _HostChat(root, app);
    addTearDown(() => fixture.chat.dispose());
    fixture.chat.createSession('条目', agentId: 'a');
    return fixture;
  }

  void reopen() {
    chat.dispose();
    chat = _runtime(app);
  }

  List<_Json> get requests {
    final file = File('${root.path}/requests.ndjson');
    return file.existsSync()
        ? file
              .readAsLinesSync()
              .map((line) => jsonDecode(line) as _Json)
              .toList()
        : [];
  }

  Future<OxInstalledOperitPackage> install(File file) async {
    final store = runner.store;
    final draft = await store.prepare(
      OxPickedFile(
        path: file.path,
        name: file.uri.pathSegments.last,
        sizeBytes: file.lengthSync(),
      ),
    );
    final key = store.keyFor(draft);
    await app.installOperitPackage(draft, replacing: store.find(key));
    return store.find(key)!;
  }

  Future<OxInstalledOperitPackage> makePackage(
    String source, {
    String id = 'catalog.prompt',
    String version = '1',
  }) {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'manifest.json',
          jsonEncode({'toolpkg_id': id, 'version': version, 'main': 'main.js'}),
        ),
      )
      ..addFile(ArchiveFile.string('main.js', source));
    final file = File('${root.path}/$id.toolpkg')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    return install(file);
  }

  void allow(
    OxInstalledOperitPackage package,
    String hook, {
    String agent = 'a',
    OxOperitPromptFamily family = _compose,
    bool enabled = true,
  }) =>
      grants.setEnabled(agent, package, hook, family: family, enabled: enabled);

  Future<void> send(String text) async {
    expect(await chat.sendMessageWithActiveConfig(text), isTrue);
    await _waitFor(() => chat.phase == OxStreamPhase.idle);
    expect(
      chat.messages.last.deliveryState,
      'sent',
      reason: chat.lastErrorMessage,
    );
    final prompt = requests.last['text'] as String;
    if (prompt.startsWith('[OrionekoX 宿主上下文。')) {
      expect(
        jsonDecode(prompt.substring(prompt.indexOf('\n') + 1))['current_user'],
        text,
      );
    } else {
      expect(prompt, text);
    }
    expect(chat.messages.where((message) => message.isUser).last.text, text);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final worker = Platform.environment['OX_TEST_OPERIT_WORKER'];
  final guidanceArchive =
      Platform.environment['OX_TEST_OPERIT_GUIDANCE_TOOLPKG'];
  final unavailable = !Platform.isLinux || worker == null;

  testWidgets(
    '原版思考引导通过 Host 发给 CLI，冷续收保留本轮回执',
    (tester) async {
      final sample = (await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          final f = await _HostChat.open(worker!);
          final package = await f.install(File(guidanceArchive!));
          expect(await f.runner.discover(package), [
            (family: _compose, id: _guidance),
          ]);
          f.allow(package, _guidance);
          f.allow(package, _guidance, agent: 'b');
          final session = f.chat.activeSessionId;

          Future<void> toggle(bool checked) async {
            Future<OxOperitInputMenu?> openMenu() => OxOperitInputMenu.open(
              f.runner,
              package,
              session,
              agentId: 'a',
              grants: f.grants,
              locale: 'en',
              checkCurrent: () {},
            );
            final menu = (await openMenu())!;
            final item = menu.items.single;
            expect(item.checked, checked);
            await menu.activate(item, checkCurrent: () {});
            expect((await openMenu())!.items.single.checked, !checked);
          }

          await f.send('开启前');
          expect(f.requests.last['system'], isNot(contains(_english)));
          await toggle(false);
          await f.send('开启后');
          final first = f.requests.last;
          expect(
            first['system'],
            allOf(
              contains(_profileText),
              contains('核对目录 a。'),
              contains(_english),
            ),
          );
          expect(first['native'], isNot(f.requests.first['native']));
          expect(first['resumed'], isFalse);
          final receipt = f.chat.messages.last.firstOperitPrompt!;
          expect(receipt.hooks.single.version, '1.0.0');
          expect(receipt.hooks.single.hookId, _guidance);
          expect(receipt.toolCatalog, isNull);
          expect(receipt.changes.rewritten, 1);
          expect(f.chat.messages.last.firstPromptProfile!.placements, isNull);
          final shownMessage = f.chat.messages.last.id;

          await f.send('沿用设置');
          expect(f.requests.last['native'], first['native']);
          expect(f.requests.last['resumed'], isTrue);
          f.chat.createSession('另一条会话', agentId: 'a');
          await f.send('另一条会话的条目');
          expect(f.requests.last['system'], isNot(contains(_english)));
          f.chat.switchSession(session);
          f.chat.updateActiveSessionBinding(agentId: 'b');
          await f.send('乙的条目');
          expect(
            f.requests.last['system'],
            allOf(contains('核对目录 b。'), isNot(contains(_english))),
          );
          f.chat.updateActiveSessionBinding(agentId: 'a');

          f.app.updateAppLanguage('zh_CN');
          expect(await f.chat.sendMessageWithActiveConfig('等待续收'), isTrue);
          await _waitFor(
            () => f.chat.hasSavedHarnessTurn && f.requests.length == 6,
          );
          expect(
            f.requests.last['system'],
            allOf(contains(_chinese), isNot(contains(_english))),
          );
          final saved = Map<String, dynamic>.from(
            f.app.persistence!.loadSync()['chatHarnessReplay'] as Map,
          );
          expect(
            OxHarnessReplay.fromJson(saved)?.operitPrompt?.toJson(),
            receipt.toJson(),
          );
          final legacy = OxHarnessReplay.fromJson(
            saved..remove('operit_prompt'),
          )!;
          expect(legacy.owner, session);
          expect(legacy.operitPrompt, isNull);
          expect(legacy.promptProfile?.profile?.version, 4);
          f.allow(package, _guidance, enabled: false);
          f.reopen();
          File('${f.root.path}/finish').createSync();
          await _waitFor(() => f.chat.phase == OxStreamPhase.idle);
          expect(
            f.chat.messages.last.deliveryState,
            'sent',
            reason: f.chat.lastErrorMessage,
          );
          expect(
            f.chat.messages.last.firstOperitPrompt?.toJson(),
            receipt.toJson(),
          );
          expect(f.requests, hasLength(6));
          await f.send('撤回后');
          expect(f.requests.last['native'], isNot(f.requests[5]['native']));
          expect(f.requests.last['system'], isNot(contains(_chinese)));
          expect(f.chat.messages.last.firstOperitPrompt, isNull);
          return (runtime: f.chat, message: shownMessage);
        }, _Loopback()),
      ))!;

      await tester.pumpWidget(
        MaterialApp(
          home: MessageDetailPage(
            runtime: sample.runtime,
            messageId: sample.message,
          ),
        ),
      );
      final section = find.text('本轮提示词配置');
      await tester.ensureVisible(section);
      await tester.tap(section);
      await tester.pumpAndSettle();
      expect(find.textContaining('目录核验 · v4'), findsOneWidget);
      expect(
        find.textContaining('1.0.0 · 系统提示词组合 · $_guidance'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
    skip: unavailable || guidanceArchive == null,
  );

  group('CLI 预处理边界', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test(
      '组合阶段只能修改宿主正文，允许清空并沿用 CLI 历史',
      () => HttpOverrides.runWithHttpOverrides(() async {
        final f = await _HostChat.open(worker!);
        final package = await f.makePackage(r'''
exports.registerToolPkg = () => {
  const wrongFamily = () => { throw new Error('CLI callback family'); };
  ToolPkg.registerPromptInputHook({id: 'probe', function: wrongFamily});
  ToolPkg.registerPromptHistoryHook({id: 'probe', function: wrongFamily});
  ToolPkg.registerPromptFinalizeHook({id: 'probe', function: wrongFamily});
  ToolPkg.registerToolPromptComposeHook({id: 'probe', function: wrongFamily});
  ToolPkg.registerSystemPromptComposeHook({id: 'probe', function(event) {
    const p = event.eventPayload;
    if (!p.chatId || p.rawInput != null || p.processedInput != null ||
        p.chatHistory.length || p.preparedHistory.length || p.availableTools.length) {
      throw new Error('Unexpected CLI payload');
    }
    switch (p.stage) {
      case 'before_compose_system_prompt': return {metadata: {first: true}};
      case 'compose_system_prompt_sections':
        if (!p.metadata.first || !p.systemPrompt.includes('核对目录 a。')) {
          throw new Error('Missing base or metadata');
        }
        return {systemPrompt: '整理版本信息。', metadata: {second: true}};
      case 'after_compose_system_prompt':
        if (!p.metadata.second || p.systemPrompt !== '整理版本信息。') {
          throw new Error('Missing composed result');
        }
        return '';
    }
  }});
};
''');
        for (final family in OxOperitPromptFamily.values.where(
          (value) => value.isChatPrompt,
        )) {
          f.allow(package, 'probe', family: family);
        }
        final plan = await f.makePackage(
          r'''
exports.registerToolPkg = () => ToolPkg.registerSystemPromptComposeHook({
  id: 'plan_mode_prompt', function() { throw new Error('API plan tool policy'); }
});
''',
          id: 'com.operit.plan_mode_bundle',
          version: '0.1.0',
        );
        f.allow(plan, 'plan_mode_prompt');
        f.allow(
          plan,
          'plan_mode_tool_prompt',
          family: OxOperitPromptFamily.toolCompose,
        );
        f.grants
            .planSession(f.chat.activeSessionId, f.grants.forChat('a'))!
            .setEnabled(true);

        await f.send('第一项');
        expect(f.requests.single['system'], '');
        expect(
          f.chat.messages.last.firstOperitPrompt!.hooks.single.hookId,
          'probe',
        );
        expect(f.chat.messages.last.firstOperitPrompt!.changes.removed, 1);
        await f.send('第二项');
        expect(f.requests.last['native'], f.requests.first['native']);
        expect(f.requests.last['resumed'], isTrue);
      }, _Loopback()),
    );

    test('在提交正文前撤回授权，原输入可重发', () async {
      final f = await _HostChat.open(worker!);
      final package = await f.makePackage(r'''
exports.registerToolPkg = () => ToolPkg.registerSystemPromptComposeHook({
  id: 'probe', function() { return '工具包的编目说明。'; }
});
''');
      f.allow(package, 'probe');
      final pause = _PauseTurn();
      addTearDown(() {
        if (!pause.release.isCompleted) pause.release.complete();
      });
      await HttpOverrides.runWithHttpOverrides(() async {
        expect(await f.chat.sendMessageWithActiveConfig('核对此条目'), isTrue);
        await pause.opened.future.timeout(const Duration(seconds: 5));
        f.allow(package, 'probe', enabled: false);
        pause.release.complete();
        await _waitFor(() => f.chat.phase == OxStreamPhase.idle);
      }, pause);
      expect(f.requests, isEmpty);
      expect(f.chat.messages.last.deliveryState, 'failed');
      expect(f.chat.messages.last.firstOperitPrompt, isNull);
      expect(f.chat.lastErrorMessage, contains('授权已更改'));
      await HttpOverrides.runWithHttpOverrides(() async {
        expect(await f.chat.resendFailedMessage(), isTrue);
        await _waitFor(() => f.chat.phase == OxStreamPhase.idle);
      }, _Loopback());
      expect(
        f.chat.messages.last.deliveryState,
        'sent',
        reason: f.chat.lastErrorMessage,
      );
      expect(f.chat.messages.where((message) => message.isUser), hasLength(1));
      expect(f.requests.single['system'], isNot(contains('工具包的编目说明。')));
    });

    test(
      '停止和超时结束本地回调，替换包后按新版本授权',
      () => HttpOverrides.runWithHttpOverrides(() async {
        final f = await _HostChat.open(worker!);
        final slow = await f.makePackage(r'''
exports.registerToolPkg = () => ToolPkg.registerSystemPromptComposeHook({
  id: 'probe', function() { for (;;) {} }
});
''');
        f.allow(slow, 'probe');
        final started = Completer<void>();
        f.app.onWorker = () {
          if (!started.isCompleted) started.complete();
        };
        final stopped = f.chat.sendMessageWithActiveConfig('暂缓这一项');
        await started.future.timeout(const Duration(seconds: 5));
        f.chat.stopStream();
        expect(await stopped, isFalse);
        expect(f.chat.messages.last.deliveryState, 'interrupted');
        expect(f.requests, isEmpty);

        expect(await f.chat.sendMessageWithActiveConfig('检查回调限时'), isFalse);
        expect(f.chat.lastErrorMessage, contains('超时'));
        expect(f.chat.messages.last.deliveryState, 'failed');
        expect(f.requests, isEmpty);

        final replacement = await f.makePackage(r'''
exports.registerToolPkg = () => ToolPkg.registerSystemPromptComposeHook({
  id: 'probe', function() { return '新版编目规则。'; }
});
''', version: '2');
        expect(await f.chat.resendFailedMessage(), isTrue);
        await _waitFor(() => f.chat.phase == OxStreamPhase.idle);
        expect(f.requests.single['system'], isNot(contains('新版编目规则。')));
        expect(f.chat.messages.last.firstOperitPrompt, isNull);
        f.allow(replacement, 'probe');
        await f.send('采用新规则');
        expect(f.requests.last['system'], '新版编目规则。');
        expect(
          f.chat.messages.last.firstOperitPrompt?.hooks.single.version,
          '2',
        );
      }, _Loopback()),
    );
  }, skip: unavailable);
}
