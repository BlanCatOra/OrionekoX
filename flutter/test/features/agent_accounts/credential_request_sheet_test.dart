import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/tools/ox_credential_request_tool.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent_accounts/agent_accounts_page.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

const _origin = 'https://social.example';
const _token = 'fixture-detached-access-token';
const _agentId = 'north';
const _agentName = '北岸记录员';
const _sessionId = 'evening-notes';

class _Social implements OxAgentSocialClient {
  int verifications = 0;
  Completer<void>? verifyGate;
  bool reject = false;

  @override
  Future<OxAgentSocialIdentity> verify(
    Uri origin,
    String accessToken, {
    void Function()? checkCurrent,
  }) async {
    verifications++;
    checkCurrent?.call();
    await verifyGate?.future;
    checkCurrent?.call();
    if (reject) throw OxAgentAccountException('Rejected token $accessToken');
    return const OxAgentSocialIdentity(
      remoteId: '123',
      handle: 'fixture-account',
    );
  }

  @override
  Future<List<OxAgentPublicPost>> readHome(
    Uri origin,
    String accessToken, {
    required int limit,
    void Function()? checkCurrent,
  }) => throw StateError('授权面板不会读取动态');

  @override
  Future<String> publish(
    Uri origin,
    String accessToken, {
    required String text,
    required OxAgentPostVisibility visibility,
    required String idempotencyKey,
    void Function()? checkCurrent,
  }) => throw StateError('授权面板不会发布帖子');
}

class _RequestFixture {
  _RequestFixture() {
    addTearDown(() => directory.deleteSync(recursive: true));
    addTearDown(accounts.dispose);
    addTearDown(current.dispose);
  }

  final directory = Directory.systemTemp.createTempSync(
    'ox_credential_request_ui_',
  );
  final social = _Social();
  final current = ValueNotifier<bool>(true);
  final navigator = GlobalKey<NavigatorState>();
  late final accounts = OxAgentAccountsService(
    OxAgentAccountStore(
      null,
      vault: SyntheticKeyedVault(),
      resolveDirectory: () async => directory.path,
    ),
    isAgentActive: (id) => id == _agentId || id == 'south',
    client: social,
  );
  OxCredentialPurpose purpose = OxCredentialPurpose.readHome;
  Future<OxAgentAccount?>? result;

