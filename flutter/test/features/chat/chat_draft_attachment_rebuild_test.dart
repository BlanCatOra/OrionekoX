import 'dart:io';

import 'package:flutter/services.dart' show TextEditingValue, TextSelection;
import 'package:flutter/widgets.dart' show debugOnRebuildDirtyWidget;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_music_invitation.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

const _draft = '路线已有记录。';
const _fileName = '步道记录.txt';
final _composer = find.byKey(const ValueKey('chat_composer'));
final _input = find.descendant(
  of: _composer,
  matching: find.byType(EditableText),
);
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _horizontalScroll = find.byWidgetPredicate(
  (widget) =>
      widget is SingleChildScrollView &&
      widget.scrollDirection == Axis.horizontal,
);

Finder _attachment(String name) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == '预览附件 $name',
);

Finder _previewButton(String name) => find
    .descendant(of: _attachment(name), matching: find.byType(InkWell))
    .first;

Finder _removeButton(String name) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == '移除附件 $name',
);

class _Fixture {
  const _Fixture(this.directory, this.providers, this.runtime, this.owner);

  final Directory directory;
  final OxAppProviders providers;
  final OxChatRuntimeController runtime;
  final OxChatSessionMeta owner;

  static Future<_Fixture> open(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final directory = Directory.systemTemp.createTempSync('ox-draft-items-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${directory.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(providers.dispose);
    await tester.pumpWidget(OxApp(providers: providers, persistence: disk));
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final owner = runtime.createSession('沿河步道');
    await tester.pumpAndSettle();
    return _Fixture(directory, providers, runtime, owner);
  }

  OxChatAttachment addFile(String name, {OxChatSessionMeta? session}) {
    final file = File('${directory.path}/$name')..writeAsStringSync('沿河巡查记录。');
    final attachment = OxChatAttachment.local(
      id: 'trail-notes',
      name: name,
      path: file.path,
      bytes: file.lengthSync(),
    );
    expect(
      runtime.addPendingAttachments([attachment], session: session ?? owner),
      isTrue,
    );
    return attachment;
  }
}

TextEditingController _editing(WidgetTester tester) =>
    tester.widget<EditableText>(_input).controller;

Future<void> _finish(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}

Color? _chipColor(WidgetTester tester, String name) {
  final chip = find.descendant(
    of: _attachment(name),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.constraints?.hasBoundedWidth == true &&
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).border != null,
    ),
  );
  return (tester.widget<Container>(chip).decoration! as BoxDecoration).color;
}

