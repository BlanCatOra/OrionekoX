import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_service.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/integrations/mcp_connection_sheet.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _Loopback extends HttpOverrides {}

class _UnreadyMcpApp extends OxAppProviders {
  _UnreadyMcpApp({required super.mcpOAuth});

  int connectCalls = 0;

  @override
  Future<bool> connectMcpServer(
    String id, {
    bool Function()? stillCurrent,
    bool retry = true,
  }) async {
    connectCalls++;
    return true;
  }
}

List<Uri> _browserOpens(WidgetTester tester) {
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  final messenger = tester.binding.defaultBinaryMessenger;
  final opened = <Uri>[];
  messenger.setMockMethodCallHandler(launcher, (call) async {
    expect(call.method, 'launch');
    expect(call.arguments['useWebView'], isFalse);
    opened.add(Uri.parse(call.arguments['url'] as String));
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
  return opened;
}

Finder _input(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is OxTextField && widget.label == label,
  ),
  matching: find.byType(EditableText),
);

Future<void> _pump(WidgetTester tester, OxAppProviders app, Widget page) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) =>
          OxThemeHost(controller: app.themeController, child: child!),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label, findRichText: true).last;
  await tester.ensureVisible(target);
  await tester.pump();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pump();
}

Future<void> _until(
  WidgetTester tester,
  bool Function() ready,
  String stage,
) async {
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < const Duration(seconds: 8)) {
    await tester.pump(const Duration(milliseconds: 35));
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail(stage);
}

