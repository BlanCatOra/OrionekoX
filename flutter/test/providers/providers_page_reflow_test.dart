import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/main.dart';

const _frame = Duration(milliseconds: 16);

Finder _button(String label) => find.widgetWithText(OxButton, label);

Finder _input(String label) => find.descendant(
  of: find.widgetWithText(OxTextField, label),
  matching: find.byType(EditableText),
);

Finder _toggle(String label) => find.byWidgetPredicate(
  (widget) => widget is OxSwitch && widget.semanticLabel == '自定义 $label',
);

Finder get _providerSelect => find.byWidgetPredicate(
  (widget) => widget is OxSelectField && widget.label == 'Provider',
);

Finder get _providerSearch => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is OxTextField && widget.hint == '搜索 Provider',
  ),
  matching: find.byType(EditableText),
);

Future<void> _showProviderPicker(WidgetTester tester) async {
  await tester.tap(_button('添加 Provider'));
  await tester.pumpAndSettle();
  await tester.tap(_providerSelect);
  await tester.pumpAndSettle();
}

void _setInsets(WidgetTester tester, double bottom) {
  tester.view.viewInsets = FakeViewPadding(bottom: bottom);
  tester.view.padding = FakeViewPadding(top: 24, bottom: bottom == 0 ? 24 : 0);
}

Future<void> _openProviders(
  WidgetTester tester,
  Size size, {
  double scale = 1,
  bool reduced = false,
  bool configured = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  _setInsets(tester, 0);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reduced);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final directory = Directory.systemTemp.createTempSync('providers_reflow_');
  addTearDown(() => directory.deleteSync(recursive: true));
  final router = OxRouter();
  final store = OxAppProviders();
  addTearDown(router.dispose);
  addTearDown(store.dispose);
  if (configured) {
    store.upsertProvider(
      const OxProviderConfig(
        id: 'fixture',
        name: '测试 Provider',
        endpoint: 'https://example.invalid/v1',
        models: ['fixture-model'],
        selectedModel: 'fixture-model',
        isCustom: true,
        userAdded: true,
      ),
    );
    store.setActiveProvider('fixture');
  }
  await tester.pumpWidget(
    OxApp(
      router: router,
      providers: store,
      persistence: OxPersistenceService(
        filePath: '${directory.path}${Platform.pathSeparator}state.json',
      ),
    ),
  );
  await tester.pumpAndSettle();
  router.openDeepLink('ox://providers');
  await tester.pumpAndSettle();
}

