import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/services/tools/ox_tool_guides.dart';
import 'package:orionekox/core/services/workflows/ox_follow_up_source.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/providers/provider_web_settings.dart';

void main() {
  final network = HttpOverrides.current;
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = network;

  test('公开网页逐跳核对地址，返回最终地址、标题和可见正文', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final calls = <String>[];
    final reader = OxFollowUpReader.forTesting(
      readWorkspace: (_, _) async => null,
      lookup: (host) async => [
        InternetAddress(
          host.startsWith('private.')
              ? InternetAddress.loopbackIPv4.address
              : '93.184.216.34',
        ),
      ],
      startConnect: (address, port) {
        expect(port, 80);
        expect(address.address, '93.184.216.34');
        return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
      },
    );
    server.listen((request) async {
      calls.add(request.uri.path);
      final response = request.response;
      if (request.uri.path == '/doc') {
        response.headers.contentType = ContentType.html;
        response.add(
          utf8.encode(
            '<title>指南</title><nav>工具栏</nav><article>浏览正文</article><script>无关</script>',
          ),
        );
      } else {
        response.statusCode = 302;
        response.headers.set(
          'location',
          request.uri.path == '/start' ? '/doc' : 'http://private.example.com/',
        );
      }
      await response.close();
    });
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final page = await reader.readPage(
      'http://example.com/start',
      client,
      () {},
    );
    expect(page.url.toString(), 'http://example.com/doc');
    expect(page.title, '指南');
    expect(page.content, '浏览正文');
    await expectLater(
      reader.readPage('http://example.com/other', client, () {}),
      throwsFormatException,
    );
    expect(calls, ['/start', '/doc', '/other']);
    for (final url in [
      'http://localhost',
      'http://127.0.0.1',
      'http://[::1]',
      'https://a@example.com',
      'https://example.com:3000',
    ]) {
      expect(() => OxFollowUpReader.pageUrl(url), throwsFormatException);
    }
  });

  test('随包指南不声明未开放的联网工具', () async {
    final guide = await OxToolGuides.read(
      OxToolGuides.tools,
      includeChatEffect: false,
    );
    for (final name in ['provider_web', 'web_fetch', 'web_search']) {
      expect(guide!.body, isNot(contains(name)));
    }
  });

  testWidgets('搜索来源可直接打开，失败时可切换联网服务', (tester) async {
    String? opened;
    final message = OxChatMessage(
      id: 'result',
      isUser: false,
      text: '',
      toolChain: const [
        OxToolCallTrace(
          id: 'query',
          toolName: 'web_search',
          argsSummary: '{"query":"指南"}',
          durationMs: 24,
          success: true,
          outputSummary: '{"engine":"AnySearch","results":[{"url":"https://example.com","title":"网页指南","snippet":"节选"}]}',
        ),
        OxToolCallTrace(
          id: 'read',
          toolName: 'web_fetch',
          argsSummary: '',
          durationMs: 20,
          success: false,
          isError: true,
          outputSummary: '网页返回 HTTP 403',
          outcome: OxToolCallOutcome.failed,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: Builder(
              builder: (context) => SingleChildScrollView(
                child: SizedBox(
                  width: 340,
                  child: OxToolCallCard(
                    message: message,
                    expanded: true,
                    highlighted: false,
                    onToggle: () {},
                    onWebLink: (url) => opened = url,
                    onConfigureWeb: () => pickWebSettings(
                      context,
                      oxAutoWeb,
                      'https://relay.example.com/v1',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('来源 · AnySearch'), findsOneWidget);
    final link = find.text('网页指南');
    await tester.ensureVisible(link);
    await tester.tap(link);
    expect(opened, 'https://example.com');
    final switcher = find.text('更换联网服务');
    await tester.ensureVisible(switcher);
    await tester.tap(switcher);
    await tester.pumpAndSettle();
    await tester.tap(find.text('自动 · AnySearch · 免密钥'));
    await tester.pumpAndSettle();
    expect(find.text('DeepSeek 官方'), findsNothing);
    expect(find.text('SearXNG · 自托管'), findsOneWidget);
  });
}
