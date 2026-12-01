import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_pipeline.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_preview.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_typescript.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart' show OxListTile;
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/widgets/first_request_profile.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_ask_card.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_block.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/tools/chat_plugin_menu.dart';
import 'package:orionekox/features/tools/operit_prompt_sheet.dart';
import 'package:ox_chat/ox_chat.dart' show OxMessageActionBar, OxPlanQuestionnaire;

import '../data_migration/synthetic_keyed_vault.dart';

class _Loopback extends HttpOverrides {}

class _PauseHttpWrite extends HttpOverrides {
  final opened = Completer<void>();
  final resume = Completer<void>();

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _PausedHttpClient(super.createHttpClient(context), this);
}

class _PausedHttpClient implements HttpClient {
  _PausedHttpClient(this.client, this.gate);

  final HttpClient client;
  final _PauseHttpWrite gate;

  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;

  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    final request = await client.postUrl(url);
    gate.opened.complete();
    await gate.resume.future;
    return request;
  }

  @override
  void close({bool force = false}) => client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _planAsk = '''
<planask>
<title>整理方案确认</title>
<description>请确定整理顺序和结果存放位置。</description>
<question id="order"><title>整理顺序</title><option id="review">先核对条目</option><option id="group">先按主题分组</option></question>
<question id="destination"><title>结果存放位置</title><option id="notes">本地笔记</option><option id="shared">共享文档</option></question>
</planask>''';

typedef _Json = Map<String, dynamic>;
const _first = 'before_finalize_prompt';
const _last = 'before_send_to_model';
const _hook = 'recent';
const _entry = 'dist/main.js';
const _picker = MethodChannel('orionekox/file_picker');
const _scripts = MethodChannel('orionekox/operit_script');

List<_Json> _rows(_Json map, String field) =>
    (map[field] as List).cast<_Json>();
List<String> _userTexts(_Json body) => [
  for (final row in _rows(body, 'messages'))
    if (row['role'] == 'user') row['content'] as String,
];

class _LinuxChatProviders extends OxAppProviders {
  _LinuxChatProviders({required super.persistence, required this.worker});

  final String worker;

  @override
  OxOperitChatTools get operitChatTools => _linuxTools;

  late final _linuxTools = OxOperitChatTools(
    OxOperitPackageStore(
      statePath: persistence!.filePath,
      vault: SyntheticKeyedVault(),
      transpile: OxOperitTypeScript(
        newLinuxTrial: () => OxOperitLinuxTrial.forExecutable(worker),
      ).transpile,
    ),
    toolRegistry,
  );

  late final _operitPipeline = OxOperitPromptPipeline(
    OxOperitPromptGrants(persistence!.filePath),
    OxOperitPromptRunner.forLinuxWorker(
      operitChatTools.store,
      () => OxOperitLinuxTrial.forExecutable(worker),
      readAppLanguage: () => appLanguage,
    ),
  );
  @override
  OxOperitPromptPipeline get operitPromptPipeline => _operitPipeline;
}

class _Chat {
  _Chat(this.root, this.server, this.app)
    : grants = OxOperitPromptGrants(app.persistence!.filePath);

  final Directory root;
  final HttpServer server;
  final OxAppProviders app;
  final OxOperitPromptGrants grants;
  late final OxChatRuntimeController chat;
  late OxInstalledOperitPackage installed;
  late String session;
  final bodies = <_Json>[];
  final events = <_Json>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  FutureOr<Object?> Function(_Json event) onHook = (event) => null;
  late _Json Function(_Json body) response;
  _Json? responseUsage;
  Future<void>? responseEnd;
  int responseStatus = HttpStatus.ok;

