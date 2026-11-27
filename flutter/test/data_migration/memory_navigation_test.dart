import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/main.dart';

void main() {
  const short = OxMemoryRecord(
    id: 'shelf',
    agentId: 'library',
    layer: OxMemoryLayer.l1,
    content: '书架编号',
  );
  const target = OxMemoryRecord(
    id: 'shelf',
    agentId: 'library',
    layer: OxMemoryLayer.l2,
    content: 'cedar 书架上的蓝色画册',
    sourceSession: 'reading',
    sourceTurnId: 'page',
  );
  const other = OxMemoryRecord(
    id: 'shelf',
    agentId: 'garden',
    layer: OxMemoryLayer.l2,
    content: 'cedar 幼苗',
    sourceSession: 'planting',
    sourceTurnId: 'page',
  );

  Future<OxRouter> open(WidgetTester tester, String link) async {
    final directory = Directory.systemTemp.createTempSync('ox-memory-link-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final persistence = OxPersistenceService(
      filePath: '${directory.path}/state.json',
    );
    final library = OxMemoryStore();
    library.upsert(target.copyWith(content: '旧版书架笔记'));
    for (final record in [short, target, other]) {
      library.upsert(record);
    }
    persistence.saveSync({
      'onboardingCompleted': true,
      'agents': [
        for (final id in ['library', 'garden'])
          OxAgentSummary(id: id, name: id).toJson(),
      ],
      'agentId': 'library',
      'activeChatSessionId': 'reading',
      'chatSessions': [
        for (final (id, agent) in [
          ('reading', 'library'),
          ('planting', 'garden'),
        ])
          OxChatSessionMeta(
            id: id,
            title: id,
            agentId: agent,
            updatedAt: '',
          ).toJson(),
      ],
      'chatMessages': {
        for (final (id, text) in [('reading', '画册原文'), ('planting', '幼苗原文')])
          id: [
            OxChatMessage(
              id: 'page',
              isUser: true,
              text: text,
              timestampLabel: '',
            ).toJson(),
          ],
      },
      OxMemoryStore.backupKey: library.toJson(),
    });
    library.dispose();
    final router = OxRouter()..openDeepLink(link);
    addTearDown(router.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 880);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OxApp(persistence: persistence, router: router));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('搜索一条记忆后打开对应层级、版本及来源对话', (tester) async {
    final router = await open(tester, 'ox://search');
    await tester.tap(find.text('记忆').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'cedar');
    await tester.pumpAndSettle();
    final hit = find.textContaining('蓝色画册', findRichText: true);
    expect(hit, findsOneWidget);
    await tester.tap(hit);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    expect(router.activeSubEntry?.params, {'agent': 'library', 'layer': 'L2'});
    expect(find.text(target.content), findsOneWidget);
    expect(find.text(short.content), findsNothing);
    expect(find.text('画册原文'), findsOneWidget);
    expect(find.text('幼苗原文'), findsNothing);
    await tester.ensureVisible(find.text('查看版本'));
    await tester.tap(find.text('查看版本'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    expect(find.text('记忆版本'), findsOneWidget);
    expect(find.text('旧版书架笔记'), findsOneWidget);
    expect(find.text(other.content), findsNothing);
    expect(find.text(target.content), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'cedar',
    );
    await tester.tap(hit);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('定位来源消息'));
    await tester.tap(find.text('定位来源消息'));
    await tester.pumpAndSettle();
    expect(router.tab, OxMainTab.chat);
    expect(find.text('画册原文', findRichText: true), findsWidgets);
    expect(find.text('幼苗原文', findRichText: true), findsNothing);
  });

  testWidgets('旧链接遇到同名记录可选择，删除或其他 Agent 的链接显示空态', (tester) async {
    final router = await open(tester, 'ox://memory/shelf');
    expect(find.text(short.content), findsOneWidget);
    expect(find.text(target.content), findsOneWidget);
    expect(find.text(other.content), findsNothing);
    await tester.tap(find.text(target.content));
    await tester.pumpAndSettle();
    expect(find.text('画册原文'), findsOneWidget);
    for (final uri in [
      'ox://memory/removed',
      'ox://memory/shelf?agent=garden&layer=L2',
    ]) {
      router.openDeepLink(uri);
      await tester.pumpAndSettle();
      expect(find.textContaining('可能已被删除'), findsOneWidget);
      expect(find.text(short.content), findsNothing);
      expect(find.text(target.content), findsNothing);
      expect(find.text(other.content), findsNothing);
    }
  });
}