  Future<void> mount(WidgetTester tester) async {
    await tester.runAsync(() => accounts.dashboard(_agentId));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 780);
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
                onPressed: () => result = showOxCredentialRequestSheet(
                  context,
                  accounts: accounts,
                  agentId: _agentId,
                  agentName: _agentName,
                  sessionId: _sessionId,
                  purpose: purpose,
                  stillCurrent: () => current.value,
                  requestChanges: current,
                ),
                child: const Text('打开请求'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<OxAgentAccount> seedAccount(
    String agentId,
    String label, {
    required bool read,
  }) => accounts.connect(
    agentId: agentId,
    instance: _origin,
    label: label,
    accessToken: _token,
    allowRead: read,
    allowDrafts: !read,
    allowAutomation: true,
  );

  Future<OxAgentCredential> seedCredential(String agentId, String label) =>
      accounts.createMastodonCredential(
        agentId: agentId,
        label: label,
        instance: _origin,
        accessToken: _token,
      );
}

Finder _field(String label) => find.descendant(
  of: find.widgetWithText(OxTextField, label),
  matching: find.byType(EditableText),
);

Future<void> _reach(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      135,
      scrollable: find
          .descendant(
            of: find.byType(SingleChildScrollView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(target);
  await tester.pump();
}

Future<void> _tap(
  WidgetTester tester,
  String label, {
  bool settle = true,
}) async {
  final target = find.text(label, findRichText: true);
  await _reach(tester, target);
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = _field(label);
  await _reach(tester, field);
  await tester.enterText(field, value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

Future<void> _until(
  WidgetTester tester,
  bool Function() ready,
  String stage,
) async {
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < const Duration(seconds: 6)) {
    await tester.pump(const Duration(milliseconds: 50));
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
  }
  fail(stage);
}

void main() {
  testWidgets('窄屏只列出当前 Agent 的可用账号和凭据，显式选择后沿用授权', (tester) async {
    final f = _RequestFixture();
    final reader = (await tester.runAsync(() async {
      final reader = await f.seedAccount(_agentId, '可读取的账号', read: true);
      await f.seedAccount(_agentId, '只可起草的账号', read: false);
      await f.seedAccount('south', '其他 Agent 的账号', read: true);
      await f.seedCredential(_agentId, '已有发帖凭据');
      final paused = await f.seedCredential(_agentId, '暂停凭据');
      await f.accounts.setCredentialPaused(paused, true);
      await f.seedCredential('south', '其他 Agent 的凭据');
      return reader;
    }))!;
    final beforeVerify = f.social.verifications;
    await f.mount(tester);
    await _tap(tester, '打开请求');
    expect(find.text('授权 Mastodon'), findsOneWidget);
    expect(find.text(_agentName), findsOneWidget);
    expect(find.text('读取关注流'), findsOneWidget);
    await _until(
      tester,
      () => find.text('可读取的账号', findRichText: true).evaluate().isNotEmpty,
      '已授权账号未显示',
    );
    expect(find.text('只可起草的账号', findRichText: true), findsNothing);
    expect(find.text('其他 Agent 的账号', findRichText: true), findsNothing);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '使用此账号')).onPressed,
      isNull,
    );
    await _tap(tester, '可读取的账号');
    await _tap(tester, '使用此账号');
    await _until(
      tester,
      () => find.text('授权 Mastodon').evaluate().isEmpty,
      '所选账号未提交',
    );
    final reused = (await f.result)!;
    expect(reused.id, reader.id);
    expect(reused.revision, reader.revision);
    expect(reused.allowAutomation, isTrue);
    expect(f.social.verifications, beforeVerify);

    f.purpose = OxCredentialPurpose.draft;
    await _tap(tester, '打开请求');
    expect(find.text('准备发帖草稿'), findsOneWidget);
    await _tap(tester, '使用已有凭据');
    await _until(
      tester,
      () => find.text('已有发帖凭据', findRichText: true).evaluate().isNotEmpty,
      '可用凭据未显示',
    );
    expect(find.text('暂停凭据', findRichText: true), findsNothing);
    expect(find.text('其他 Agent 的凭据', findRichText: true), findsNothing);
    expect(find.byType(OxSwitch), findsNothing);
    await _tap(tester, '已有发帖凭据');
    await _tap(tester, '授权');
    await _until(
      tester,
      () => find.text('授权 Mastodon').evaluate().isEmpty,
      '所选凭据未授权',
    );
    final bound = (await f.result)!;
    expect(bound.credentialLabel, '已有发帖凭据');
    expect(
      (
        bound.agentId,
        bound.allowRead,
        bound.allowDrafts,
        bound.allowAutomation,
      ),
      (_agentId, false, true, false),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('手动令牌遮盖，验证可重试，成功只保存本次需要的授权', (tester) async {
    final f = _RequestFixture();
    await f.mount(tester);
    await _tap(tester, '打开请求');
    await _tap(tester, '输入访问令牌');
    await _enter(tester, '实例地址（HTTPS）', _origin);
    await _enter(tester, '账号别名（选填）', '夜间值班');
    await _enter(tester, '访问令牌', _token);
    final tokenInput = tester.widget<EditableText>(_field('访问令牌'));
    expect(tokenInput.obscureText, isTrue);
    f.social.reject = true;
    await _tap(tester, '授权');
    expect(tokenInput.controller.text, isEmpty);
    expect(find.textContaining('请重新粘贴令牌后重试'), findsOneWidget);
    expect(find.textContaining(_token), findsNothing);
    expect(
      tester.widget<EditableText>(_field('实例地址（HTTPS）')).controller.text,
      _origin,
    );
    expect(
      tester.widget<EditableText>(_field('账号别名（选填）')).controller.text,
      '夜间值班',
    );

    f.social.reject = false;
    await _enter(tester, '访问令牌', _token);
    await _tap(tester, '授权', settle: false);
    await _until(
      tester,
      () => find.text('授权 Mastodon').evaluate().isEmpty,
      '新令牌授权未结束',
    );
    final selected = (await f.result)!;
    expect(
      (
        selected.agentId,
        selected.allowRead,
        selected.allowDrafts,
        selected.allowAutomation,
      ),
      (_agentId, true, false, false),
    );
    final saved = (await tester.runAsync(
      () => f.accounts.credentialsFor(_agentId),
    ))!.single;
    expect(saved.id, selected.credentialId);
    final dashboard = (await tester.runAsync(
      () => f.accounts.dashboard(_agentId),
    ))!;
    expect(dashboard.activity.single.sessionId, _sessionId);
    final disk = utf8.decode(
      File('${f.directory.path}/accounts.sqlite3').readAsBytesSync(),
      allowMalformed: true,
    );
    expect(disk, contains('ox1:'));
    expect(disk, isNot(contains(_token)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('会话失效会清空令牌并撤销本弹层，迟到的验证不会落库', (tester) async {
    final f = _RequestFixture();
    await f.mount(tester);
    await _tap(tester, '打开请求');
    await _tap(tester, '输入访问令牌');
    await _enter(tester, '访问令牌', _token);
    final token = tester.widget<EditableText>(_field('访问令牌')).controller;
    unawaited(
      showDialog<void>(
        context: f.navigator.currentState!.context,
        builder: (_) => const AlertDialog(title: Text('独立面板')),
      ),
    );
    await tester.pumpAndSettle();
    f.current.value = false;
    await tester.pumpAndSettle();
    expect(find.text('独立面板'), findsOneWidget);
    expect(find.text('授权 Mastodon', skipOffstage: false), findsNothing);
    expect(token.text, isEmpty);
    expect(await f.result, isNull);
    expect(f.social.verifications, 0);
    f.navigator.currentState!.pop();
    await tester.pumpAndSettle();

    final verify = f.social.verifyGate = Completer<void>();
    f.current.value = true;
    await _tap(tester, '打开请求');
    await _tap(tester, '输入访问令牌');
    await _enter(tester, '实例地址（HTTPS）', _origin);
    await _enter(tester, '访问令牌', _token);
    final authorize = find.text('授权');
    await _reach(tester, authorize);
    await tester.tap(authorize.hitTestable());
    await tester.pump();
    expect(f.social.verifications, 1);
    f.current.value = false;
    await tester.pumpAndSettle();
    verify.complete();
    await tester.pumpAndSettle();
    expect(await f.result, isNull);
    final saved = (await tester.runAsync(
      () => f.accounts.dashboard(_agentId),
    ))!;
    expect(saved.accounts, isEmpty);
    expect(
      (await tester.runAsync(() => f.accounts.credentialsFor(_agentId)))!,
      isEmpty,
    );
    expect(find.text('打开请求'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
