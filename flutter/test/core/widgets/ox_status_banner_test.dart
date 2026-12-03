import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show DebugSemanticsDumpOrder;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_status_banner.dart';
import 'package:orionekox/features/agent_accounts/agent_credentials_page.dart';
import 'package:orionekox/features/settings/desktop_project_routes_page.dart';

const _credentialError = '实例拒绝了访问令牌。请更新账号令牌。';
const _fields = [
  ('授权服务地址', 'https://accounts.example.test/authorize?scope=read'),
  ('凭据检查时间', '2026-01-12 08:09:10 UTC'),
  ('终端检查命令', 'ox --version && ox routes list'),
];
const _title = '无法继续授权';
const _hint = '请核对授权信息后重试。';

class _RejectedCredentialStore extends ChangeNotifier
    implements OxAgentCredentials {
  int attempts = 0;

  @override
  Future<List<OxAgentCredential>> credentialsFor(String agentId) async => [];

  @override
  Future<OxAgentCredential> createMastodonCredential({
    required String agentId,
    required String label,
    required String instance,
    required String accessToken,
    void Function()? checkCurrent,
  }) async {
    checkCurrent?.call();
    attempts++;
    throw const OxAgentSocialException(_credentialError, code: 'auth_expired');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RouteHost extends OxDesktopHarnessHost {
  _RouteHost() : super(dataDirectory: Directory.systemTemp);

  int reads = 0;

  @override
  Future<String> projectDirectory(String requestedDirectory) {
    reads++;
    return super.projectDirectory(requestedDirectory);
  }
}

void _narrow(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 740);
  tester.platformDispatcher.textScaleFactorTestValue = 1.8;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _mount(WidgetTester tester, Widget page) async {
  const tokens = OxThemes.paperInk;
  await tester.pumpWidget(
    MaterialApp(
      theme: OxThemes.toMaterialTheme(tokens),
      builder: (context, child) => OxThemeScope(tokens: tokens, child: child!),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

Finder _key(String suffix) => find.byKey(ValueKey('agent-credential-$suffix'));
Finder _button(String label) => find.widgetWithText(OxButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

int _lineCount(WidgetTester tester, String text) => tester
    .renderObject<RenderParagraph>(find.text(text))
    .getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    )
    .map((box) => box.top)
    .toSet()
    .length;

void _expectReadingAxis(WidgetTester tester, Finder one, Finder two) =>
    expect(tester.getRect(two).left, closeTo(tester.getRect(one).left, 0.5));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final changed = Completer<void>();
    void notice() {
      if (!changed.isCompleted) changed.complete();
    }

    binding.systemFonts.addListener(notice);
    try {
      await (FontLoader(paperFontFamily)
            ..addFont(rootBundle.load('assets/fonts/NotoSerifSC-Variable.ttf')))
          .load();
      await changed.future.timeout(const Duration(seconds: 10));
    } finally {
      binding.systemFonts.removeListener(notice);
    }
  });

  testWidgets('账号凭据验证失败的标题与原因沿相同阅读轴', (tester) async {
    _narrow(tester);
    final credentials = _RejectedCredentialStore();
    addTearDown(credentials.dispose);
    await _mount(
      tester,
      AgentCredentialsPage(
        credentials: credentials,
        agentId: 'north',
        agentName: '资料助理',
      ),
    );
    await _tap(tester, find.byKey(const ValueKey('agent-credentials-add')));
    for (final (field, value) in const [
      ('label', '资料账号'),
      ('instance', 'https://accounts.example.test'),
      ('token', 'sample-token'),
    ]) {
      final input = find.descendant(
        of: _key(field),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(input);
      await tester.enterText(input, value);
      await tester.pump();
    }
    await _tap(tester, _key('submit'));
    final message = find.text(_credentialError);
    await tester.ensureVisible(message);
    await tester.pumpAndSettle();
    expect(credentials.attempts, 1);
    expect(find.byType(OxStatusBanner), findsOneWidget);
    _expectReadingAxis(tester, find.text('验证失败'), message);
    expect(tester.takeException(), isNull);
  });

  testWidgets('项目路由的目录错误与重试对齐并可重新读取', (tester) async {
    _narrow(tester);
    final host = _RouteHost();
    addTearDown(host.close);
    await _mount(
      tester,
      OxDesktopProjectRoutesPage(
        host: host,
        directory: 'missing-project',
        initialBackend: 'claude',
      ),
    );
    final problem = find.text('请选择已存在的本机工作目录。');
    final retry = _button('重试');
    expect(problem, findsOneWidget);
    expect(find.bySemanticsLabel('重试'), findsOneWidget);
    _expectReadingAxis(tester, problem, retry);
    await _tap(tester, retry);
    expect(host.reads, 2);
    expect(problem, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多行标签、链接、时间和命令根据宽度换行并保留操作顺序', (tester) async {
    _narrow(tester);
    final actions = <String>[];
    await _mount(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: OxStatusBanner(
            title: _title,
            message: [
              ..._fields.map((pair) => '${pair.$1}：${pair.$2}'),
              _hint,
            ].join('\n'),
            tone: OxStatusTone.warning,
            actionLabel: '重试',
            onAction: () => actions.add('retry'),
            secondaryActionLabel: '稍后',
            onSecondaryAction: () => actions.add('later'),
          ),
        ),
      ),
    );
    final title = find.text(_title);
    tester.view.physicalSize = const Size(800, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    await tester.pumpAndSettle();
    for (final (label, value) in _fields) {
      final labelRect = tester.getRect(find.text(label));
      final valueRect = tester.getRect(find.text(value));
      expect(labelRect.top, closeTo(valueRect.top, 0.5));
      expect(valueRect.left, greaterThan(labelRect.left));
      expect(_lineCount(tester, value), 1);
    }

    tester.view.physicalSize = const Size(320, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    await tester.pumpAndSettle();
    for (final (label, value) in _fields) {
      final labelText = find.text(label);
      final valueText = find.text(value);
      expect(_lineCount(tester, label), 1, reason: label);
      _expectReadingAxis(tester, title, labelText);
      _expectReadingAxis(tester, title, valueText);
      expect(
        tester.getRect(valueText).top,
        greaterThanOrEqualTo(tester.getRect(labelText).bottom),
      );
      final paragraph = tester.renderObject<RenderParagraph>(valueText);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        paragraph.getBoxesForSelection(
          TextSelection(
            baseOffset: value.length - 1,
            extentOffset: value.length,
          ),
        ),
        isNotEmpty,
      );
    }
    _expectReadingAxis(tester, title, find.text(_hint));
    _expectReadingAxis(tester, title, _button('重试'));
    final semantics = tester
        .getSemantics(find.byType(OxStatusBanner))
        .toStringDeep(childOrder: DebugSemanticsDumpOrder.traversalOrder);
    var previous = -1;
    for (final text in [
      _title,
      ..._fields.expand((pair) => [pair.$1, pair.$2]),
      _hint,
      '重试',
      '稍后',
    ]) {
      final index = semantics.indexOf(text, previous + 1);
      expect(index, greaterThan(previous), reason: text);
      previous = index;
    }
    await _tap(tester, _button('重试'));
    await _tap(tester, _button('稍后'));
    expect(actions, ['retry', 'later']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('高对比度提示完整显示字段值，换行按钮保留键盘顺序', (tester) async {
    _narrow(tester);
    final c = OxThemes.paperInkDark.colors;
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: OxThemes.toMaterialTheme(OxThemes.paperInkDark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true),
          child: OxThemeScope(tokens: OxThemes.paperInkDark, child: child!),
        ),
        home: Scaffold(
          backgroundColor: c.canvas,
          body: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(28, 12, 28, 12),
            child: OxStatusBanner(
              title: '先前的记录无法读取',
              tone: OxStatusTone.error,
              message: '文件状态：缺少正文\n记录版本：2',
              actionLabel: '重新读取',
              onAction: () => actions.add('read'),
              secondaryActionLabel: '删除记录',
              onSecondaryAction: () => actions.add('delete'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final banner = find.byType(OxStatusBanner);
    final container = tester.widget<Container>(
      find.descendant(of: banner, matching: find.byType(Container)).first,
    );
    final background = (container.decoration as BoxDecoration).color!;
    expect(tester.getSemantics(banner).flagsCollection.isLiveRegion, isTrue);
    for (final text in ['先前的记录无法读取', '文件状态', '缺少正文', '记录版本', '2']) {
      final style = tester.widget<Text>(find.text(text)).style!;
      expect(
        OxContrastAudit.contrastRatio(style.color!, background),
        greaterThanOrEqualTo(7),
      );
    }
    final primary = _button('重新读取');
    final secondary = _button('删除记录');
    _expectReadingAxis(tester, primary, secondary);
    expect(
      tester.getRect(secondary).top,
      greaterThanOrEqualTo(tester.getRect(primary).bottom),
    );
    for (final label in ['重新读取', '删除记录']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(label))
            .didExceedMaxLines,
        isFalse,
      );
      expect(tester.getSize(_button(label)).height, greaterThanOrEqualTo(44));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(actions, ['read', 'delete']);
    expect(tester.takeException(), isNull);
  });
}
