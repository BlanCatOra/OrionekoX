import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart'
    show OxToolContext;
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/desktop/desktop_browser_page.dart';

class _AddressBrowser extends OxDesktopBrowser {
  _AddressBrowser() : super(Directory.systemTemp);

  OxBrowserTab _tab = (id: 'current', title: '', url: 'about:blank');

  @override
  bool get ready => true;
  @override
  OxBrowserTab get activeTab => _tab;
  @override
  List<OxBrowserTab> get tabs => [_tab];
  @override
  Future<void> open(OxToolContext scope) async {}
  @override
  Future<void> setVisible(bool value) async {}
  @override
  Future<void> resize(Size size) async {}

  void navigate(String url, {String id = 'current'}) {
    _tab = (id: id, title: '页面', url: url);
    notifyListeners();
  }
}

void main() {
  testWidgets('首次链接更新已聚焦的地址栏，输入中的地址仍可继续编辑', (tester) async {
    final browser = _AddressBrowser();
    addTearDown(browser.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopBrowserPage(
            browser: browser,
            owner: (agentId: 'agent', sessionId: 'conversation'),
            agentName: '助手',
            canHandOff: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(OxTextField);
    final input = tester.widget<OxTextField>(field);
    expect(input.focusNode!.hasFocus, isTrue);
    expect(input.controller!.text, isEmpty);

    browser.navigate('https://example.com/first');
    await tester.pumpAndSettle();
    expect(input.controller!.text, 'https://example.com/first');

    await tester.enterText(find.byType(TextField), 'editing.example');
    browser.navigate('https://example.com/redirect');
    await tester.pumpAndSettle();
    expect(input.controller!.text, 'editing.example');
    browser.navigate('https://example.com/other', id: 'other');
    await tester.pumpAndSettle();
    expect(input.controller!.text, 'https://example.com/other');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