void main() {
  for (final (size, scale, inset) in [
    (const Size(844, 390), 1.0, 230.0),
    (const Size(844, 390), 1.0, 260.0),
    (const Size(380, 570), 2.0, 350.0),
  ]) {
    testWidgets('键盘升降时保留搜索，打开键盘也可选择 Provider $size / $inset', (tester) async {
      await _openProviders(tester, size, scale: scale);
      await _showProviderPicker(tester);
      final search = _providerSearch;
      final results = find.byType(CustomScrollView);
      final viewport = find.descendant(
        of: results,
        matching: find.byType(Scrollable),
      );
      await tester.drag(results, const Offset(0, -140));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(viewport).position.pixels,
        greaterThan(0),
      );
      await tester.tap(search);
      await tester.pumpAndSettle();
      final state = tester.state<EditableTextState>(search);
      const draft = TextEditingValue(
        text: 'dEePsEeK',
        selection: TextSelection(baseOffset: 2, extentOffset: 6),
      );
      for (final (i, step) in [
        ...List.generate(8, (i) => i + 1),
        ...List.generate(8, (i) => 7 - i),
        8,
      ].indexed) {
        _setInsets(tester, inset * step / 8);
        if (i == 2) tester.testTextInput.updateEditingValue(draft);
        await tester.pump(_frame);
        await tester.pump(_frame);
        expect(tester.state<EditableTextState>(search), same(state));
        expect(state.widget.focusNode.hasFocus, isTrue);
        expect(search.hitTestable(), findsOneWidget, reason: '键盘档位 $step');
        if (i >= 2) expect(state.widget.controller.value, draft);
        expect(tester.takeException(), isNull);
      }
      final choice = find.widgetWithText(OxListTile, 'DeepSeek');
      for (
        var drag = 0;
        drag < 3 && choice.hitTestable().evaluate().isEmpty;
        drag++
      ) {
        await tester.drag(results, const Offset(0, -75));
        await tester.pumpAndSettle();
      }
      expect(choice.hitTestable(), findsOneWidget);
      await tester.tap(choice);
      _setInsets(tester, 0);
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(
        find.descendant(of: _providerSelect, matching: find.text('DeepSeek')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('候选列表收起键盘时保留阅读位置，紧凑面板可由拖拽条关闭', (tester) async {
    await _openProviders(tester, const Size(844, 390));
    await _showProviderPicker(tester);
    await tester.tap(_providerSearch);
    _setInsets(tester, 260);
    await tester.pumpAndSettle();
    final list = find.byType(CustomScrollView);
    final controller = tester.widget<CustomScrollView>(list).controller!;
    for (var drag = 0; drag < 3; drag++) {
      await tester.drag(list, const Offset(0, -62));
      await tester.pumpAndSettle();
    }
    expect(controller.offset, greaterThan(160));
    final visible = find.descendant(
      of: list,
      matching: find.byType(OxListTile),
    );
    final title = tester.widget<OxListTile>(visible.hitTestable().first).title;
    final anchor = find.widgetWithText(OxListTile, title);
    final relativeY = tester.getTopLeft(anchor).dy - tester.getTopLeft(list).dy;

    for (final inset in [235.0, 190.0, 135.0, 80.0, 0.0]) {
      _setInsets(tester, inset);
      await tester.pumpAndSettle();
      expect(anchor.hitTestable(), findsOneWidget, reason: '键盘占位 $inset');
      expect(
        tester.getTopLeft(anchor).dy - tester.getTopLeft(list).dy,
        closeTo(relativeY, 1),
      );
    }

    _setInsets(tester, 260);
    await tester.pumpAndSettle();
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    final handle = Offset(
      tester.getCenter(list).dx,
      tester.getTopLeft(list).dy + 2,
    );
    await tester.dragFrom(handle, const Offset(0, 104));
    _setInsets(tester, 0);
    await tester.pumpAndSettle();
    expect(_providerSearch, findsNothing);
    expect(_providerSelect.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (size, scale, inset) in [
    (const Size(360, 640), 2.0, 320.0),
    (const Size(844, 390), 1.0, 230.0),
    (const Size(844, 390), 1.0, 260.0),
    (const Size(380, 570), 2.0, 350.0),
  ]) {
    testWidgets('键盘逐帧变化时保留可编辑字段，并可滚动提交 $size / $scale / $inset', (
      tester,
    ) async {
      await _openProviders(tester, size, scale: scale);
      await tester.tap(_button('添加 Provider'));
      await tester.pumpAndSettle();
      final key = _input('API Key');
      final submit = _button('添加并启用');
      final body = find.ancestor(of: key, matching: find.byType(Scrollable));
      await tester.ensureVisible(key);
      await tester.pumpAndSettle();
      await tester.tap(key);
      await tester.pump();
      final state = tester.state<EditableTextState>(key);
      const draft = TextEditingValue(
        text: 'fixture-key',
        selection: TextSelection.collapsed(offset: 4),
      );
      tester.testTextInput.updateEditingValue(draft);
      await tester.pumpAndSettle();
      for (final step in [
        for (var step = 1; step <= 12; step++) step,
        for (var step = 11; step >= 0; step--) step,
      ]) {
        final keyboard = inset * step / 12;
        _setInsets(tester, keyboard);
        await tester.pump(_frame);
        final field = tester.widget<EditableText>(key);
        expect(tester.state(key), same(state));
        expect(field.focusNode.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(field.controller.value, draft);
        expect(
          MediaQuery.textScalerOf(tester.element(key)).scale(10),
          10 * scale,
        );
        expect(key.hitTestable(), findsOneWidget, reason: '键盘高度 $keyboard');
        final viewport = tester.getRect(body);
        final editor = tester.getRect(key);
        expect(viewport.height, greaterThan(0));
        expect(editor.top, greaterThanOrEqualTo(viewport.top - 0.01));
        expect(editor.bottom, lessThanOrEqualTo(viewport.bottom + 0.01));
        expect(tester.takeException(), isNull);
      }

      _setInsets(tester, inset);
      await tester.pump(_frame);
      for (
        var drag = 0;
        drag < 4 && submit.hitTestable().evaluate().isEmpty;
        drag++
      ) {
        await tester.drag(body, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(submit.hitTestable(), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      final feedback = find.text('请选择或填写模型。');
      await tester.ensureVisible(feedback);
      await tester.pumpAndSettle();
      expect(feedback.hitTestable(), findsOneWidget);
      expect(tester.widget<EditableText>(key).controller.text, draft.text);

      final close = find.byWidgetPredicate(
        (widget) => widget is OxIconButton && widget.semanticLabel == '关闭面板',
      );
      await tester.ensureVisible(close);
      await tester.pumpAndSettle();
      expect(close.hitTestable(), findsOneWidget);
      if (find.ancestor(of: close, matching: body).evaluate().isNotEmpty) {
        final position = tester.state<ScrollableState>(body).position;
        final before = position.pixels;
        await tester.drag(close, const Offset(0, -70));
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(before));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('高度充足时标题和提交固定在表单滚动区两端', (tester) async {
    await _openProviders(tester, const Size(390, 720));
    await tester.tap(_button('添加 Provider'));
    await tester.pumpAndSettle();
    final close = find.byWidgetPredicate(
      (widget) => widget is OxIconButton && widget.semanticLabel == '关闭面板',
    );
    final submit = _button('添加并启用');
    final fields = find.ancestor(
      of: _input('API Key'),
      matching: find.byType(Scrollable),
    );
    final titleY = tester.getTopLeft(close).dy;
    final submitY = tester.getTopLeft(submit).dy;
    await tester.drag(fields, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(close).dy, titleY);
    expect(tester.getTopLeft(submit).dy, submitY);
    expect(submit.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('横屏使用键盘下一项后，首次输入 API Key 时连续可触达', (tester) async {
    await _openProviders(tester, const Size(844, 390));
    await tester.tap(_button('添加 Provider'));
    await tester.pumpAndSettle();
    final name = _input('名称');
    await tester.ensureVisible(name);
    await tester.tap(name);
    await tester.pumpAndSettle();
    _setInsets(tester, 260);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();

    final key = _input('API Key');
    final editor = tester.state<EditableTextState>(key);
    const draft = TextEditingValue(
      text: 'fixture-key',
      selection: TextSelection.collapsed(offset: 4),
    );
    expect(editor.widget.focusNode.hasFocus, isTrue);
    expect(key.hitTestable(), findsOneWidget);
    tester.testTextInput.updateEditingValue(draft);
    for (var step = 0; step <= 8; step++) {
      await tester.pump(step == 0 ? Duration.zero : _frame);
      expect(key.hitTestable(), findsOneWidget, reason: '${step * 16}ms');
      expect(tester.state(key), same(editor));
      expect(editor.widget.focusNode.hasFocus, isTrue);
      expect(editor.widget.controller.value, draft);
    }
    final selected = draft.copyWith(
      selection: const TextSelection(baseOffset: 2, extentOffset: 5),
    );
    tester.testTextInput.updateEditingValue(selected);
    await tester.pump(_frame);
    expect(editor.widget.controller.value, selected);
    expect(key.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('已有 Provider 保留键盘上方的编辑区，保存结果紧贴当前操作', (
    tester,
  ) async {
    await _openProviders(tester, const Size(844, 390), configured: true);
    final endpoint = _input('Base URL');
    await tester.ensureVisible(endpoint);
    await tester.pumpAndSettle();
    await tester.enterText(endpoint, 'https://example.invalid/next');
    await tester.pumpAndSettle();
    final editor = tester.state<EditableTextState>(endpoint);
    final body = find.ancestor(of: endpoint, matching: find.byType(Scrollable));
    for (final keyboard in [185.0, 205.0, 211.0, 214.0, 215.0, 260.0]) {
      _setInsets(tester, keyboard);
      await tester.pump(_frame);
      await tester.pump(_frame);
      expect(tester.state<EditableTextState>(endpoint), same(editor));
      expect(editor.widget.focusNode.hasFocus, isTrue);
      expect(endpoint.hitTestable(), findsOneWidget, reason: '键盘高度 $keyboard');
      expect(
        tester.getBottomLeft(endpoint).dy,
        lessThanOrEqualTo(tester.getBottomLeft(body).dy + 0.01),
      );
      expect(tester.takeException(), isNull);
    }

    _setInsets(tester, 0);
    await tester.pumpAndSettle();
    final advanced = find.text('协议与高级参数');
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    final temperature = _toggle('Temperature');
    await tester.ensureVisible(temperature);
    await tester.pumpAndSettle();
    await tester.tap(temperature);
    await tester.pumpAndSettle();
    final save = _button('保存');
    final position = tester.state<ScrollableState>(body).position;
    expect(position.pixels, greaterThan(0));
    await tester.tap(save);
    await tester.pumpAndSettle();
    final result = find.text('配置已保存');
    expect(result.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(result).dy, lessThan(tester.getTopLeft(save).dy));
    expect(position.pixels, greaterThan(0));
    await tester.ensureVisible(temperature);
    await tester.pumpAndSettle();
    await tester.tap(temperature);
    await tester.pumpAndSettle();
    expect(result, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final reduced in [false, true]) {
    testWidgets('参数开关保留状态且展开遵循减弱动效 $reduced', (tester) async {
      await _openProviders(
        tester,
        const Size(390, 720),
        reduced: reduced,
        configured: true,
      );
      final advanced = find.text('协议与高级参数');
      await tester.ensureVisible(advanced);
      await tester.tap(advanced);
      await tester.pumpAndSettle();
      final temperature = _toggle('Temperature');
      final topP = _toggle('Top P');
      await tester.ensureVisible(temperature);
      await tester.pumpAndSettle();
      Finder spring(Finder toggle) =>
          find.descendant(of: toggle, matching: find.byType(OxSpringSwitch));
      final thumb = find.descendant(
        of: spring(temperature),
        matching: find.byType(AnimatedContainer),
      );
      final temperatureState = tester.state(spring(temperature));
      final topPState = tester.state(spring(topP));
      final start = tester.getTopLeft(topP).dy;
      final thumbStart = tester.getCenter(thumb).dx;
      await tester.tap(temperature);
      await tester.pump();
      final first = tester.getTopLeft(topP).dy;
      final thumbFirst = tester.getCenter(thumb).dx;
      expect(tester.state(spring(temperature)), same(temperatureState));
      expect(tester.state(spring(topP)), same(topPState));
      await tester.pump(const Duration(milliseconds: 64));
      final intermediate = tester.getTopLeft(topP).dy;
      await tester.pumpAndSettle();
      final end = tester.getTopLeft(topP).dy;
      final thumbEnd = tester.getCenter(thumb).dx;
      expect(end, greaterThan(start));
      expect(thumbEnd, greaterThan(thumbStart));
      if (reduced) {
        expect(first, closeTo(end, 0.01));
        expect(thumbFirst, closeTo(thumbEnd, 0.01));
      } else {
        expect(first, closeTo(start, 0.01));
        expect(intermediate, allOf(greaterThan(start), lessThan(end)));
        expect(thumbFirst, closeTo(thumbStart, 0.01));
      }

      await tester.tap(temperature);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(topP).dy, closeTo(start, 0.01));
      expect(tester.state(spring(temperature)), same(temperatureState));
      await tester.tap(topP);
      await tester.pumpAndSettle();
      expect(tester.state(spring(topP)), same(topPState));
      expect(tester.widget<OxSwitch>(topP).value, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
