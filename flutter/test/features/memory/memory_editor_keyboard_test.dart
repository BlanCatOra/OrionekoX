import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/main.dart';

import 'memory_editor_finders.dart';

const _frame = Duration(milliseconds: 16);
const _keyboardFrames = [36.0, 80.0, 121.0, 164.0, 204.0, 230.0, 260.0];

Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is OxButton && widget.label == label,
);

Finder get _editor =>
    find.descendant(of: memoryEditorBody, matching: find.byType(EditableText));

Finder get _scroll => find.ancestor(
  of: memoryEditorBody,
  matching: find.byType(SingleChildScrollView),
);

void _setInset(WidgetTester tester, double bottom) {
  tester.view.viewInsets = FakeViewPadding(bottom: bottom);
  tester.view.padding = FakeViewPadding(top: 24, bottom: bottom == 0 ? 24 : 0);
}

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<({OxAppProviders providers, OxPersistenceService persistence})>
_openMemoryEditor(
  WidgetTester tester, {
  OxMemoryRecord? existing,
  double scale = 1,
  Size size = const Size(844, 390),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  _setInset(tester, 0);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final directory = Directory.systemTemp.createTempSync('ox-memory-keyboard-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final persistence = OxPersistenceService(
    filePath: '${directory.path}/state.json',
  );
  persistence.saveSync({'onboardingCompleted': true});
  final providers = OxAppProviders(persistence: persistence);
  final router = OxRouter();
  addTearDown(providers.dispose);
  addTearDown(router.dispose);
  if (existing != null) providers.memoryStore.upsert(existing);

  await tester.pumpWidget(
    OxApp(router: router, providers: providers, persistence: persistence),
  );
  await tester.pumpAndSettle();
  router.openDeepLink('ox://settings/memory_workbench');
  await tester.pumpAndSettle();
  final entry = existing == null ? _button('新增') : find.text(existing.content);
  await tester.ensureVisible(entry);
  await tester.pumpAndSettle();
  await _tapVisible(tester, entry);
  return (providers: providers, persistence: persistence);
}

Future<void> _resizeKeyboard(
  WidgetTester tester,
  Iterable<double> insets,
  EditableTextState editor,
  TextEditingValue draft,
) async {
  final viewHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  for (final inset in insets) {
    _setInset(tester, inset);
    await tester.pump(_frame);
    expect(tester.takeException(), isNull, reason: '键盘高度 $inset');
    expect(tester.state<EditableTextState>(_editor), same(editor));
    expect(editor.widget.focusNode.hasFocus, isTrue);
    expect(editor.widget.controller.value, draft);
    final viewport = tester.getRect(_scroll);
    expect(viewport.height, greaterThan(0));
    expect(viewport.bottom, lessThanOrEqualTo(viewHeight - inset));
    final render = editor.renderEditable;
    final caret = render.localToGlobal(
      render.getLocalRectForCaret(draft.selection.extent).center,
    );
    expect(viewport.contains(caret), isTrue, reason: '键盘高度 $inset 的光标');
    final inputPoint = viewport.intersect(tester.getRect(_editor)).center;
    final hit = tester.hitTestOnBinding(inputPoint);
    expect(
      hit.path.map((entry) => entry.target),
      contains(tester.renderObject(_editor)),
      reason: '键盘高度 $inset 的正文触摸区域',
    );
  }
}

Future<void> _dragToSave(WidgetTester tester) async {
  final save = _button('保存');
  expect(save.hitTestable(), findsNothing);
  final initial = tester.getTopLeft(save).dy;
  for (var attempt = 0; attempt < 8; attempt++) {
    final viewport = tester.getRect(_scroll);
    if (save.hitTestable().tryEvaluate() &&
        tester.getRect(save).bottom <= viewport.bottom) {
      break;
    }
    await tester.dragFrom(
      Offset(viewport.right - 4, viewport.bottom - 12),
      const Offset(0, -64),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }
  expect(tester.getTopLeft(save).dy, lessThan(initial));
  expect(
    tester.getRect(save).bottom,
    lessThanOrEqualTo(tester.getRect(_scroll).bottom),
  );
  expect(save.hitTestable(), findsOneWidget);
  expect(tester.widget<EditableText>(_editor).focusNode.hasFocus, isTrue);
  expect(tester.testTextInput.isVisible, isTrue);
}

FocusNode _buttonFocus(WidgetTester tester, Finder button) => Focus.of(
  tester.element(find.descendant(of: button, matching: find.byType(GestureDetector))),
);

void main() {
  for (final editing in [false, true]) {
    final title = editing ? '编辑记忆' : '新增记忆';
    final scale = editing ? 1.6 : 1.0;
    testWidgets('$title 在横屏键盘开合时保留输入并可滑动保存（字号 $scale）', (tester) async {
      const existing = OxMemoryRecord(
        id: 'shelf',
        agentId: 'ox',
        layer: OxMemoryLayer.l2,
        content: '书架编号',
        sourceSession: '目录',
      );
      final (:persistence, providers: _) = await _openMemoryEditor(
        tester,
        existing: editing ? existing : null,
        scale: scale,
      );

      final heading = find.text(title);
      final save = _button('保存');
      expect(heading.hitTestable(), findsOneWidget);
      expect(save.hitTestable(), findsOneWidget);
      expect(find.ancestor(of: save, matching: _scroll), findsNothing);
      expect(find.ancestor(of: heading, matching: _scroll), findsNothing);

      await tester.ensureVisible(memoryEditorBody);
      await tester.pumpAndSettle();
      await _tapVisible(tester, _editor);
      final editor = tester.state<EditableTextState>(_editor);
      final value = editing ? '书架编号已核对\n第二层\n海岸地图' : '归档海岸地图';
      final draft = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
        composing: TextRange(start: value.length - 2, end: value.length),
      );
      tester.testTextInput.updateEditingValue(draft);
      await tester.pumpAndSettle();

      await _resizeKeyboard(tester, _keyboardFrames, editor, draft);
      expect(find.ancestor(of: save, matching: _scroll), findsOneWidget);
      expect(find.ancestor(of: heading, matching: _scroll), findsOneWidget);
      await _resizeKeyboard(
        tester,
        [..._keyboardFrames.reversed.skip(1), 0],
        editor,
        draft,
      );
      expect(heading.hitTestable(), findsOneWidget);
      expect(save.hitTestable(), findsOneWidget);
      expect(find.ancestor(of: save, matching: _scroll), findsNothing);

      await _resizeKeyboard(tester, _keyboardFrames, editor, draft);
      final finalized = draft.copyWith(composing: TextRange.empty);
      tester.testTextInput.updateEditingValue(finalized);
      await tester.pumpAndSettle();
      expect(editor.widget.controller.value, finalized);
      await _dragToSave(tester);
      await tester.tap(save);
      _setInset(tester, 0);
      await tester.pumpAndSettle();
      expect(heading, findsNothing);
      expect(tester.takeException(), isNull);

      final restored = OxMemoryStore.withStateFile(
        persistence.filePath,
        persistence.loadSync,
      );
      addTearDown(restored.dispose);
      final saved = restored.recordsOf('ox').single;
      expect(saved.content, value);
      expect(restored.search('ox', '海岸地图').single.id, saved.id);
      if (editing) {
        expect(saved.id, existing.id);
        expect(saved.history.single.content, existing.content);
        expect(saved.sourceSession, existing.sourceSession);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final (size, scale, inset) in [
    (const Size(844, 390), 1.0, 260.0),
    (const Size(380, 570), 2.0, 350.0),
  ]) {
    testWidgets('紧凑布局同时显示空正文提示和完整保存按钮（$size，字号 $scale）', (
      tester,
    ) async {
      final (:providers, persistence: _) = await _openMemoryEditor(
        tester,
        scale: scale,
        size: size,
      );
      final save = _button('保存');
      final close = find.byWidgetPredicate(
        (widget) => widget is OxIconButton && widget.semanticLabel == '关闭面板',
      );
      final closeFocus = _buttonFocus(tester, close);
      final saveFocus = _buttonFocus(tester, save);
      final feedback = find.text('请输入记忆内容。');
      await tester.ensureVisible(memoryEditorBody);
      await tester.pumpAndSettle();
      await _tapVisible(tester, _editor);
      final editor = tester.state<EditableTextState>(_editor);
      const blankDraft = TextEditingValue(
        text: '   ',
        selection: TextSelection.collapsed(offset: 3),
      );
      tester.testTextInput.updateEditingValue(blankDraft);
      await tester.pumpAndSettle();
      await _resizeKeyboard(tester, [inset], editor, blankDraft);
      await _dragToSave(tester);

      await _tapVisible(tester, save);
      expect(feedback, findsOneWidget);
      expect(feedback.hitTestable(), findsOneWidget);
      expect(save.hitTestable(), findsOneWidget);
      final viewport = tester.getRect(_scroll);
      final feedbackBounds = tester.getRect(feedback);
      final saveBounds = tester.getRect(save);
      expect(feedbackBounds.top, greaterThanOrEqualTo(viewport.top));
      expect(feedbackBounds.bottom, lessThan(saveBounds.top));
      expect(saveBounds.bottom, closeTo(viewport.bottom, 0.01));
      expect(editor.widget.controller.value, blankDraft);
      expect(editor.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(providers.memoryStore.recordsOf('ox'), isEmpty);

      expect(_buttonFocus(tester, save), same(saveFocus));
      saveFocus.requestFocus();
      await tester.pump();
      expect(saveFocus.hasPrimaryFocus, isTrue);
      _setInset(tester, 0);
      await tester.pumpAndSettle();
      expect(find.ancestor(of: save, matching: _scroll), findsNothing);
      expect(_buttonFocus(tester, save), same(saveFocus));
      expect(saveFocus.hasPrimaryFocus, isTrue);
      expect(
        find.descendant(of: memoryEditorBody, matching: feedback),
        findsOneWidget,
      );

      closeFocus.requestFocus();
      await tester.pump();
      expect(closeFocus.hasPrimaryFocus, isTrue);
      _setInset(tester, inset);
      await tester.pumpAndSettle();
      expect(find.ancestor(of: close, matching: _scroll), findsOneWidget);
      expect(_buttonFocus(tester, close), same(closeFocus));
      expect(closeFocus.hasPrimaryFocus, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
