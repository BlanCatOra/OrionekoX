import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('在聊天中选用 Skill 正文或选区，仅更新正在编辑的草稿', (tester) async {
    final root = Directory.systemTemp.createTempSync('ox-skill-draft-');
    final storage = OxPersistenceService(filePath: '${root.path}/state.json');
    storage.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(() {
      providers.dispose();
      root.deleteSync(recursive: true);
    });
    const note = OxSkillEntry(
      name: 'field-notes',
      source: OxSkillSource.user,
      description: '整理观察笔记',
      body: '先记录天气。\n再列出观察位置。',
    );
    providers.skillStore.upsert(note);
    providers.skillStore.upsert(
      const OxSkillEntry(name: 'legacy-skill', source: OxSkillSource.local),
    );
    providers.skillStore.upsert(
      const OxSkillEntry(
        name: 'archived-skill',
        source: OxSkillSource.user,
        body: '存档说明',
        enabled: false,
      ),
    );
    await tester.pumpWidget(OxApp(persistence: storage, providers: providers));
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final owner = runtime.activeSessionId;
    final messages = runtime.messages.length;
    await tester.enterText(find.byType(EditableText).last, '周六的野外记录');

    Future<void> open() async {
      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('聊天插件'));
      await tester.pumpAndSettle();
      expect(find.text('legacy-skill'), findsNothing);
      expect(find.text('archived-skill'), findsNothing);
      await tester.tap(find.text(note.name));
      await tester.pumpAndSettle();
    }

    await open();
    final preview = tester.widget<SelectableText>(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == note.body),
    );
    preview.onSelectionChanged!(
      TextSelection(
        baseOffset: note.body.indexOf('再'),
        extentOffset: note.body.length,
      ),
      SelectionChangedCause.longPress,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('将选区加入草稿'));
    await tester.pumpAndSettle();
    expect(find.text('周六的野外记录\n\n再列出观察位置。'), findsOneWidget);

    await open();
    providers.skillStore.setEnabled(note.name, false);
    await tester.tap(find.text('加入草稿'));
    await tester.pumpAndSettle();
    expect(runtime.currentDraft, '周六的野外记录\n\n再列出观察位置。');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    providers.skillStore.setEnabled(note.name, true);
    await open();
    await tester.tap(find.text('加入草稿'));
    await tester.pumpAndSettle();
    expect(
      storage.loadSync()['chatDrafts'][owner],
      '周六的野外记录\n\n再列出观察位置。\n\n${note.body}',
    );
    expect(runtime.messages.length, messages);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
