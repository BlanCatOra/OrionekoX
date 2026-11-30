import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/attachments_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/message_branches_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('chat_pages_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  });

  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('会话列表页', () {
    testWidgets('会话历史只查已展示的切句，并在长回复命中处显示摘要', (tester) async {
      runtime.createSession('晚班记录');
      final shown = '${'甲' * 220}夜航标记${'乙' * 400}';
      runtime.messages.add(OxChatMessage(id: 'later', isUser: false,
        text: '$shown 未发句子', replySegments: [
          OxReplySegment(shown, 0),
          OxReplySegment('未发句子', DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch),
        ]));
      await pump(tester, SessionListPage(runtime: runtime));
      await tester.enterText(find.byType(TextField), '未发句子');
      await tester.pump();
      expect(find.text('晚班记录'), findsNothing);
      await tester.enterText(find.byType(TextField), '夜航标记');
      await tester.pump();
      expect(find.text('晚班记录'), findsOneWidget);
      final snippet = tester.widget<OxListTile>(find.byWidgetPredicate((widget) =>
          widget is OxListTile && widget.subtitle!.contains('夜航标记'))).subtitle!;
      expect(snippet.length, lessThan(160));
      expect(snippet, isNot(contains('未发句子')));
    });

    testWidgets('传入运行时显示真实会话', (tester) async {
      runtime.createSession('第二个会话', agentId: 'ox');
      await pump(tester, SessionListPage(runtime: runtime));

      // 真实会话标题出现。
      expect(find.text('第二个会话'), findsOneWidget);
      // 演示会话不出现。
      expect(find.text('项目资料与生活记录'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传运行时显示真实空态', (tester) async {
      await pump(tester, const SessionListPage());
      expect(find.text('暂无会话记录'), findsOneWidget);
    });

    testWidgets('批量删除写回运行时', (tester) async {
      runtime.createSession('待删除会话', agentId: 'ox');
      final targetId = runtime.activeSessionId;
      final before = runtime.sessions.length;

      await pump(tester, SessionListPage(runtime: runtime));
      await tester.tap(find.text('多选'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('待删除会话'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('删除 1'));
      await tester.pumpAndSettle();
      expect(runtime.sessions, hasLength(before));
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(runtime.sessions.length, lessThan(before));
      expect(runtime.sessions.any((s) => s.id == targetId), isFalse);
    });

    testWidgets('点击会话调用打开回调', (tester) async {
      String? opened;
      runtime.createSession('可打开会话', agentId: 'ox');
      await pump(
        tester,
        SessionListPage(runtime: runtime, onOpenSession: (id) => opened = id),
      );
      await tester.tap(find.text('可打开会话'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(opened, isNotNull);
    });
  });

  group('消息分支页', () {
    testWidgets('显示真实消息的分支', (tester) async {
      runtime.messages.add(
        OxChatMessage(
          id: 'm1',
          isUser: false,
          text: '分支二',
          branches: const <String>['分支一', '分支二'],
          branchIndex: 1,
        ),
      );
      await pump(
        tester,
        MessageBranchesPage(runtime: runtime, messageId: 'm1'),
      );

      expect(find.textContaining('分支一'), findsOneWidget);
      expect(find.textContaining('分支二'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换分支写回运行时', (tester) async {
      runtime.messages.add(
        OxChatMessage(
          id: 'm1',
          isUser: false,
          text: '分支二',
          branches: const <String>['分支一', '分支二'],
          branchIndex: 1,
        ),
      );
      await pump(
        tester,
        MessageBranchesPage(runtime: runtime, messageId: 'm1'),
      );

      await tester.tap(find.textContaining('分支一'));
      await tester.pump(const Duration(milliseconds: 100));

      final msg = runtime.messages.firstWhere((m) => m.id == 'm1');
      expect(msg.branchIndex, 0);
      expect(msg.text, '分支一');
    });

    testWidgets('已删除消息显示真实空态', (tester) async {
      await pump(tester, MessageBranchesPage(runtime: runtime, messageId: 'gone'));
      expect(find.text('当前消息没有可比较的回复。'), findsOneWidget);
      expect(find.textContaining('精简版重构方案'), findsNothing);
    });

    testWidgets('未传运行时保持演示分支', (tester) async {
      await pump(tester, const MessageBranchesPage());
      expect(find.textContaining('精简版重构方案'), findsOneWidget);
    });
  });

  group('消息详情页', () {
    testWidgets('Harness 回复显示当轮配置，迁入的桌面回复沿用自身来源', (tester) async {
      const data = <String, dynamic>{
        'id': 'host',
        'text': '已经记录馆藏编号。',
        'backend': 'claude',
        'firstPromptProfile': {
          'host_context': true,
          'id': 'catalog',
          'name': '核对稿',
          'version': 3,
          'source': 'exact',
          'enabled': ['examples'],
          'placements': [
            {'key': 'examples', 'role': 'system', 'position': 'before_user'},
          ],
        },
      };
      runtime.messages.add(OxChatMessage.fromJson(data));
      await pump(tester, MessageDetailPage(runtime: runtime, messageId: 'host'));
      final section = find.text('本轮提示词配置');
      await tester.ensureVisible(section);
      await tester.tap(section);
      await tester.pumpAndSettle();
      expect(find.text('核对稿 · v3'), findsOneWidget);
      expect(find.text('宿主系统上下文'), findsOneWidget);
      expect(find.text('示例 · 上下文末尾'), findsOneWidget);
      final imported = OxChatMessage.fromJson({
        ...data,
        'desktopSource': ['owner', 'binding', 'bridge', 'digest'],
      });
      expect(imported.hasPromptProfileDetails, isFalse);
      expect(imported.firstPromptProfile, isNull);
    });

    testWidgets('旧回复如实显示未记录，和本轮未匹配分别呈现', (tester) async {
      for (final hasReceipt in [false, true]) {
        final id = hasReceipt ? 'unmatched' : 'legacy';
        runtime.messages.add(
          OxChatMessage.fromJson({
            'id': id,
            'text': '纸张已经校对。',
            'model': 'catalog',
            if (hasReceipt) 'firstPromptProfile': {'source': 'unmatched'},
          }),
        );
        await pump(
          tester,
          MessageDetailPage(key: ValueKey(id), runtime: runtime, messageId: id),
        );
        final section = find.text('首次请求提示词配置');
        await tester.ensureVisible(section);
        await tester.tap(section);
        await tester.pumpAndSettle();
        expect(
          find.text(hasReceipt ? '本轮未匹配提示词配置。' : '本轮提示词配置未记录。'),
          findsOneWidget,
        );
      }
    });

    testWidgets('后端报告的零输出在详情中可见，未报告的输入保持空白', (tester) async {
      runtime.messages.add(OxChatMessage.fromJson({
        'id': 'zero', 'text': '本次只有工具调用', 'outputTokens': 0,
        'reportedOutput': true, 'latencyMs': 45,
      }));
      await pump(tester, MessageDetailPage(runtime: runtime, messageId: 'zero'));
      expect(find.text('输出 0 tok'), findsOneWidget);
      expect(find.text('输入 0 tok'), findsNothing);
      expect(find.text('耗时 45ms'), findsOneWidget);
    });

    testWidgets('显示真实正文与标识', (tester) async {
      runtime.messages.add(
        OxChatMessage(
          id: 'msg_real',
          isUser: false,
          text: '真实回复内容',
          rawMarkdown: '**真实回复内容**',
          backend: 'claude',
          deliveryState: 'sent',
        ),
      );
      await pump(
        tester,
        MessageDetailPage(runtime: runtime, messageId: 'msg_real'),
      );

      expect(find.text('真实回复内容'), findsOneWidget);
      expect(find.text('消息详情'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('原始 Markdown 切换显示 rawMarkdown', (tester) async {
      runtime.messages.add(
        OxChatMessage(
          id: 'msg_real',
          isUser: false,
          text: '渲染文本',
          rawMarkdown: '**原始文本**',
        ),
      );
      await pump(
        tester,
        MessageDetailPage(runtime: runtime, messageId: 'msg_real'),
      );

      await tester.tap(find.text('原始 Markdown'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('**原始文本**'), findsOneWidget);
    });

    testWidgets('显示真实工具链', (tester) async {
      runtime.messages.add(
        OxChatMessage(
          id: 'msg_tool',
          isUser: false,
          text: '带工具',
          toolChain: <OxToolCallTrace>[
            const OxToolCallTrace(
              id: 'tc1',
              toolName: 'shell',
              argsSummary: 'ls',
              outputSummary: '文件列表',
              durationMs: 12,
              success: true,
              callId: 'c1',
            ),
          ],
        ),
      );
      await pump(
        tester,
        MessageDetailPage(runtime: runtime, messageId: 'msg_tool'),
      );

      expect(find.textContaining('shell'), findsOneWidget);
      expect(find.text('文件列表'), findsOneWidget);
    });

    testWidgets('未传运行时保持演示内容', (tester) async {
      await pump(tester, const MessageDetailPage());
      expect(find.text('消息详情'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('附件页', () {
    testWidgets('显示待发送附件', (tester) async {
      runtime.addPendingAttachment(
        const OxChatAttachment(
          id: 'a1',
          name: 'note.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '7 B',
          path: '/tmp/note.txt',
        ),
      );
      await pump(tester, AttachmentsPage(runtime: runtime));

      expect(find.text('note.txt'), findsOneWidget);
      // 演示附件不出现。
      expect(find.text('项目资料.md'), findsNothing);
    });

    testWidgets('显示已发送消息的附件', (tester) async {
      runtime.messages.add(
        OxChatMessage(
          id: 'm1',
          isUser: false,
          text: '带附件',
          attachments: const <OxChatAttachment>[
            OxChatAttachment(
              id: 'a2',
              name: 'sent.pdf',
              kind: OxAttachmentKind.file,
              sizeLabel: '2 KB',
              path: '/tmp/sent.pdf',
            ),
          ],
        ),
      );
      await pump(tester, AttachmentsPage(runtime: runtime));
      expect(find.text('sent.pdf'), findsOneWidget);
    });

    testWidgets('删除待发送附件写回运行时', (tester) async {
      runtime.addPendingAttachment(
        const OxChatAttachment(
          id: 'a1',
          name: 'note.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '7 B',
          path: '/tmp/note.txt',
        ),
      );
      await pump(tester, AttachmentsPage(runtime: runtime));
      expect(runtime.pendingAttachments, hasLength(1));

      await tester.tap(find.text('删除'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(runtime.pendingAttachments, isEmpty);
    });

    testWidgets('无附件时显示空态', (tester) async {
      await pump(tester, AttachmentsPage(runtime: runtime));
      expect(find.text('当前会话暂无附件'), findsOneWidget);
    });

    testWidgets('未传运行时保持演示数据', (tester) async {
      await pump(tester, const AttachmentsPage());
      expect(find.text('项目资料.md'), findsOneWidget);
    });
  });
}
