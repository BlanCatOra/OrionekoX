import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

const _owner = OxAgentSummary(id: 'harbor', name: '港区助手');
const _other = OxAgentSummary(id: 'station', name: '站区助手');
const _originalReply = '巡检简报已发布。';
const _publishedBody = '北侧通道检查记录';
const _link = OxWorkspaceArtifactLink(
  id: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  path: '巡检简报.md',
);

OxToolCallTrace _receipt(String toolName) => OxToolCallTrace(
  id: 'receipt-$toolName',
  toolName: toolName,
  argsSummary: '',
  outputSummary: '',
  durationMs: 1,
  success: true,
  workspaceArtifact: _link,
);

Future<void> _open(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late OxAppProviders app;
  late OxChatRuntimeController chat;
  late String sourceSession;
  late String shareSession;
  late OxWorkspaceFile file;

  setUp(() {
    app = OxAppProviders()
      ..upsertAgent(_owner)
      ..upsertAgent(_other);
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false)
      ..createSession('巡检记录', agentId: _owner.id);
    sourceSession = chat.activeSessionId;
    chat.messages.addAll([
      OxChatMessage(
        id: 'published',
        isUser: false,
        text: _originalReply,
        toolChain: [_receipt(OxWorkspacePublish.name)],
      ),
      for (var index = 1; index <= 10; index++)
        OxChatMessage(
          id: 'follow-up-$index',
          isUser: false,
          text: '巡检进度更新 $index。',
        ),
    ]);
    chat.createSession('巡检进度', agentId: _owner.id);
    shareSession = chat.activeSessionId;
    chat.messages.add(
      OxChatMessage(
        id: 'shared',
        isUser: false,
        text: '这里是巡检简报。',
        toolChain: [_receipt(OxAgentActivityTool.shareName)],
      ),
    );
    file = OxWorkspaceFile(
      path: _link.path,
      origin: OxWorkspaceOrigin.agentModified,
      content: '# $_publishedBody',
      isArtifact: true,
      artifactSource: (
        agentId: _owner.id,
        sessionId: sourceSession,
        messageId: 'published',
        digest: 'b' * 64,
      ),
      publication: OxWorkspacePublication(
        id: _link.id,
        publishedAtMs: 1795968000000,
        versionDigest: 'b' * 64,
      ),
    );
    app.workspaceStore.upsert(file);
  });

  tearDown(() {
    chat.dispose();
    app.dispose();
  });

  Future<void> pumpChat(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeHost(
            controller: app.themeController,
            child: Scaffold(
              body: ChatWorkbenchPage(
                providers: app,
                runtime: chat,
                showTopBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('从分享作品回到原会话并定位发布回复', (tester) async {
    tester.view.physicalSize = const Size(320, 750);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    app.setAgent(_other.id);
    await pumpChat(tester);
    expect(find.text('分享作品'), findsOneWidget);
    await _open(tester, find.text(_link.path));
    expect(find.text(_publishedBody, findRichText: true), findsOneWidget);

    await _open(tester, find.text('原会话'));
    expect(chat.activeSessionId, sourceSession);
    expect(app.currentAgentId, _owner.id);
    expect(chat.highlightedMessageId, 'published');
    expect(find.text(_originalReply, findRichText: true), findsOneWidget);
    expect(find.text('在工作区编辑'), findsNothing);

    await _open(tester, find.text(_link.path));
    expect(find.text('原会话'), findsNothing);
  });

  testWidgets('来源删除后收回入口，路径被复用后显示作品已移除', (tester) async {
    await pumpChat(tester);
    await _open(tester, find.text(_link.path));
    expect(find.text('原会话'), findsOneWidget);
    chat.deleteSession(sourceSession);
    await tester.pumpAndSettle();
    expect(find.text('原会话'), findsNothing);
    expect(find.text(_publishedBody, findRichText: true), findsOneWidget);
    expect(chat.activeSessionId, shareSession);

    app.workspaceStore
      ..remove(_link.path)
      ..upsert(
        file.copyWith(
          artifactSource: (
            agentId: _other.id,
            sessionId: 'other',
            messageId: 'other',
            digest: 'c' * 64,
          ),
          content: '# 其他巡检记录',
        ),
      );
    await tester.pumpAndSettle();
    expect(find.text('作品已移除。'), findsOneWidget);
    expect(find.text('其他巡检记录', findRichText: true), findsNothing);
  });

  testWidgets('会话改绑后旧作品回执按会话归属校验', (tester) async {
    chat.updateActiveSessionBinding(agentId: _other.id);
    app.setAgent(_owner.id);
    await pumpChat(tester);
    await _open(tester, find.text(_link.path));
    expect(find.text('作品已移除。'), findsOneWidget);
    expect(find.text(_publishedBody, findRichText: true), findsNothing);
    expect(find.text('原会话'), findsNothing);
  });
}
