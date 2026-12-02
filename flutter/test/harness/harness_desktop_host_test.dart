import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _DesktopProviders extends OxAppProviders {
  _DesktopProviders(this.desktopHarnessHost);

  @override
  final OxDesktopHarnessHost desktopHarnessHost;
}

void main() {
  late Directory root, project, bin;
  late OxDesktopHarnessHost host;
  OxDesktopHarnessHost createHost({Directory? dataDirectory}) => OxDesktopHarnessHost(
    dataDirectory: dataDirectory ?? Directory('${root.path}/service'),
    bridgePath: File('../tools/ox-harness-bridge.py').absolute.path,
    python: '/usr/bin/python3',
    environment: {'HOME': root.path, 'PATH': bin.path},
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-desktop-host-');
    project = await Directory('${root.path}/本机 项目').create();
    bin = await Directory('${root.path}/bin').create();
    final cli = File('${bin.path}/claude');
    await cli.writeAsString('''#!/usr/bin/python3
import json, os, sys
if '--version' in sys.argv:
    print('1.2.3')
    sys.exit()
mode = '--resume' if '--resume' in sys.argv else '--session-id'
sid = sys.argv[sys.argv.index(mode) + 1]
text = os.path.basename(os.getcwd()) + ' ' + mode
if '--model' in sys.argv:
    text += ' ' + sys.argv[sys.argv.index('--model') + 1]
print(json.dumps({'type':'system','subtype':'init','session_id':sid}))
print(json.dumps({'type':'stream_event','event':{'type':'content_block_delta','delta':{'type':'text_delta','text':text}}}))
print(json.dumps({'type':'result','session_id':sid,'result':text,'is_error':False}))
''');
    await Process.run('chmod', ['700', cli.path]);
    host = createHost();
  });
  tearDown(() async {
    await host.close();
    await root.delete(recursive: true);
  });

  test('工作目录并发冷启动、回环鉴权与目录隔离', () async {
    final alias = await Link('${root.path}/alias').create(project.path);
    final connections = await Future.wait([
      host.resolve(project.path),
      host.resolve(alias.path),
      host.resolve(project.path),
    ]);
    expect(connections.toSet(), hasLength(1));
    final address = connections.first;
    final endpoint = Uri.parse(address.endpoint);
    expect(endpoint.host, '127.0.0.1');
    final other = await host.resolve('');
    expect(other.endpoint, isNot(address.endpoint));
    expect(other.token == address.token, isFalse);
    final http = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => http.close(force: true));
    Future<int> status(String token) async {
      final req = await http.getUrl(endpoint.resolve('/v1/backends'));
      if (token.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final response = await req.close();
      await response.drain<void>();
      return response.statusCode;
    }

    expect(await status(''), 401);
    expect(await status(other.token), 401);
    expect(await status(address.token), 200);
    final config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: oxDesktopHarnessEndpoint,
      cwd: project.path,
    );
    final transport = OxHarnessTransport(resolveDesktop: host.resolve);
    expect(await transport.installedBackends(config), ['claude']);
    expect(await transport.workspaces(config, call: OxHarnessCall()), [
      await project.resolveSymbolicLinks(),
    ]);
    await host.close();
    await expectLater(status(address.token), throwsA(isA<SocketException>()));
    await expectLater(
      host.resolve(project.path),
      throwsA(isA<OxHarnessException>()),
    );
  }, skip: !Platform.isLinux);

  test('重开本机 Host 后按原生会话续聊，保留工作目录和流式文本', () async {
    final config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: oxDesktopHarnessEndpoint,
      cwd: project.path,
    );
    final rows = <OxHarnessHistoryRow>[];
    OxHarnessService service() => OxHarnessService.withRoot(
      root,
      transport: OxHarnessTransport(resolveDesktop: host.resolve),
    );
    Future<String> turn(OxHarnessService service, String question) async {
      final id = 'u-${rows.length}';
      rows.add(OxHarnessHistoryRow(id: id, role: 'user', content: question));
      final pieces = <String>[], done = <String>[], errors = <String>[];
      await service
          .turn(
            config: config,
            userId: id,
            owner: 'chat',
            rows: List.of(rows),
            callbacks: OxHarnessTurnCallbacks(
              onText: pieces.add,
              onDone: (text, native) => done.add(text),
              onError: errors.add,
            ),
          )
          .done;
      expect(errors, isEmpty);
      expect(done.single, pieces.join());
      rows.add(
        OxHarnessHistoryRow(
          id: 'a-$id',
          role: 'assistant',
          turn: id,
          content: done.single,
          finalRow: true,
        ),
      );
      return done.single;
    }

    final first = service();
    expect(await turn(first, '开始'), '本机 项目 --session-id');
    final native = await first.nativeSessionOf('chat', config);
    expect(native, isNotEmpty);
    await host.close();
    host = createHost();
    final second = service();
    expect(await turn(second, '继续'), '本机 项目 --resume');
    expect(await second.nativeSessionOf('chat', config), native);
  }, skip: !Platform.isLinux);

  test('项目共享使用同一 Host，重启保留端口和配对设备', () async {
    const address = '127.0.0.2';
    final local = await host.resolve(project.path);
    final before = await host.shareStatus(project.path);
    expect(before.endpoint, isNull);
    final endpoint = await host.startSharing(project.path, address);
    expect(endpoint.host, address);
    expect(endpoint.toString(), isNot(local.endpoint));
    final pairing = await host.issuePairingCode(project.path);
    expect(pairing.lifetime, const Duration(minutes: 5));
    final mobile = OxHarnessService();
    final device = await mobile.redeemPairing(
      endpoint.toString(),
      code: pairing.code,
      name: '阅读设备',
      call: OxHarnessCall(),
    );
    expect(await host.pairedDevices(project.path), [(id: device.id, name: '阅读设备')]);

    Future<int> status(Uri server, String token) async {
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      try {
        final request = await client.getUrl(server.resolve('/v1/backends'));
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        final response = await request.close();
        await response.drain<void>();
        return response.statusCode;
      } finally {
        client.close(force: true);
      }
    }

    expect(await status(endpoint, local.token), 401);
    expect(await status(endpoint, device.token), 200);
    expect(await status(Uri.parse(local.endpoint), local.token), 200);
    await host.stopSharing(project.path);
    await expectLater(status(endpoint, device.token), throwsA(isA<SocketException>()));
    expect(await status(Uri.parse(local.endpoint), local.token), 200);

    await host.close();
    host = createHost();
    final stored = await host.shareStatus(project.path);
    expect(stored.endpoint, isNull);
    expect(stored.lastEndpoint, endpoint);
    expect(stored.lastTailscaleEndpoint, isNull);
    expect(await host.startSharing(project.path, address), endpoint);
    expect(await status(endpoint, device.token), 200);
    await host.revokePairedDevice(project.path, device.id);
    expect(await status(endpoint, device.token), 401);
    expect(await host.pairedDevices(project.path), isEmpty);
  }, skip: !Platform.isLinux);

  test('桌面聊天通过配对地址分享和撤回本轮观看码', () async {
    final store = OxPersistenceService(filePath: '${root.path}/chat.json');
    store.saveSync({
      'activeChatSessionId': 'paper',
      'chatSessions': [{'id': 'paper', 'agentId': 'local', 'title': '工作台'}],
    });
    final providers = _DesktopProviders(host);
    providers.upsertAgent(
      OxAgentSummary(
        id: 'local',
        name: '整理',
        harness: 'claude',
        harnessEndpoint: oxDesktopHarnessEndpoint,
        harnessCwd: project.path,
      ),
    );
    final chat = OxChatRuntimeController(
      appProviders: providers,
      persistence: store,
      seedInitialDemo: false,
    );
    addTearDown(providers.dispose);
    addTearDown(chat.dispose);
    expect(await chat.sendMessageWithActiveConfig('整理项目'), isTrue);
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (chat.messages.last.deliveryState == 'streaming' &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(chat.messages.last.deliveryState, 'sent');
    final reply = chat.currentWatchReply!;
    await expectLater(
      chat.issueWatchCode('paper', reply),
      throwsA(isA<OxWatchException>()),
    );
    final localService = OxHarnessService();
    final endpoint = await host.startSharing(project.path, '127.0.0.2');
    final pair = await host.issuePairingCode(project.path);
    final device = await localService.redeemPairing(
      endpoint.toString(),
      code: pair.code,
      name: '接收端',
      call: OxHarnessCall(),
    );
    await chat.issueWatchCode('paper', reply);
    expect(chat.issuedWatchEndpoint('paper', reply), endpoint);
    final code = chat.issuedWatchCode('paper', reply)!.code;
    final remote = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: endpoint.toString(),
      token: device.token,
    );
    final received = <OxWatchEvent>[];
    Future<void> watch() => localService.readWatch(
      remote,
      code: code,
      after: 0,
      call: OxHarnessCall(),
      onConnected: () {},
      onEvent: received.add,
    );
    await watch();
    expect(
      received.where((event) => event.kind == OxWatchEventKind.text).single.text,
      '本机 项目 --session-id',
    );
    expect(received.last.kind, OxWatchEventKind.done);
    expect(store.loadSync()['chatHarnessReplay'], isNull);
    await chat.revokeWatchCode('paper', reply);
    await expectLater(
      watch(),
      throwsA(isA<OxWatchException>().having((error) => error.expired, 'expired', isTrue)),
    );
  }, skip: !Platform.isLinux);

  test('两个桌面客户端共用项目 Host，关闭一个后另一个继续使用', () async {
    final original = await host.resolve(project.path);
    final second = createHost();
    addTearDown(second.close);
    expect(await second.resolve(project.path), original);
    await host.close();
    final transport = OxHarnessTransport(resolveDesktop: second.resolve);
    expect(await transport.installedBackends(OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: oxDesktopHarnessEndpoint,
      cwd: project.path,
    )), ['claude']);
  }, skip: !Platform.isLinux);

  test('桌面与终端共用项目路由，默认变更后保留原会话配置和原生会话', () async {
    await host.close();
    final xdg = Directory('${root.path}/data');
    host = createHost(
      dataDirectory: Directory('${xdg.path}/orionekox/desktop-harness'),
    );
    final opencode = File('${bin.path}/opencode');
    await opencode.writeAsString('''#!/usr/bin/python3
import json, sys
if '--version' in sys.argv:
    print('1.2.3')
    sys.exit()
model = sys.argv[sys.argv.index('--model') + 1]
print(json.dumps({'type': 'text', 'sessionID': 'ses_fixture', 'part': {'text': model}}))
''');
    await Process.run('chmod', ['700', opencode.path]);
    final other = await Directory('${root.path}/other-project').create();

    Future<String> cliRoute(Directory directory, List<String> arguments) async {
      final result = await Process.run(
        '/usr/bin/python3',
        [
          '-I',
          File('../tools/ox-cli.py').absolute.path,
          'route',
          ...arguments,
        ],
        workingDirectory: directory.path,
        environment: {
          'HOME': root.path,
          'XDG_DATA_HOME': xdg.path,
          'PATH': bin.path,
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return result.stdout as String;
    }

    await host.saveProjectRoute(
      project.path,
      const OxDesktopProjectRoute(name: 'review', backend: 'claude', model: 'review-model'),
      makeDefault: true,
    );
    final firstList = jsonDecode(await cliRoute(project, ['list', '--json'])) as Map;
    expect(firstList['default'], 'review');
    expect((firstList['routes'] as List).single, {
      'name': 'review', 'backend': 'claude', 'model': 'review-model', 'profile': 'official',
    });
    await cliRoute(other, ['set', 'review', '--backend', 'opencode', '--default']);
    expect((await host.resolveProjectRoute(other.path))?.backend, 'opencode');
    expect((await host.resolveProjectRoute(project.path))?.backend, 'claude');

    final store = OxPersistenceService(filePath: '${root.path}/routed-chat.json');
    final providers = _DesktopProviders(host);
    providers.upsertAgent(OxAgentSummary(
      id: 'project',
      name: '项目助理',
      harness: 'codex',
      harnessEndpoint: oxDesktopHarnessEndpoint,
      harnessCwd: project.path,
    ));
    providers.upsertAgent(const OxAgentSummary(id: 'direct', name: 'API 助理'));
    providers.setAgent('project');
    OxChatRuntimeController chatRuntime() => OxChatRuntimeController(
      appProviders: providers,
      persistence: store,
      seedInitialDemo: false,
    );
    var chat = chatRuntime();
    addTearDown(providers.dispose);
    addTearDown(() => chat.dispose());
    Future<OxChatMessage> waitForReply(OxChatRuntimeController runtime) async {
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (runtime.messages.last.deliveryState == 'streaming' &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(runtime.messages.last.deliveryState, 'sent', reason: runtime.lastErrorMessage);
      return runtime.messages.last;
    }
    Future<OxChatMessage> turn(String prompt) async {
      expect(await chat.sendMessageWithActiveConfig(prompt), isTrue);
      return waitForReply(chat);
    }

    expect(chat.activeSessionId, 's_main');
    chat.saveDraft('开始审阅');
    chat.flushDraftNow();
    chat.dispose();
    chat = chatRuntime();
    final old = chat.activeSession;
    expect(old.agentId, 'project');
    expect(old.desktopProjectRoute, isNull);
    final first = await turn('开始审阅');
    expect(old.desktopProjectRoute?.name, 'review');
    expect(first.backend, 'claude');
    expect(first.text, '本机 项目 --session-id review-model');
    expect(first.nativeSession, isNotEmpty);

    await cliRoute(project, [
      'set', 'write', '--backend', 'opencode', '--model', 'vendor/write-model', '--default',
    ]);
    final next = (await chat.createInteractiveSession('编写', agentId: 'project'))!;
    expect(next.desktopProjectRoute?.name, 'write');
    final second = await turn('开始编写');
    expect(second.backend, 'opencode');
    expect(second.text, 'vendor/write-model');

    final selected = await chat.createInteractiveSession(
      '指定审阅', agentId: 'project', routeName: 'review',
    );
    expect(selected?.desktopProjectRoute?.backend, 'claude');
    final direct = await chat.createInteractiveSession('直连', agentId: 'direct');
    expect(direct?.agentId, 'direct');
    expect(direct?.desktopProjectRoute, isNull);

    await host.removeProjectRoute(project.path, 'review');
    chat.dispose();
    chat = chatRuntime();
    chat.switchSession(old.id);
    expect(chat.activeSession.desktopProjectRoute?.name, 'review');
    final resumed = await turn('继续审阅');
    expect(resumed.backend, 'claude');
    expect(resumed.text, '本机 项目 --resume review-model');
    expect(resumed.nativeSession, first.nativeSession);

    final voice = OxChatRuntimeController(
      appProviders: providers,
      persistence: OxPersistenceService(filePath: '${root.path}/voice-chat.json'),
      seedInitialDemo: false,
    );
    addTearDown(voice.dispose);
    voice.saveDraft('保留编辑中的草稿');
    OxChatMessage? bound;
    expect(await voice.sendVoiceMessage(
      '语音首轮',
      sessionId: voice.activeSessionId,
      agentId: 'project',
      onBound: (reply, _) => bound = reply,
    ), isTrue);
    final spoken = await waitForReply(voice);
    expect(voice.activeSession.desktopProjectRoute?.name, 'write');
    expect(spoken, same(bound));
    expect(spoken.backend, 'opencode');
    expect(spoken.text, 'vendor/write-model');
    expect(voice.currentDraft, '保留编辑中的草稿');
  }, skip: !Platform.isLinux);

  test('桌面会话入口接入同一项目的终端记录', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final local = await host.resolve(project.path);
    final terminal = await Process.start(
      '/usr/bin/python3',
      [
        '-I',
        File('../tools/ox-harness-bridge.py').absolute.path,
        '--chat', local.endpoint, '--harness', 'claude', '--live-sync',
      ],
      environment: {'OX_BRIDGE_TOKEN': local.token},
    );
    final output = terminal.stdout.transform(utf8.decoder).join();
    final status = terminal.stderr.transform(utf8.decoder).join();
    terminal.stdin.writeln('检查项目说明');
    await terminal.stdin.close();
    expect(await terminal.exitCode, 0);
    expect(await output, contains('本机 项目 --session-id'));
    final id = RegExp(r'oxs_[a-f0-9]{16}').firstMatch(await status)!.group(0)!;
    final alias = await Link('${root.path}/project-link').create(project.path);
    final providers = _DesktopProviders(host);
    providers.upsertAgent(OxAgentSummary(
      id: 'project',
      name: '项目助理',
      harness: 'claude',
      harnessEndpoint: oxDesktopHarnessEndpoint,
      harnessCwd: alias.path,
    ));
    final chat = OxChatRuntimeController(
      appProviders: providers,
      persistence: OxPersistenceService(filePath: '${root.path}/terminal.json'),
      seedInitialDemo: false,
    );
    addTearDown(providers.dispose);
    addTearDown(chat.dispose);
    final preview = await chat.previewTerminalConversation('project', id);
    expect(preview.page.turns.single.assistantText, '本机 项目 --session-id');
    final owner = await chat.acceptTerminalConversation('project', preview);
    expect(chat.sessions.singleWhere((session) => session.id == owner).usesDesktopSettings, isTrue);
  }, skip: !Platform.isLinux);

  test('已配对设备继续桌面图形对话并读回同一份接续记录', () async {
    final desktop = OxHarnessService.withRoot(
      root,
      transport: OxHarnessTransport(resolveDesktop: host.resolve),
    );
    final source = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: oxDesktopHarnessEndpoint,
      cwd: project.path,
    );
    final replies = <String>[], failures = <String>[];
    await desktop.turn(
      config: source,
      owner: 'paper',
      userId: 'first',
      rows: const [
        OxHarnessHistoryRow(id: 'first', role: 'user', content: '桌面原对话'),
      ],
      callbacks: OxHarnessTurnCallbacks(
        onDone: (text, _) => replies.add(text),
        onError: failures.add,
      ),
    ).done;
    expect(failures, isEmpty);
    expect(replies.single, '本机 项目 --session-id');
    final native = await desktop.nativeSessionOf('paper', source);
    Future<OxGuiShareStatus?> readStatus() =>
        desktop.readGuiShareStatus(
          source,
          'paper',
          expectedNative: native,
          call: OxHarnessCall(),
        );
    expect(await readStatus(), isNull);
    final endpoint = await host.startSharing(project.path, '127.0.0.2');
    final pair = await host.issuePairingCode(project.path);
    final phone = OxHarnessService();
    final device = await phone.redeemPairing(
      endpoint.toString(),
      code: pair.code,
      name: '接收端',
      call: OxHarnessCall(),
    );
    final remote = source.copyWith(endpoint: endpoint.toString(), token: device.token);
    expect(await phone.listGuiShares(remote, call: OxHarnessCall()), isEmpty);
    const recent = [
      (role: 'user', text: '桌面的可见提问'),
      (role: 'assistant', text: '桌面的可见回复'),
    ];
    final offered = await desktop.shareGuiConversation(
      source,
      'paper',
      expectedNative: native,
      title: '工作台',
      call: OxHarnessCall(),
      recentMessages: recent,
    );
    expect(offered!.recentMessageCount, recent.length);
    final share = (await phone.listGuiShares(remote, call: OxHarnessCall())).single;
    expect(share.title, '工作台');
    final published = await readStatus();
    expect(published!.title, '工作台');
    expect(published.expiresIn, inInclusiveRange(1, 900));
    expect(published.recentMessageCount, recent.length);
    expect(
      await desktop.readGuiShareStatus(
        source,
        'paper',
        expectedNative: 'changed-native',
        call: OxHarnessCall(),
      ),
      isNull,
    );

    final connection = await host.resolve(project.path);
    var resolutions = 0;
    final rediscovered = OxHarnessService.withRoot(
      root,
      transport: OxHarnessTransport(
        resolveDesktop: (_) async => ++resolutions == 1
            ? connection
            : (
                endpoint: connection.endpoint,
                token: 'changed-fixture-connection',
              ),
      ),
    );
    await expectLater(
      rediscovered.readGuiShareStatus(
        source,
        'paper',
        expectedNative: native,
        call: OxHarnessCall(),
      ),
      throwsA(
        isA<OxHarnessException>().having(
          (error) => error.message,
          'message',
          '本机 Host 已变更。',
        ),
      ),
    );
    expect(resolutions, 2);
    final initial = await phone.readGuiHistory(remote, share, after: 0, call: OxHarnessCall());
    expect(initial.turns, isEmpty);
    expect(initial.recentMessages, recent);
    final parts = <String>[];
    const turnId = '0123456789abcdef0123456789abcdef';
    Future<String> send() => phone.continueGuiShare(
      remote,
      share,
      after: initial.after,
      turnId: turnId,
      text: '手机接续',
      call: OxHarnessCall(),
      onText: parts.add,
    );
    expect(await send(), '本机 项目 --resume');
    expect(parts.join(), '本机 项目 --resume');
    parts.clear();
    expect(await send(), '本机 项目 --resume');
    final history = await phone.readGuiHistory(remote, share, after: 0, call: OxHarnessCall());
    expect(history.turns.single.turnId, turnId);
    expect(history.turns.single.assistantText, '本机 项目 --resume');
    expect(history.recentMessages, recent);
    final incremental = await phone.readGuiHistory(
      remote, share, after: history.nextAfter, call: OxHarnessCall(),
    );
    expect(incremental.turns, isEmpty);
    expect(incremental.recentMessages, isEmpty);
    final imported = await desktop.readContinuations(source, 'paper', expectedNative: native);
    expect(imported.turns.single.userText, '手机接续');
    expect(imported.turns.single.assistantText, history.turns.single.assistantText);
    await desktop.shareGuiConversation(
      source,
      'paper',
      expectedNative: native,
      title: null,
      call: OxHarnessCall(),
    );
    expect(await readStatus(), isNull);
    expect(await phone.listGuiShares(remote, call: OxHarnessCall()), isEmpty);
    await expectLater(send(), throwsA(isA<OxHarnessException>()));
    await expectLater(
      phone.readGuiHistory(remote, share, after: 0, call: OxHarnessCall()),
      throwsA(isA<OxGuiShareAccessDenied>()),
    );
  }, skip: !Platform.isLinux);

  test('本机 CLI 浏览只读取当前项目，空目录使用 Host 工作区', () async {
    final cli = File('${bin.path}/pi');
    await cli.writeAsString('#!/bin/sh\nexit 0\n');
    await Process.run('chmod', ['700', cli.path]);
    final workspace = await host.projectDirectory('');
    final bucket = workspace.substring(1).replaceAll('/', '-');
    final history = await Directory('${root.path}/.pi/agent/sessions/--$bucket--')
        .create(recursive: true);
    final file = File('${history.path}/example.jsonl');
    final original = [
      {'type': 'session', 'version': 3, 'cwd': workspace, 'id': 'catalog'},
      {
        'type': 'message', 'id': 'q1', 'parentId': null,
        'message': {'role': 'user', 'content': '下一次观测什么时候开始？'},
      },
      {
        'type': 'message', 'id': 'a1', 'parentId': 'q1',
        'message': {'role': 'assistant', 'content': '周日傍晚。'},
      },
    ].map(jsonEncode).join('\n');
    await file.writeAsString('$original\n');
    final service = OxHarnessService.withRoot(
      root,
      transport: OxHarnessTransport(resolveDesktop: host.resolve),
    );
    const config = OxHarnessConnectionConfig(
      harness: 'pi',
      endpoint: oxDesktopHarnessEndpoint,
    );
    final page = await service.listNativeSessions(config, call: OxHarnessCall());
    expect(page.cwd, workspace);
    final entry = page.entries.single;
    expect(entry.id, 'catalog');
    final preview = await service.previewNativeSession(
      config, entry, cwd: page.cwd, agentId: 'observatory', call: OxHarnessCall(),
    );
    expect(preview.messages.map((row) => row.text), ['下一次观测什么时候开始？', '周日傍晚。']);
    expect(preview.canAdopt, isFalse);
    expect(preview.canCopy, isTrue);
    final other = await service.listNativeSessions(
      config.copyWith(cwd: project.path), cwd: workspace, call: OxHarnessCall(),
    );
    expect(other.cwd, project.path);
    expect(other.entries, isEmpty);
    expect(await file.readAsString(), '$original\n');
  }, skip: !Platform.isLinux);

  test('本机 Pi 预览接入原文件，Host 重启后沿用绑定发送', () async {
    final cli = File('${bin.path}/pi');
    await cli.writeAsString(r'''#!/usr/bin/python3
import json, sys
from pathlib import Path

if sys.argv[1:] == ['--version']:
    print('1.6.1')
    sys.exit()
file = Path(sys.argv[4])
assert sys.argv[1:] == ['--mode', 'rpc', '--session', str(file)]
header, *saved = map(json.loads, file.read_text().splitlines())
assert file.name == 'ordinary.jsonl' and header['cwd'] == str(Path.cwd())
assert [row['message']['content'] for row in saved if row['type'] == 'message'] == ['What is planted?', 'An oak.']

def emit(kind, **data):
    print(json.dumps({'type': kind, **data}), flush=True)

for line in sys.stdin:
    request = json.loads(line)
    command = request['type']
    if command == 'get_state':
        data = {'sessionId': header['id'], 'sessionFile': str(file), 'isStreaming': False,
                'isCompacting': False, 'pendingMessageCount': 0, 'model': {'provider': 'garden', 'id': 'oak'}}
    else:
        assert command == 'prompt' and request['message'] == 'Which plot?'
        data = {'disposition': 'started'}
        user = {'role': 'user', 'content': request['message']}
        reply = {'role': 'assistant', 'content': [{'type': 'text', 'text': 'Plot four.'}], 'stopReason': 'stop'}
        with file.open('a') as output:
            for key, parent, message in [('q2', 'a1', user), ('a2', 'q2', reply)]:
                output.write(json.dumps({'type': 'message', 'id': key, 'parentId': parent, 'message': message}) + '\n')
        emit('message_end', message=user)
        emit('turn_start')
        emit('message_update', assistantMessageEvent={'type': 'text_delta', 'delta': 'Plot '})
        emit('message_update', assistantMessageEvent={'type': 'text_delta', 'delta': 'four.'})
        emit('turn_end', message=reply, toolResults=[])
        emit('agent_settled', aborted=False)
    emit('response', id=request['id'], command=command, success=True, data=data)
''');
    expect((await Process.run('chmod', ['700', cli.path])).exitCode, 0);
    final workspace = await project.resolveSymbolicLinks();
    final bucket = workspace.substring(1).replaceAll('/', '-');
    final directory = await Directory(
      '${root.path}/.pi/agent/sessions/--$bucket--',
    ).create(recursive: true);
    final transcript = File('${directory.path}/ordinary.jsonl');
    final original = [
      {'type': 'session', 'version': 3, 'cwd': workspace, 'id': 'oak-notebook'},
      {
        'type': 'model_change',
        'id': 'model',
        'parentId': null,
        'provider': 'garden',
        'modelId': 'oak',
      },
      {
        'type': 'message',
        'id': 'q1',
        'parentId': 'model',
        'message': {'role': 'user', 'content': 'What is planted?'},
      },
      {
        'type': 'message',
        'id': 'a1',
        'parentId': 'q1',
        'message': {'role': 'assistant', 'content': 'An oak.'},
      },
    ].map((row) => '${jsonEncode(row)}\n').join();
    await transcript.writeAsString(original);
    final config = OxHarnessConnectionConfig(
      harness: 'pi',
      endpoint: oxDesktopHarnessEndpoint,
      cwd: workspace,
    );
    OxHarnessService service() => OxHarnessService.withRoot(
      root,
      transport: OxHarnessTransport(resolveDesktop: host.resolve),
    );
    final first = service();
    final capabilities = await first.nativeSessionCapabilities(
      config,
      call: OxHarnessCall(),
    );
    expect(capabilities, (canBrowse: true, state: 'available'));
    final page = await first.listNativeSessions(config, call: OxHarnessCall());
    final entry = page.entries.single;
    final preview = await first.previewNativeSession(
      config,
      entry,
      cwd: page.cwd,
      agentId: 'garden',
      call: OxHarnessCall(),
    );
    expect(preview.canAdopt, isTrue);
    expect(preview.canCopy, isTrue);
    expect(preview.model, 'garden/oak');
    final settings = await first.adoptNativeSession(
      config,
      preview,
      agentId: 'garden',
      call: OxHarnessCall(),
    );
    expect(settings.info.nativeSession, entry.id);
    expect(settings.info.nativeAdopted, isTrue);
    expect(settings.transport, 'pi-rpc');
    expect(settings.interactivePermissions, isFalse);
    expect(await transcript.readAsString(), original);
    final sourceRows = [
      OxHarnessHistoryRow(id: 'q1', role: 'user', content: 'What is planted?'),
      OxHarnessHistoryRow(id: 'a1', role: 'assistant', content: 'An oak.'),
    ];
    final owner = OxHarnessTerminalPreview.ownerFor(
      config,
      settings.info.sessionId,
    );
    await first.sessions.bindDesktopSource(
      config,
      agentId: 'garden',
      settings: settings,
      rows: {for (final row in sourceRows) row.id: row.digest},
      stillEmpty: () => true,
    );

    await host.close();
    host = createHost();
    final resumed = service();
    final chunks = <String>[], done = <(String, String)>[], errors = <String>[];
    await resumed
        .turn(
          config: config,
          owner: owner,
          userId: 'q2',
          rows: [
            ...sourceRows,
            OxHarnessHistoryRow(id: 'q2', role: 'user', content: 'Which plot?'),
          ],
          callbacks: OxHarnessTurnCallbacks(
            onText: chunks.add,
            onDone: (text, native) => done.add((text, native)),
            onError: errors.add,
            terminalAgentId: () => 'garden',
          ),
        )
        .done;
    expect(errors, isEmpty);
    expect(chunks, ['Plot ', 'four.']);
    expect(done, [('Plot four.', 'oak-notebook')]);
    expect(await resumed.bridgeOf(owner, config), settings.info.sessionId);
    expect(await transcript.readAsString(), startsWith(original));
    final saved = await resumed.readBoundNativeHistory(
      config,
      owner: owner,
      agentId: 'garden',
      bridge: settings.info.sessionId,
      native: settings.info.nativeSession,
      cwd: workspace,
      call: OxHarnessCall(),
    );
    expect(saved.preview.messages.map((row) => row.text), [
      'What is planted?', 'An oak.', 'Which plot?', 'Plot four.',
    ]);
    expect(await directory.list().map((file) => file.path).toList(), [
      transcript.path,
    ]);
  }, skip: !Platform.isLinux);

  test('拒绝不存在的目录，修正后可继续启动', () async {
    final missing = Directory('${project.path}/next');
    await expectLater(
      host.resolve(missing.path),
      throwsA(isA<OxHarnessException>()),
    );
    expect(await missing.exists(), isFalse);
    await missing.create();
    expect(
      Uri.parse((await host.resolve(missing.path)).endpoint).hasPort,
      isTrue,
    );
  }, skip: !Platform.isLinux);
}
