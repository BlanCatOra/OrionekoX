import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/tools/chat_plugin_menu.dart';

class _Resources extends OxMcpProcessService {
  _Resources() : super(command: '') {
    supportsResources = true;
    status = OxMcpProcessStatus.running;
  }
  int reads = 0;
  final reply = Completer<List<OxMcpResourceContent>>();
  @override
  Future<List<OxMcpResource>> listResources({
    Duration timeout = const Duration(seconds: 20),
    bool Function()? current,
  }) async => [
    const OxMcpResource(uri: 'urn:book', title: '摘录'),
    const OxMcpResource(uri: 'urn:large', title: '大型附件', size: 90000),
  ];
  @override
  Future<List<OxMcpResourceContent>> readResource(
    OxMcpResource resource, {
    bool Function()? current,
  }) {
    reads++;
    return reply.future;
  }
}

class _Connected extends OxMcpChatTools {
  _Connected(this.entry)
    : super(OxToolRegistry(), configs: () => [entry.config], onChanged: () {});
  final OxMcpCatalog entry;
  @override
  List<OxMcpCatalog> resourceServers(String owner) =>
      canReadResources(entry, owner) ? [entry] : [];
  @override
  bool canReadResources(OxMcpCatalog candidate, String owner) =>
      identical(entry, candidate) &&
      entry.config.agentIds.contains(owner) &&
      entry.process.status == OxMcpProcessStatus.running;
}

class _App extends OxAppProviders {
  _App(this.tools);
  final OxMcpChatTools tools;
  @override
  OxMcpChatTools get mcpChatTools => tools;
  void changed() => notifyListeners();
}

class _Chat {
  final process = _Resources();
  late final app = _App(
    _Connected(
      OxMcpCatalog(
        const OxMcpServerConfig(
          id: 'book',
          name: '借阅室',
          command: 'test',
          agentIds: {'ox'},
          launchGrant: 'test',
        ),
        process,
      ),
    ),
  );
  late final chat = OxChatRuntimeController(
    appProviders: app,
    seedInitialDemo: false,
  );
  final page = GlobalKey<ChatWorkbenchPageState>();
  late String original, second;

  Future<void> mount(WidgetTester t, {String draft = '保留  '}) async {
    app.upsertAgent(OxAgentSummary(id: 'other', name: '另一人'));
    original = chat.activeSessionId;
    chat.saveDraft(draft);
    chat.createSession('其他会话', agentId: 'ox');
    second = chat.activeSessionId;
    chat.saveDraft('独立草稿');
    chat.switchSession(original);
    await t.pumpWidget(
      OxThemeHost(
        controller: app.themeController,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(
                title: TextButton(
                  child: const Text('聊天插件'),
                  onPressed: () => showChatPluginMenu(
                    context,
                    chat,
                    [],
                    (id, agent, text) =>
                        page.currentState!.appendPromptToDraft(id, agent, text),
                  ),
                ),
              ),
              body: ChatWorkbenchPage(
                key: page,
                runtime: chat,
                providers: app,
                showTopBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('聊天插件'));
    await t.pumpAndSettle();
    expect(process.reads, 0);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(milliseconds: 400));
    chat.dispose();
    app.dispose();
  }
}

void main() {
  testWidgets('多项资源按勾选追加至真实聊天草稿，保留正文换行和原有输入', (t) async {
    final f = _Chat();
    await f.mount(t);
    await t.tap(find.text('大型附件'));
    await t.pumpAndSettle();
    expect(f.process.reads, 0);
    expect(find.text('超过 64 KiB 预览上限'), findsOneWidget);
    await t.tap(find.text('返回资源列表'));
    await t.pumpAndSettle();
    await t.tap(find.text('摘录'));
    await t.pump();
    expect(f.process.reads, 1);
    f.process.reply.complete([
      const OxMcpResourceContent('urn:one', 'text/plain', 3, text: '甲'),
      const OxMcpResourceContent('urn:scan', 'image/png', 2),
      const OxMcpResourceContent('urn:two', 'text/plain', 8, text: '乙\r\n丙'),
    ]);
    await t.pumpAndSettle();
    expect(find.textContaining('二进制文件 · image/png · 2 字节'), findsOneWidget);
    final toggle = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '选择文本片段 3',
    );
    await t.ensureVisible(toggle);
    await t.tap(toggle);
    await t.pumpAndSettle();
    final add = find.text('将所选文本加入草稿');
    await t.ensureVisible(add);
    await t.tap(add);
    await t.pumpAndSettle();
    expect(f.chat.currentDraft, '保留  \n\n乙\r\n丙');
    expect(f.chat.messages, isEmpty);
    f.chat.switchSession(f.second);
    expect(f.chat.currentDraft, '独立草稿');
    await f.close(t);
  });

