import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_list_page.dart';

OxChatRuntimeController openChat(
  OxPersistenceService disk,
  OxAppProviders providers,
) {
  final runtime = OxChatRuntimeController(
    persistence: disk,
    appProviders: providers,
    seedInitialDemo: false,
    seedCardGreeting: false,
    resumeHarness: false,
  );
  addTearDown(runtime.dispose);
  return runtime;
}

void main() {
  final targets = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.linux,
  });

  testWidgets('正文扫描期间可打开标题命中，结果追加后可直接打开原消息', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = defaultTargetPlatform == TargetPlatform.android
        ? const Size(390, 844)
        : const Size(820, 700);
    addTearDown(tester.view.reset);
    final temp = Directory.systemTemp.createTempSync('ox-history-scan-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${temp.path}/state.json');
    final providers = OxAppProviders(persistence: disk);
    addTearDown(providers.dispose);
    final chat = openChat(disk, providers);
    final title = chat.createSession(
      '库房标识 amber-key',
      agentId: chat.activeSession.agentId,
    );
    chat.messages.add(
      OxChatMessage(id: 'bulk', isUser: true, text: '盘' * 52000),
    );
    final body = chat.createSession('原始记录', agentId: title.agentId);
    chat.messages.addAll([
      OxChatMessage(
        id: 'mixed-hit',
        isUser: false,
        text: '本月范围 amber-key 待分析。',
      ),
      OxChatMessage(
        id: 'body-only-hit',
        isUser: false,
        text: '另一批范围 copper-key 待分析。',
      ),
    ]);
    final opened = <(String, String)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: SessionListPage(
            providers: providers,
            runtime: chat,
            onOpenSearchResult: (target) {
              opened.add((target.sessionId, target.messageId));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(EditableText);
    final searching = find.text('正在搜索正文…');
    final titleRow = find.byKey(ValueKey<(String, String?)>((title.id, null)));
    Finder bodyRow(String id) =>
        find.byKey(ValueKey<(String, String?)>((body.id, id)));

    Future<void> awaitHit(Finder target) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (target.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(target, findsOneWidget);
    }

    await tester.enterText(field, 'amber-key');
    await tester.pump();
    expect(titleRow.hitTestable(), findsOneWidget);
    expect(bodyRow('mixed-hit'), findsNothing);
    expect(searching, findsOneWidget);
    expect(
      tester.getSemantics(searching),
      matchesSemantics(label: '正在搜索正文…', isLiveRegion: true),
    );
    await tester.tap(titleRow);
    expect(opened, [(title.id, '')]);
    await awaitHit(bodyRow('mixed-hit'));
    expect(searching, findsNothing);
    expect(find.text('2 条结果'), findsOneWidget);
    await tester.tap(bodyRow('mixed-hit'));
    expect(opened.last, (body.id, 'mixed-hit'));

    await tester.enterText(field, 'copper-key');
    await tester.pump();
    expect(titleRow, findsNothing);
    expect(bodyRow('body-only-hit'), findsNothing);
    expect(searching, findsOneWidget);
    await awaitHit(bodyRow('body-only-hit'));
    expect(searching, findsNothing);
    await tester.tap(bodyRow('body-only-hit'));
    expect(opened.last, (body.id, 'body-only-hit'));
    expect(tester.takeException(), isNull);
  }, variant: targets);
}
