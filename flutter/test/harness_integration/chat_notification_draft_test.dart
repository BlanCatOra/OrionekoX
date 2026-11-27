import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/main.dart';

void main() {
  for (final target in ['保存', '取消', 'Provider']) {
    testWidgets('通知等当前编辑处理后再定位原回复 · $target', (tester) async {
      const channel = OxChatTaskNotifications.channel;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Map<String, String>? event;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pending') return event;
        if (call.method == 'acknowledge') event = null;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final dir = Directory.systemTemp.createTempSync('ox-notice-draft-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final storage = OxPersistenceService(filePath: '${dir.path}/state.json');
      storage.saveSync({
        'onboardingCompleted': true,
        'agentId': 'ship',
        'activeChatSessionId': 'navigation',
        'agents': [
          for (final id in ['atlas', 'ship'])
            OxAgentSummary(id: id, name: id).toJson(),
        ],
        'chatSessions': [
          for (final (id, agent) in [
            ('navigation', 'ship'),
            ('observatory', 'atlas'),
          ])
            OxChatSessionMeta(
              id: id,
              title: id,
              agentId: agent,
              updatedAt: '',
            ).toJson(),
        ],
        'chatMessages': {
          for (final id in ['navigation', 'observatory'])
            id: [
              OxChatMessage(
                id: 'same-reply',
                turnId: 'turn',
                isUser: false,
                text: '$id 的回复',
              ).toJson(),
            ],
        },
      });
      final providers = OxAppProviders(persistence: storage)..restoreFromDisk();
      providers.upsertProvider(
        providers.providers.first.copyWith(userAdded: true),
      );
      final router = OxRouter();
      await tester.pumpWidget(
        OxApp(persistence: storage, providers: providers, router: router),
      );
      await tester.pumpAndSettle();
      final runtime = tester
          .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
          .runtime!;
      if (target == 'Provider') {
        router.openDeepLink('ox://settings/providers');
        await tester.pumpAndSettle();
        expect(find.byType(ProvidersPage), findsOneWidget);
        await tester.enterText(
          find.byType(TextField).first,
          'https://example.test/v1',
        );
      } else {
        await tester.tap(find.bySemanticsLabel(RegExp('会话标题：navigation')));
        await tester.pumpAndSettle();
        expect(find.text('重命名对话'), findsOneWidget);
        await tester.enterText(find.byType(EditableText).last, '航线草稿');
      }
      await tester.pump();
      event = {
        'agent': 'atlas',
        'session': 'observatory',
        'message': 'same-reply',
        'turn': 'turn',
        'action': 'open',
        'id': 'opening',
      };
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('actionAvailable'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(runtime.activeSessionId, 'navigation');
      expect(providers.currentAgentId, 'ship');
      if (target == 'Provider') {
        expect(find.text('https://example.test/v1'), findsWidgets);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃更改'));
      } else {
        expect(find.text('航线草稿'), findsOneWidget);
        await tester.tap(find.text(target));
      }
      await tester.pumpAndSettle();
      expect(runtime.activeSessionId, 'observatory');
      expect(providers.currentAgentId, 'atlas');
      expect(runtime.activeSession.title, 'observatory');
      expect(
        runtime.sessions.firstWhere((s) => s.id == 'navigation').title,
        target == '保存' ? '航线草稿' : 'navigation',
      );
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      providers.dispose();
    });
  }
}
