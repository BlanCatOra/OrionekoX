import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart'
    show OxToolContext;
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/desktop/desktop_browser_page.dart';
import 'package:orionekox/features/desktop/desktop_browser_split.dart';
import 'package:orionekox/main.dart';

const _pageAddress = 'http://127.0.0.1/focus-fixture';

class _PreviewBrowser extends OxDesktopBrowser {
  _PreviewBrowser() : super(Directory.systemTemp);

  final openings = <OxToolContext>[];
  final pageClicks = <Offset>[];
  final _preview = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAIElEQVR4nGN0KW9kwAaYsIoSIXFwQhd2CfuCMmrZgQkAPbQETBr7MykAAAAASUVORK5CYII=',
  );
  OxToolContext? _owner;
  OxBrowserTab _tab = (id: 'fixture-tab', title: '', url: 'about:blank');
  Size _viewport = Size.zero;

  @override
  OxToolContext? get scope => _owner;
  @override
  bool get ready => _owner != null;
  @override
  bool get inputFrameReady => ready && frames.value != null;
  @override
  Size get viewport => _viewport;
  @override
  OxBrowserTab get activeTab => _tab;
  @override
  List<OxBrowserTab> get tabs => [_tab];

  @override
  Future<void> open(OxToolContext scope) async {
    openings.add(scope);
    _owner = scope;
  }

  @override
  Future<void> setVisible(bool value) async {
    frames.value = value ? _preview : null;
  }

  @override
  Future<void> openUrl(String address) async {
    _tab = (id: _tab.id, title: '焦点测试页', url: address);
    notifyListeners();
  }

  @override
  Future<void> resize(Size size) async {
    _viewport = OxDesktopBrowser.fittedViewport(size);
    notifyListeners();
  }

  @override
  Future<void> userClick(Offset point) async => pageClicks.add(point);

  @override
  Future<void> close() async {
    _owner = null;
    await setVisible(false);
  }
}

class _DesktopProviders extends OxAppProviders {
  _DesktopProviders(this.desktopBrowser);

  @override
  final OxDesktopBrowser desktopBrowser;
}

final _pane = find.byType(DesktopBrowserPage);
final _composer = find.descendant(
  of: find.byKey(const ValueKey('chat_composer')),
  matching: find.byType(TextField),
);
final _address = find.descendant(of: _pane, matching: find.byType(TextField));
final _grip = find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == '浏览器大小',
);

Future<void> _mountShell(WidgetTester tester, _PreviewBrowser browser) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1120, 760);
  addTearDown(tester.view.reset);
  final providers = _DesktopProviders(browser);
  final router = OxRouter();
  addTearDown(browser.dispose);
  addTearDown(providers.dispose);
  addTearDown(router.dispose);
  await tester.pumpWidget(OxApp(router: router, providers: providers));
  await tester.pumpAndSettle();
}

Future<void> _openBrowser(WidgetTester tester) async {
  await tester.tap(
    find.bySemanticsLabel('更多操作'),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('浏览器'), kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
  expect(_pane, findsOneWidget);
}

Future<void> _hideBrowser(WidgetTester tester) async {
  await tester.tap(
    find.bySemanticsLabel('收起浏览器'),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
  expect(_pane, findsNothing);
}

Future<void> _resize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 130));
  await tester.pumpAndSettle();
}

