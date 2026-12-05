import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/ox_chat_optical_metrics.dart';
import 'package:orionekox/main.dart';
import 'package:ox_chat/ox_chat.dart' show OxMessageActionBar;

class _LoopbackHttp extends HttpOverrides {}

void main() {
  Future<HttpServer> startMockServer(List<String> replies) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var count = 0;
    server.listen((request) async {
      await request.drain<void>();
      final reply = replies[count < replies.length ? count : replies.length - 1];
      count++;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': reply},
            },
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    return server;
  }

  testWidgets('分支在侧栏与会话列表合并为单条目，标题不追加分支后缀且分支按钮显示 n/m', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox_branch_sidebar_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final server = await startMockServer(['第一版回答', '第二版回答']);
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final providers = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..updateMotion(const OxMotionConfig(enabled: false));
    addTearDown(providers.dispose);
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本地',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['mock-model'],
        selectedModel: 'mock-model',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'ox',
        name: 'Orioneko',
        providerId: 'local',
      ),
    );
    disk.saveSync({'onboardingCompleted': true});

    final router = OxRouter();
    addTearDown(router.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      OxApp(persistence: disk, router: router, providers: providers),
    );
    await tester.pumpAndSettle();

    final chat = tester.widget<ChatWorkbenchPage>(
      find.byType(ChatWorkbenchPage),
    ).runtime!;
    chat.renameActiveSession('量子力学讨论');
    await tester.runAsync(() async {
      await HttpOverrides.runWithHttpOverrides(() async {
        expect(await chat.sendMessageWithActiveConfig('解释一下叠加态'), isTrue);
        final deadline = DateTime.now().add(const Duration(seconds: 4));
        while (chat.messages.lastOrNull?.deliveryState != 'sent' &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }, _LoopbackHttp());
    });
    await tester.pumpAndSettle();

    final firstReplyId = chat.messages.last.id;
    await tester.runAsync(() async {
      await HttpOverrides.runWithHttpOverrides(() async {
        expect(await chat.regenerateMessage(firstReplyId), isTrue);
        final deadline = DateTime.now().add(const Duration(seconds: 4));
        while (chat.messages.lastOrNull?.deliveryState != 'sent' &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }, _LoopbackHttp());
    });
    await tester.pumpAndSettle();

    // 内部有两个会话元信息，但标题没有「· 分支」且侧栏只展示一条。
    expect(chat.sessions, hasLength(2));
    expect(chat.activeSession.title, '量子力学讨论');
    expect(chat.librarySessions, hasLength(1));

    // 分支按钮直接显示「2/2」。
    expect(
      find.descendant(
        of: find.byType(OxMessageActionBar),
        matching: find.text('2/2'),
      ),
      findsOneWidget,
    );

    // 打开侧栏检查仅有一条「量子力学讨论」。
    await tester.tap(find.bySemanticsLabel('打开 OrionekoX 导航面板'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(OxV4DrawerPanel),
        matching: find.text('量子力学讨论'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(OxV4DrawerPanel),
        matching: find.textContaining('分支'),
      ),
      findsNothing,
    );

    // 侧栏长按删除会清理整族分支会话。
    chat.createSession('另一段对话', agentId: 'ox', select: false);
    await tester.pumpAndSettle();
    expect(chat.librarySessions, hasLength(2));
    chat.deleteSessionFamily(chat.activeSessionId);
    await tester.pumpAndSettle();
    expect(chat.librarySessions, hasLength(1));
    expect(chat.sessions, hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切换分支时保留上下文而非把回复顶在屏幕顶端留出大块空白', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox_branch_scroll_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final providers = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..updateMotion(const OxMotionConfig(enabled: false));
    addTearDown(providers.dispose);

    final mainMeta = OxChatSessionMeta(
      id: 's_root',
      title: '上下文测试',
      agentId: 'ox',
      updatedAt: '2026-12-05T10:00:00Z',
    );
    final forkMeta = OxChatSessionMeta.fromJson({
      'id': 's_fork',
      'title': '上下文测试',
      'agentId': 'ox',
      'updatedAt': '2026-12-05T10:01:00Z',
      'replyFork': {
        'agent': 'ox',
        'session': 's_root',
        'reply': 'a_tail',
        'question': 'u_tail_f',
      },
    });
    final history = [
      for (var i = 1; i <= 8; i++) ...[
        OxChatMessage(id: 'u_$i', isUser: true, text: '历史问题 $i\n补充背景说明 $i'),
        OxChatMessage(id: 'a_$i', isUser: false, turnId: 'u_$i', text: '历史回答 $i\n详细正文内容 $i'),
      ],
    ];
    final rootMessages = [
      ...history,
      OxChatMessage(id: 'u_tail', isUser: true, text: '最后一个问题：为什么天空是蓝色的？'),
      OxChatMessage(id: 'a_tail', isUser: false, turnId: 'u_tail', text: '版本一：瑞利散射。'),
    ];
    final forkMessages = [
      for (final m in history) OxChatMessage.fromJson({...m.toJson(), 'id': 'f_${m.id}'}),
      OxChatMessage(id: 'u_tail_f', isUser: true, text: '最后一个问题：为什么天空是蓝色的？'),
      OxChatMessage(id: 'a_tail_f', isUser: false, turnId: 'u_tail_f', text: '版本二：短波散射更强。'),
    ];
    disk.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': 's_root',
      'chatSessions': [mainMeta.toJson(), forkMeta.toJson()],
      'chatMessages': {
        's_root': rootMessages.map((m) => m.toJson()).toList(),
        's_fork': forkMessages.map((m) => m.toJson()).toList(),
      },
    });

    final router = OxRouter();
    addTearDown(router.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      OxApp(persistence: disk, router: router, providers: providers),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('分支 1/2'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('版本 2'));
    await tester.pumpAndSettle();

    final replyFinder = find.text('版本二：短波散射更强。', findRichText: true);
    final questionFinder = find.text('最后一个问题：为什么天空是蓝色的？', findRichText: true);
    expect(replyFinder, findsOneWidget);
    expect(questionFinder, findsOneWidget);

    // 提问在回复上方同时可见，且最后一条回复处于视口中下部（不会顶到顶部留下半屏空白）。
    final questionRect = tester.getRect(questionFinder);
    final replyRect = tester.getRect(replyFinder);
    expect(questionRect.bottom, lessThanOrEqualTo(replyRect.top));
    expect(replyRect.top, greaterThan(220));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('助手消息头像、正文/气泡与操作栏在 minimal、paper 与 bubble 样式下保持水平与双间隔视觉对齐', (
    tester,
  ) async {
    for (final bubbleStyle in const ['minimal', 'paper', 'bubble']) {
      final dir = Directory.systemTemp.createTempSync('ox_align_$bubbleStyle');
      addTearDown(() => dir.deleteSync(recursive: true));
      final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
      final session = OxChatSessionMeta(
        id: 's_align',
        title: '对齐测试',
        agentId: 'ox',
        updatedAt: '2026-12-05T10:00:00Z',
      );
      disk.saveSync({
        'onboardingCompleted': true,
        'chatBubbleStyle': bubbleStyle,
        'activeChatSessionId': 's_align',
        'chatSessions': [session.toJson()],
        'chatMessages': {
          's_align': [
            OxChatMessage(id: 'u1', isUser: true, text: '你好').toJson(),
            OxChatMessage(
              id: 'a1',
              isUser: false,
              turnId: 'u1',
              text: '这是一条用于验证视觉对齐与上下间隔均衡的回复正文。',
            ).toJson(),
          ],
        },
      });
      final providers = OxAppProviders(persistence: disk)
        ..restoreFromDisk()
        ..updateMotion(const OxMotionConfig(enabled: false));
      addTearDown(providers.dispose);
      final router = OxRouter();
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        OxApp(persistence: disk, router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      final chatCtx = tester.element(find.byType(ChatWorkbenchPage));
      final t = OxThemeScope.of(chatCtx);
      final bodyReading = t.typography.resolvedBodyReading;
      final iconGlyphInset =
          OxMessageActionBar.iconGlyphInsetFor(t.typography.label);
      final optical = OxChatOpticalMetrics.resolve(
        hasVisibleBubble: bubbleStyle != 'minimal',
        topStartRadius: bubbleStyle == 'bubble'
            ? 22.0
            : (bubbleStyle == 'paper' ? t.radius.lg : 0.0),
        bottomStartRadius: bubbleStyle == 'bubble'
            ? 6.0
            : (bubbleStyle == 'paper' ? t.radius.lg : 0.0),
        contentHorizontalPadding: t.spacing.md,
        avatarSize: providers.chatAvatarSize.toDouble(),
        avatarRoundness: providers.chatAvatarRoundness,
        bodyFontSize: bodyReading.fontSize ?? 15.5,
        bodyLineHeight: bodyReading.height ?? 1.55,
        baseSpacing: t.spacing.sm,
        actionBarOpticalTopInset:
            OxMessageActionBar.opticalTopInsetFor(t.typography.label),
        trimReplyTopHalfLeading: bubbleStyle == 'minimal',
        trimReplyBottomHalfLeading: bubbleStyle == 'minimal',
      );

      final avatarRect = tester.getRect(find.byType(OxAvatar).last);
      final replySlotRect = tester.getRect(find.byKey(const ValueKey('reply-slot')));
      final replyTextRect = tester.getRect(find.byKey(const ValueKey('reply-text')));
      final firstActionIconRect =
          tester.getRect(find.byIcon(Icons.select_all_rounded));
      final actionInkLeft = firstActionIconRect.left + iconGlyphInset;

      expect(
        (avatarRect.left - (replySlotRect.left + optical.avatarStartOffset)).abs(),
        lessThanOrEqualTo(0.5),
        reason: '$bubbleStyle avatarLeft=${avatarRect.left} expected=${replySlotRect.left + optical.avatarStartOffset}',
      );
      expect(
        (actionInkLeft - (replySlotRect.left + optical.actionBarOpticalStartInset)).abs(),
        lessThanOrEqualTo(0.5),
        reason: '$bubbleStyle actionInkLeft=$actionInkLeft expected=${replySlotRect.left + optical.actionBarOpticalStartInset}',
      );
      if (bubbleStyle == 'minimal') {
        expect(
          (replyTextRect.left - replySlotRect.left).abs(),
          lessThanOrEqualTo(0.5),
        );
      }

      final hl = OxChatOpticalMetrics.halfLeading(
        bodyReading.fontSize ?? 15.5,
        bodyReading.height ?? 1.55,
      );
      final double visualGap1 = bubbleStyle == 'minimal'
          ? (replyTextRect.top + hl) - avatarRect.bottom
          : replySlotRect.top - avatarRect.bottom;
      final double visualGap2 = bubbleStyle == 'minimal'
          ? (firstActionIconRect.top + iconGlyphInset) - (replyTextRect.bottom - hl)
          : (firstActionIconRect.top + iconGlyphInset) - replySlotRect.bottom;

      expect(
        (visualGap1 - visualGap2).abs(),
        lessThanOrEqualTo(1.0),
        reason: '$bubbleStyle visualGap1=$visualGap1 visualGap2=$visualGap2',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
