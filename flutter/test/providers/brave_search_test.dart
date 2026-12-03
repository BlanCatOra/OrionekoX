import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/providers/provider_web_settings.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/services/tools/ox_provider_web_tool.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const settings = (
  search: OxWebEngine.brave,
  fetch: OxWebEngine.direct,
  instance: '',
);
const profile = OxProviderConfig(
  id: 'a',
  name: '甲',
  endpoint: 'https://chat.example.com/v1',
  protocol: 'openai',
  models: ['model'],
  selectedModel: 'model',
  apiKey: 'synthetic-chat',
  customHeaders: {'X-Chat': 'synthetic-header'},
);

class _LocalBrave extends HttpOverrides {
  _LocalBrave(this.port);
  final int port;
  final urls = <Uri>[];
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (uri, _, _) {
          urls.add(uri);
          return Socket.startConnect(InternetAddress.loopbackIPv4, port);
        };
}

void main() {
  final network = HttpOverrides.current;
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = network;

  testWidgets('仅选用 Brave 时才展示密钥，移除不改网页读取', (tester) async {
    OxWebChoice? last;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('设置'),
                onPressed: () async {
                  last = await pickWebSettings(
                    context,
                    last?.settings ?? oxAutoWeb,
                    profile.endpoint,
                    braveKey: last?.braveKey ?? '',
                    chatKey: profile.apiKey,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String name) async {
      final item = find.text(name).last;
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('设置');
    final input = find.byType(EditableText);
    expect(input, findsNothing);
    await tap('自动 · AnySearch · 免密钥');
    await tap('Brave Search');
    expect(tester.widget<EditableText>(input).obscureText, isTrue);
    await tester.enterText(input, profile.apiKey);
    await tap('确定');
    expect(last, isNull);
    await tester.enterText(input, 'synthetic-search');
    await tap('确定');
    expect(last!.settings.search, OxWebEngine.brave);
    await tap('设置');
    await tap('移除密钥并关闭搜索');
    await tap('确定');
    expect(last!.braveKey, isEmpty);
    expect(last!.settings.search, OxWebEngine.off);
    expect(last!.settings.fetch, OxWebEngine.auto);
  });

  test('会话选用另一连接时按本轮配置搜索，全局禁止网络时不声明也不执行', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final calls = <String>[];
    var advertised = false, continued = false;
    server.listen((request) async {
      final spec = await utf8.decoder.bind(request).join();
      calls.add(request.uri.path);
      final response = request.response;
      if (request.uri.path.endsWith('search')) {
        expect(request.headers.value('authorization'), isNull);
        response.write(
          '{"results":[{"url":"https://example.com","title":"示例网站"}]}',
        );
      } else {
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final input = jsonDecode(spec);
        final first = calls.length == 1;
        if (first) {
          advertised = (input['tools'] as List).any(
            (row) => row['function']['name'] == 'web_search',
          );
        } else {
          continued = jsonEncode(input['messages']).contains('示例网站');
        }
        final delta = first
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'web1',
                    'type': 'function',
                    'function': {
                      'name': 'web_search',
                      'arguments': '{"query":"公开资料"}',
                    },
                  },
                ],
              }
            : {'content': '已找到资料'};
        response.write(
          'data: ${jsonEncode({
            'choices': [
              {'index': 0, 'delta': delta, 'finish_reason': first ? 'tool_calls' : 'stop'},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
      }
      await response.close();
    });
    final app = OxAppProviders()..ensureBuiltinTools();
    addTearDown(app.dispose);
    app.upsertProvider(profile.copyWith(webSettings: oxNoWeb));
    app.upsertProvider(
      OxProviderConfig(
        id: 'b',
        name: '乙',
        protocol: 'openai',
        apiKey: 'synthetic-other',
        endpoint: '$base/v1',
        selectedModel: 'model',
        models: const ['model'],
        webSettings: (
          search: OxWebEngine.searxng,
          fetch: OxWebEngine.direct,
          instance: base,
        ),
      ),
    );
    const agent = OxAgentSummary(
      id: 'chosen',
      name: '资料员',
      providerId: 'a',
      model: 'model',
    );
    app.upsertAgent(agent);
    final runtime = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: agent.id);
    addTearDown(runtime.dispose);
    final session = runtime.activeSession;
    expect(
      runtime.setSessionApiModel(session, providerId: 'b', model: 'model'),
      isNull,
    );
    app.updatePermNetAccess(false);
    expect(
      app
          .toolsForAgent(agent, sessionId: session.id, webProviderId: 'b')
          .map((tool) => tool.name)
          .where(OxProviderWebTool.names.contains),
      isEmpty,
    );
    final denied = await app.toolExecutor.execute(
      callId: 'blocked',
      toolName: 'web_search',
      confirmed: true,
      arguments: {'query': '公开资料'},
      context: (agentId: agent.id, sessionId: session.id),
    );
    expect(denied.error, contains('网络访问已关闭'));
    expect(calls, isEmpty);
    app.updatePermNetAccess(true);
    expect(await runtime.sendMessageWithActiveConfig('查找资料'), isTrue);
    expect(calls, ['/v1/chat/completions', '/search', '/v1/chat/completions']);
    expect(advertised, isTrue);
    expect(continued, isTrue);
    expect(runtime.messages.last.toolChain.single.success, isTrue);
  });

  test('Brave 密钥按连接加密，可恢复和清除', () async {
    final dir = Directory.systemTemp.createTempSync('ox-search-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/state.json');
    final vault = SyntheticKeyedVault();
    Future<OxAppProviders> open() async {
      final persistence = await OxPersistenceService.create(
        overrideFilePath: file.path,
        vaultClient: vault,
      );
      return OxAppProviders(persistence: persistence)
        ..restoreFromDisk()
        ..ensureBuiltinTools();
    }

    final app = await open();
    expect(await app.saveProvider(profile), isTrue);
    expect(
      await app.setProviderWebSettings(
        profile,
        settings,
        braveSearchKey: profile.apiKey,
      ),
      isFalse,
    );
    expect(
      await app.setProviderWebSettings(
        profile,
        settings,
        braveSearchKey: 'synthetic-search',
      ),
      isTrue,
    );
    expect(await app.setProviderWebSettings(profile, oxNoWeb), isFalse);
    final saved = app.providers.singleWhere((p) => p.id == 'a');
    expect(saved.toJson().containsKey('braveSearchKey'), isFalse);
    expect(file.readAsStringSync(), isNot(contains('synthetic-search')));
    const other = OxProviderConfig(
      name: '乙',
      models: ['model'],
      selectedModel: 'model',
      id: 'b',
      endpoint: 'https://api.deepseek.com/v1',
      apiKey: 'synthetic-other',
    );
    expect(await app.saveProvider(other), isTrue);
    expect(app.activeProvider!.braveSearchKey, isEmpty);
    expect(app.activeProvider!.web.search, OxWebEngine.provider);
    expect(
      await app.setProviderWebSettings(
        other,
        settings,
        braveSearchKey: profile.apiKey,
      ),
      isFalse,
    );
    app.dispose();
    final restored = await open();
    final first = restored.providers.singleWhere((p) => p.id == 'a');
    expect(first.braveSearchKey, 'synthetic-search');
    expect(first.web, settings);
    expect(restored.activeProvider!.id, 'b');
    expect(
      await restored.setProviderWebSettings(
        first,
        oxAutoWeb,
        braveSearchKey: '',
      ),
      isTrue,
    );
    expect(restored.activeProvider!.id, 'b');
    restored.dispose();
    final cleared = await open();
    addTearDown(cleared.dispose);
    expect(
      cleared.providers.singleWhere((p) => p.id == 'a').braveSearchKey,
      isEmpty,
    );
  });

  test('Brave 只接收独立密钥，保留来源，拒绝请求跳转', () async {
    final app = OxAppProviders()..ensureBuiltinTools();
    addTearDown(app.dispose);
    expect(
      await app.saveProvider(
        profile.copyWith(
          webSettings: settings,
          braveSearchKey: 'synthetic-search',
        ),
      ),
      isTrue,
    );
    const agent = OxAgentSummary(
      id: 'search-agent',
      name: '资料员',
      providerId: 'a',
      model: 'model',
    );
    app.upsertAgent(agent);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final mock = _LocalBrave(server.port);
    var redirect = false;
    server.listen((request) async {
      expect(request.headers.value('authorization'), isNull);
      expect(request.headers.value('X-Chat'), isNull);
      expect(request.headers.value('X-Subscription-Token'), 'synthetic-search');
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      expect(body['q'], '公开指南');
      if (redirect) {
        request.response.statusCode = 307;
        request.response.headers.set('location', 'https://other.example.com/');
      } else {
        request.response.write(
          jsonEncode({
            'grounding': {
              'generic': [
                {
                  'title': '标题',
                  'url': 'https://example.com',
                  'snippets': ['节选'],
                },
              ],
            },
          }),
        );
      }
      await request.response.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      for (final value in [false, true]) {
        redirect = value;
        final result = await app.toolExecutor.execute(
          callId: 'request',
          toolName: OxProviderWebTool.search,
          arguments: {'query': '公开指南'},
          context: (agentId: agent.id, sessionId: 'question'),
        );
        if (!value) {
          expect(result.ok, isTrue, reason: result.error);
          expect(result.output, contains('Brave Search'));
          final trace = OxToolCallTrace(
            id: 'receipt',
            toolName: OxProviderWebTool.search,
            argsSummary: '',
            outputSummary: result.output,
            durationMs: 1,
            success: true,
          );
          expect(trace.outputSummary, contains('https://example.com'));
          expect(
            jsonEncode(trace.toJson()),
            isNot(contains('https://example.com')),
          );
          expect(jsonEncode(trace.toJson()), isNot(contains('节选')));
          expect(result.output, contains('节选'));
          expect(result.output, isNot(contains('synthetic-search')));
        } else {
          expect(result.ok, isFalse);
          expect(result.error, contains('HTTP 307'));
        }
      }
    }, mock);
    expect(mock.urls, [
      for (var i = 0; i < 2; i++)
        Uri.parse('https://api.search.brave.com/res/v1/llm/context'),
    ]);
  });
}