void main() {
  testWidgets('窄屏导入远端配置，完成真实目录后才显示已连接', (tester) async {
    await HttpOverrides.runWithHttpOverrides(() async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final directory = Directory.systemTemp.createTempSync(
        'ox_mcp_remote_ui_',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final state = directory.uri.resolve('state.json').toFilePath();
      final app = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: state,
          vaultClient: SyntheticKeyedVault(),
        ),
      );
      addTearDown(app.dispose);
      final owner = app.currentAgentId;
      final requests = <({String method, String? auth})>[];
      final releaseList = Completer<void>();
      final server = (await tester.runAsync(() async {
        final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        host.listen((request) async {
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          final method = body['method'] as String;
          requests.add((
            method: method,
            auth: request.headers.value(HttpHeaders.authorizationHeader),
          ));
          final response = request.response;
          if (method == 'notifications/initialized') {
            response.statusCode = HttpStatus.accepted;
          } else {
            response.headers.contentType = ContentType.json;
            if (method == 'tools/list') await releaseList.future;
            response.write(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': body['id'],
                if (method == 'server/discover')
                  'error': {'code': -32601, 'message': 'Method not found'}
                else if (method == 'initialize')
                  'result': {
                    'protocolVersion': OxMcpProcessService.legacyVersions.first,
                    'capabilities': {'tools': {}},
                    'serverInfo': {'name': 'fixture', 'version': '1'},
                  }
                else
                  'result': {
                    'tools': [
                      {
                        'name': 'read_sample',
                        'inputSchema': {'type': 'object'},
                      },
                    ],
                  },
              }),
            );
          }
          await response.close();
        });
        return host;
      }))!;
      addTearDown(() => server.close(force: true));
      addTearDown(() {
        if (!releaseList.isCompleted) releaseList.complete();
      });

      await _pump(tester, app, McpServersPage(providers: app));
      await _tap(tester, '添加远端');
      await tester.pumpAndSettle();
      for (final preset in OxMcpConnectorPreset.values) {
        expect(find.text(preset.label), findsOneWidget);
      }
      await _tap(tester, '自定义 Streamable HTTP');
      await tester.pumpAndSettle();
      await _tap(tester, '导入 JSON');
      await tester.pumpAndSettle();

      const authorization = 'Bearer fixture-remote-token';
      final endpoint = 'http://127.0.0.1:${server.port}/mcp';
      final config = _input('MCP 配置 JSON');
      expect(tester.widget<EditableText>(config).obscureText, isTrue);
      await tester.enterText(
        config,
        jsonEncode({
          'mcpServers': {
            '验收远端': {
              'url': endpoint,
              'headers': {'Authorization': authorization},
              'agentIds': ['another-agent'],
              'launchGrant': 'ignored',
            },
          },
        }),
      );
      await _tap(tester, '填入表单');
      await tester.pumpAndSettle();
      final secret = _input('请求头（JSON，可选）');
      expect(tester.widget<EditableText>(secret).obscureText, isTrue);
      expect(
        tester.widget<EditableText>(_input('服务器地址')).controller.text,
        endpoint,
      );
      expect(app.mcpServers, isEmpty);
      expect(requests, isEmpty);

      await _tap(tester, '连接并授权');
      await _until(
        tester,
        () => requests.any((row) => row.method == 'tools/list'),
        '远端工具目录请求没有到达',
      );
      final saved = app.mcpServers.single;
      expect(saved.agentIds, {owner});
      expect(saved.approved, isTrue);
      expect(app.mcpChatTools.catalog(saved.id)?.ready, isFalse);
      expect(find.text('已连接'), findsNothing);
      releaseList.complete();
      await _until(
        tester,
        () => find.text('已连接').hitTestable().evaluate().isNotEmpty,
        '收到工具目录后连接状态没有更新',
      );
      expect(app.mcpChatTools.catalog(saved.id)?.ready, isTrue);
      expect(requests, isNotEmpty);
      expect(requests.every((row) => row.auth == authorization), isTrue);
      final disk = File(state).readAsStringSync();
      expect(disk, isNot(contains(authorization)));
      expect(disk, contains('ox1:'));

      await _tap(tester, '编辑');
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(secret).controller.text, isEmpty);
      await _tap(tester, '取消');
      await tester.pumpAndSettle();
      expect(app.mcpServers.single, same(saved));

      await _tap(tester, '停用');
      await _until(
        tester,
        () => find.text('已停用').evaluate().isNotEmpty,
        '停用后连接状态没有更新',
      );
      expect(app.mcpServers.single.enabled, isFalse);
      expect(app.mcpChatTools.catalog(saved.id)?.ready, isNot(true));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(app.flushPersistence);
    }, _Loopback());
  });

  testWidgets('官方预设只显示当前 Agent 的授权表单，取消不会写入配置', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    const preset = OxMcpConnectorPreset.github;
    const other = OxAgentSummary(id: 'other', name: '隔壁观察员');
    app.upsertAgent(other);
    const draft = OxMcpServerConfig(
      id: 'foreign-github',
      name: '其他 Agent 的 GitHub',
      command: '',
      transport: OxMcpTransport.streamableHttp,
      endpoint: 'https://api.githubcopilot.com/mcp/readonly',
      presetId: 'github',
      headers: {'Authorization': 'Bearer fixture-foreign-token'},
      agentIds: {'other'},
    );
    expect(await app.saveMcpServer(draft, approveLaunch: true), isTrue);
    final approved = app.mcpServers.single;
    Future<OxMcpServerConfig?>? result;
    var current = true;
    await _pump(
      tester,
      app,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => result = showOxMcpConnectionSheet(
              context,
              app: app,
              agentId: app.currentAgentId,
              preset: preset,
              stillCurrent: () => current,
            ),
            child: const Text('配置 GitHub'),
          ),
        ),
      ),
    );

    await _tap(tester, '配置 GitHub');
    await tester.pumpAndSettle();
    expect(find.text(preset.endpoint), findsOneWidget);
    expect(find.text('官方配置指引'), findsOneWidget);
    expect(find.text(draft.name), findsNothing);
    await _tap(tester, '手动令牌');
    await tester.pumpAndSettle();
    final token = _input('访问令牌');
    expect(tester.widget<EditableText>(token).obscureText, isTrue);
    expect(tester.widget<EditableText>(token).controller.text, isEmpty);
    await tester.enterText(token, 'fixture-new-token');
    current = false;
    await _tap(tester, '连接并授权');
    expect(find.text('当前连接请求已失效，请重新打开。'), findsOneWidget);
    expect(app.mcpServers.single, same(approved));
    await _tap(tester, '取消');
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(app.mcpServers.single, same(approved));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏完成 GitHub 设备授权，重连和留空编辑沿用已保存账号', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const userCode = 'TEST-CODE';
    const token = 'fixture-oauth-token';
    final opened = _browserOpens(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final requests = <String>[];
    final app = _UnreadyMcpApp(
      mcpOAuth: OxMcpOAuthService(
        request: (uri, {form, headers}) async {
          requests.add(uri.path);
          switch (uri.path) {
            case '/login/device/code':
              expect(form?['client_id'], 'fixture-app');
              expect(form?.containsKey('client_secret'), isFalse);
              return {
                'device_code': 'fixture-device-code',
                'user_code': userCode,
                'verification_uri': 'https://github.com/login/device',
                'expires_in': 900,
                'interval': 1,
              };
            case '/login/oauth/access_token':
              expect(form?['device_code'], 'fixture-device-code');
              return {
                'access_token': token,
                'refresh_token': 'fixture-refresh',
              };
            case '/user':
              expect(headers?['Authorization'], 'Bearer $token');
              return {'id': 14, 'login': 'fixture-account'};
            default:
              fail('意外的授权请求路径');
          }
        },
      ),
    );
    addTearDown(app.dispose);
    await _pump(tester, app, McpServersPage(providers: app));
    await _tap(tester, '添加远端');
    await tester.pumpAndSettle();
    await _tap(tester, 'GitHub');
    await tester.pumpAndSettle();
    expect(_input('Client Secret'), findsNothing);
    await tester.enterText(_input('Client ID'), 'fixture-app');
    await _tap(tester, '授权账号');
    expect(find.text(userCode, findRichText: true), findsOneWidget);
    expect(app.mcpServers, isEmpty);
    await _tap(tester, '复制代码');
    expect(copied, userCode);
    await _tap(tester, '打开浏览器');
    expect(opened.single, Uri.parse('https://github.com/login/device'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    final saved = app.mcpServers.single;
    expect(saved.agentIds, {app.currentAgentId});
    expect(saved.oauth?.accountLabel, 'fixture-account');
    expect(saved.headers, isEmpty);
    expect(saved.connectionHeaders['Authorization'], 'Bearer $token');
    expect(find.text('已连接'), findsNothing);
    expect(find.text(token), findsNothing);
    expect(app.connectCalls, 1);
    await _tap(tester, '取消');
    await tester.pumpAndSettle();
    expect(find.text('账号 · fixture-account'), findsOneWidget);
    await _tap(tester, '编辑');
    await tester.pumpAndSettle();
    await _tap(tester, '重连');
    await tester.pumpAndSettle();
    expect(app.connectCalls, 2);
    expect(requests, [
      '/login/device/code',
      '/login/oauth/access_token',
      '/user',
    ]);
    expect(app.mcpServers.single, same(saved));

    await _tap(tester, '更换账号');
    await tester.pumpAndSettle();
    expect(find.text('授权账号'), findsOneWidget);
    expect(requests, hasLength(3));
    expect(app.mcpServers.single, same(saved));

    await _tap(tester, '手动令牌');
    await tester.pumpAndSettle();
    final manual = _input('访问令牌');
    expect(tester.widget<EditableText>(manual).controller.text, isEmpty);
    await _tap(tester, '连接并授权');
    await tester.pumpAndSettle();
    expect(app.mcpServers.single, same(saved));
    await tester.enterText(manual, 'fixture-manual-token');
    await _tap(tester, '连接并授权');
    await tester.pumpAndSettle();
    expect(app.mcpServers.single.usesOAuth, isFalse);
    expect(app.mcpServers.single.headers, {
      'Authorization': 'Bearer fixture-manual-token',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('Slack 授权仅在等待时接收回调，切换 Agent 会丢弃返回结果', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final opened = _browserOpens(tester);
    final reply = Completer<Map<String, dynamic>>();
    final requests = <String>[];
    final app = OxAppProviders(
      mcpOAuth: OxMcpOAuthService(
        request: (uri, {form, headers}) {
          requests.add(uri.path);
          return reply.future;
        },
      ),
    );
    addTearDown(app.dispose);
    const other = OxAgentSummary(id: 'other', name: '另一个 Agent');
    app.upsertAgent(other);
    await _pump(tester, app, McpServersPage(providers: app));
    await _tap(tester, '添加远端');
    await tester.pumpAndSettle();
    await _tap(tester, 'Slack');
    await tester.pumpAndSettle();
    expect(_input('浏览器返回地址'), findsNothing);
    final secret = _input('Client Secret');
    expect(tester.widget<EditableText>(secret).obscureText, isTrue);
    await tester.enterText(_input('Client ID'), 'fixture-slack-app');
    await tester.enterText(secret, 'fixture-client-secret');
    const redirect = 'https://example.org/slack-callback';
    await tester.enterText(_input('已登记的 HTTPS 回调地址'), redirect);
    await _tap(tester, '授权账号');
    await tester.pump();
    expect(opened.single.host, 'slack.com');
    expect(opened.single.queryParameters['redirect_uri'], redirect);
    final returned = _input('浏览器返回地址');
    expect(tester.widget<EditableText>(returned).obscureText, isTrue);
    await tester.enterText(
      returned,
      Uri.parse(redirect)
          .replace(
            queryParameters: {
              'code': 'fixture-slack-code',
              'state': opened.single.queryParameters['state']!,
            },
          )
          .toString(),
    );
    await _tap(tester, '提交回调');
    expect(requests, ['/api/oauth.v2.user.access']);
    app.setAgent(other.id);
    reply.complete({
      'ok': true,
      'access_token': 'fixture-token',
      'token_type': 'user',
    });
    await tester.pumpAndSettle();
    expect(find.text('当前连接请求已失效，请重新打开。'), findsOneWidget);
    expect(_input('浏览器返回地址'), findsNothing);
    expect(requests, ['/api/oauth.v2.user.access']);
    expect(app.mcpServers, isEmpty);
    await _tap(tester, '取消');
    expect(tester.takeException(), isNull);
  });

  testWidgets('显式连接已授权的本机服务器，工具目录可用后返回原配置', (tester) async {
    final directory = Directory.systemTemp.createTempSync('ox_mcp_local_ui_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final journal = directory.uri.resolve('requests.jsonl').toFilePath();
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final agentId = app.currentAgentId;
    final draft = OxMcpServerConfig(
      id: 'local-calendar',
      name: '本机公历',
      command: 'python3',
      arguments: [
        File('test/fixtures/mcp/calendar_server.py').absolute.path,
        'legacy',
        journal,
      ],
      agentIds: {agentId},
    );
    expect(await app.saveMcpServer(draft, approveLaunch: true), isTrue);
    final stored = app.mcpServers.single;
    Future<OxMcpServerConfig?>? result;
    await _pump(
      tester,
      app,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => result = showOxMcpConnectionSheet(
              context,
              app: app,
              agentId: agentId,
              connection: stored,
            ),
            child: const Text('使用本机 MCP'),
          ),
        ),
      ),
    );

    await _tap(tester, '使用本机 MCP');
    await tester.pumpAndSettle();
    expect(find.text('连接本机 MCP'), findsOneWidget);
    expect(app.mcpChatTools.catalog(stored.id), isNull);
    expect(File(journal).existsSync(), isFalse);
    await _tap(tester, '连接服务器');
    await _until(
      tester,
      () => find.text('连接本机 MCP').evaluate().isEmpty,
      '本机 MCP 未完成目录读取',
    );
    final catalog = app.mcpChatTools.catalog(stored.id)!;
    addTearDown(catalog.process.stop);
    expect(catalog.ready, isTrue);
    expect(
      catalog.tools.values.map((tool) => tool.remoteName),
      contains('weekday'),
    );
    expect(await result, same(stored));
    expect(app.mcpServers.single, same(stored));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