  testWidgets('从超过草稿上限的原文中选取一行，逐字追加选区', (t) async {
    final f = _Chat();
    await f.mount(t);
    await t.tap(find.text('摘录'));
    await t.pump();
    final source = '前文\n第二行 原文\n${'页' * 8001}';
    f.process.reply.complete([
      OxMcpResourceContent('urn:book', null, 24028, text: source),
    ]);
    await t.pumpAndSettle();
    final field = t.state<EditableTextState>(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is SelectableText && w.data == source,
        ),
        matching: find.byType(EditableText),
      ),
    );
    final start = source.indexOf('第二'), end = source.indexOf('\n', start);
    field.userUpdateTextEditingValue(
      field.textEditingValue.copyWith(
        selection: TextSelection(baseOffset: start, extentOffset: end),
      ),
      SelectionChangedCause.drag,
    );
    await t.pumpAndSettle();
    final add = find.text('将选区加入草稿');
    await t.ensureVisible(add);
    await t.tap(add);
    await t.pumpAndSettle();
    expect(f.chat.currentDraft, '保留  \n\n第二行 原文');
    expect(f.chat.messages, isEmpty);
    await f.close(t);
  });

  testWidgets('追加将超过已有 8000 字符上限时，原草稿逐字保留', (t) async {
    final f = _Chat(), draft = '页' * 7998;
    await f.mount(t, draft: draft);
    await t.tap(find.text('摘录'));
    await t.pump();
    f.process.reply.complete([
      const OxMcpResourceContent('urn:book', null, 3, text: '甲'),
    ]);
    await t.pumpAndSettle();
    await t.tap(find.text('将所选文本加入草稿'));
    await t.pumpAndSettle();
    expect(find.textContaining('8000 字符上限'), findsOneWidget);
    expect(f.chat.currentDraft, draft);
    expect(f.chat.messages, isEmpty);
    await f.close(t);
  });

  for (final reason in ['会话', 'Agent', '连接', '取消', '清单']) {
    testWidgets('资源读取后$reason发生变化，迟到预览不能发送或更改草稿', (t) async {
      final f = _Chat();
      await f.mount(t);
      await t.tap(find.text('摘录'));
      await t.pump();
      expect(f.process.reads, 1);
      switch (reason) {
        case '会话':
          f.chat.switchSession(f.second);
          f.chat.switchSession(f.original);
        case 'Agent':
          f.app.setAgent('other');
          f.app.setAgent('ox');
        case '连接':
          f.process.status = OxMcpProcessStatus.stopped;
          f.app.changed();
          f.process.status = OxMcpProcessStatus.running;
          f.app.changed();
        case '取消':
          await t.binding.handlePopRoute();
        case '清单':
          f.process.resourceRevision++;
          f.app.changed();
      }
      f.process.reply.complete([
        const OxMcpResourceContent('urn:book', null, 3, text: '迟到'),
      ]);
      await t.pumpAndSettle();
      expect(find.text('迟到'), findsNothing);
      expect(find.text('将所选文本加入草稿'), findsNothing);
      expect(f.chat.currentDraft, '保留  ');
      f.chat.switchSession(f.second);
      expect(f.chat.currentDraft, '独立草稿');
      await f.close(t);
    });
  }
}
