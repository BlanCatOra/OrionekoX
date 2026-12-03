import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('草稿按可见字符计数，保存边界保留完整字符', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-draft-text-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final router = OxRouter();
    addTearDown(router.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(411, 850);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OxApp(router: router, persistence: disk));
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byKey(const ValueKey('chat_composer')),
      matching: find.byType(EditableText),
    );
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    for (final glyph in ['a', '文', '🙂', 'e\u0301', '👨‍👩‍👧‍👦']) {
      await tester.enterText(input, '  ${glyph * 120}  ');
      await tester.pump();
      expect(find.text('120 字'), findsNothing);
      await tester.enterText(input, '  ${glyph * 121}  ');
      await tester.pump();
      expect(find.text('121 字'), findsOneWidget);
    }
    final prefix = 'a' * 7999;
    const family = '👨‍👩‍👧‍👦';
    await tester.enterText(input, '$prefix$family');
    await tester.pump();
    expect(find.text('8000 字 · 超出本机草稿保存上限'), findsOneWidget);
    expect(
      tester.widget<EditableText>(input).controller.text,
      '$prefix$family',
    );
    runtime.flushDraftNow();
    expect(runtime.currentDraft, prefix);
    await tester.enterText(input, '${'a' * 7998}🙂x');
    await tester.pump();
    runtime.flushDraftNow();
    expect(runtime.currentDraft, '${'a' * 7998}🙂');
    await tester.enterText(input, '短文');
    await tester.pump();
    expect(find.textContaining('草稿保存上限'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
