import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_mcp_elicitation.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/integrations/mcp_elicitation_sheet.dart';

class _Fixture {
  _Fixture(this.request, {this.openUrl}) {
    addTearDown(current.dispose);
  }

  final OxMcpElicitation request;
  final Future<bool> Function(Uri)? openUrl;
  final current = ValueNotifier<bool>(true);
  final navigator = GlobalKey<NavigatorState>();
  Future<OxMcpElicitationResponse>? response;

  Future<void> mount(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => response = showOxMcpElicitationSheet(
                  context,
                  request: request,
                  serverLabel: '观测资料库',
                  toolLabel: '整理观测日报',
                  agentName: '北岸记录员',
                  stillCurrent: () => current.value,
                  requestChanges: current,
                  openUrl: openUrl,
                ),
                child: const Text('查看补问'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<Map<String, Object?>> wireResponse() async =>
      (await response)!.toWire(request);
}

Finder _text(String label) => find.text(label, findRichText: true);

Finder _field(String label) => find.widgetWithText(OxTextField, label);

Finder _input(String label) =>
    find.descendant(of: _field(label), matching: find.byType(EditableText));

Future<void> _tap(
  WidgetTester tester,
  Finder target, {
  bool settle = true,
}) async {
  await tester.ensureVisible(target);
  await tester.pump();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _enter(WidgetTester tester, String label, String text) async {
  final input = _input(label);
  await tester.ensureVisible(input);
  await tester.pump();
  await tester.enterText(input, text);
  await tester.pump();
}

OxMcpElicitation _form(
  Map<String, Object?> properties,
  List<String> required,
) => OxMcpElicitation.fromParams({
  'mode': 'form',
  'message': '请补充本次观测日报的选项。',
  'requestedSchema': {
    'type': 'object',
    'properties': properties,
    'required': required,
  },
});

OxMcpElicitation _link(String url) => OxMcpElicitation.fromParams({
  'mode': 'url',
  'message': '请在浏览器完成连接。',
  'url': url,
  'elicitationId': 'fixture-link',
});

void main() {
  testWidgets('窄屏大字号填写各字段，修正格式后才提交类型明确的答复', (tester) async {
    final fixture = _Fixture(
      _form(
        {
          'email': {'type': 'string', 'title': '收件邮箱', 'format': 'email'},
          'count': {'type': 'integer', 'title': '次数', 'minimum': 1},
          'ratio': {'type': 'number', 'title': '比例', 'default': 1.25},
          'include': {'type': 'boolean', 'title': '附带原表'},
          'optional_flag': {'type': 'boolean', 'title': '可选标记'},
          'period': {
            'type': 'string',
            'title': '时间范围',
            'enum': ['每周', '每月'],
          },
          'targets': {
            'type': 'array',
            'title': '处理方式',
            'items': {
              'type': 'string',
              'enum': ['通知', '归档'],
            },
            'minItems': 1,
          },
          'memo': {'type': 'string', 'title': '备注', 'default': '保留默认说明'},
          'extra': {'type': 'string', 'title': '可选说明'},
        },
        ['email', 'count', 'include', 'period', 'targets'],
      ),
    );
    await fixture.mount(tester);
    await _tap(tester, _text('查看补问'));
    expect(_text('服务 · 观测资料库'), findsOneWidget);
    expect(_text('工具 · 整理观测日报'), findsOneWidget);
    expect(_text('Agent · 北岸记录员'), findsOneWidget);
    expect(tester.widget<EditableText>(_input('比例')).controller.text, '1.25');

    await _enter(tester, '收件邮箱（必填）', 'wrong-address');
    await _enter(tester, '次数（必填）', '2.75');
    await _tap(tester, _text('提交答复'));
    expect(_text('MCP 补问'), findsOneWidget);
    expect(tester.widget<OxTextField>(_field('收件邮箱（必填）')).errorText, isNotNull);
    expect(tester.widget<OxTextField>(_field('次数（必填）')).errorText, isNotNull);

    await _enter(tester, '收件邮箱（必填）', 'reader@example.org');
    await _enter(tester, '次数（必填）', '3');
    await _enter(tester, '比例', '2.75');
    await _tap(
      tester,
      find.descendant(
        of: find.byType(OxChoiceChipGroup<bool?>).first,
        matching: _text('否'),
      ),
    );
    await _tap(tester, _text('每周'));
    await _tap(tester, _text('通知'));
    await _tap(tester, _text('归档'));
    await _tap(tester, _text('提交答复'));
    expect(await fixture.wireResponse(), {
      'action': 'accept',
      'content': {
        'email': 'reader@example.org',
        'count': 3,
        'ratio': 2.75,
        'include': false,
        'period': '每周',
        'targets': ['通知', '归档'],
        'memo': '保留默认说明',
      },
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('链接原文和域名可见，浏览器成功打开也要由用户继续', (tester) async {
    final raw = 'https://LOGIN.example/approve?target=%2Fdocs%2F${'x' * 80}';
    final opened = <Uri>[];
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      expect(call.arguments['useWebView'], isFalse);
      opened.add(Uri.parse(call.arguments['url'] as String));
      return opened.length > 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final fixture = _Fixture(_link(raw));
    await fixture.mount(tester);
    await _tap(tester, _text('查看补问'));
    expect(_text('域名 · login.example'), findsOneWidget);
    final originalAddress = tester.widget<SelectableText>(
      find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == raw,
      ),
    );
    expect(originalAddress.data, raw);
    expect(opened, isEmpty);
    expect(_text('继续'), findsNothing);

    await _tap(tester, _text('打开链接'));
    expect(opened, [fixture.request.url]);
    expect(_text('无法打开系统浏览器，请重试。'), findsOneWidget);
    expect(_text('继续'), findsNothing);
    await _tap(tester, _text('打开链接'));
    expect(opened, hasLength(2));
    expect(_text('MCP 补问'), findsOneWidget);
    await _tap(tester, _text('继续'));
    expect(await fixture.wireResponse(), {'action': 'accept'});

    await _tap(tester, _text('查看补问'));
    await _tap(tester, _text('拒绝'));
    expect(await fixture.wireResponse(), {'action': 'decline'});
    expect(opened, hasLength(2));
    await _tap(tester, _text('查看补问'));
    await _tap(tester, find.bySemanticsLabel('关闭面板'));
    expect(await fixture.wireResponse(), {'action': 'cancel'});
    expect(opened, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('过期清空输入，只关闭补问弹层并保留上方路由', (tester) async {
    final fixture = _Fixture(
      _form(
        {
          'memo': {'type': 'string', 'title': '备注'},
        },
        ['memo'],
      ),
    );
    await fixture.mount(tester);
    await _tap(tester, _text('查看补问'));
    await _enter(tester, '备注（必填）', '临时输入');
    final controller = tester.widget<EditableText>(_input('备注（必填）')).controller;
    unawaited(
      showDialog<void>(
        context: fixture.navigator.currentState!.context,
        builder: (context) {
          fixture.current.value = false;
          return const AlertDialog(title: Text('独立面板'));
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(_text('独立面板'), findsOneWidget);
    expect(find.text('MCP 补问', skipOffstage: false), findsNothing);
    expect(controller.text, isEmpty);
    expect(await fixture.wireResponse(), {'action': 'cancel'});
    fixture.navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(_text('查看补问'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换会话后，迟到的浏览器打开回执不会变成接受', (tester) async {
    final opened = Completer<bool>();
    final fixture = _Fixture(
      _link('https://login.example/approve'),
      openUrl: (_) => opened.future,
    );
    await fixture.mount(tester);
    await _tap(tester, _text('查看补问'));
    await _tap(tester, _text('打开链接'), settle: false);
    expect(_text('继续'), findsNothing);
    fixture.current.value = false;
    await tester.pumpAndSettle();
    opened.complete(true);
    await tester.pumpAndSettle();
    expect(await fixture.wireResponse(), {'action': 'cancel'});
    expect(_text('继续'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
