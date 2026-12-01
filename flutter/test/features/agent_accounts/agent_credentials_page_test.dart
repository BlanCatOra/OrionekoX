import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/features/agent_accounts/agent_credentials_page.dart';

const _agentId = 'north';
const _agentName = '北岸记录员';
const _alias = '资料账号';
const _instance = 'https://social.example';
const _token = 'sample-community-token';
const _id = 'credential-01';

Finder _control(String suffix) =>
    find.byKey(ValueKey('agent-credential-$suffix'));
Finder get _add => find.byKey(const ValueKey('agent-credentials-add'));
Finder get _submit => _control('submit');
Finder get _tokenField =>
    find.descendant(of: _control('token'), matching: find.byType(TextField));

void main() {
  late _Credentials credentials;

  setUp(() => credentials = _Credentials());
  tearDown(() => credentials.dispose());

  AgentCredentialsPage page() => AgentCredentialsPage(
    credentials: credentials,
    agentId: _agentId,
    agentName: _agentName,
  );

  testWidgets('窄屏大字和软键盘下可验证、更新、暂停、恢复和移除凭据', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);

    await _mount(tester, page(), largeDark: true);
    expect(find.text('账号凭据'), findsOneWidget);
    expect(_add, findsOneWidget);
    await _tap(tester, _add);
    await _enter(tester, _control('label'), _alias);
    await _enter(tester, _control('instance'), 'http://social.example');

    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await _enter(tester, _tokenField, _token);
    expect(tester.getBottomRight(_tokenField).dy, lessThanOrEqualTo(420));
    final tokenInput = tester.widget<TextField>(_tokenField);
    expect(tokenInput.obscureText, isTrue);
    expect(tokenInput.enableSuggestions, isFalse);
    expect(tokenInput.enableIMEPersonalizedLearning, isFalse);
    final tokenSemantics = tester.getSemantics(_tokenField).getSemanticsData();
    expect(tokenSemantics.value, '•' * _token.length);
    expect(tokenSemantics.label, isNot(contains(_token)));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(credentials.created, isEmpty);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await _tap(tester, _submit);
    expect(credentials.created, isEmpty);
    expect(find.textContaining('请输入完整的 HTTPS 实例地址'), findsOneWidget);
    await _enter(tester, _control('instance'), _instance);
    await _tap(tester, _submit);
    expect(credentials.created.single, (_agentId, _alias, _instance));
    expect(find.text(_alias), findsOneWidget);
    expect(find.text('@observer'), findsOneWidget);
    expect(find.text('可用'), findsOneWidget);

    await _tap(tester, _control('rotate-$_id'));
    expect(_control('label'), findsNothing);
    expect(_control('instance'), findsNothing);
    expect(tester.widget<TextField>(_tokenField).controller!.text, isEmpty);
    await _enter(tester, _tokenField, 'sample-new-token');
    await _tap(tester, _submit);
    expect(credentials.rotated.single.id, _id);
    expect(find.text('账号凭据'), findsOneWidget);

    await _tap(tester, _control('pause-$_id'));
    expect(credentials.entries.single.paused, isTrue);
    expect(find.text('已暂停'), findsOneWidget);
    await _tap(tester, _control('pause-$_id'));
    expect(credentials.entries.single.paused, isFalse);
    expect(find.text('可用'), findsOneWidget);

    await _tap(tester, _control('revoke-$_id'));
    expect(find.textContaining('相关账号需要更换凭据'), findsOneWidget);
    await _tap(tester, find.text('取消'));
    expect(credentials.entries, hasLength(1));
    await _tap(tester, _control('revoke-$_id'));
    await _tap(tester, find.bySemanticsLabel('确认移除'));
    expect(credentials.entries, isEmpty);
    expect(_add, findsOneWidget);
    expect(find.text(_alias), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('表单遮盖验证错误中的令牌并在离开页面后使当前请求失效', (tester) async {
    await _mount(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push<void>(MaterialPageRoute(builder: (_) => page())),
            child: const Text('打开社区凭据库'),
          ),
        ),
      ),
    );
    await _tap(tester, find.text('打开社区凭据库'));
    await _tap(tester, _add);
    await _enter(tester, _control('label'), _alias);
    await _enter(tester, _control('instance'), _instance);
    await _enter(tester, _tokenField, _token);

    credentials.verifyError = const OxAgentAccountException('令牌验证失败 $_token');
    await _tap(tester, _submit);
    expect(find.textContaining('令牌验证失败'), findsOneWidget);
    expect(find.textContaining(_token), findsNothing);
    expect(tester.widget<TextField>(_tokenField).controller!.text, isEmpty);

    credentials.verifyError = null;
    final gate = credentials.verifyGate = Completer<void>();
    await _enter(tester, _tokenField, _token);
    await _tap(tester, _submit, settle: false);
    expect(credentials.created, hasLength(2));
    expect(tester.widget<TextField>(_tokenField).controller!.text, isEmpty);
    await _tap(tester, find.text('取消'));
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();
    expect(credentials.canceled, 1);
    expect(credentials.entries, isEmpty);
    expect(find.text('打开社区凭据库'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('凭据已变化时重新读取当前状态，隐藏未知异常', (tester) async {
    credentials.entries.add(_fixture());
    credentials.readError = StateError('synthetic read error');
    await _mount(tester, page());
    expect(find.text('无法读取账号凭据'), findsOneWidget);
    expect(find.textContaining('synthetic read error'), findsNothing);
    credentials.readError = null;
    await _tap(tester, find.text('重试'));
    expect(find.text('可用'), findsOneWidget);

    credentials.entries[0] = _fixture(revision: 2, paused: true);
    await _tap(tester, _control('pause-$_id'));
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.text('凭据已更新。请重试。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mount(
  WidgetTester tester,
  Widget page, {
  bool largeDark = false,
}) async {
  final tokens = largeDark ? OxThemes.paperInkDark : OxThemes.paperInk;
  await tester.pumpWidget(
    MaterialApp(
      theme: OxThemes.toMaterialTheme(tokens),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(largeDark ? 2 : 1),
        ),
        child: OxThemeScope(tokens: tokens, child: child!),
      ),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, Finder target, String text) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.enterText(target, text);
  await tester.pump();
}

Future<void> _tap(
  WidgetTester tester,
  Finder target, {
  bool settle = true,
}) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

OxAgentCredential _fixture({int revision = 1, bool paused = false}) =>
    OxAgentCredential(
      id: _id,
      agentId: _agentId,
      label: _alias,
      origin: Uri.parse(_instance),
      identity: const OxAgentSocialIdentity(
        remoteId: '42',
        handle: '@observer',
      ),
      revision: revision,
      paused: paused,
    );

class _Credentials extends ChangeNotifier implements OxAgentCredentials {
  final entries = <OxAgentCredential>[];
  final created = <(String, String, String)>[];
  final rotated = <OxAgentCredential>[];
  Object? readError;
  Object? verifyError;
  Completer<void>? verifyGate;
  int canceled = 0;

  @override
  Future<List<OxAgentCredential>> credentialsFor(String agentId) async {
    if (readError case final error?) throw error;
    return entries.where((entry) => entry.agentId == agentId).toList();
  }

  @override
  Future<OxAgentCredential> createMastodonCredential({
    required String agentId,
    required String label,
    required String instance,
    required String accessToken,
    void Function()? checkCurrent,
  }) async {
    created.add((agentId, label, instance));
    await verifyGate?.future;
    try {
      checkCurrent?.call();
    } on OxAgentAccountException {
      canceled++;
      rethrow;
    }
    if (verifyError case final error?) throw error;
    final entry = _fixture();
    entries.add(entry);
    notifyListeners();
    return entry;
  }

  @override
  Future<OxAgentCredential> rotateMastodonCredential(
    OxAgentCredential credential,
    String accessToken, {
    void Function()? checkCurrent,
  }) async {
    checkCurrent?.call();
    rotated.add(credential);
    final entry = _fixture(revision: credential.revision + 1);
    entries[0] = entry;
    notifyListeners();
    return entry;
  }

  @override
  Future<void> setCredentialPaused(
    OxAgentCredential credential,
    bool paused,
  ) async {
    if (entries.single.revision != credential.revision) {
      throw const OxAgentAccountException('凭据已更新。请重试。');
    }
    entries[0] = _fixture(revision: credential.revision + 1, paused: paused);
    notifyListeners();
  }

  @override
  Future<void> revokeCredential(OxAgentCredential credential) async {
    entries.removeWhere((entry) => entry.id == credential.id);
    notifyListeners();
  }

  @override
  Future<OxAgentAccount> connectWithCredential({
    required String agentId,
    required OxAgentCredential credential,
    required String label,
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
    OxAgentAccount? replace,
    void Function()? checkCurrent,
  }) => throw UnimplementedError();
}
