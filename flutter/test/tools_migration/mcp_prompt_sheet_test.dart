import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/tools/chat_plugin_menu.dart';

class _PendingPrompt extends OxMcpProcessService {
  _PendingPrompt() : super(command: '') {
    supportsPrompts = true;
    status = OxMcpProcessStatus.running;
  }
  final result = Completer<OxMcpPromptPreview>();
  bool requested = false;
  @override
  Future<List<OxMcpPrompt>> listPrompts({
    Duration timeout = const Duration(seconds: 20),
  }) async => [const OxMcpPrompt('one', '观察提纲', '', [])];
  @override
  Future<OxMcpPromptPreview> getPrompt(
    OxMcpPrompt prompt,
    Map<String, String> args,
  ) {
    requested = true;
    return result.future;
  }
}

class _Connected extends OxMcpChatTools {
  _Connected(this.entry)
    : super(OxToolRegistry(), configs: () => [entry.config], onChanged: () {});
  final OxMcpCatalog entry;
  @override
  List<OxMcpCatalog> promptServers(String owner) =>
      canReadPrompts(entry, owner) ? [entry] : [];
  @override
  bool canReadPrompts(OxMcpCatalog value, String owner) =>
      identical(entry, value) &&
      entry.config.agentIds.contains(owner) &&
      entry.process.status == OxMcpProcessStatus.running;
}

class _App extends OxAppProviders {
  _App(this.tools);
  final OxMcpChatTools tools;
  @override
  OxMcpChatTools get mcpChatTools => tools;
}

void main() {
  for (final change in ['会话', 'Agent', '返回']) {
    testWidgets('模板预览期间$change发生变化后，迟到内容不写入任一草稿', (tester) async {
      final process = _PendingPrompt();
      const server = OxMcpServerConfig(
        id: 'shore',
        name: '观察站',
        command: 'test',
        agentIds: {'ox'},
        launchGrant: 'fixture',
      );
      final app = _App(_Connected(OxMcpCatalog(server, process)));
      app.upsertAgent(OxAgentSummary(id: 'other', name: '访客'));
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      final first = chat.activeSessionId;
      chat.saveDraft('原有草稿');
      chat.createSession('另一次观察', agentId: 'ox');
      final second = chat.activeSessionId;
      chat.saveDraft('另一个草稿');
      chat.switchSession(first);
      int writes = 0;
      await tester.pumpWidget(
        OxThemeHost(
          controller: app.themeController,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      showChatPluginMenu(context, chat, [], (_, _, _) {
                        writes++;
                        return null;
                      }),
                  child: const Text('聊天插件'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('聊天插件'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('观察提纲'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('预览模板'));
      await tester.pump();
      expect(process.requested, isTrue);
      switch (change) {
        case '会话':
          chat.switchSession(second);
          chat.switchSession(first);
        case 'Agent':
          app.setAgent('other');
          app.setAgent('ox');
        case '返回':
          await tester.binding.handlePopRoute();
      }
      process.result.complete(
        const OxMcpPromptPreview('', [
          OxMcpPromptMessage('user', '文本', '迟到文本', text: '迟到文本'),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('迟到文本'), findsNothing);
      expect(find.text('将用户文本加入草稿'), findsNothing);
      expect(writes, 0);
      expect(chat.currentDraft, '原有草稿');
      chat.switchSession(second);
      expect(chat.currentDraft, '另一个草稿');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
      chat.dispose();
      app.dispose();
    });
  }
}