  static Future<_Chat> open({String? worker}) async {
    final root = await Directory.systemTemp.createTemp('operit-prompt-chat-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final persistence = OxPersistenceService(
      filePath: '${root.path}/state.json',
    );
    final app = worker == null
        ? OxAppProviders(persistence: persistence)
        : _LinuxChatProviders(persistence: persistence, worker: worker);
    app.updateAppLanguage('zh_CN');
    final sample = _Chat(root, server, app);
    addTearDown(sample.close);
    sample.response = (_) => {'content': '回信${sample.bodies.length}'};
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/v1/chat/completions');
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as _Json;
      sample.bodies.add(body);
      request.response.statusCode = sample.responseStatus;
      if (sample.responseStatus != HttpStatus.ok) {
        await request.response.close();
        return;
      }
      final end = sample.responseEnd;
      if (end != null) request.response.bufferOutput = false;
      final delta = sample.response(body);
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final frame = jsonEncode({
        'usage': ?sample.responseUsage,
        'choices': [
          {
            'delta': delta,
            'finish_reason': delta.containsKey('tool_calls')
                ? 'tool_calls'
                : 'stop',
          },
        ],
      });
      request.response.write('data: $frame\n\n');
      if (end != null) {
        await request.response.flush();
        await end;
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    sample.messenger.setMockMethodCallHandler(_picker, (call) async {
      expect(call.method, 'readOperitToolPackage');
      final args = call.arguments as Map;
      final bytes =
          args['archive'] as Uint8List? ??
          await File(args['path'] as String).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      return <String, Uint8List>{
        for (final name in (args['entries'] as List).cast<String>())
          if (archive.findFile(name) case final file?) name: file.content,
      };
    });
    sample.messenger.setMockMethodCallHandler(_scripts, (call) async {
      final args = call.arguments as Map;
      expect(args['entry'], _entry);
      final source = ZipDecoder()
          .decodeBytes(args['archive'] as Uint8List)
          .findFile(_entry)!;
      expect(args['source'], utf8.decode(source.content));
      final event = jsonDecode(args['arguments'] as String) as _Json;
      expect(event['event'], event['eventName']);
      expect(
        call.method,
        OxOperitPromptFamily.values
            .singleWhere((family) => family.isChatPrompt && family.stages.contains(event['event']))
            .runMethod,
      );
      expect(event['hookId'], _hook);
      expect(event['toolPkgId'], 'shelf');
      sample.events.add(event);
      return jsonEncode(await sample.onHook(event));
    });
    sample.app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机目录',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['catalog'],
        selectedModel: 'catalog',
      ),
    );
    for (final id in ['a', 'b']) {
      sample.app.upsertAgent(
        OxAgentSummary(
          id: id,
          name: '目录员 $id',
          providerId: 'local',
          model: 'catalog',
          systemPrompt: '目录 $id 的工作说明。',
        ),
      );
    }
    sample.chat = OxChatRuntimeController(
      appProviders: sample.app,
      seedInitialDemo: false,
    );
    sample.chat.createSession('甲的目录', agentId: 'a');
    sample.session = sample.chat.activeSessionId;
    if (worker == null) await sample.install(1);
    return sample;
  }

  Future<void> install(int version) async {
    final pack = Archive()
      ..addFile(
        ArchiveFile.string(
          'manifest.json',
          jsonEncode({
            'toolpkg_id': 'shelf',
            'version': '$version',
            'main': _entry,
            'subpackages': [],
          }),
        ),
      )
      ..addFile(
        ArchiveFile.string(_entry, '''
exports.registerToolPkg = () => {
  ToolPkg.registerPromptFinalizeHook({id:'recent',function:exports.recent});
  ToolPkg.registerPromptHistoryHook({id:'recent',function:() => null});
  ToolPkg.registerPromptInputHook({id:'recent',function:() => null});
};
exports.recent = e => ({preparedHistory:e.eventPayload.preparedHistory});
'''),
      );
    final file = File('${root.path}/shelf.toolpkg')
      ..writeAsBytesSync(ZipEncoder().encode(pack));
    installed = await installArchive(file);
  }

  Future<OxInstalledOperitPackage> installArchive(File file) async {
    final store = app.operitChatTools!.store;
    final draft = await store.prepare(
      OxPickedFile(
        path: file.path,
        name: file.uri.pathSegments.last,
        sizeBytes: file.lengthSync(),
      ),
    );
    await app.installOperitPackage(
      draft,
      replacing: store.find(store.keyFor(draft)),
    );
    return store.find(store.keyFor(draft))!;
  }

  void enable([OxOperitPromptFamily family = OxOperitPromptFamily.finalize]) =>
      grants.setEnabled('a', installed, _hook, enabled: true, family: family);
  void revoke([OxOperitPromptFamily family = OxOperitPromptFamily.finalize]) =>
      grants.setEnabled(
        'a',
        installed,
        _hook,
        enabled: false,
        family: family,
        expectedToken: grants.forAgent('a').single.token,
      );
  Future<bool> send(String text) => chat.sendMessageWithActiveConfig(text);
  Future<void> close() async {
    chat.dispose();
    app.dispose();
    messenger.setMockMethodCallHandler(_picker, null);
    messenger.setMockMethodCallHandler(_scripts, null);
    await server.close(force: true);
    await root.delete(recursive: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final linuxWorker = Platform.environment['OX_TEST_OPERIT_WORKER'];
  final floorArchive = Platform.environment['OX_TEST_OPERIT_FLOOR_TOOLPKG'];
  final planArchive = Platform.environment['OX_TEST_OPERIT_PLAN_TOOLPKG'];
  final guidanceArchive = Platform.environment['OX_TEST_OPERIT_GUIDANCE_TOOLPKG'];

  testWidgets(
    '原版思考引导从聊天插件菜单切换，只修改当前 Agent 和会话的实际 API 请求',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      const hook = (family: OxOperitPromptFamily.compose, id: 'thinking_guidance_prompt');
      final f = (await tester.runAsync(() async {
        final f = await _Chat.open(worker: linuxWorker!);
        f.app.updateAppLanguage('en');
        f.installed = await f.installArchive(File(guidanceArchive!));
        expect(f.installed.package.environment, isEmpty);
        expect(await f.app.operitPromptPipeline!.runner.discover(f.installed), [hook]);
        return f;
      }))!;
      late BuildContext pageContext;
      await tester.pumpWidget(MaterialApp(
        home: OxThemeHost(
          controller: f.app.themeController,
          child: Builder(builder: (context) {
            pageContext = context;
            return const Scaffold();
          }),
        ),
      ));

      final item = find.widgetWithText(OxListTile, 'Thinking Guidance');
      const authorizationMessage = '请在工具包的「对话预处理」中为当前 Agent 开启系统提示词组合。';
      Future<void> waitForMenu(Finder target) async {
        final deadline = DateTime.now().add(const Duration(seconds: 8));
        while (target.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        expect(target, findsOneWidget);
      }

      Future<void> openMenu(bool checked) async {
        await tester.runAsync(() async {
          unawaited(showChatPluginMenu(pageContext, f.chat, [f.installed], (_, _, _) => null));
          await waitForMenu(item);
          await tester.pumpAndSettle();
        });
        expect(find.descendant(of: item, matching: find.byIcon(
          checked ? Icons.check_circle : Icons.radio_button_unchecked,
        )), findsOneWidget);
      }

      Future<void> clickMenuItem(Finder result) => tester.runAsync(() async {
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item, warnIfMissed: true);
        await waitForMenu(result);
      });

      Future<void> closeMenu() async {
        Navigator.of(pageContext).pop();
        await tester.pumpAndSettle();
      }

      Future<void> send(String text, {String? marker}) => tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          expect(await f.send(text), isTrue, reason: f.chat.lastErrorMessage);
          final system = _rows(f.bodies.last, 'messages').singleWhere(
            (row) => row['role'] == 'system',
          )['content'] as String;
          const en = 'THINKING PROCESS GUIDELINES:';
          const zh = '思考过程指南：';
          if (marker == null) {
            expect(system, isNot(contains(en)));
            expect(system, isNot(contains(zh)));
          } else {
            expect(marker.allMatches(system), hasLength(1));
            expect(f.chat.messages.last.firstOperitPrompt!.hooks.single.hookId, hook.id);
          }
          expect(_userTexts(f.bodies.last).last, text);
          expect(f.chat.messages.where((row) => row.isUser).last.text, text);
        }, _Loopback()),
      );

      await openMenu(false);
      await clickMenuItem(find.text(authorizationMessage));
      await closeMenu();
      for (final id in ['a', 'b']) {
        f.grants.setEnabled(id, f.installed, hook.id, family: hook.family, enabled: true);
      }
      await send('开启前');
      await openMenu(false);
      await clickMenuItem(find.descendant(of: item, matching: find.byIcon(Icons.check_circle)));
      await closeMenu();
      await send('开启后', marker: 'THINKING PROCESS GUIDELINES:');

      await tester.runAsync(() async {
        final pipeline = f.app.operitPromptPipeline!;
        final reopened = await OxOperitInputMenu.open(
          pipeline.runner, f.installed, f.session,
          agentId: 'a', grants: OxOperitPromptGrants(f.app.persistence!.filePath),
          locale: 'zh_CN', checkCurrent: () {},
        );
        expect(reopened!.items.single.title, '思考引导');
        expect(reopened.items.single.checked, isTrue);
      });
      f.chat.createSession('甲的另一会话', agentId: 'a');
      await send('另一会话');
      f.chat.switchSession(f.session);
      f.chat.updateActiveSessionBinding(agentId: 'b');
      await send('同会话换成乙');
      f.chat.updateActiveSessionBinding(agentId: 'a');
      f.app.updateAppLanguage('zh_CN');
      await send('切回甲', marker: '思考过程指南：');

      f.app.updateAppLanguage('en');
      await openMenu(true);
      await clickMenuItem(find.descendant(of: item, matching: find.byIcon(Icons.radio_button_unchecked)));
      await closeMenu();
      await send('关闭后');
      await openMenu(false);
      await clickMenuItem(find.descendant(of: item, matching: find.byIcon(Icons.check_circle)));
      f.grants.setEnabled('a', f.installed, hook.id, family: hook.family, enabled: false);
      await clickMenuItem(find.text('思考引导设置或授权已更改，请重试。'));
      await closeMenu();
      await send('撤权后');
      expect(f.chat.messages.last.firstOperitPrompt, isNull);
      f.grants.setEnabled('a', f.installed, hook.id, family: hook.family, enabled: true);
      await openMenu(false);
      await closeMenu();
      await send('重新授权后需再开启');
      expect(f.bodies, hasLength(8));
    },
    skip: !Platform.isLinux || linuxWorker == null || guidanceArchive == null,
  );

  Future<void> pumpEstimatePage(WidgetTester tester, _Chat fixture) =>
      tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: fixture.app.themeController,
            child: ContextGovernancePage(runtime: fixture.chat),
          ),
        ),
      );

  Future<void> waitForEstimate(
    WidgetTester tester,
    bool Function() ready,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (!ready() && DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(ready(), isTrue);
  }

  testWidgets('上下文面板使用独立的 QuickJS 估算，发送原文并显示服务商实际用量', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final f = (await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        final f = await _Chat.open(worker: linuxWorker!);
        f.response = (_) => {'content': '原始目录回信'};
        f.responseUsage = {'prompt_tokens': 73, 'completion_tokens': 12};
        expect(await f.send('目录编号 A-17'), isTrue);
        f.chat.createSession('旁册', agentId: 'b');
        f.chat.messages.add(
          OxChatMessage(id: 'separate', isUser: true, text: '旁册专属条目'),
        );
        f.chat.switchSession(f.session);
        f.chat.saveDraft('未提交的草稿');
        final archive = Archive()
          ..addFile(ArchiveFile.string(
            'manifest.json',
            '{"toolpkg_id":"window","version":"1","main":"main.js"}',
          ))
          ..addFile(ArchiveFile.string('main.js', r'''
exports.registerToolPkg = () => {
  ToolPkg.registerPromptFinalizeHook({id: 'window', function(e) {
    const p = e.eventPayload;
    return p.stage === 'before_send_to_model' ? p.processedInput + ' / 正式标记' : null;
  }});
  ToolPkg.registerPromptEstimateHistoryHook({id: 'window', async function(e) {
    await Promise.resolve();
    const p = e.eventPayload;
    if (e.event !== p.stage || e.pluginId !== 'window' ||
        p.promptFunctionType !== 'CHAT' || p.useEnglish ||
        getLang() !== 'zh-CN' || p.metadata.providerModel !== 'catalog' ||
        /旁册专属条目|未提交的草稿/.test(JSON.stringify(p))) throw new Error('history scope');
    if (p.stage === 'before_prepare_history' && !p.preparedHistory.length &&
        p.chatHistory[0]?.kind === 'USER' && p.chatHistory[0].content === '目录编号 A-17' &&
        p.chatHistory[1]?.kind === 'ASSISTANT' && p.chatHistory[1].content === '原始目录回信') {
      return [null, {kind: 'summary', content: '新版摘要'}, {kind: 'unsupported'}];
    }
    if (p.stage === 'after_prepare_history' && p.preparedHistory[0]?.kind === 'SUMMARY' &&
        p.preparedHistory.length === 1) {
      return {
        preparedHistory: [...p.preparedHistory, {kind: 'ASSISTANT', content: '核对目录'}],
        metadata: {prepared: true},
      };
    }
    throw new Error('history order');
  }});
  ToolPkg.registerPromptEstimateFinalizeHook({id: 'window', function(e) {
    const p = e.eventPayload;
    if (!p.metadata.prepared || p.preparedHistory[1]?.content !== '核对目录') {
      throw new Error('prepared data');
    }
    if (p.stage === 'before_finalize_prompt') {
      return {
        systemPrompt: '估算用系统说明',
        toolPrompt: '估算工具说明',
        availableTools: [false, {name: 'preview'}],
        metadata: {finalized: true},
      };
    }
    if (p.metadata.finalized && p.systemPrompt === '估算用系统说明' &&
        p.toolPrompt === '估算工具说明' && p.availableTools[0]?.name === 'preview') {
      return '新的待计文字';
    }
    throw new Error('finalize order');
  }});
};
'''));
        f.installed = await f.installArchive(
          File('${f.root.path}/window.toolpkg')..writeAsBytesSync(ZipEncoder().encode(archive)),
        );
        final pipeline = f.app.operitPromptPipeline!;
        final hooks = await pipeline.runner.discover(f.installed);
        expect(hooks, [
          (family: OxOperitPromptFamily.finalize, id: 'window'),
          (family: OxOperitPromptFamily.estimateHistory, id: 'window'),
          (family: OxOperitPromptFamily.estimateFinalize, id: 'window'),
        ]);
        for (final hook in hooks) {
          pipeline.grants.setEnabled(
            'a', f.installed, hook.id, enabled: true, family: hook.family,
          );
        }
        return f;
      }, _Loopback()),
    ))!;
    await pumpEstimatePage(tester, f);
    expect(find.text('正文用量'), findsOneWidget);
    expect(find.text('最近回复累计输入 73 tok'), findsOneWidget);
    await tester.tap(find.text('更新估算'));
    final adjusted = find.text('上下文估算（Operit）');
    await waitForEstimate(tester, () => adjusted.evaluate().isNotEmpty);
    const adjustedText = '新版摘要核对目录估算用系统说明估算工具说明{"name":"preview"}新的待计文字';
    expect(find.text('~${(adjustedText.length / 2.2).ceil()} tok'), findsOneWidget);
    expect(find.text('部分 Operit 回调未完成。'), findsNothing);
    expect(find.text('最近回复累计输入 73 tok'), findsOneWidget);
    expect(f.bodies, hasLength(1));
    expect(f.chat.messages.map((row) => row.text), ['目录编号 A-17', '原始目录回信']);
    expect(f.chat.currentDraft, '未提交的草稿');
    expect(f.chat.messages.last.inputTokens, 73);

    final grants = f.app.operitPromptPipeline!.grants;
    grants.setEnabled(
      'a', f.installed, 'window', enabled: false,
      family: OxOperitPromptFamily.estimateHistory,
    );
    await tester.pump();
    expect(adjusted, findsNothing);
    expect(find.text('正文用量'), findsOneWidget);
    expect(find.text('更新估算'), findsOneWidget);
    expect(await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() => f.send('录入复核'), _Loopback()),
    ), isTrue);
    expect(f.bodies, hasLength(2));
    expect(_userTexts(f.bodies.last), ['目录编号 A-17', '录入复核 / 正式标记']);
    expect(f.chat.messages.last.firstOperitPrompt!.hooks.single.family, OxOperitPromptFamily.finalize);
    expect(f.chat.messages.where((row) => row.isUser).last.text, '录入复核');
  }, skip: !Platform.isLinux || linuxWorker == null);

  testWidgets('取消、撤销授权和切换会话会结束当前估算', (tester) async {
    final f = (await tester.runAsync(_Chat.open))!;
    const family = OxOperitPromptFamily.estimateFinalize;
    final grants = f.app.operitPromptPipeline!.grants;
    void authorize(bool enabled) =>
        grants.setEnabled('a', f.installed, _hook, enabled: enabled, family: family);
    authorize(true);
    f.chat.messages.add(OxChatMessage(id: 'source', isUser: true, text: '估算测试正文'));
    late Completer<void> gate;
    final calls = <String>[];
    final cancelled = <String>[];
    f.messenger.setMockMethodCallHandler(_scripts, (call) async {
      final arguments = call.arguments as Map;
      final id = arguments['requestId'] as String;
      if (call.method == 'cancelHook') {
        cancelled.add(id);
        return null;
      }
      expect(call.method, family.runMethod);
      calls.add(id);
      await gate.future;
      return jsonEncode('已经失效的回调结果');
    });
    await pumpEstimatePage(tester, f);
    for (var attempt = 0; attempt < 3; attempt++) {
      gate = Completer<void>();
      await tester.tap(find.text('更新估算'));
      await waitForEstimate(tester, () => calls.length == attempt + 1);
      switch (attempt) {
        case 0:
          await tester.tap(find.text('取消估算'));
        case 1:
          authorize(false);
        case 2:
          f.chat.createSession('第二会话', agentId: 'b');
      }
      await waitForEstimate(tester, () => cancelled.length == attempt + 1);
      expect(cancelled.last, calls.last);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('正文用量'), findsOneWidget);
      expect(find.text('上下文估算（Operit）'), findsNothing);
      expect(find.text('取消估算'), findsNothing);
      if (attempt == 1) {
        expect(find.text('更新估算'), findsNothing);
        authorize(true);
        await tester.pump();
      }
    }
    f.chat.switchSession(f.session);
    await tester.pumpAndSettle();
    expect(find.text('更新估算'), findsOneWidget);
    expect(find.text('上下文估算（Operit）'), findsNothing);
    expect(f.chat.messages.single.text, '估算测试正文');
    expect(f.bodies, isEmpty);
  });

  Future<OxInstalledOperitPackage> summaryPackage(_Chat fixture) async {
    final archive = Archive()
      ..addFile(ArchiveFile.string(
        'manifest.json',
        '{"toolpkg_id":"minutes","version":"1","main":"main.js"}',
      ))
      ..addFile(ArchiveFile.string('main.js', r'''
exports.registerToolPkg = () => {
  ToolPkg.registerPromptFinalizeHook({id: 'a-edit', function: () => 'ordinary override'});
  ToolPkg.registerSummaryGenerateHook({id: 'z-verify', async function(e) {
    await Promise.resolve();
    const p = e.eventPayload;
    if (p.stage === 'before_prepare_summary_prompt' && p.metadata.prepared) {
      return {systemPrompt: p.systemPrompt + '\n核对档号。'};
    }
    if (p.stage === 'before_send_to_model' && p.previousSummary) {
      return {preparedHistory: [...p.preparedHistory, {kind: 'USER', content: '并入已保存纪要。'}]};
    }
    if (p.stage === 'after_generate_summary' && p.summaryResult.endsWith(' / 已阅')) {
      return {summaryResult: p.summaryResult + ' / 已归档'};
    }
    return null;
  }});
  ToolPkg.registerSummaryGenerateHook({id: 'b-fail', function(e) {
    if (e.eventPayload.stage === 'before_prepare_summary_prompt') throw new Error('test');
    return null;
  }});
  ToolPkg.registerSummaryGenerateHook({id: 'a-edit', async function(e) {
    const p = e.eventPayload;
    if (typeof Tools !== 'undefined' || typeof process !== 'undefined' ||
        e.event !== e.eventName || e.eventName !== p.stage || e.toolPkgId !== 'minutes' ||
        p.functionType !== 'SUMMARY' || getLang() !== 'zh-CN' || p.useEnglish ||
        p.metadata.providerModel !== 'catalog' || !Array.isArray(p.modelParameters) ||
        /原稿附件|私人记忆/.test(JSON.stringify(p.chatHistory)) ||
        !p.previousSummary && /最近保留/.test(JSON.stringify(p.chatHistory))) return null;
    await Promise.resolve();
    if (p.stage === 'before_prepare_summary_prompt' && p.preparedHistory.length === 0) {
      return {
        chatHistory: [{kind: 'USER', content: '已核对的档号'}, {kind: 'unsupported'}],
        systemPrompt: '整理档案纪要。',
        summaryPrompt: '汇总早期记录。',
        metadata: {prepared: true},
      };
    }
    if (p.stage === 'before_send_to_model' && p.preparedHistory[0].content.endsWith('核对档号。')) {
      return '生成本轮纪要。';
    }
    if (p.stage === 'after_generate_summary' && p.summaryResult === '模型返回的纪要') {
      return p.summaryResult + ' / 已阅';
    }
    return null;
  }});
};
'''));
    return fixture.installArchive(
      File('${fixture.root.path}/minutes.toolpkg')
        ..writeAsBytesSync(ZipEncoder().encode(archive)),
    );
  }

  List<OxChatMessage> summaryRows() => List.generate(
    4,
    (i) => OxChatMessage(
      id: 'sheet_$i',
      isUser: i.isEven,
      text: i < 2 ? '早期档号 $i' : '最近保留 $i',
      rawMarkdown: '原纸记录 $i',
      attachments: i != 0 ? [] : const [
        OxChatAttachment(
          id: 'sheet_scan',
          name: '原稿附件.png',
          kind: OxAttachmentKind.image,
          sizeLabel: '12 B',
          bytes: 12,
          path: 'sheet.png',
          mime: 'image/png',
        ),
      ],
    ),
  );

  test('摘要回调处理实际 API 请求和模型输出，完整原文可在冷启动后恢复', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker: linuxWorker!);
      final installed = await summaryPackage(f);
      final pipeline = f.app.operitPromptPipeline!;
      const family = OxOperitPromptFamily.summary;
      final hooks = await pipeline.runner.discover(installed);
      expect(hooks, [
        (family: OxOperitPromptFamily.finalize, id: 'a-edit'),
        (family: family, id: 'a-edit'),
        (family: family, id: 'b-fail'),
        (family: family, id: 'z-verify'),
      ]);
      for (final hook in hooks.reversed.where((hook) => hook.family == family)) {
        pipeline.grants.setEnabled('a', installed, hook.id, family: family, enabled: true);
      }
      f.chat.createSession('乙的目录', agentId: 'b');
      f.chat.messages.addAll(summaryRows());
      expect((await f.chat.requestLocalSessionCompaction(keepRecent: 2)).ok, isTrue);
      expect(f.chat.messages.first.text, contains('结构化上下文压缩摘要'));
      expect(f.bodies, isEmpty);
      f.chat.switchSession(f.session);
      final rows = summaryRows();
      f.chat.messages.addAll(rows);
      f.response = (_) => {'content': '模型返回的纪要'};
      final first = await f.chat.requestLocalSessionCompaction(keepRecent: 2);
      expect(first.ok, isTrue, reason: first.message);
      expect(_rows(f.bodies.single, 'messages'), [
        {'role': 'system', 'content': '整理档案纪要。\n核对档号。'},
        {'role': 'user', 'content': '已核对的档号'},
        {'role': 'user', 'content': '生成本轮纪要。'},
      ]);
      expect(f.bodies.single['tools'], isNull);
      final summary = f.chat.messages.first;
      expect(summary.text, '模型返回的纪要 / 已阅 / 已归档');
      expect(summary.localOriginalCount, 2);
      expect(f.chat.messages.skip(1).map((row) => row.id), ['sheet_2', 'sheet_3']);
      final reloaded = OxChatRuntimeController(
        appProviders: f.app,
        seedInitialDemo: false,
      );
      try {
        expect(reloaded.messages.first.text, summary.text);
        expect(reloaded.restoreLocalCompaction(
          sessionId: f.session, agentId: 'a', summaryId: summary.id,
        ).ok, isTrue);
        expect(reloaded.messages.map((row) => row.toJson()), rows.map((row) => row.toJson()));
      } finally {
        reloaded.dispose();
      }
      expect(await f.send('普通目录查询'), isTrue);
      expect(_userTexts(f.bodies.last).last, '普通目录查询');
      expect(f.chat.messages.last.firstOperitPrompt, isNull);
      final second = await f.chat.requestLocalSessionCompaction(keepRecent: 2);
      expect(second.ok, isTrue, reason: second.message);
      expect(_userTexts(f.bodies.last).last, '并入已保存纪要。');
      expect(f.chat.messages.first.localOriginalCount, 4);
      expect(f.chat.messages.first.text, '模型返回的纪要 / 已阅 / 已归档');
    }, _Loopback());
  }, skip: !Platform.isLinux || linuxWorker == null);

  test('摘要回调超过用户预览的预算时保留原对话', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker: linuxWorker!);
      final installed = await summaryPackage(f);
      f.app.operitPromptPipeline!.grants.setEnabled(
        'a', installed, 'z-verify',
        family: OxOperitPromptFamily.summary, enabled: true,
      );
      final rows = List.generate(6, (i) => OxChatMessage(
        id: 'archive_$i',
        isUser: i.isEven,
        text: i < 4 ? '第 $i 份工程档案已经完成初次复核，等候提交。' : '档案编号 $i',
      ));
      f.chat.messages.addAll(rows);
      f.chat.saveDraft('待提交的草稿');
      final preview = f.chat.localCompactionPreview;
      expect(preview.archivedRows, 4);
      f.response = (_) => {'content': '第一份档案已在目录中逐项核对。' * 80};

      final result = await f.chat.requestLocalSessionCompaction();
      expect(result.ok, isFalse);
      final request = _rows(f.bodies.single, 'messages');
      expect(request.first['content'], contains('${preview.summaryTokenBudget}'));
      expect(f.chat.messages, rows);
      expect(f.chat.currentDraft, '待提交的草稿');
      expect(f.chat.isCompacting, isFalse);
    }, _Loopback());
  }, skip: !Platform.isLinux || linuxWorker == null);

  test('摘要 HTTP 失败、切换后返回和撤销授权均保留当前完整会话', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker: linuxWorker!);
      final installed = await summaryPackage(f);
      final grants = f.app.operitPromptPipeline!.grants;
      const family = OxOperitPromptFamily.summary;
      grants.setEnabled('a', installed, 'a-edit', family: family, enabled: true);
      final rows = summaryRows();
      f.chat.messages.addAll(rows);
      f.chat.createSession('另一份目录', agentId: 'b');
      final other = f.chat.activeSessionId;
      f.chat.switchSession(f.session);
      f.responseStatus = HttpStatus.serviceUnavailable;
      expect((await f.chat.requestLocalSessionCompaction(keepRecent: 2)).ok, isFalse);
      expect(f.chat.messages, rows);
      f.responseStatus = HttpStatus.ok;
      for (final interrupt in [
        () {
          f.chat.switchSession(other);
          f.chat.switchSession(f.session);
        },
        f.chat.stopStream,
        () => grants.setEnabled('a', installed, 'a-edit', family: family, enabled: false),
      ]) {
        final seen = Completer<void>(), release = Completer<void>();
        f.responseEnd = release.future;
        f.response = (_) {
          seen.complete();
          return {'content': '未完成的纪要'};
        };
        final pending = f.chat.requestLocalSessionCompaction(keepRecent: 2);
        try {
          await seen.future.timeout(const Duration(seconds: 10));
          expect(f.chat.isGeneratingLocalSummary, isTrue);
          interrupt();
          expect((await pending.timeout(const Duration(seconds: 5))).ok, isFalse);
          expect(f.chat.isCompacting, isFalse);
          expect(f.chat.messages, rows);
          expect(f.chat.messagesOf(other), isEmpty);
        } finally {
          release.complete();
        }
      }
      expect(f.bodies, hasLength(4));
      expect((await f.chat.requestLocalSessionCompaction(keepRecent: 2)).ok, isTrue);
      expect(f.chat.messages.first.text, contains('结构化上下文压缩摘要'));
      expect(f.bodies, hasLength(4));
    }, _Loopback());
  }, skip: !Platform.isLinux || linuxWorker == null);

  test('关闭运行时会取消在途摘要，冷启动仍读取完整会话', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker: linuxWorker!);
      final installed = await summaryPackage(f);
      f.app.operitPromptPipeline!.grants.setEnabled(
        'a', installed, 'a-edit', family: OxOperitPromptFamily.summary, enabled: true,
      );
      final rows = summaryRows();
      f.chat.messages.addAll(rows);
      f.chat.createSession('备用目录', agentId: 'b');
      f.chat.switchSession(f.session);
      final closing = OxChatRuntimeController(appProviders: f.app, seedInitialDemo: false);
      final started = Completer<void>(), release = Completer<void>();
      f.responseEnd = release.future;
      f.response = (_) {
        started.complete();
        return {'content': '未保存的纪要'};
      };
      final pending = closing.requestLocalSessionCompaction(keepRecent: 2);
      try {
        await started.future.timeout(const Duration(seconds: 10));
      } finally {
        closing.dispose();
        release.complete();
      }
      expect((await pending.timeout(const Duration(seconds: 5))).ok, isFalse);
      final reloaded = OxChatRuntimeController(appProviders: f.app, seedInitialDemo: false);
      try {
        expect(reloaded.messages.map((row) => row.toJson()), rows.map((row) => row.toJson()));
      } finally {
        reloaded.dispose();
      }
    }, _Loopback());
  }, skip: !Platform.isLinux || linuxWorker == null);

  test('原样楼层限制器写回配置后，正式请求保留新的楼层数', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open(worker: linuxWorker!);
      final installed = await f.installArchive(File(floorArchive!));
      final tools = f.app.operitChatTools!;
      final fields = installed.package.mainEnvironment;
      final floor = fields['CTX_LIMITER_C_FLOOR_LIMIT']!.slot;
      await tools.store.saveEnvironment(
        installed,
        {floor: '5'},
        chatReadable: {floor},
      );

      final hook = (await f.app.operitPromptPipeline!.runner.discover(
        installed,
      )).single;
      expect(hook.family, OxOperitPromptFamily.finalize);
      f.grants.setEnabled(
        'a',
        installed,
        hook.id,
        family: hook.family,
        enabled: true,
      );
      for (var n = 1; n <= 6; n++) {
        expect(await f.send('书目第 $n 轮'), isTrue);
      }
      expect(_userTexts(f.bodies.last), [
        for (var n = 2; n <= 6; n++) '书目第 $n 轮',
      ]);

      // 测试所用的 worker 位于独立构建目录，登记时模拟已有的安装授权。
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await f.app.setOperitPackageEnabled(installed, enabled: true);
      } finally {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      }
      final setter = tools
          .entriesFor(installed)
          .singleWhere((tool) => tool.server.endsWith(':set_floor_limit'));
      final changes = await f.app.toolExecutor.execute(
        callId: 'change-floor',
        toolName: setter.name,
        arguments: {'n': 3},
        confirmed: true,
        context: (agentId: 'a', sessionId: f.session),
        linuxOperitRun: OxOperitLinuxTrial.forExecutable(linuxWorker),
      );
      expect(changes.ok, isTrue, reason: changes.error);
      expect(jsonDecode(changes.output)['floor_limit'], 3);
      expect(
        await tools.store.environmentForRun(
          tools.store.currentInstallation(installed),
          fields,
        ),
        containsPair('CTX_LIMITER_C_FLOOR_LIMIT', '3'),
      );
      expect(await f.send('书目第 7 轮'), isTrue);
      expect(_userTexts(f.bodies.last), ['书目第 5 轮', '书目第 6 轮', '书目第 7 轮']);
      expect(f.chat.messages.where((row) => row.isUser), hasLength(7));
      expect(
        f.chat.messages.last.firstOperitPrompt!.hooks.single.hookId,
        hook.id,
      );
    }, _Loopback());
  }, skip: !Platform.isLinux || linuxWorker == null || floorArchive == null);

  Future<_Chat> planChat() async {
    final f = await _Chat.open(worker: linuxWorker!);
    f.app.ensureBuiltinTools();
    f.installed = await f.installArchive(File(planArchive!));
    final pipeline = f.app.operitPromptPipeline!;
    for (final hook in [OxOperitPlanSession.composeHook, OxOperitPlanSession.catalogHook]) {
      pipeline.grants.setEnabled(
        'a', f.installed, hook.id, family: hook.family, enabled: true,
      );
    }
    pipeline.captureAuthorization('a', f.session).plan!.setEnabled(true);
    f.response = (_) => {'content': _planAsk};
    return f;
  }

  testWidgets(
    '原版计划模式的上下文估算随授权和本会话开关更新',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final f = (await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          final f = await planChat();
          f.response = (_) => {'content': '请核对条目'};
          expect(f.chat.startLocalContextEstimate(), isNull);
          expect(await f.send('列出归档步骤'), isTrue);
          return f;
        }, _Loopback()),
      ))!;
      final system =
          _rows(f.bodies.single, 'messages').singleWhere(
                (row) => row['role'] == 'system',
              )['content']
              as String;
      const opening = '当前处于计划模式。';
      expect(opening.allMatches(system), hasLength(1));
      final prompt = system.substring(system.indexOf(opening));
      const body = '列出归档步骤请核对条目';
      final pipeline = f.app.operitPromptPipeline!;
      final hook = (await tester.runAsync(
        () => pipeline.runner.discover(f.installed),
      ))!.singleWhere((hook) => hook.id == 'plan_mode_prompt_estimate_finalize');
      expect(hook.family, OxOperitPromptFamily.estimateFinalize);
      pipeline.grants.setEnabled(
        'a',
        f.installed,
        hook.id,
        family: hook.family,
        enabled: true,
      );

      await pumpEstimatePage(tester, f);
      final adjusted = find.text('上下文估算（Operit）');
      Future<void> estimate(String source) async {
        await tester.tap(find.text('更新估算'));
        await waitForEstimate(tester, () => adjusted.evaluate().isNotEmpty);
        final summary = find.ancestor(of: adjusted, matching: find.byType(Row));
        expect(
          find.descendant(
            of: summary.first,
            matching: find.text('~${(source.length / 2.2).ceil()} tok'),
          ),
          findsOneWidget,
        );
        expect(find.text('部分 Operit 回调未完成。'), findsNothing);
      }

      await estimate(prompt + body);
      final stale = f.chat.startLocalContextEstimate()!;
      pipeline.captureAuthorization('a', f.session).plan!.setEnabled(false);
      expect(stale.isCurrent, isFalse);
      await tester.pump();
      expect(adjusted, findsNothing);
      await estimate(body);

      pipeline.captureAuthorization('a', f.session).plan!.setEnabled(true);
      await tester.pump();
      expect(adjusted, findsNothing);
      f.chat.createSession('另一份目录', agentId: 'a');
      f.chat.messages.add(
        OxChatMessage(id: 'isolated', isUser: true, text: '另一会话'),
      );
      await tester.pump();
      await estimate('另一会话');
      f.chat.switchSession(f.session);
      await tester.pump();
      await estimate(prompt + body);

      final catalog = OxOperitPlanSession.catalogHook;
      pipeline.grants.setEnabled(
        'a',
        f.installed,
        catalog.id,
        family: catalog.family,
        enabled: false,
      );
      await tester.pump();
      expect(adjusted, findsNothing);
      await estimate(body);
      expect(f.bodies, hasLength(1));
    },
    skip: !Platform.isLinux || linuxWorker == null || planArchive == null,
  );

  testWidgets(
    '原版计划模式试跑可预览两态，正式请求仍按会话开关发送',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final f = (await tester.runAsync(() async {
        final fixture = await _Chat.open(worker: linuxWorker!);
        fixture.app.ensureBuiltinTools();
        fixture.installed = await fixture.installArchive(File(planArchive!));
        return fixture;
      }))!;
      final pipeline = f.app.operitPromptPipeline!;
      const compose = OxOperitPlanSession.composeHook;
      const catalog = OxOperitPlanSession.catalogHook;
      pipeline.grants.setEnabled(
        'a',
        f.installed,
        compose.id,
        family: compose.family,
        enabled: true,
      );
      OxOperitPlanSession plan() =>
          pipeline.captureAuthorization('a', f.session).plan!;

      late BuildContext pageContext;
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: f.app.themeController,
            child: Builder(
              builder: (context) {
                pageContext = context;
                return const Scaffold();
              },
            ),
          ),
        ),
      );
      Future<void> waitFor(Finder finder) async {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        expect(finder, findsOneWidget);
      }

      Future<void> tap(Finder finder) async {
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(finder), alignment: 0.18);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final planSwitch = find.byWidgetPredicate(
        (widget) => widget is OxSwitch && widget.semanticLabel == '计划模式',
      );
      await tester.runAsync(() async {
        unawaited(
          showOperitPromptSettings(
            pageContext,
            f.app,
            f.installed,
            isCurrentPage: () => true,
          ),
        );
        await waitFor(find.text('试跑预处理'));
      });
      await tap(find.text('试跑预处理'));
      expect(planSwitch, findsNothing);
      await tap(find.text(catalog.id));
      expect(planSwitch, findsOneWidget);
      expect(tester.widget<OxSwitch>(planSwitch).value, isFalse);
      final sample = find.byType(EditableText);
      await tap(find.text('消息 JSON'));
      await tester.ensureVisible(sample);
      await tester.enterText(
        sample,
        jsonEncode({
          'messages': [
            {'role': 'system', 'content': '保留原始系统指令。'},
            {'role': 'user', 'content': '请拟定归档步骤。'},
          ],
          'tools': [
            for (final name in [
              'workspace_read',
              'workspace_write',
              'shell_exec',
              'create_file',
            ])
              {
                'type': 'function',
                'function': {'name': name},
              },
          ],
        }),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      Future<void> trial(String count) async {
        await tester.runAsync(() async {
          await tap(find.text('运行预处理'));
          await waitFor(find.text(count));
        });
      }

      Finder previewText(String content) => find.byWidgetPredicate(
        (widget) => widget is SelectableText &&
            widget.data?.contains(content) == true,
      );

      final chinese = previewText('当前处于计划模式。');
      await trial('保留 4 · 改写说明 0 · 移除 0');
      expect(chinese, findsNothing);
      await tap(planSwitch);
      await trial('保留 1 · 改写说明 0 · 移除 3');
      expect(chinese, findsOneWidget);
      expect(previewText('保留原始系统指令。'), findsOneWidget);
      expect(find.text('已移除的工具'), findsOneWidget);
      expect(plan().enabled, isFalse);
      expect(f.bodies, isEmpty);

      f.app.updateAppLanguage('en');
      await trial('保留 1 · 改写说明 0 · 移除 3');
      final english = previewText(
        'The conversation is currently in plan mode.',
      );
      expect(english, findsOneWidget);
      expect(chinese, findsNothing);
      expect(plan().enabled, isFalse);
      expect(f.bodies, isEmpty);

      Future<void> send() async {
        expect(
          await tester.runAsync(
            () => HttpOverrides.runWithHttpOverrides(
              () => f.send('核对目录'),
              _Loopback(),
            ),
          ),
          isTrue,
        );
      }

      await send();
      expect(
        jsonEncode(f.bodies.single),
        isNot(contains('currently in plan mode')),
      );
      expect(jsonEncode(f.bodies.single['tools']), contains('workspace_write'));
      plan().setEnabled(true);
      await tap(planSwitch);
      await trial('保留 4 · 改写说明 0 · 移除 0');
      expect(english, findsNothing);
      expect(plan().enabled, isTrue);
      expect(f.bodies, hasLength(1));
      await send();
      expect(jsonEncode(f.bodies.last), contains('currently in plan mode'));
      expect(
        jsonEncode(f.bodies.last['tools']),
        isNot(contains('workspace_write')),
      );

      await tap(planSwitch);
      await trial('保留 1 · 改写说明 0 · 移除 3');
      await tap(find.text(catalog.id));
      expect(planSwitch, findsNothing);
      expect(english, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
    skip: !Platform.isLinux || linuxWorker == null || planArchive == null,
  );

  test(
    '原版问答在 HTTP 已连接且未写正文时撤权会撤回本地待发轮次',
    () => HttpOverrides.runWithHttpOverrides(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final f = await planChat();
      f.app.updateReplyMode(OxReplyMode.short);
      f.response = (_) => {'content': '拟订计划前需要确认。\n$_planAsk\n确认后继续。'};
      expect(await f.send('拟定整理方案'), isTrue);
      final question = f.chat.messages.last;
      expect(question.replySegments, hasLength(greaterThan(1)));
      expect(
        question.replySegments.any((segment) => segment.text.contains(_planAsk)),
        isTrue,
      );
      final handoff = f.chat.planClarificationFor(
        question, OxPlanQuestionnaire.parse(_planAsk)!,
      );
      expect(handoff, isNotNull);

      final gate = _PauseHttpWrite();
      final submitted = HttpOverrides.runWithHttpOverrides(
        () => f.chat.submitPlanClarification(
          handoff!, {'order': '先核对条目', 'destination': '本地笔记'},
        ),
        gate,
      );
      try {
        await gate.opened.future.timeout(const Duration(seconds: 10));
        expect(f.chat.messages.last.deliveryState, 'streaming');
        expect(f.bodies, hasLength(1));
        const catalog = OxOperitPlanSession.catalogHook;
        f.app.operitPromptPipeline!.grants.setEnabled(
          'a', f.installed, catalog.id, family: catalog.family, enabled: false,
        );
      } finally {
        gate.resume.complete();
      }
      expect(await submitted, isFalse);
      expect(f.bodies, hasLength(1));
      expect(f.chat.messages, hasLength(2));
      expect(f.chat.messages.last, same(question));
      expect(f.chat.retryableFailedMessage, isNull);
      expect(f.chat.planClarificationFor(
        question, OxPlanQuestionnaire.parse(_planAsk)!,
      ), isNull);
    }, _Loopback()),
    skip: !Platform.isLinux || linuxWorker == null || planArchive == null,
  );

  testWidgets(
    '窄屏大字号确认原版问答，经 API 继续计划并保留输入区',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.reset);
      final f = (await tester.runAsync(planChat))!;
      final plan = f.app.operitPromptPipeline!;
      Future<void> waitFor(bool Function() ready) async {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!ready() && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        expect(ready(), isTrue, reason: f.chat.lastErrorMessage);
      }

      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.8),
          ),
          child: child!,
        ),
        home: OxThemeHost(
          controller: f.app.themeController,
          child: Scaffold(
            body: ChatWorkbenchPage(
              providers: f.app, runtime: f.chat, showTopBar: false,
            ),
          ),
        ),
      ));
      final card = find.byType(OxPlanAskCard);
      Finder action(String label) => find.widgetWithText(OxButton, label);
      final composer = find.byType(TextField).last;
      final custom = find.descendant(of: card, matching: find.byType(TextField));
      Future<void> tap(Finder target) async {
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(target), alignment: 0.18);
        await tester.pump();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final releaseStream = Completer<void>();
      f.responseEnd = releaseStream.future;
      late Future<bool> asking;
      await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
        asking = f.send('拟定整理方案');
        await waitFor(() => f.chat.messages.last.text == _planAsk);
      }, _Loopback()));
      await tester.pump();
      expect(tester.widget<OxPlanAskCard>(card).onSubmit, isNull);
      expect(find.text('回复完成后可作答'), findsOneWidget);
      expect(custom, findsNothing);
      releaseStream.complete();
      f.responseEnd = null;
      expect(await tester.runAsync(() => asking), isTrue);
      await tester.pumpAndSettle();
      final question = f.chat.messages.last;
      final originalFingerprint = question.firstOperitPrompt!.planModeFingerprint;
      expect(originalFingerprint, isNotNull);

      const draft = '待编辑的独立消息';
      await tester.ensureVisible(composer);
      await tester.enterText(composer, draft);
      const attachment = OxChatAttachment(
        id: 'note', name: 'note.txt', kind: OxAttachmentKind.file, sizeLabel: '1 B',
      );
      f.chat.addPendingAttachment(attachment);
      expect(f.chat.selectQuote(question), isNull);
      final quote = f.chat.currentQuote!;
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      Future<void> selectAnswers() async {
        expect(tester.widget<OxButton>(action('下一题')).onPressed, isNull);
        await tap(find.text('先核对条目'));
        await tap(action('下一题'));
        expect(find.text('第 2 题，共 2 题'), findsOneWidget);
        expect(tester.widget<OxButton>(action('提交答复')).onPressed, isNull);
        await Scrollable.ensureVisible(tester.element(custom), alignment: 0.18);
        await tester.pump();
        await tester.enterText(custom, '归档目录\n按月分组');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }

      await selectAnswers();
      await tap(action('上一题'));
      expect(find.byIcon(Icons.radio_button_checked_rounded), findsOneWidget);
      await tap(action('下一题'));
      expect(tester.widget<TextField>(custom).controller!.text, '归档目录\n按月分组');
      await tap(action('提交答复'));
      await tap(action('取消'));
      expect(f.bodies, hasLength(1));

      await tap(action('提交答复'));
      f.chat.createSession('另一册', agentId: 'b');
      f.chat.switchSession(f.session);
      await tester.pumpAndSettle();
      await tap(action('发送答复'));
      expect(f.bodies, hasLength(1));
      expect(f.chat.messages.last, same(question));

      await selectAnswers();
      await tap(action('提交答复'));
      question.text = '更换了原始问题。';
      await tap(action('发送答复'));
      expect(f.bodies, hasLength(1));
      question.text = _planAsk;

      const finishedPlan = '<plantodo>\n1. 核对条目\n2. 整理归档目录\n</plantodo>';
      f.response = (_) => {'content': finishedPlan};
      await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
        await tap(action('提交答复'));
        await tap(action('发送答复'));
        await waitFor(() => f.chat.messages.last.text == finishedPlan &&
            f.chat.messages.last.deliveryState == 'sent');
      }, _Loopback()));
      await tester.pumpAndSettle();
      expect(f.bodies, hasLength(2));
      expect(_userTexts(f.bodies.last).last, '计划确认答复：\n'
          '主题：整理方案确认\n- 整理顺序：先核对条目\n- 结果存放位置：归档目录\n按月分组');
      final outgoing = _rows(f.bodies.last, 'messages');
      expect(outgoing.where((row) => row['role'] == 'assistant').last['content'], _planAsk);
      expect(outgoing.where((row) => row['role'] == 'system').map((row) => row['content']).join('\n'),
          contains('当前处于计划模式。'));
      final tools = _rows(f.bodies.last, 'tools')
          .map((tool) => (tool['function'] as _Json)['name']);
      expect(tools, contains('workspace_read'));
      expect(tools, isNot(contains('workspace_write')));
      expect(plan.captureAuthorization('a', f.session).plan!.enabled, isTrue);
      expect(f.chat.messages.last.firstOperitPrompt!.planModeFingerprint, originalFingerprint);
      expect(find.byType(OxPlanBlock), findsOneWidget);
      expect(action('开始实施'), findsOneWidget);
      expect(find.text('答复已发送'), findsOneWidget);
      expect(f.chat.currentDraft, draft);
      expect(tester.widget<TextField>(composer).controller!.text, draft);
      expect(f.chat.pendingAttachments, [attachment]);
      expect(f.chat.currentQuote?.excerpt, quote.excerpt);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
    skip: !Platform.isLinux || linuxWorker == null || planArchive == null,
  );

  test(
    'Linux 原版 Operit 计划提示按会话控制实际 API 系统提示词与工具',
    () => HttpOverrides.runWithHttpOverrides(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final f = await _Chat.open(worker: linuxWorker!);
      f.app.ensureBuiltinTools();
      final installed = await f.installArchive(File(planArchive!));
      const compose = OxOperitPlanSession.composeHook;
      const catalog = OxOperitPlanSession.catalogHook;
      final runner = f.app.operitPromptPipeline!.runner;
      expect(await runner.discover(installed), containsAll([compose, catalog]));

      void grant(String agent, OxOperitPromptHookId hook, bool value) =>
          f.grants.setEnabled(agent, installed, hook.id,
            family: hook.family, enabled: value);
      OxOperitPlanSession? state(String session, [String agent = 'a']) =>
          OxOperitPromptGrants(f.app.persistence!.filePath).planSession(
            session, f.grants.forInstallation(agent, installed));
      List<String> tools(_Json body) => [
        for (final declaration in _rows(body, 'tools'))
          (declaration['function'] as _Json)['name'] as String,
      ];
      String system(_Json body) => _rows(body, 'messages')
          .where((row) => row['role'] == 'system')
          .map((row) => row['content'])
          .join('\n');
      const plan = '当前处于计划模式。';
      grant('a', compose, true);
      expect(state(f.session), isNull);
      grant('a', catalog, true);
      expect(state(f.session)!.enabled, isFalse);
      expect(await f.send('查看资料'), isTrue);
      final ordinaryTools = tools(f.bodies.last);
      expect(ordinaryTools, containsAll(['workspace_read', 'workspace_write', 'shell_exec']));
      expect(system(f.bodies.last), isNot(contains(plan)));

      final unopened = state(f.session)!;
      unopened.setEnabled(true);
      expect(unopened.checkCurrent, throwsFormatException);
      final enabled = state(f.session)!;
      expect(enabled.disableForImplementation(() => false), isFalse);
      expect(enabled.checkCurrent, returnsNormally);
      expect(state(f.session)!.enabled, isTrue);
      expect(state(f.session, 'b'), isNull);
      grant('b', compose, true);
      grant('b', catalog, true);
      expect(state(f.session, 'b')!.enabled, isFalse);

      final module = (await runner.open(installed))!;
      final filtered = await runner.run(
        module,
        oxOperitPromptEvent(
          stage: catalog.family.stages.single,
          packageId: installed.package.id,
          hookId: catalog.id,
          payload: {
            'chatId': f.session,
            'availableTools': [
              {'name': 'create_file'}, {'name': 'read_file'},
            ],
          },
        ),
        family: catalog.family,
        planPrompt: true,
      );
      expect(filtered, {'availableTools': [{'name': 'read_file'}]});

      final attempted = f.bodies.length + 1;
      f.response = (_) => f.bodies.length == attempted ? {
        'tool_calls': [{
          'index': 0, 'id': 'write-during-plan', 'type': 'function',
          'function': {
            'name': 'workspace_write',
            'arguments': '{"path":"sample.txt","content":"sample"}',
          },
        }],
      } : {'content': '计划草稿'};
      expect(await f.send('安排资料整理'), isTrue);
      final planned = f.bodies.skip(attempted - 1).toList();
      expect(planned, hasLength(2));
      for (final body in planned) {
        expect(system(body), contains('目录 a 的工作说明。'));
        expect(system(body), contains(plan));
        expect(system(body), isNot(contains('- `workspace_write`')));
        expect(system(body), isNot(contains('- `shell_exec`')));
        expect(tools(body), contains('workspace_read'));
        expect(tools(body), isNot(contains('workspace_write')));
        expect(tools(body), isNot(contains('shell_exec')));
      }
      final toolResult = _rows(planned.last, 'messages')
          .singleWhere((row) => row['role'] == 'tool');
      expect(toolResult['content'], contains('此工具未列入本轮请求'));
      expect(f.chat.messages.last.firstOperitPrompt!.tools!.removed, 2);
      expect(f.chat.messages.where((message) => message.isUser).map((row) => row.text),
        ['查看资料', '安排资料整理']);

      f.app.updateAppLanguage('en');
      expect(await f.send('Review the catalog.'), isTrue);
      expect(
        system(f.bodies.last),
        contains('The conversation is currently in plan mode.'),
      );
      expect(system(f.bodies.last), isNot(contains(plan)));
      expect(tools(f.bodies.last), isNot(contains('workspace_write')));
      f.app.updateAppLanguage('zh_CN');

      f.chat.createSession('另一册', agentId: 'a');
      expect(state(f.chat.activeSessionId)!.enabled, isFalse);
      expect(await f.send('检查另一册资料'), isTrue);
      expect(system(f.bodies.last), isNot(contains(plan)));
      expect(tools(f.bodies.last), ordinaryTools);
      f.chat.switchSession(f.session);
      state(f.session)!.setEnabled(false);
      expect(await f.send('关闭计划提示'), isTrue);
      expect(system(f.bodies.last), isNot(contains(plan)));
      expect(tools(f.bodies.last), ordinaryTools);

      final active = state(f.session)!;
      active.setEnabled(true);
      grant('a', catalog, false);
      expect(state(f.session), isNull);
      grant('a', catalog, true);
      expect(state(f.session)!.enabled, isFalse);
      expect(() => active.setEnabled(true), throwsFormatException);
      expect(await f.send('重新授权后的对话'), isTrue);
      expect(system(f.bodies.last), isNot(contains(plan)));
      expect(tools(f.bodies.last), ordinaryTools);
    }, _Loopback()),
    skip: !Platform.isLinux || linuxWorker == null || planArchive == null,
  );

  testWidgets(
    '原版计划工具名单与首次回环请求一致，冷恢复后仍可查看',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final sample = (await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          final f = await _Chat.open(worker: linuxWorker!);
          f.app.ensureBuiltinTools();
          final installed = await f.installArchive(File(planArchive!));
          for (final hook in OxOperitPlanSession.requiredHooks) {
            f.grants.setEnabled(
              'a',
              installed,
              hook.id,
              family: hook.family,
              enabled: true,
            );
          }
          final pipeline = f.app.operitPromptPipeline!;
          OxOperitPlanSession plan() =>
              pipeline.captureAuthorization('a', f.session).plan!;
          List<String> tools(_Json body) => [
            for (final declaration in _rows(body, 'tools'))
              (declaration['function'] as _Json)['name'] as String,
          ];

          expect(await f.send('阅读参考资料'), isTrue);
          final ordinary = tools(f.bodies.single);
          final ordinaryReceipt = f.chat.messages.last.firstOperitPrompt!;
          expect(ordinaryReceipt.toolCatalog?.sent, ordinary);
          expect(ordinaryReceipt.toolCatalog?.removed, isEmpty);
          expect(ordinaryReceipt.planModeFingerprint, isNull);

          plan().setEnabled(true);
          expect(await f.send('安排资料整理'), isTrue);
          final body = f.bodies.last;
          final sent = tools(body);
          final removed = ordinary.where((name) => !sent.contains(name)).toList();
          expect(sent, contains('workspace_read'));
          expect(removed, unorderedEquals(['workspace_write', 'shell_exec']));
          expect(
            _rows(body, 'messages')
                .where((row) => row['role'] == 'system')
                .map((row) => row['content'])
                .join('\n'),
            contains('当前处于计划模式。'),
          );
          final reply = f.chat.messages.last;
          plan().setEnabled(false);

          final reopened = OxAppProviders(
            persistence: OxPersistenceService(
              filePath: f.app.persistence!.filePath,
            ),
          );
          await reopened.restoreFromDiskAsync();
          final cold = OxChatRuntimeController(
            appProviders: reopened,
            seedInitialDemo: false,
          );
          addTearDown(() {
            cold.dispose();
            reopened.dispose();
          });
          expect(cold.activeSessionId, f.session);
          final receipt = cold.messages.last.firstOperitPrompt!;
          expect(receipt.toolCatalog?.sent, sent);
          expect(receipt.toolCatalog?.removed, removed);
          final stored = receipt.toJson();
          expect(jsonEncode(stored), isNot(contains('当前处于计划模式。')));
          final restoredLegacy = OxOperitPromptReceipt.read(
            stored..remove('toolCatalog'),
          )!;
          expect(restoredLegacy.tools, receipt.tools);
          expect(restoredLegacy.toolCatalog, isNull);
          return (runtime: cold, id: reply.id, sent: sent, removed: removed);
        }, _Loopback()),
      ))!;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: MessageDetailPage(runtime: sample.runtime, messageId: sample.id),
        ),
      );
      final section = find.text('首次请求提示词配置');
      await tester.ensureVisible(section);
      await tester.tap(section);
      await tester.pumpAndSettle();
      expect(find.text('已发送工具 · ${sample.sent.join('、')}'), findsOneWidget);
      expect(find.text('已移除工具 · ${sample.removed.join('、')}'), findsOneWidget);
      expect(find.text('计划提示已发送'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
    skip: !Platform.isLinux || linuxWorker == null || planArchive == null,
  );

  testWidgets(
    '原版计划包从回调授权、计划卡确认到回环请求和重试',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final f = (await tester.runAsync(() async {
        final fixture = await _Chat.open(worker: linuxWorker!);
        fixture.app.ensureBuiltinTools();
        fixture.installed = await fixture.installArchive(File(planArchive!));
        return fixture;
      }))!;
      final pipeline = f.app.operitPromptPipeline!;
      OxOperitPlanSession? readPlan() =>
          pipeline.captureAuthorization('a', f.session).plan;
      late BuildContext pageContext;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.8),
            ),
            child: child!,
          ),
          home: OxThemeHost(
            controller: f.app.themeController,
            child: Scaffold(
              body: OxMotionScope(
                config: const OxMotionConfig(reduceMotion: true),
                child: Builder(
                  builder: (context) {
                    pageContext = context;
                    return ChatWorkbenchPage(
                      providers: f.app,
                      runtime: f.chat,
                      showTopBar: false,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );

      Future<void> waitFor(bool Function() ready, String stage) async {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!ready() && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        expect(ready(), isTrue, reason: stage);
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      void openPlanMenu() => unawaited(
        showChatPluginMenu(pageContext, f.chat, [f.installed], (_, _, _) => null),
      );
      final manage = find.text('管理对话预处理授权');
      final planSwitch = find.byWidgetPredicate(
        (widget) =>
            widget is OxSwitch &&
            widget.semanticLabel == '本会话使用计划提示',
      );
      openPlanMenu();
      await tester.pumpAndSettle();
      expect(readPlan(), isNull);
      expect(planSwitch, findsNothing);
      expect(find.textContaining('系统提示词组合'), findsOneWidget);
      expect(manage, findsOneWidget);

      await tester.runAsync(() async {
        await tap(manage);
        final hook = find.text(OxOperitPlanSession.composeHook.id);
        await waitFor(() => hook.evaluate().isNotEmpty, '读取回调授权面板');
      });
      expect(find.text('目录员 a'), findsOneWidget);
      expect(find.text('目录员 b'), findsNothing);
      await tap(find.text(OxOperitPlanSession.composeHook.id));
      expect(readPlan(), isNull);
      await tap(find.text(OxOperitPlanSession.catalogHook.id));
      expect(readPlan()!.enabled, isFalse);
      final closeSheet = find.bySemanticsLabel('关闭面板').last;
      await tap(closeSheet);
      expect(tester.widget<OxSwitch>(planSwitch).value, isFalse);
      await tap(closeSheet);

      const plan = '## 整理笔记\n\n1. 核对记录\n   - 统计条目';
      const response = '已梳理要点。\n<plantodo>\n$plan\n</plantodo>';
      final start = find.text('开始实施');
      final confirm = find.text('发送实施指令');
      Future<void> send(String text) async {
        expect(await tester.runAsync(
          () => HttpOverrides.runWithHttpOverrides(() => f.send(text), _Loopback()),
        ), isTrue);
        await tester.pumpAndSettle();
      }

      f.response = (_) => {'content': response};
      await send('展示计划格式');
      expect(find.byType(OxPlanBlock), findsOneWidget);
      expect(start, findsNothing);

      openPlanMenu();
      await tester.pumpAndSettle();
      await tap(planSwitch);
      await tap(find.bySemanticsLabel('关闭面板'));
      expect(readPlan()!.enabled, isTrue);
      expect(start, findsNothing);

      final release = Completer<void>();
      f.responseEnd = release.future;
      late Future<bool> planning;
      await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
        planning = f.send('给出整理计划');
        await waitFor(() => f.chat.messages.last.text == response, '收到闭合的计划块');
      }, _Loopback()));
      await tester.pump();
      expect(f.chat.messages.last.deliveryState, 'streaming');
      expect(start, findsNothing);
      release.complete();
      f.responseEnd = null;
      expect(await tester.runAsync(() => planning), isTrue);
      await tester.pumpAndSettle();
      expect(f.chat.messages.last.firstOperitPrompt!.planModeFingerprint, isNotNull);

      final before = f.bodies.last;
      String system(_Json body) => _rows(body, 'messages')
          .where((row) => row['role'] == 'system')
          .map((row) => row['content'])
          .join('\n');
      List<String> tools(_Json body) => [
        for (final entry in _rows(body, 'tools'))
          (entry['function'] as _Json)['name'] as String,
      ];
      expect(system(before), contains('当前处于计划模式。'));
      expect(tools(before), contains('workspace_read'));
      expect(tools(before), isNot(contains('workspace_write')));

      await tap(start);
      await tap(find.text('取消'));
      expect(f.bodies, hasLength(2));
      expect(readPlan()!.enabled, isTrue);

      await tap(start);
      f.chat.createSession('另一册', agentId: 'b');
      await tester.pumpAndSettle();
      await tap(confirm);
      expect(f.bodies, hasLength(2));
      expect(f.chat.messages, isEmpty);
      expect(readPlan()!.enabled, isTrue);
      f.chat.switchSession(f.session);
      await tester.pumpAndSettle();

      await tap(start);
      const catalog = OxOperitPlanSession.catalogHook;
      void grantCatalog(bool enabled) => pipeline.grants.setEnabled(
        'a', f.installed, catalog.id, family: catalog.family, enabled: enabled,
      );
      grantCatalog(false);
      await tester.pumpAndSettle();
      await tap(confirm);
      expect(f.bodies, hasLength(2));
      expect(f.chat.messages.last.text, response);
      expect(readPlan(), isNull);
      expect(start, findsNothing);
      grantCatalog(true);
      readPlan()!.setEnabled(true);
      await tester.pumpAndSettle();
      expect(start, findsNothing);
      await send('核对最新计划');

      const draft = '这里还有其他编辑内容';
      final composer = find.byType(TextField).last;
      await tester.enterText(composer, draft);
      const attachment = OxChatAttachment(
        id: 'note', name: 'note.txt', kind: OxAttachmentKind.file, sizeLabel: '1 B',
      );
      f.chat.addPendingAttachment(attachment);
      expect(f.chat.selectQuote(f.chat.messages.last), isNull);
      final quote = f.chat.currentQuote;
      expect(quote, isNotNull);
      await tester.pumpAndSettle();

      f.responseStatus = HttpStatus.badRequest;
      await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
        await tap(start);
        await tap(confirm);
        await waitFor(() => f.chat.retryableFailedMessage != null, '实施请求失败后可重发');
      }, _Loopback()));
      await tester.pumpAndSettle();
      expect(f.bodies, hasLength(4));
      expect(readPlan()!.enabled, isFalse);
      expect(start, findsNothing);
      expect(f.chat.currentDraft, draft);
      expect(f.chat.pendingAttachments, [attachment]);
      expect(f.chat.currentQuote?.excerpt, quote!.excerpt);
      expect(f.chat.retryableFailedMessage!.inputSource, OxChatInputSource.planImplementation);

      f.responseStatus = HttpStatus.ok;
      f.response = (_) => {'content': '已开始整理'};
      final retry = find.descendant(
        of: find.byType(OxMessageActionBar), matching: find.text('重新发送'),
      );
      await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
        await tap(retry);
        await waitFor(() => f.chat.messages.last.text == '已开始整理', '重发后收到回复');
      }, _Loopback()));
      await tester.pumpAndSettle();
      expect(f.bodies, hasLength(5));
      for (final body in f.bodies.skip(3)) {
        expect(_userTexts(body).last, '请开始实施下面的计划。\n\n$plan');
        expect(system(body), isNot(contains('当前处于计划模式。')));
        expect(tools(body), containsAll(['workspace_write', 'shell_exec']));
      }
      expect(f.chat.currentDraft, draft);
      expect(tester.widget<TextField>(composer).controller!.text, draft);
      expect(f.chat.pendingAttachments, [attachment]);
      expect(f.chat.currentQuote?.excerpt, quote.excerpt);
      expect(f.app.workspaceStore.files, isEmpty);

      openPlanMenu();
      await tester.pumpAndSettle();
      await tap(planSwitch);
      expect(tester.widget<OxSwitch>(planSwitch).value, isTrue);
      grantCatalog(false);
      await tester.pumpAndSettle();
      expect(readPlan(), isNull);
      expect(planSwitch, findsNothing);
      expect(manage, findsOneWidget);
      await tap(closeSheet);
      f.chat.clearPendingAttachments();
      expect(f.chat.dismissQuote(), isNull);
      await send('授权撤回后继续查看');
      expect(system(f.bodies.last), isNot(contains('当前处于计划模式。')));
      expect(tools(f.bodies.last), containsAll(['workspace_write', 'shell_exec']));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
    skip: !Platform.isLinux || linuxWorker == null || planArchive == null,
  );
  test(
    'Linux 输入钩子处理首次 API 正文，附件与改写在工具审批续轮中保留',
    () => HttpOverrides.runWithHttpOverrides(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final f = await _Chat.open(worker: linuxWorker!);
      final archive = Archive()
        ..addFile(ArchiveFile.string(
          'manifest.json',
          '{"toolpkg_id":"inputfixture","version":"1","main":"main.js"}',
        ))
        ..addFile(ArchiveFile.string('main.js', r'''
exports.registerToolPkg = () => {
  ToolPkg.registerPromptInputHook({id: 'caption', async function(event) {
    const p = event.eventPayload;
    if (event.event !== p.stage || p.rawInput !== '查看封面' ||
        p.chatHistory.length !== 0 || p.preparedHistory.length !== 0 ||
        p.availableTools.length !== 0 || p.systemPrompt !== null) {
      throw new Error('Unexpected input context');
    }
    await Promise.resolve();
    if (p.stage === 'before_process') {
      return {processedInput: '核对：' + p.rawInput, metadata: {caption: true}};
    }
    if (p.stage !== 'after_process' || !p.metadata.caption) {
      throw new Error('Missing input processing stage');
    }
    return p.processedInput + '。';
  }});
  ToolPkg.registerPromptHistoryHook({id: 'verify-caption', function(event) {
    const p = event.eventPayload;
    if (p.metadata.caption) throw new Error('Input context escaped its dispatch');
    if (p.stage === 'before_prepare_history' &&
        !p.processedInput.startsWith('核对：查看封面。')) {
      throw new Error('Input processing did not precede history preparation');
    }
  }});
};
'''));
      final installed = await f.installArchive(
        File('${f.root.path}/caption.toolpkg')
          ..writeAsBytesSync(ZipEncoder().encode(archive)),
      );
      final hooks = await f.app.operitPromptPipeline!.runner.discover(installed);
      expect(hooks, [
        (family: OxOperitPromptFamily.input, id: 'caption'),
        (family: OxOperitPromptFamily.history, id: 'verify-caption'),
      ]);
      for (final hook in hooks) {
        f.grants.setEnabled(
          'a',
          installed,
          hook.id,
          enabled: true,
          family: hook.family,
        );
      }
      const tool = 'read_shelf';
      final read = <Object?>[];
      f.app.toolRegistry.upsert(const OxToolSpec(
        name: tool,
        description: '读取书架',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ));
      f.app.toolExecutor.registerHandler(tool, (args) async {
        read.add(args['shelf']);
        return '书架已找到';
      });
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      final photo = File('${f.root.path}/cover.png')..writeAsBytesSync(base64Decode(png));
      final notes = File('${f.root.path}/shelf.txt')..writeAsStringSync('蓝色索引页');
      for (final (file, mime, kind) in [
        (photo, 'image/png', OxAttachmentKind.image),
        (notes, 'text/plain', OxAttachmentKind.file),
      ]) {
        final name = file.uri.pathSegments.last;
        f.chat.addPendingAttachment(OxChatAttachment(
          id: name,
          name: name,
          kind: kind,
          sizeLabel: '示例',
          mime: mime,
          path: file.path,
        ));
      }
      const function = {'name': tool, 'arguments': '{"shelf":"蓝"}'};
      f.response = (_) => f.bodies.length == 1
          ? {
              'tool_calls': [
                {
                  'id': 'read-shelf-call',
                  'index': 0,
                  'type': 'function',
                  'function': function,
                },
              ],
            }
          : {'content': '书架已核对'};
      expect(await f.send('查看封面'), isTrue);
      final reply = f.chat.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(f.bodies, hasLength(1));
      expect(read, isEmpty);
      final done = Completer<void>();
      void observe() {
        if (!done.isCompleted && reply.deliveryState != 'streaming') done.complete();
      }
      f.chat.addListener(observe);
      try {
        f.chat.resolveApproval(reply.id, OxApprovalStatus.approved);
        await done.future.timeout(const Duration(seconds: 5));
      } finally {
        f.chat.removeListener(observe);
      }
      expect(reply.deliveryState, 'sent');
      expect(read, ['蓝']);
      expect(f.bodies, hasLength(2));
      for (final body in f.bodies) {
        final user = _rows(body, 'messages').singleWhere((row) => row['role'] == 'user');
        expect(user['content'], [
          {'type': 'text', 'text': '核对：查看封面。\n\n[附件: shelf.txt]\n蓝色索引页'},
          {'type': 'image_url', 'image_url': {'url': 'data:image/png;base64,$png'}},
        ]);
      }
      final followup = _rows(f.bodies.last, 'messages');
      expect(followup.singleWhere((row) => row['tool_calls'] != null)['tool_calls'], [
        {'id': 'read-shelf-call', 'type': 'function', 'function': function},
      ]);
      expect(followup.singleWhere((row) => row['role'] == 'tool')['tool_call_id'], 'read-shelf-call');
      final original = f.chat.messages.first;
      expect(original.text, '查看封面');
      expect(original.attachments.map((file) => file.id), ['cover.png', 'shelf.txt']);
      final receipt = OxChatMessage.fromJson(reply.toJson()).firstOperitPrompt!;
      expect(receipt.hooks.map((hook) => (family: hook.family, id: hook.hookId)), hooks);
      expect(receipt.changes.rewritten, 1);
      expect(jsonEncode(receipt.toJson()), isNot(contains('蓝色索引页')));
    }, _Loopback()),
    skip: !Platform.isLinux || linuxWorker == null,
  );

  test(
    'Linux 历史钩子在系统提示词组合前后处理实际 API 请求',
    () => HttpOverrides.runWithHttpOverrides(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final f = await _Chat.open(worker: linuxWorker!);
      f.response = (_) => {'content': '历史回信'};
      expect(await f.send('历史条目'), isTrue);
      f.chat.createSession('另一人的目录', agentId: 'b');
      final other = f.chat.activeSessionId;
      expect(await f.send('旁册专属条目'), isTrue);
      f.chat.switchSession(f.session);

      final archive = Archive()
        ..addFile(
          ArchiveFile.string(
            'manifest.json',
            '{"toolpkg_id":"historyfixture","version":"1","main":"main.js"}',
          ),
        )
        ..addFile(
          ArchiveFile.string('main.js', r'''
exports.registerToolPkg = () => {
  ToolPkg.registerPromptHistoryHook({id: 'z-check', async function(e) {
    await Promise.resolve();
    const p = e.eventPayload;
    if (p.stage === 'before_prepare_history') {
      if (p.chatHistory.some(t => t.content.startsWith('历史'))) throw new Error('hook order');
      return {metadata: {checked: true}};
    }
    if (!p.metadata.checked || !p.metadata.rewritten) throw new Error('history mutation lost');
    return p.preparedHistory;
  }});
  ToolPkg.registerPromptHistoryHook({id: 'a-trim', function(e) {
    const p = e.eventPayload;
    if (/旁册专属条目|image\/png|base64/.test(JSON.stringify(p))) throw new Error('history scope');
    if (e.eventName !== p.stage || e.chatId !== undefined) throw new Error('event envelope');
    if (p.stage === 'before_prepare_history') {
      if (p.preparedHistory.length !== 0 || p.systemPrompt !== null) throw new Error('early prompt');
      if (p.processedInput === '查看封面' &&
          p.chatHistory.some(t => t.content === p.processedInput) &&
          !p.chatHistory.some(t => t.kind === 'TOOL_RESULT')) throw new Error('current input in past history');
      return p.chatHistory.filter(t => !t.content.startsWith('历史'));
    }
    if (!p.metadata.checked || !p.systemPrompt.endsWith('核对版次。')) throw new Error('prompt order');
    return {
      preparedHistory: p.preparedHistory.map(t =>
        t.content === '查看封面' ? {...t, content:'封面核对'} : t),
      metadata: {rewritten: true}
    };
  }});
  ToolPkg.registerSystemPromptComposeHook({id: 'a-trim', function(e) {
    const p = e.eventPayload;
    if (p.stage === 'after_compose_system_prompt') return p.systemPrompt + '\n核对版次。';
    return null;
  }});
  ToolPkg.registerPromptFinalizeHook({id: 'a-trim', function(e) {
    if (!e.eventPayload.metadata.rewritten) throw new Error('finalize order');
    return null;
  }});
  ToolPkg.registerPromptEstimateHistoryHook({id: 'estimate', function() {
    throw new Error('estimate history must use its own registry');
  }});
};
'''),
        );
      final installed = await f.installArchive(
        File('${f.root.path}/history.toolpkg')
          ..writeAsBytesSync(ZipEncoder().encode(archive)),
      );
      final pipeline = f.app.operitPromptPipeline!;
      final hooks = await pipeline.runner.discover(installed);
      expect(hooks, [
        (family: OxOperitPromptFamily.history, id: 'a-trim'),
        (family: OxOperitPromptFamily.history, id: 'z-check'),
        (family: OxOperitPromptFamily.compose, id: 'a-trim'),
        (family: OxOperitPromptFamily.finalize, id: 'a-trim'),
        (family: OxOperitPromptFamily.estimateHistory, id: 'estimate'),
      ]);
      for (final hook in hooks.reversed) {
        f.grants.setEnabled(
          'a',
          installed,
          hook.id,
          family: hook.family,
          enabled: true,
        );
      }
      const tool = 'read_catalog';
      final invoked = <Object?>[];
      f.app.toolRegistry.upsert(
        const OxToolSpec(
          name: tool,
          description: '读取目录',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      f.app.toolExecutor.registerHandler(tool, (args) async {
        invoked.add(args['edition']);
        return '目录已找到';
      });
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      final photo = File('${f.root.path}/cover.png')
        ..writeAsBytesSync(base64Decode(png));
      f.chat.addPendingAttachment(
        OxChatAttachment(
          id: 'cover',
          name: 'cover.png',
          kind: OxAttachmentKind.image,
          sizeLabel: '1px',
          mime: 'image/png',
          path: photo.path,
        ),
      );
      const function = {'name': tool, 'arguments': '{"edition":2}'};
      f.response = (_) => f.bodies.length == 3
          ? {
              'tool_calls': [
                {
                  'id': 'catalog-call',
                  'index': 0,
                  'type': 'function',
                  'function': function,
                },
              ],
            }
          : {'content': '已核对'};
      expect(await f.send('查看封面'), isTrue);
      expect(invoked, [2]);
      expect(f.bodies, hasLength(4));
      for (final body in f.bodies.skip(2)) {
        final rows = _rows(body, 'messages');
        expect(rows.first['content'], endsWith('核对版次。'));
        final parts = _rows(
          rows.singleWhere((row) => row['role'] == 'user'),
          'content',
        );
        expect(parts, [
          {'type': 'text', 'text': '封面核对'},
          {
            'type': 'image_url',
            'image_url': {'url': 'data:image/png;base64,$png'},
          },
        ]);
        expect(jsonEncode(rows), isNot(contains('历史条目')));
        expect(jsonEncode(rows), isNot(contains('旁册专属条目')));
      }
      final followup = _rows(f.bodies.last, 'messages');
      final calls = followup.singleWhere((row) => row['tool_calls'] != null);
      expect(calls['tool_calls'], [
        {'id': 'catalog-call', 'type': 'function', 'function': function},
      ]);
      final result = followup.singleWhere((row) => row['role'] == 'tool');
      expect(result['tool_call_id'], 'catalog-call');
      expect(result['content'], contains('目录已找到'));
      expect(
        f.chat.messages.where((row) => row.isUser).map((row) => row.text),
        ['历史条目', '查看封面'],
      );
      expect(
        f.chat.messages.where((row) => row.isUser).last.attachments.single.id,
        'cover',
      );
      final restored = OxChatMessage.fromJson(f.chat.messages.last.toJson());
      final receipt = restored.firstOperitPrompt!;
      expect(
        receipt.hooks.map((hook) => (family: hook.family, id: hook.hookId)),
        hooks.where((hook) => hook.family.isChatPrompt),
      );
      expect(receipt.changes, (
        kept: 0,
        rewritten: 2,
        removed: 2,
        added: 0,
        reordered: false,
      ));

      final preview = await pipeline.preview(
        agentId: 'a',
        installed: installed,
        sample: OxOperitPromptSample.parse('''
        [{"role":"system","content":"样本说明"},{"role":"user","content":"历史样本"},
         {"role":"assistant","content":"历史样本回复"},{"role":"user","content":"查看封面"}]
        ''', json: true),
        defaultModel: 'catalog',
        ownsPreview: () => true,
        cancellation: OxOperitPromptCancellation(),
      );
      expect(preview.messages.last.message['content'], '封面核对');
      expect(preview.changes.removed, 2);
      expect(f.bodies, hasLength(4));

      expect(
        await f.chat.sendWorkflowMessage('独立工作流输入', (
          agent: 'a',
          session: f.session,
          message: 'workflow-reply',
          turn: 'workflow-turn',
        )),
        isTrue,
      );
      expect(_rows(f.bodies.last, 'messages').last['content'], '独立工作流输入');
      expect(f.chat.messages.last.firstOperitPrompt, isNull);

      f.chat.switchSession(other);
      expect(await f.send('旁册新条目'), isTrue);
      expect(_userTexts(f.bodies.last), ['旁册专属条目', '旁册新条目']);
      expect(f.chat.messages.last.firstOperitPrompt, isNull);
    }, _Loopback()),
    skip: !Platform.isLinux || linuxWorker == null,
  );
  testWidgets('Linux 组合插件与 Operit 原版楼层限制器共同处理实际 API 请求', (tester) async {
    final sample = (await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final f = await _Chat.open(worker: linuxWorker!);
        final agent = f.app.activeAgentById('a')!;
        f.app.upsertAgent(
          agent.copyWith(
            promptProfiles: const OxPromptProfiles(
              enabled: true,
              profiles: [
                OxPromptProfile(
                  id: 'catalog',
                  name: '馆藏核对',
                  version: 3,
                  blocks: [OxProfileBlock(key: 'system', content: '附上馆藏编号。')],
                ),
              ],
              rules: [OxProfileRule(profileId: 'catalog')],
            ),
          ),
        );
        final archive = Archive()
          ..addFile(
            ArchiveFile.string('manifest.json', '''
            {"schema_version":1,"api_version":"1.0.0","toolpkg_id":"catalog",
             "version":"2","display_name":"编目插件","main":"main.js"}
          '''),
          )
          ..addFile(
            ArchiveFile.string('main.js', '''
            exports.registerToolPkg = () => {
              ToolPkg.registerPromptFinalizeHook({id:'catalog', function() {
                throw new Error('unapproved finalize callback');
              }});
              ToolPkg.registerSystemPromptComposeHook({id:'catalog', async function(e) {
                const {stage, systemPrompt, metadata, preparedHistory} = e.eventPayload;
                if (e.eventName !== stage || preparedHistory.length || typeof Tools !== 'undefined')
                  throw new Error('compose event');
                await Promise.resolve();
                if (stage === 'before_compose_system_prompt') {
                  if (systemPrompt !== null) throw new Error('early system prompt');
                  return {metadata:{catalogStage:1}};
                }
                if (stage === 'compose_system_prompt_sections') {
                  if (metadata.catalogStage !== 1 || !systemPrompt.includes('附上馆藏编号。'))
                    throw new Error('default system prompt');
                  return {systemPrompt:systemPrompt + '\\n查对版次。', metadata:{catalogStage:2}};
                }
                if (stage !== 'after_compose_system_prompt' || metadata.catalogStage !== 2)
                  throw new Error('stage order');
                return systemPrompt + '\\n列出书名。';
              }});
            };
          '''),
          );
        final composeFile = File('${f.root.path}/catalog.toolpkg')
          ..writeAsBytesSync(ZipEncoder().encode(archive));
        final compose = await f.installArchive(composeFile);
        final floor = await f.installArchive(File(floorArchive!));
        final runner = f.app.operitPromptPipeline!.runner;
        final catalog = await runner.discover(compose);
        expect(catalog, [
          for (final family in [
            OxOperitPromptFamily.compose,
            OxOperitPromptFamily.finalize,
          ])
            (family: family, id: 'catalog'),
        ]);
        final limiter = (await runner.discover(floor)).single;
        expect(limiter.family, OxOperitPromptFamily.finalize);
        for (var n = 1; n <= 6; n++) {
          expect(await f.send('目录第 $n 轮'), isTrue);
        }
        for (final (pack, hook) in [
          (compose, catalog.first),
          (floor, limiter),
        ]) {
          f.grants.setEnabled(
            'a',
            pack,
            hook.id,
            family: hook.family,
            enabled: true,
          );
        }
        expect(await f.send('目录第 7 轮'), isTrue);
        final body = f.bodies.last;
        expect(_userTexts(body), [for (var n = 3; n <= 7; n++) '目录第 $n 轮']);
        final system = _rows(
          body,
          'messages',
        ).where((row) => row['role'] == 'system').single;
        expect(system['content'], endsWith('查对版次。\n列出书名。'));
        expect(system['content'], contains('附上馆藏编号。'));
        expect(f.chat.messages.where((row) => row.isUser), hasLength(7));
        final reply = OxChatMessage.fromJson(f.chat.messages.last.toJson());
        expect(reply.firstPromptProfile!.profile!.version, 3);
        final receipt = reply.firstOperitPrompt!;
        expect(receipt.hooks.map((hook) => (hook.family, hook.packageId)), [
          (OxOperitPromptFamily.compose, 'catalog'),
          (OxOperitPromptFamily.finalize, 'com.operit.context_limiter_c'),
        ]);
        expect(jsonEncode(receipt.toJson()), isNot(contains('附上馆藏编号。')));

        f.grants.setEnabled(
          'a',
          compose,
          'catalog',
          family: OxOperitPromptFamily.compose,
          enabled: false,
        );
        expect(await f.send('目录第 8 轮'), isTrue);
        expect(_userTexts(f.bodies.last), [
          for (var n = 4; n <= 8; n++) '目录第 $n 轮',
        ]);
        expect(jsonEncode(f.bodies.last), isNot(contains('查对版次。')));
        return reply;
      }, _Loopback()),
    ))!;
    debugDefaultTargetPlatformOverride = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FirstRequestProfile(
            sample.firstPromptProfile,
            operit: sample.firstOperitPrompt,
          ),
        ),
      ),
    );
    await tester.tap(find.text('首次请求提示词配置'));
    await tester.pumpAndSettle();
    expect(find.text('编目插件 · 2 · 系统提示词组合 · catalog'), findsOneWidget);
    expect(find.textContaining('楼层限制器 · 1.0.0 · 发送前处理'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isLinux || linuxWorker == null || floorArchive == null);

  test('首个 HTTP 请求按预处理后实际保留的完整 L3 来源记账', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open();
      f.app.ensureBuiltinTools();
      final agent = f.app.activeAgentById('a')!;
      f.app.upsertAgent(
        agent.copyWith(
          promptProfiles: const OxPromptProfiles(
            enabled: true,
            profiles: [
              OxPromptProfile(
                id: 'shelf',
                name: '馆藏核对',
                blocks: [OxProfileBlock(key: 'system', content: '附上馆藏编号。')],
              ),
            ],
            rules: [OxProfileRule(profileId: 'shelf')],
          ),
        ),
      );
      const keep = '使用小开本', trim = '装订采用软封';
      final rows = {'keep': keep, 'trim': trim};
      for (final entry in rows.entries) {
        f.app.memoryStore.upsert(OxMemoryRecord(id: entry.key, agentId: 'a', layer: OxMemoryLayer.l3, content: entry.value));
      }
      f.enable();
      f.onHook = (event) {
        final body = event['eventPayload'] as _Json;
        final system = body['systemPrompt'] as String;
        return {'systemPrompt': system.replaceAll('- $trim', '- 装订')};
      };
      await f.send('对照原文\n- $trim');
      final reply = f.chat.messages.last;
      final messages = _rows(f.bodies.single, 'messages');
      expect(messages.first['content'], contains('- $keep'));
      expect(messages.first['content'], isNot(contains(trim)));
      expect(messages.last['content'], contains(trim));
      expect(reply.firstCoreMemory!.sources.map((s) => s.id), ['keep']);
      expect(reply.firstCoreMemory!.uncertain, isFalse);
      final profile = reply.firstPromptProfile!;
      expect(profile.profile!.id, 'shelf');
      expect(profile.enabledBlocks, ['system']);
      expect(profile.placements, isNull);
      expect(profile.toJson(), isNot(contains('placements')));
      expect(
        OxChatMessage.fromJson(reply.toJson()).firstPromptProfile!.placements,
        isNull,
      );
      f.onHook = (event) {
        final body = event['eventPayload'] as _Json;
        return {'preparedHistory': _rows(body, 'preparedHistory').where((r) => r['kind'] != 'SYSTEM').toList()};
      };
      await f.send('原文包含\n- $keep');
      expect(f.chat.messages.last.firstCoreMemory!.sources, isEmpty);
      expect(f.chat.messages.last.firstCoreMemory!.uncertain, isFalse);
      final sent = f.bodies.length;
      f.onHook = (event) {
        f.app.toolRegistry.setPolicy('memory_search', OxToolPolicy.deny);
        return null;
      };
      await f.send('下一册');
      expect(f.bodies.length, sent);
      expect(f.chat.messages.last.deliveryState, 'failed');
      expect(f.chat.messages.last.firstCoreMemory, isNull);
      expect(f.chat.messages.last.firstPromptProfile, isNull);
    }, _Loopback());
  });

  test('首个 HTTP 请求记录相关记忆来源，暂停后停止尚未写出的请求', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open();
      f.app.ensureBuiltinTools();
      final agent = f.app.activeAgentById('a')!;
      f.app.upsertAgent(
        agent.copyWith(
          promptProfiles: const OxPromptProfiles(
            enabled: true,
            includeRecall: true,
            profiles: [
              OxPromptProfile(
                id: 'shelf',
                name: '装订检查',
                memoryBinding: 'query',
                blocks: [OxProfileBlock(key: 'memory_top', content: '')],
              ),
            ],
            rules: [OxProfileRule(profileId: 'shelf')],
          ),
        ),
      );
      const recent = OxMemoryRecord(
        id: 'stitch',
        agentId: 'a',
        layer: OxMemoryLayer.l1,
        content: 'Bookbinding stitch spacing was 3 mm on the last volume.',
      );
      const lasting = OxMemoryRecord(
        id: 'signature',
        agentId: 'a',
        layer: OxMemoryLayer.l2,
        content: 'Bookbinding preference: use four leaves per signature.',
      );
      f.app.memoryStore
        ..upsert(recent)
        ..upsert(lasting)
        ..upsert(recent.copyWith(agentId: 'b', content: 'Bookbinding glue for another project.'));
      f.enable();
      f.onHook = (event) => event['event'] != _first
          ? null
          : {'systemPrompt': '${(event['eventPayload'] as _Json)['systemPrompt']}\n请核对装订尺寸。'};

      await f.send('bookbinding');
      final reply = f.chat.messages.last;
      final rows = _rows(f.bodies.single, 'messages');
      expect(rows.map((row) => row['content']).join('\n'), allOf(
        contains(recent.content),
        contains(lasting.content),
        isNot(contains('glue for another project')),
      ));
      final receipt = reply.firstRecallMemory!;
      expect(receipt.owner, 'a');
      expect(receipt.uncertain, isFalse);
      expect(
        receipt.sources.map((source) => (source.layer, source.id)),
        unorderedEquals([(OxMemoryLayer.l1, 'stitch'), (OxMemoryLayer.l2, 'signature')]),
      );
      expect(jsonEncode(receipt.toJson()), isNot(contains(lasting.content)));
      expect(
        OxChatMessage.fromJson(reply.toJson()).firstRecallMemory!.toJson(),
        receipt.toJson(),
      );
      expect(f.chat.inspectFirstRecallMemory(reply)!.map((row) => row.state),
          everyElement('发送时版本'));

      final started = Completer<String>();
      final proceed = Completer<void>();
      f.onHook = (event) async {
        if (event['event'] == _first) {
          final payload = event['eventPayload'] as _Json;
          started.complete(_rows(payload, 'preparedHistory')
              .map((row) => row['content']).join('\n'));
          await proceed.future;
        }
        return null;
      };
      final pending = f.send('bookbinding');
      try {
        final pendingPrompt = await started.future.timeout(const Duration(seconds: 5));
        expect(pendingPrompt, contains(recent.content));
        f.app.memoryStore.setRecallPaused(recent, paused: true);
      } finally {
        proceed.complete();
      }
      await pending;
      expect(f.bodies, hasLength(1));
      expect(f.chat.messages.last.deliveryState, 'failed');
      expect(f.chat.messages.last.firstRecallMemory, isNull);
      expect(
        f.chat.inspectFirstRecallMemory(reply)!
            .singleWhere((row) => row.source.id == recent.id).state,
        '已暂停召回',
      );

      f.onHook = (_) => null;
      await f.send('bookbinding');
      final next = _rows(f.bodies.last, 'messages');
      expect(next.map((row) => row['content']).join('\n'), isNot(contains(recent.content)));
      expect(f.chat.messages.last.firstRecallMemory!.sources.map((row) => row.id), ['signature']);

      final provider = f.app.resolveProviderForAgent(f.app.activeAgentById('a')!)!;
      f.onHook = (event) {
        if (event['event'] == _first) {
          f.app.upsertProvider(provider.copyWith(endpoint: '${provider.endpoint}/changed'));
        }
        return null;
      };
      await f.send('bookbinding');
      expect(f.bodies, hasLength(2));
      expect(f.chat.messages.last.deliveryState, 'failed');
      expect(f.chat.messages.last.firstRecallMemory, isNull);
    }, _Loopback());
  });

  testWidgets('八轮对话经两次预处理后只发送最近两轮，聊天界面与冷恢复保留原文', (tester) async {
    final sample = await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        final f = await _Chat.open();
        for (var n = 1; n <= 8; n++) {
          expect(await f.send('目录第 $n 轮'), isTrue);
        }
        expect(f.events, isEmpty);
        expect(_userTexts(f.bodies.last), hasLength(8));
        f.chat.createSession('甲的另一本', agentId: 'a');
        await f.send('另一册专属记录');
        f.chat.createSession('乙的私册', agentId: 'b');
        final other = f.chat.activeSessionId;
        await f.send('乙所见的第一条');
        f.chat.switchSession(f.session);
        f.enable();
        f.onHook = (event) {
          final payload = event['eventPayload'] as _Json;
          final turns = _rows(payload, 'preparedHistory');
          if (event['event'] == _first) {
            final lastTwo = turns
                .where((r) => r['kind'] == 'USER')
                .toList()
                .reversed
                .take(2);
            final from = turns.indexOf(lastTwo.last);
            return {
              'preparedHistory': [
                ...turns.where((r) => r['kind'] == 'SYSTEM'),
                ...turns.skip(from),
              ],
              'metadata': {'pass': '目录'},
            };
          }
          return {'processedInput': '交给模型的第九轮'};
        };
        expect(await f.send('目录第 9 轮'), isTrue);
        expect(f.events.map((e) => e['event']), [_first, _last]);
        final first = f.events.first['eventPayload'] as _Json;
        final last = f.events.last['eventPayload'] as _Json;
        expect(first['chatId'], f.session);
        expect(first['modelParameters']['model'], 'catalog');
        expect(
          _rows(first, 'preparedHistory').where((r) => r['kind'] == 'USER'),
          hasLength(9),
        );
        expect(
          _rows(
            last,
            'preparedHistory',
          ).where((r) => r['kind'] == 'USER').map((r) => r['content']),
          ['目录第 8 轮', '目录第 9 轮'],
        );
        expect(
          _rows(last, 'chatHistory').where((r) => r['kind'] == 'USER'),
          hasLength(9),
        );
        expect(last['metadata']['pass'], '目录');
        expect(jsonEncode(f.events), isNot(contains('另一册专属记录')));
        expect(jsonEncode(f.events), isNot(contains('乙所见的第一条')));
        final wire = _rows(f.bodies.last, 'messages');
        expect(
          wire
              .where((r) => r['role'] == 'system')
              .map((r) => r['content'])
              .join(),
          contains('目录 a 的工作说明。'),
        );
        expect(_userTexts(f.bodies.last), ['目录第 8 轮', '交给模型的第九轮']);
        expect(
          wire.where((r) => r['role'] == 'assistant').map((r) => r['content']),
          ['回信8'],
        );
        final expected = [for (var n = 1; n <= 9; n++) '目录第 $n 轮'];
        expect(
          f.chat.messages.where((m) => m.isUser).map((m) => m.text),
          expected,
        );
        final reopened = OxAppProviders(
          persistence: OxPersistenceService(
            filePath: f.app.persistence!.filePath,
          ),
        );
        await reopened.restoreFromDiskAsync();
        final cold = OxChatRuntimeController(
          appProviders: reopened,
          seedInitialDemo: false,
        );
        try {
          expect(
            cold
                .messagesOf(f.session)
                .where((m) => m.isUser)
                .map((m) => m.text),
            expected,
          );
        } finally {
          cold.dispose();
          reopened.dispose();
        }
        f.chat.switchSession(other);
        expect(await f.send('乙所见的第二条'), isTrue);
        expect(f.events, hasLength(2));
        expect(_userTexts(f.bodies.last), ['乙所见的第一条', '乙所见的第二条']);
        f.chat.switchSession(f.session);
        return f;
      }, _Loopback()),
    );
    if (sample == null) return;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: sample.app.themeController,
          child: ChatWorkbenchPage(providers: sample.app, runtime: sample.chat),
        ),
      ),
    );
    final scrollable = find.byType(Scrollable).first;
    final pos = tester.state<ScrollableState>(scrollable).position;
    pos.jumpTo(pos.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('目录第 9 轮', findRichText: true), findsWidgets);
    expect(find.text('交给模型的第九轮', findRichText: true), findsNothing);
    final oldest = find.text('目录第 1 轮', findRichText: true);
    await tester.scrollUntilVisible(oldest, -240, scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(oldest.hitTestable(), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    '同一 Agent 改用 Harness 时由宿主接收原始输入',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open();
      f.enable();
      f.enable(OxOperitPromptFamily.history);
      f.enable(OxOperitPromptFamily.input);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final turns = <_Json>[];
      const remote = 'oxs_0000000000000001';
      server.listen((request) async {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join()) as _Json;
        if (request.uri.path == '/v1/sessions') {
          request.response.statusCode = 201;
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'ok': true,
              'session': {'session_id': remote},
            }),
          );
        } else if (request.uri.path == '/v1/sessions/$remote/turns') {
          turns.add(body);
          request.response.headers.contentType = ContentType(
            'application',
            'x-ndjson',
            charset: 'utf-8',
          );
          request.response.writeln('{"type":"text","text":"宿主收讫"}');
          request.response.writeln('{"type":"done","text":"宿主收讫"}');
        } else {
          request.response.statusCode = 404;
        }
        await request.response.close();
      });
      f.app.upsertAgent(
        f.app
            .activeAgentById('a')!
            .copyWith(
              harness: 'generic',
              harnessEndpoint: 'http://127.0.0.1:${server.port}',
              harnessAuthType: 'none',
            ),
      );
      f.chat.createSession('宿主目录', agentId: 'a');
      final done = Completer<void>();
      f.chat.addListener(() {
        if (!done.isCompleted &&
            f.chat.messages.lastOrNull?.text == '宿主收讫' &&
            f.chat.messages.last.deliveryState == 'sent') {
          done.complete();
        }
      });
      expect(await f.send('交给宿主'), isTrue);
      await done.future.timeout(const Duration(seconds: 3));
      expect(turns.single['text'], contains('交给宿主'));
      expect(f.bodies, isEmpty);
      expect(f.events, isEmpty);
    }, _Loopback()),
  );

  for (final (action, family) in [
    for (final action in ['撤销再授权', '替换安装包', '停止'])
      for (final family in [
        OxOperitPromptFamily.input,
        OxOperitPromptFamily.history,
        OxOperitPromptFamily.finalize,
      ])
        (action, family),
  ]) {
    test(
      '${family.label}在$action后丢弃迟到的结果',
      () => HttpOverrides.runWithHttpOverrides(() async {
        final f = await _Chat.open();
        f.enable(family);
        final stages = family.stages;
        final entered = Completer<void>();
        final release = Completer<void>();
        f.onHook = (event) async {
          if (event['event'] == (action == '停止' ? stages.first : stages.last)) {
            entered.complete();
            await release.future;
          }
          return {'processedInput': '原授权的迟到结果'};
        };
        final send = f.send('等待预处理');
        await entered.future.timeout(const Duration(seconds: 3));
        expect(f.bodies, isEmpty);
        try {
          switch (action) {
            case '撤销再授权':
              f.revoke(family);
              f.enable(family);
            case '替换安装包':
              await f.install(2);
              expect(f.grants.forAgent('a'), isEmpty);
            case '停止':
              f.chat.stopStream();
              f.chat.createSession('乙正在工作', agentId: 'b');
              expect(await f.send('乙的新请求'), isTrue);
          }
        } finally {
          release.complete();
        }
        await send;
        expect(
          f.events.map((e) => e['event']),
          action == '停止' ? [stages.first] : stages,
        );
        if (action == '停止') {
          expect(_userTexts(f.bodies.single), ['乙的新请求']);
          expect(
            f.chat.messagesOf(f.session).last.deliveryState,
            'interrupted',
          );
          expect(f.chat.messages.last.deliveryState, 'sent');
        } else {
          expect(f.bodies, isEmpty);
          expect(f.chat.messages.last.deliveryState, 'failed');
          if (action == '替换安装包') {
            expect(await f.send('新安装暂未授权'), isTrue);
            expect(_userTexts(f.bodies.single).last, '新安装暂未授权');
            expect(f.events, hasLength(2));
          }
        }
      }, _Loopback()),
    );
  }

  test(
    '工具执行间撤销并重新授权输入处理，已改写的正文停止发送',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open();
      const family = OxOperitPromptFamily.input;
      f.enable(family);
      f.onHook = (event) => event['event'] == family.stages.first
          ? '加工后的目录问题'
          : null;
      const tool = 'read_shelf';
      f.app.toolRegistry.upsert(const OxToolSpec(
        name: tool,
        description: '读取书架',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.auto,
      ));
      f.app.toolExecutor.registerHandler(tool, (_) async {
        f.revoke(family);
        f.enable(family);
        return '书架已找到';
      });
      f.response = (_) => f.bodies.length == 1
          ? {
              'tool_calls': [
                {
                  'id': 'read-shelf-call',
                  'index': 0,
                  'type': 'function',
                  'function': {'name': tool, 'arguments': '{}'},
                },
              ],
            }
          : {'content': '书架已核对'};
      await f.send('原始目录问题');
      expect(f.events.map((event) => event['event']), family.stages);
      expect(_userTexts(f.bodies.single), ['加工后的目录问题']);
      expect(f.chat.messages.first.text, '原始目录问题');
      final reply = f.chat.messages.last;
      expect(reply.deliveryState, 'failed');
      expect(reply.text, contains('对话预处理授权已更改'));
      expect(reply.firstOperitPrompt!.hooks.single.family, family);
    }, _Loopback()),
  );

  test(
    '图片和同轮工具调用按原字节与调用 ID 到达模型，工作流保持自己的请求范围',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final f = await _Chat.open();
      f.enable();
      const name = 'read_catalog';
      final ran = <Object?>[];
      f.app.toolRegistry.upsert(
        const OxToolSpec(
          name: name,
          description: '读取目录',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      f.app.toolExecutor.registerHandler(name, (args) async {
        ran.add(args['shelf']);
        return '目录答复';
      });
      f.onHook = (event) {
        final payload = event['eventPayload'] as _Json;
        if (event['event'] == _first) return {'processedInput': '临时调整的封面说明'};
        final user = _rows(
          payload,
          'preparedHistory',
        ).singleWhere((row) => row['kind'] == 'USER');
        expect(user['content'], '临时调整的封面说明');
        return {'preparedHistory': payload['chatHistory']};
      };
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      final photo = File('${f.root.path}/cover.png')
        ..writeAsBytesSync(base64Decode(png));
      f.chat.addPendingAttachment(
        OxChatAttachment(
          id: 'cover',
          name: 'cover.png',
          kind: OxAttachmentKind.image,
          sizeLabel: '1px',
          mime: 'image/png',
          path: photo.path,
        ),
      );
      const function = {'name': name, 'arguments': '{"shelf":"梅"}'};
      f.response = (body) => f.bodies.length == 1
          ? {
              'tool_calls': [
                {
                  'id': 'call-shelf',
                  'index': 0,
                  'type': 'function',
                  'function': function,
                },
              ],
            }
          : {'content': '找到目录'};
      expect(await f.send('查看封面'), isTrue);
      expect(ran, ['梅']);
      expect(f.bodies, hasLength(2));
      expect(f.events.map((e) => e['event']), [_first, _last, _first, _last]);
      for (final b in f.bodies) {
        final user = _rows(
          b,
          'messages',
        ).singleWhere((r) => r['role'] == 'user');
        final parts = (user['content'] as List).cast<_Json>();
        expect(parts.singleWhere((p) => p['type'] == 'text')['text'], '查看封面');
        expect(
          parts.singleWhere(
            (p) => p['type'] == 'image_url',
          )['image_url']['url'],
          'data:image/png;base64,$png',
        );
      }
      final followup = _rows(f.bodies.last, 'messages');
      final request =
          followup.singleWhere((r) => r['tool_calls'] != null)['tool_calls']
              as List;
      expect(request.single, {
        'id': 'call-shelf',
        'type': 'function',
        'function': function,
      });
      final result = followup.singleWhere((r) => r['role'] == 'tool');
      expect(result['tool_call_id'], 'call-shelf');
      expect(result['content'], contains('目录答复'));
      final turns = _rows(
        f.events.last['eventPayload'] as _Json,
        'preparedHistory',
      );
      expect(
        turns.singleWhere(
          (r) => r['kind'] == 'TOOL_RESULT',
        )['metadata']['toolCallId'],
        'call-shelf',
      );
      expect(f.chat.messages.first.attachments.single.id, 'cover');
      expect(
        await f.chat.sendWorkflowMessage('工作流独立输入', (
          agent: 'a',
          session: f.session,
          message: 'scheduled-reply',
          turn: 'scheduled-turn',
        )),
        isTrue,
      );
      expect(f.events, hasLength(4));
      expect(_rows(f.bodies.last, 'messages').last['content'], '工作流独立输入');
    }, _Loopback()),
  );
}