void main() {
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);

  testWidgets('宽窗和覆盖式浏览器收起后继续编辑原草稿', (tester) async {
    final browser = _PreviewBrowser();
    await _mountShell(tester, browser);
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final composer = tester.widget<TextField>(_composer);
    final draftFocus = composer.focusNode!;
    final draft = composer.controller!;
    final owner = (
      agentId: chat.activeSession.agentId,
      sessionId: chat.activeSessionId,
    );
    const firstDraft = '海边草稿';
    const wideDraft = '海边甲稿';
    const finalDraft = '海乙甲稿';
    await tester.enterText(_composer, firstDraft);
    draft.selection = const TextSelection(baseOffset: 2, extentOffset: 3);
    await tester.pump();
    expect(draftFocus.hasPrimaryFocus, isTrue);

    await _openBrowser(tester);
    expect(tester.getSize(_grip).width, 12);
    await tester.tap(_address, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(
      tester.widget<TextField>(_address).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    expect(draftFocus.hasPrimaryFocus, isFalse);
    await _hideBrowser(tester);
    expect(draftFocus.hasPrimaryFocus, isTrue);
    expect(draft.text, firstDraft);
    expect(
      draft.selection,
      const TextSelection(baseOffset: 2, extentOffset: 3),
    );
    expect(tester.testTextInput.hasAnyClients, isTrue);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: wideDraft,
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pumpAndSettle();
    expect(chat.currentDraft, wideDraft);

    draft.selection = const TextSelection(baseOffset: 1, extentOffset: 2);
    await tester.pump();
    await _openBrowser(tester);
    final paneState = tester.state(_pane);
    await tester.enterText(_address, _pageAddress);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(browser.activeTab.url, _pageAddress);
    final activeTab = browser.activeTab;
    final pageImage = find.descendant(of: _pane, matching: find.byType(Image));
    await tester.tap(pageImage, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(browser.pageClicks, hasLength(1));
    final pageInput = find.descendant(
      of: _pane,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is EditableText && widget.cursorColor == Colors.transparent,
      ),
    );
    final pageFocus = tester.widget<EditableText>(pageInput).focusNode;
    expect(pageFocus.hasPrimaryFocus, isTrue);

    for (final viewport in [
      const Size(870, 650),
      const Size(870, 580),
      const Size(1120, 760),
      const Size(870, 580),
    ]) {
      await _resize(tester, viewport);
      if (viewport.width >= 880) {
        expect(tester.getSize(_grip).width, 12);
      } else if (viewport.height >= 600) {
        expect(tester.getSize(_grip).height, 12);
      } else {
        expect(_grip, findsNothing);
        expect(_composer.hitTestable(), findsNothing);
      }
      expect(tester.state(_pane), same(paneState));
      expect(browser.activeTab, activeTab);
      expect(pageFocus.hasPrimaryFocus, isTrue);
      expect(draftFocus.hasPrimaryFocus, isFalse);
    }
    expect(browser.openings, [owner, owner]);
    await _hideBrowser(tester);
    expect(draftFocus.hasPrimaryFocus, isTrue);
    expect(draft.text, wideDraft);
    expect(
      draft.selection,
      const TextSelection(baseOffset: 1, extentOffset: 2),
    );
    expect(tester.testTextInput.hasAnyClients, isTrue);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: finalDraft,
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(chat.currentDraft, finalDraft);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('收起浏览器保留新的可见焦点和各会话草稿', (tester) async {
    final browser = _PreviewBrowser();
    await _mountShell(tester, browser);
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final firstSession = chat.activeSessionId;
    final draftFocus = tester.widget<TextField>(_composer).focusNode!;
    await tester.enterText(_composer, '第一份草稿');
    await tester.pumpAndSettle();
    await _openBrowser(tester);

    final title = find.ancestor(
      of: find.text('OrionekoX'),
      matching: find.byType(InkWell),
    );
    final titleFocus = tester.widget<InkWell>(title).focusNode!;
    titleFocus.requestFocus();
    await tester.pump();
    expect(titleFocus.hasPrimaryFocus, isTrue);
    await _hideBrowser(tester);
    expect(titleFocus.hasPrimaryFocus, isTrue);
    expect(draftFocus.hasFocus, isFalse);

    draftFocus.requestFocus();
    await tester.pump();
    await _openBrowser(tester);
    final second = chat.createSession(
      '其他会话',
      agentId: chat.activeSession.agentId,
    );
    await tester.pumpAndSettle();
    expect(_pane, findsNothing);
    expect(chat.activeSessionId, second.id);
    expect(draftFocus.hasFocus, isFalse);
    expect(chat.currentDraft, isEmpty);

    await _openBrowser(tester);
    await tester.tap(_address, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(
      tester.widget<TextField>(_address).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    await _hideBrowser(tester);
    expect(draftFocus.hasFocus, isFalse);
    expect(chat.currentDraft, isEmpty);

    await _openBrowser(tester);
    await tester.enterText(_composer, '第二份草稿');
    await tester.pumpAndSettle();
    expect(draftFocus.hasPrimaryFocus, isTrue);
    await _hideBrowser(tester);
    expect(draftFocus.hasPrimaryFocus, isTrue);
    expect(chat.currentDraft, '第二份草稿');
    chat.switchSession(firstSession);
    await tester.pumpAndSettle();
    expect(chat.currentDraft, '第一份草稿');
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('横纵分隔柄报告当前比例、可达的下一档和调整边界', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const pane = ValueKey('browser-surface');
    final surface = find.byKey(pane);
    final gripSemantics = find.semantics.byLabel('浏览器大小');

    for (final side in [true, false]) {
      final viewport = side ? const Size(900, 620) : const Size(820, 600);
      tester.view.physicalSize = viewport;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopBrowserSplit(
              chat: const SizedBox.expand(),
              browser: const SizedBox.expand(key: pane),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final extent = (side ? viewport.width : viewport.height) - 12;
      final minimum = side ? 390.0 : 275.0;
      final maximum = side ? 468.0 : 328.0;
      final grow = side
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowDown;
      final shrink = side
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowUp;
      final gripSurface = find.descendant(
        of: _grip,
        matching: find.byType(MouseRegion),
      );
      final focus = Focus.of(tester.element(gripSurface));
      double pixels() =>
          side ? tester.getSize(surface).width : tester.getSize(surface).height;
      String value(double size) => '${(size * 100 / extent).round()}%';
      SemanticsData status() =>
          gripSemantics.evaluate().single.getSemanticsData();

      final initial = pixels();
      expect(status().value, side ? '45%' : '52%');
      expect(
        status().increasedValue,
        value((initial + 24).clamp(minimum, maximum)),
      );
      expect(
        status().decreasedValue,
        value((initial - 24).clamp(minimum, maximum)),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(grow);
      await tester.pumpAndSettle();
      expect(pixels(), closeTo((initial + 24).clamp(minimum, maximum), 0.01));
      expect(status().value, value(pixels()));
      await tester.sendKeyEvent(shrink);
      await tester.pumpAndSettle();
      expect(pixels(), closeTo(side ? initial : maximum - 24, 0.01));

      for (
        var i = 0;
        i < 5 && status().hasAction(SemanticsAction.increase);
        i++
      ) {
        final expected = status().increasedValue;
        tester.semantics.increase(gripSemantics);
        await tester.pumpAndSettle();
        expect(status().value, expected);
      }
      expect(pixels(), closeTo(maximum, 0.01));
      expect(status().value, value(maximum));
      expect(status().hasAction(SemanticsAction.increase), isFalse);
      expect(status().increasedValue, isEmpty);
      await tester.sendKeyEvent(grow);
      await tester.pumpAndSettle();
      expect(pixels(), closeTo(maximum, 0.01));

      for (
        var i = 0;
        i < 5 && status().hasAction(SemanticsAction.decrease);
        i++
      ) {
        final expected = status().decreasedValue;
        tester.semantics.decrease(gripSemantics);
        await tester.pumpAndSettle();
        expect(status().value, expected);
      }
      expect(pixels(), closeTo(minimum, 0.01));
      expect(status().value, value(minimum));
      expect(status().hasAction(SemanticsAction.decrease), isFalse);
      expect(status().decreasedValue, isEmpty);
      await tester.sendKeyEvent(shrink);
      await tester.pumpAndSettle();
      expect(pixels(), closeTo(minimum, 0.01));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  }, variant: linux);
}
