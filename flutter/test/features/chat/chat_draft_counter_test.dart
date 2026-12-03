import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('草稿按可见字符计数，旧保存边界两侧的文字均可冷开恢复', (tester) async {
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
    final combined = '$prefix$family';
    await tester.enterText(input, combined);
    await tester.pump();
    expect(find.text('8000 字'), findsOneWidget);
    expect(
      tester.widget<EditableText>(input).controller.text == combined,
      isTrue,
      reason: '编辑器保留位于旧边界的家庭表情',
    );
    runtime.flushDraftNow();
    final reopened = OxPersistenceService(filePath: disk.filePath);
    final session = runtime.activeSessionId;
    expect(
      reopened.loadSync()['chatDrafts'][session] == combined,
      isTrue,
      reason: '重新读盘后完整恢复家庭表情',
    );
    final afterBoundary = '${'a' * 7998}🙂x';
    await tester.enterText(input, afterBoundary);
    await tester.pump();
    expect(find.text('8000 字'), findsOneWidget);
    expect(
      runtime.currentDraft == afterBoundary,
      isTrue,
      reason: '单表情之后的尾字仍在当前草稿',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      OxApp(persistence: OxPersistenceService(filePath: disk.filePath)),
    );
    await tester.pumpAndSettle();
    expect(find.text('8000 字'), findsOneWidget);
    expect(
      tester.widget<EditableText>(input).controller.text == afterBoundary,
      isTrue,
      reason: '冷开后恢复表情及其后面的尾字',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
