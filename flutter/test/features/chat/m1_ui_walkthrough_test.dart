import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

import 'reply_split_page_test.dart' show wrap;

OxChatRuntimeController _seeded(Directory dir, List<Map<String, dynamic>> rows) {
  final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
  disk.saveSync(<String, dynamic>{
    'chatSessions': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 's_long',
        'agentId': 'ox',
        'title': '长会话走查',
        'updatedAt': '2026-12-05T00:00:00.000Z',
      },
    ],
    'chatMessages': <String, dynamic>{'s_long': rows},
    'activeSession': 's_long',
  });
  final chat = OxChatRuntimeController(persistence: disk, seedInitialDemo: false);
  return chat;
}

void main() {
  test('上下文水位只在 75% 之后提示，未知窗口不提示', () {
    expect(contextPressureOf(740, 1000), isNull);
    expect(contextPressureOf(750, 1000)?.ratio, 0.75);
    expect(contextPressureOf(1200, 1000)?.ratio, greaterThan(0.9));
    expect(contextPressureOf(9000, null), isNull);
    expect(contextPressureOf(0, 8000), isNull);
  });

  testWidgets('归档长会话里点载入更早能接上前一页，输入区显示上下文与冷库规模', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('ox-ui-walk-');
    final rows = List<Map<String, dynamic>>.generate(
      200,
      (i) => <String, dynamic>{
        'id': 'm$i',
        'isUser': i.isEven,
        'text': '第 $i 条正文，用来把热窗撑到需要分页的长度 ${'x' * 40}',
      },
    );
    final chat = _seeded(dir, rows);
    addTearDown(() {
      chat.dispose();
      dir.deleteSync(recursive: true);
    });
    final session = chat.sessions.firstWhere((s) => s.id == 's_long');
    chat.organizeSessions([session], OxSessionAction.archive);
    chat.activeSessionId = 's_long';

    final cold = chat.olderHistoryCount('s_long');
    expect(cold, greaterThan(0), reason: '归档后应有一页以上的更早原文留在冷库');

    final app = OxAppProviders();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      wrap(ChatWorkbenchPage(providers: app, runtime: chat, showTopBar: false)),
    );
    await tester.pumpAndSettle();

    final coldOnScreen = chat.olderHistoryCount('s_long');
    expect(coldOnScreen, greaterThan(0));
    expect(
      find.textContaining('上下文已用'),
      findsNothing,
      reason: '没到水位就不该常驻一行横条',
    );

    // 直接滚到历史那一端（偏移 0）：列表会在触顶时自动接上一页。
    final beforeScroll = coldOnScreen;
    for (final element in find.byType(Scrollable).evaluate()) {
      final state = (element as StatefulElement).state as ScrollableState;
      final position = state.position;
      if (position.axis == Axis.vertical && position.hasContentDimensions) {
        position.jumpTo(0);
      }
    }
    await tester.pumpAndSettle();
    expect(
      chat.olderHistoryCount('s_long'),
      lessThan(beforeScroll),
      reason: '滚到更早一端后应接上冷库里的前一页',
    );
  });

  testWidgets('超长回复默认折叠，点展开全文后可收回', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('ox-ui-fold-');
    final long = List<String>.generate(
      120,
      (i) => '第 $i 段走查正文，检查折叠后不会把页面撑爆。',
    ).join('\n');
    final chat = _seeded(dir, <Map<String, dynamic>>[
      <String, dynamic>{'id': 'u0', 'isUser': true, 'text': '帮我写一段长文'},
      <String, dynamic>{'id': 'a0', 'isUser': false, 'text': long},
    ]);
    addTearDown(() {
      chat.dispose();
      dir.deleteSync(recursive: true);
    });
    final app = OxAppProviders();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      wrap(ChatWorkbenchPage(providers: app, runtime: chat, showTopBar: false)),
    );
    await tester.pumpAndSettle();

    final open = find.text('展开全文');
    expect(open, findsOneWidget, reason: '超长回复应先折叠');
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('展开全文'), findsOneWidget);
  });
}