void main() {
  for (final compact in [false, true]) {
    final layout = compact ? '横屏键盘内嵌' : '竖屏独立行';
    testWidgets('$layout 输入和移动光标时复用待发附件栏', variant: _android, (tester) async {
      final fixture = await _Fixture.open(tester);
      final file = fixture.addFile(_fileName);
      if (compact) {
        tester.view.devicePixelRatio = 2.1;
        tester.view.physicalSize = const Size(1920, 864);
        tester.view.viewPadding = const FakeViewPadding(top: 61);
        tester.view.padding = const FakeViewPadding(top: 61);
      }
      await tester.pumpAndSettle();
      var draft = List.filled(16, _draft).join();
      await tester.enterText(_input, draft);
      if (compact) tester.view.viewInsets = const FakeViewPadding(bottom: 548);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(
        find.descendant(of: _composer, matching: _horizontalScroll),
        compact ? findsOneWidget : findsNothing,
      );

      final strip = find.ancestor(
        of: _attachment(file.name),
        matching: _horizontalScroll,
      );
      final stripElement = tester.element(strip);
      final previewElement = tester.element(_previewButton(file.name));
      final editorElement = tester.element(_input);
      var stripBuilds = 0;
      var previewBuilds = 0;
      var editorBuilds = 0;
      late final List<int> typing;
      late final List<int> caret;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        final widget = element.widget;
        if (widget case SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: final Row row,
        )) {
          if (row.children.any(
            (child) =>
                child is Semantics &&
                child.properties.label == '预览附件 ${file.name}',
          )) {
            stripBuilds++;
          }
        }
        if (identical(element, previewElement)) previewBuilds++;
        if (identical(element, editorElement)) editorBuilds++;
      };
      try {
        for (var index = 0; index < 15; index++) {
          draft += '第 $index 段。';
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: draft,
              selection: TextSelection.collapsed(offset: draft.length),
            ),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        typing = [stripBuilds, previewBuilds];
        final editorTyping = editorBuilds;
        expect(_editing(tester).text, draft);
        expect(fixture.runtime.currentDraft, draft);
        final stripAfterTyping = tester.element(strip);
        final previewAfterTyping = tester.element(_previewButton(file.name));

        for (var offset = 1; offset <= 15; offset++) {
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: draft,
              selection: TextSelection.collapsed(offset: offset),
            ),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        caret = [stripBuilds - typing[0], previewBuilds - typing[1]];
        final editorCaret = editorBuilds - editorTyping;
        debugPrint(
          '$layout 待发附件重建（滚动行、预览按钮） '
          '输入 15 次 $typing，移动光标 15 次 $caret，'
          '编辑器重建 $editorTyping/$editorCaret',
        );
        expect(
          _editing(tester).selection,
          const TextSelection.collapsed(offset: 15),
        );
        expect(fixture.runtime.currentDraft, draft);
        expect(stripAfterTyping, same(stripElement));
        expect(previewAfterTyping, same(previewElement));
        expect(tester.element(strip), same(stripElement));
        expect(tester.element(_previewButton(file.name)), same(previewElement));
        expect(editorTyping, greaterThanOrEqualTo(15));
        expect(editorCaret, greaterThanOrEqualTo(15));
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
      await _finish(tester);
      expect(typing, [0, 0]);
      expect(caret, [0, 0]);
    });
  }

  testWidgets('在会话间切换并更新同标识文件后，附件行使用当前预览与移除动作', (tester) async {
    final fixture = await _Fixture.open(tester);
    final original = fixture.addFile(_fileName);
    final other = fixture.runtime.createSession('北岸步道');
    final otherFile = fixture.addFile('北岸记录.txt', session: other);
    await tester.pumpAndSettle();
    expect(otherFile.id, original.id);
    expect(_attachment(otherFile.name), findsOneWidget);
    expect(_attachment(original.name), findsNothing);

    fixture.runtime.switchSession(fixture.owner.id);
    await tester.pumpAndSettle();
    expect(_attachment(otherFile.name), findsNothing);
    final oldPreview = tester
        .widget<InkWell>(_previewButton(original.name))
        .onTap!;
    final oldRemove = tester
        .widget<Semantics>(_removeButton(original.name))
        .properties
        .onTap!;
    const updatedText = '河岸西侧施工，请从北侧步道绕行再回到水边。';
    final updatedFile = File(original.path)..writeAsStringSync(updatedText);
    final updated = OxChatAttachment.local(
      id: original.id,
      name: '步道记录修订.txt',
      path: updatedFile.path,
      bytes: updatedFile.lengthSync(),
    );
    expect(updated.sizeLabel, isNot(original.sizeLabel));
    expect(
      fixture.runtime.addPendingAttachments([updated], session: fixture.owner),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(_attachment(original.name), findsNothing);
    expect(_attachment(updated.name), findsOneWidget);
    expect(
      find.descendant(
        of: _attachment(updated.name),
        matching: find.text(updated.sizeLabel),
      ),
      findsOneWidget,
    );

    oldPreview();
    oldRemove();
    await tester.pumpAndSettle();
    expect(find.text('附件预览 · ${original.name}'), findsNothing);
    expect(fixture.runtime.pendingAttachments, [same(updated)]);

    final preview = _previewButton(updated.name).hitTestable();
    expect(preview, findsOneWidget);
    await tester.tap(preview);
    await tester.pump();
    final content = find.text(updatedText);
    for (
      var attempt = 0;
      attempt < 40 && content.evaluate().isEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('附件预览 · ${updated.name}'), findsOneWidget);
    expect(content, findsOneWidget);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final remove = _removeButton(updated.name).hitTestable();
    expect(remove, findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(fixture.runtime.pendingAttachments, isEmpty);
    expect(_attachment(updated.name), findsNothing);
    fixture.runtime.switchSession(other.id);
    await tester.pumpAndSettle();
    expect(fixture.runtime.pendingAttachments, [same(otherFile)]);
    expect(_attachment(otherFile.name), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('待发附件随系统字号、窄窗和配色更新', (tester) async {
    final fixture = await _Fixture.open(tester);
    fixture.providers.themeController.setBrightnessMode(OxBrightnessMode.light);
    tester.view.physicalSize = const Size(360, 900);
    final attachment = fixture.addFile('沿河步道巡查和施工绕行规划讨论记录-补充稿.txt');
    await tester.pumpAndSettle();
    final chip = _attachment(attachment.name);
    final initialWidth = tester.getSize(chip).width;
    final lightColor = _chipColor(tester, attachment.name);
    expect(
      lightColor,
      OxThemeScope.of(tester.element(chip)).colors.surfaceElevated,
    );

    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    await tester.pumpAndSettle();
    final enlargedWidth = tester.getSize(chip).width;
    expect(enlargedWidth, greaterThan(initialWidth));
    tester.view.physicalSize = const Size(320, 900);
    await tester.pumpAndSettle();
    expect(tester.getSize(chip).width, lessThan(enlargedWidth));

    fixture.providers.themeController.setBrightnessMode(OxBrightnessMode.dark);
    await tester.pumpAndSettle();
    final dark = OxThemeScope.of(tester.element(chip));
    expect(dark.brightness, Brightness.dark);
    expect(dark.colors.surfaceElevated, isNot(lightColor));
    expect(_chipColor(tester, attachment.name), dark.colors.surfaceElevated);
    expect(_removeButton(attachment.name).hitTestable(), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('共享邀请增删和替换会刷新附件栏，保留编辑值', (tester) async {
    final fixture = await _Fixture.open(tester);
    await tester.enterText(_input, _draft);
    await tester.pumpAndSettle();
    final initial = _editing(tester).value;
    final page = tester.state<ChatWorkbenchPageState>(
      find.byType(ChatWorkbenchPage),
    );
    final first = OxMusicInvitation.fromShare(
      'https://st.music.163.com/listen-together/share/?roomId=walk-a&inviterId=7',
    )!;
    final second = OxMusicInvitation.fromShare(
      'https://st.music.163.com/listen-together/share/?roomId=walk-b&inviterId=7',
    )!;
    final remove = _removeButton(OxMusicInvitation.title);
    expect(remove, findsNothing);

    fixture.runtime.saveDraft(
      OxMusicInvitation.composeMessage(_draft, [first]),
    );
    page.refreshSharedDraft(fixture.owner.id);
    await tester.pumpAndSettle();
    expect(_editing(tester).value, initial);
    expect(remove.hitTestable(), findsOneWidget);
    final oldRemove = tester.widget<Semantics>(remove).properties.onTap!;

    final secondDraft = OxMusicInvitation.composeMessage(_draft, [second]);
    fixture.runtime.saveDraft(secondDraft);
    page.refreshSharedDraft(fixture.owner.id);
    await tester.pumpAndSettle();
    expect(_editing(tester).value, initial);
    oldRemove();
    expect(fixture.runtime.currentDraft, secondDraft);
    await tester.tap(remove.hitTestable());
    await tester.pumpAndSettle();
    expect(remove, findsNothing);
    expect(_editing(tester).value, initial);
    expect(fixture.runtime.currentDraft, _draft);
    await _finish(tester);
  });
}
