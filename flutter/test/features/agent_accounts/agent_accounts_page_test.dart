import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent_accounts/agent_accounts_page.dart';

const _agentId = 'north';
const _agentName = '北岸记录员';
const _alias = '值班账号';
const _instance = 'https://social.example';
const _token = 'sample-credential-input';
const _body = '**观察记录**\n\n晴，详情见 https://news.example/notes';
const _time = 1780000000000;
const _tokenKey = ValueKey('mastodon-access-token');
const _libraryKey = ValueKey('agent-credentials-library');
const _savedSourceKey = ValueKey('mastodon-use-saved-credential');
const _manualSourceKey = ValueKey('mastodon-use-access-token');
const _selectCredentialKey = ValueKey('mastodon-select-credential');
const _editCredentialKey = ValueKey('mastodon-edit-credential');

void main() {
  late _FakeAccounts service;

  setUp(() => service = _FakeAccounts());

  tearDown(() => service.dispose());

  AgentAccountsPage page({
    String agentId = _agentId,
    String name = _agentName,
  }) => AgentAccountsPage(accounts: service, agentId: agentId, agentName: name);

  testWidgets('添加账号验证中可取消，保留非敏感输入并遮盖令牌', (tester) async {
    await _mount(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => OxButton(
            label: '社区账号',
            onPressed: () => showOxAgentAccounts(
              context,
              accounts: service,
              agentId: _agentId,
              agentName: _agentName,
            ),
          ),
        ),
      ),
    );
    await _tap(tester, '社区账号');
    expect(find.text(_agentName), findsOneWidget);
    await _tap(tester, '添加账号');

    final controls = find.byType(OxSwitch);
    expect(tester.widgetList<OxSwitch>(controls).map((item) => item.value), [
      false,
      false,
      false,
    ]);
    await _enter(tester, _field('实例地址（HTTPS）'), _instance);
    await _enter(tester, _field('账号别名（选填）'), _alias);
    await _tapFinder(tester, controls.at(0), scroll: _sheetScroll);
    await _tapFinder(tester, controls.at(2), scroll: _sheetScroll);
    expect(tester.widgetList<OxSwitch>(controls).map((item) => item.value), [
      true,
      false,
      true,
    ]);
    expect(find.textContaining('read:statuses'), findsOneWidget);
    expect(find.textContaining('write:statuses'), findsNothing);

    final tokenField = find.byKey(_tokenKey);
    final tokenInput = find.descendant(
      of: tokenField,
      matching: find.byType(TextField),
    );
    await _enter(tester, tokenField, _token);
    final initialToken = tester.widget<TextField>(tokenInput);
    expect(initialToken.obscureText, isTrue);
    expect(initialToken.enableSuggestions, isFalse);
    expect(initialToken.enableIMEPersonalizedLearning, isFalse);

    service.connectError = const OxAgentAccountException('令牌错误 $_token');
    await _tap(tester, '验证并连接', scroll: _sheetScroll);
    expect(initialToken.controller!.text, isEmpty);
    expect(find.text('验证失败'), findsOneWidget);
    expect(find.textContaining(_token), findsNothing);
    expect(
      tester.widget<TextFormField>(_field('实例地址（HTTPS）')).controller!.text,
      _instance,
    );
    expect(
      tester.widget<TextFormField>(_field('账号别名（选填）')).controller!.text,
      _alias,
    );

    service.connectError = null;
    final gate = service.connectGate = Completer<void>();
    await _enter(tester, tokenField, _token);
    await _tap(tester, '验证并连接', scroll: _sheetScroll, settle: false);
    expect(service.connectionAttempts, hasLength(2));
    expect(tester.widget<TextField>(tokenInput).controller!.text, isEmpty);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '验证并连接')).busy,
      isTrue,
    );

    await _tap(tester, '取消', scroll: _sheetScroll);
    gate.complete();
    await tester.pumpAndSettle();
    expect(service.canceledAttempts, 1);
    expect(find.text('暂无账号'), findsOneWidget);
    expect(find.text(_alias), findsNothing);
  });

  testWidgets('保存授权、更新同一账号的令牌、暂停恢复及确认移除', (tester) async {
    await _mount(tester, page());
    expect(find.byKey(_libraryKey), findsNothing);
    await _tap(tester, '添加账号');
    await _enter(tester, _field('实例地址（HTTPS）'), _instance);
    await _enter(tester, _field('账号别名（选填）'), _alias);
    await _enter(tester, find.byKey(_tokenKey), _token);
    await _tap(tester, '验证并连接', scroll: _sheetScroll);

    final attempt = service.connectionAttempts.single;
    expect(
      (attempt.agentId, attempt.label, attempt.instance),
      (_agentId, _alias, _instance),
    );
    expect(
      (attempt.read, attempt.drafts, attempt.workflow),
      (false, false, false),
    );

    await _tap(tester, _alias);
    expect(find.text('账号设置'), findsOneWidget);
    expect(find.text('@observer'), findsOneWidget);
    expect(find.text(_instance), findsOneWidget);
    expect(find.text('••••••••'), findsOneWidget);
    await _tapFinder(tester, find.byType(OxSwitch).at(1));
    await _tap(tester, '保存授权');
    expect(service.bound.single.allowDrafts, isTrue);
    expect(service.bound.single.allowRead, isFalse);
    expect(service.bound.single.allowAutomation, isFalse);

    await _tap(tester, _alias);
    await _tap(tester, '更新访问令牌');
    expect(find.textContaining('write:statuses'), findsOneWidget);
    expect(_field('实例地址（HTTPS）'), findsNothing);
    expect(_field('账号别名（选填）'), findsNothing);
    await _enter(tester, find.byKey(_tokenKey), 'replacement-credential');
    await _tap(tester, '验证并更新', scroll: _sheetScroll);
    expect(
      service.connectionAttempts.last.replace?.id,
      service.bound.single.id,
    );
    expect(service.connectionAttempts.last.drafts, isTrue);
    expect(find.text('账号设置'), findsOneWidget);

    await _tap(tester, '暂停账号');
    expect(service.bound.single.paused, isTrue);
    expect(find.text('social.example · 已暂停'), findsOneWidget);
    await _tap(tester, _alias);
    await _tap(tester, '恢复账号');
    expect(service.bound.single.paused, isFalse);

    await _tap(tester, _alias);
    await _tap(tester, '移除账号');
    expect(find.text('移除账号？'), findsOneWidget);
    await _tap(tester, '取消');
    expect(service.bound, hasLength(1));
    await _tap(tester, '移除账号');
    await _tapFinder(tester, find.widgetWithText(OxButton, '移除账号'));
    expect(service.bound, isEmpty);
    expect(find.text('暂无账号'), findsOneWidget);
  });

  testWidgets('账号和活动均可打开凭据库，新连接仅能选择本 Agent 的可用凭据', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);
    final selected = _credential('main', '社区发帖');
    final credentials = _FakeCredentialAccounts()
      ..saved.addAll([
        selected,
        _credential('paused', '暂停凭据', paused: true),
        _credential('foreign', '其他 Agent 凭据', agentId: 'south'),
      ]);
    addTearDown(credentials.dispose);
    await _mount(tester, _credentialsPage(credentials), scale: 2, dark: true);
    expect(find.byKey(_libraryKey), findsOneWidget);
    await _tap(tester, '活动');
    await _tapFinder(tester, find.byKey(_libraryKey));
    expect(find.text('社区凭据库'), findsOneWidget);
    expect(find.text(_agentName), findsOneWidget);
    expect(find.text('其他 Agent 凭据'), findsNothing);
    await _back(tester);
    await _tap(tester, '账号');

    await _tap(tester, '添加账号');
    await _enter(tester, _field('账号别名（选填）'), _alias);
    final tokenInput = find.descendant(
      of: find.byKey(_tokenKey),
      matching: find.byType(TextField),
    );
    await _enter(tester, find.byKey(_tokenKey), _token);
    await _tapFinder(tester, find.byKey(_savedSourceKey), scroll: _sheetScroll);
    expect(find.byKey(_tokenKey), findsNothing);
    expect(_field('实例地址（HTTPS）'), findsNothing);
    await _tapFinder(
      tester,
      find.byKey(_manualSourceKey),
      scroll: _sheetScroll,
    );
    expect(tester.widget<TextField>(tokenInput).controller!.text, isEmpty);
    await _tapFinder(tester, find.byKey(_savedSourceKey), scroll: _sheetScroll);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '验证并连接')).onPressed,
      isNull,
    );

    await _tapFinder(
      tester,
      find.byKey(_selectCredentialKey),
      scroll: _sheetScroll,
    );
    expect(
      find.byKey(const ValueKey('mastodon-credential-paused')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('mastodon-credential-foreign')),
      findsNothing,
    );
    await _tapFinder(
      tester,
      find.byKey(const ValueKey('mastodon-credential-main')),
      scroll: _sheetScroll,
    );
    await _tapFinder(tester, find.byType(OxSwitch).at(1), scroll: _sheetScroll);
    await _tap(tester, '验证并连接', scroll: _sheetScroll);
    expect(credentials.credentialReads, everyElement(_agentId));
    expect(credentials.connectionAttempts, isEmpty);
    expect(credentials.bound.single.credentialId, selected.id);
    expect(credentials.bound.single.allowDrafts, isTrue);
    expect(find.text(_alias), findsOneWidget);
    expect(find.text('social.example · 已连接 · 社区发帖'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('凭据暂停后草稿不可发布，账号只能换绑为同一实例和身份的凭据', (tester) async {
    final original = _credential('main', '社区发帖');
    final replacement = _credential('replacement', '社区备用');
    final credentials = _FakeCredentialAccounts()
      ..saved.addAll([
        original,
        replacement,
        _credential('wrong-host', '不同实例', instance: 'https://other.example'),
        _credential('wrong-id', '不同账号', remoteId: '99'),
      ])
      ..seedDraft(account: _account(credential: original));
    addTearDown(credentials.dispose);
    await _mount(tester, _credentialsPage(credentials));
    await _tapFinder(tester, find.byKey(_libraryKey));
    await _tapFinder(
      tester,
      find.byKey(const ValueKey('agent-credential-pause-main')),
    );
    await _back(tester);
    expect(find.text('social.example · 凭据不可用 · 社区发帖'), findsOneWidget);

    await _tap(tester, '公开草稿');
    expect(find.text('凭据不可用。恢复或更换凭据后可发布此草稿。'), findsOneWidget);
    expect(find.text('发布帖子'), findsNothing);
    expect(credentials.published, isEmpty);
    await _back(tester);

    await _tap(tester, _alias);
    expect(find.text('凭据不可用'), findsOneWidget);
    await _tapFinder(tester, find.byKey(_editCredentialKey));
    expect(find.byKey(_tokenKey), findsNothing);
    expect(find.text('已选凭据不可用'), findsOneWidget);
    await _tapFinder(
      tester,
      find.byKey(_selectCredentialKey),
      scroll: _sheetScroll,
    );
    expect(
      find.byKey(const ValueKey('mastodon-credential-main')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('mastodon-credential-wrong-host')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('mastodon-credential-wrong-id')),
      findsNothing,
    );
    await _tapFinder(
      tester,
      find.byKey(const ValueKey('mastodon-credential-replacement')),
      scroll: _sheetScroll,
    );
    credentials.bindError = StateError('synthetic binding failure');
    await _tap(tester, '验证并更新', scroll: _sheetScroll);
    expect(find.text('未能绑定凭据'), findsOneWidget);
    expect(find.textContaining('synthetic binding failure'), findsNothing);
    expect(credentials.bound.single.credentialId, original.id);

    credentials.bindError = null;
    await _tap(tester, '验证并更新', scroll: _sheetScroll);
    expect(credentials.bound.single.credentialId, replacement.id);
    expect(credentials.bound.single.id, _account().id);
    expect(credentials.bound.single.allowDrafts, isTrue);
    expect(find.text(replacement.label), findsOneWidget);
    await _back(tester);
    await _tap(tester, '公开草稿');
    expect(find.text('发布帖子'), findsOneWidget);
  });

  testWidgets('凭据读取失败可重试，缺少匹配凭据时可改用手动令牌', (tester) async {
    final unavailable = _credential('main', '社区发帖');
    final credentials = _FakeCredentialAccounts()
      ..bound.add(_account(credential: unavailable, credentialAvailable: false))
      ..credentialReadError = StateError('synthetic read failure');
    addTearDown(credentials.dispose);
    await _mount(tester, _credentialsPage(credentials));

    await _tap(tester, _alias);
    await _tapFinder(tester, find.byKey(_editCredentialKey));
    expect(find.text('无法读取凭据'), findsOneWidget);
    expect(find.textContaining('synthetic read failure'), findsNothing);
    credentials.credentialReadError = null;
    await _tap(tester, '重试', scroll: _sheetScroll);
    expect(find.text('暂无匹配的凭据'), findsOneWidget);
    await _tapFinder(
      tester,
      find.byKey(_manualSourceKey),
      scroll: _sheetScroll,
    );
    await _enter(tester, find.byKey(_tokenKey), _token);
    await _tap(tester, '验证并更新', scroll: _sheetScroll);
    expect(
      credentials.connectionAttempts.single.replace?.credentialId,
      unavailable.id,
    );
    expect(credentials.bound.single.credentialId, isNull);
    expect(credentials.bound.single.credentialAvailable, isTrue);
    expect(find.text('更新访问令牌'), findsOneWidget);
    expect(find.text('凭据不可用'), findsNothing);
  });

  testWidgets('草稿显示完整纯文本，用户再次确认后才发布并展示帖子 ID', (tester) async {
    service.seedDraft();
    await _mount(tester, page());
    await _tap(tester, '公开草稿');
    expect(find.text(_body), findsOneWidget);
    expect(find.text('@observer'), findsOneWidget);
    expect(find.text(_instance), findsOneWidget);
    expect(find.text('可见范围 · 未列出'), findsOneWidget);
    expect(service.published, isEmpty);

    await _tap(tester, '发布帖子');
    expect(find.text('发布到 Mastodon？'), findsOneWidget);
    expect(find.textContaining('@observer（social.example）'), findsOneWidget);
    expect(service.published, isEmpty);
    await _tap(tester, '取消');
    expect(service.published, isEmpty);

    final pending = service.publishGate = Completer<void>();
    await _tap(tester, '发布帖子');
    await _tap(tester, '确认发布', settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('发送中'), findsOneWidget);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '发布帖子')).busy,
      isTrue,
    );
    expect(service.published.single.text, _body);
    expect(service.published.single.account?.agentId, _agentId);

    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('已发布'), findsOneWidget);
    expect(find.text('远端帖子 ID 72841'), findsOneWidget);
    expect(service.published, hasLength(1));
    expect(find.widgetWithText(OxButton, '发布帖子'), findsNothing);
  });

  testWidgets('失败说明与不确定状态可查，不确定草稿只能丢弃原稿', (tester) async {
    service.seedDraft(state: OxAgentDraftState.failed, detail: '令牌缺少发帖权限。');
    service.publishState = OxAgentDraftState.uncertain;
    await _mount(tester, page());
    await _tap(tester, '公开草稿');
    expect(find.text('发布失败'), findsOneWidget);
    expect(find.text('令牌缺少发帖权限。'), findsOneWidget);

    await _tap(tester, '发布帖子');
    await _tap(tester, '确认发布');
    expect(find.text('发布结果未确认'), findsOneWidget);
    expect(find.text('请先在 Mastodon 核对这条帖子的发布结果。'), findsOneWidget);
    expect(find.text(_body), findsOneWidget);
    expect(find.widgetWithText(OxButton, '发布帖子'), findsNothing);

    await _tap(tester, '丢弃原稿');
    await _tap(tester, '取消');
    expect(service.discarded, isEmpty);
    await _tap(tester, '丢弃原稿');
    await _tap(tester, '确认丢弃');
    expect(service.discarded.single.state, OxAgentDraftState.uncertain);
    expect(service.published, hasLength(1));
    expect(find.text('暂无草稿'), findsOneWidget);
    await _tap(tester, '活动');
    expect(find.text('结果未确认'), findsOneWidget);
    expect(find.text('丢弃草稿'), findsOneWidget);
  });

  testWidgets('活动按操作者筛选，读取失败可重试', (tester) async {
    service.dashboardError = StateError('synthetic database failure');
    await _mount(tester, page());
    await _tap(tester, '活动');
    expect(find.text('无法读取活动'), findsOneWidget);
    expect(find.textContaining('synthetic database'), findsNothing);
    service.dashboardError = null;
    await _tap(tester, '重试');
    expect(find.text('暂无活动'), findsOneWidget);

    service.addActivity(OxAgentAccountActor.user, OxAgentAccountAction.connect);
    service.addActivity(OxAgentAccountActor.agent, OxAgentAccountAction.home);
    service.addActivity(
      OxAgentAccountActor.workflow,
      OxAgentAccountAction.draft,
      result: OxAgentAccountResult.rejected,
      detail: '工作流未获授权。',
    );
    await tester.pumpAndSettle();
    expect(find.text('阅读关注流'), findsOneWidget);
    expect(find.text('连接账号'), findsOneWidget);
    await _tap(tester, '工作流');
    expect(find.text('工作流 · $_alias'), findsOneWidget);
    expect(find.text('未完成'), findsOneWidget);
    expect(find.text('工作流未获授权。'), findsOneWidget);
    expect(find.text('连接账号'), findsNothing);
    expect(find.text('阅读关注流'), findsNothing);
    await _tap(tester, 'Agent');
    expect(find.text('Agent · $_alias'), findsOneWidget);
    expect(find.text('阅读关注流'), findsOneWidget);
    expect(find.text('工作流未获授权。'), findsNothing);
  });

  testWidgets('活动详情使用原记录，草稿按需查看，失效后显示空状态', (tester) async {
    service.seedDraft();
    service.addActivity(OxAgentAccountActor.agent, OxAgentAccountAction.draft);
    final accounts = _ActivityAccounts(service);
    addTearDown(accounts.dispose);
    final entry = service.activity.single;
    await _mount(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => OxButton(
            label: '打开活动',
            onPressed: () => showOxAgentAccountActivity(
              context,
              accounts: accounts,
              agentId: _agentId,
              activityId: entry.id.toString(),
            ),
          ),
        ),
      ),
    );
    await _tap(tester, '打开活动');
    expect(find.text('活动详情'), findsOneWidget);
    expect(find.text('保存发帖草稿'), findsOneWidget);
    expect(accounts.draftReads, 0);

    await _tap(tester, '查看草稿');
    expect(accounts.draftReads, 1);
    expect(find.text(_body), findsOneWidget);
    expect(find.text('发布帖子'), findsNothing);
    expect(find.text('丢弃草稿'), findsNothing);

    accounts.clearActivity();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.text('找不到这条活动'), findsOneWidget);
    expect(find.text('查看草稿'), findsNothing);
  });

  testWidgets('切换 Agent 后，旧页面迟到的账号数据不会覆盖当前结果', (tester) async {
    final north = Completer<OxAgentAccountsDashboard>();
    service.dashboardGates[_agentId] = north.future;
    service.bound.add(_account(agentId: 'south', label: '南岸值班台'));
    final selection = ValueNotifier<String>(_agentId);
    addTearDown(selection.dispose);
    await _mount(
      tester,
      ValueListenableBuilder(
        valueListenable: selection,
        builder: (context, agentId, _) => page(
          agentId: agentId,
          name: agentId == _agentId ? _agentName : '南岸记录员',
        ),
      ),
      settle: false,
    );
    selection.value = 'south';
    await tester.pumpAndSettle();
    north.complete((
      accounts: [_account()],
      drafts: <OxAgentAccountDraft>[],
      activity: <OxAgentAccountActivity>[],
    ));
    await tester.pumpAndSettle();
    expect(find.text('南岸记录员'), findsOneWidget);
    expect(find.text('南岸值班台'), findsOneWidget);
    expect(find.text(_alias), findsNothing);
    expect(find.text(_agentName), findsNothing);
  });

  testWidgets('320dp、两倍字号、深色主题和软键盘下可以填写并核对草稿', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);
    service.seedDraft();
    await _mount(tester, page(), scale: 2, dark: true);
    await _tap(tester, '添加账号');
    await _enter(tester, _field('实例地址（HTTPS）'), _instance);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final tokenField = find.byKey(_tokenKey);
    await _reach(tester, tokenField, scroll: _sheetScroll);
    expect(tester.getBottomRight(tokenField).dy, lessThan(420));
    await _enter(tester, tokenField, _token);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await _tap(tester, '验证并连接', scroll: _sheetScroll);
    expect(service.connectionAttempts, hasLength(1));

    await _tap(tester, '公开草稿');
    await _reach(tester, find.text(_body), scroll: _pageScroll);
    expect(find.text(_body), findsOneWidget);
    await _tap(tester, '发布帖子');
    expect(find.text('发布到 Mastodon？'), findsOneWidget);
    await _tap(tester, '取消');
    expect(service.published, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mount(
  WidgetTester tester,
  Widget page, {
  double scale = 1,
  bool dark = false,
  bool settle = true,
}) async {
  final tokens = dark ? OxThemes.paperInkDark : OxThemes.paperInk;
  await tester.pumpWidget(
    MaterialApp(
      theme: OxThemes.toMaterialTheme(tokens),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: OxThemeScope(tokens: tokens, child: child!),
      ),
      home: page,
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

AgentAccountsPage _credentialsPage(_FakeCredentialAccounts service) =>
    AgentAccountsPage(
      accounts: service,
      agentId: _agentId,
      agentName: _agentName,
    );

Future<void> _back(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator)).pop();
  await tester.pumpAndSettle();
}

Finder get _sheetScroll => find
    .descendant(
      of: find.byType(SingleChildScrollView).last,
      matching: find.byType(Scrollable),
    )
    .first;

Finder get _pageScroll => find
    .descendant(
      of: find.byType(OxPageScaffold).last,
      matching: find.byType(Scrollable),
    )
    .first;

Finder _field(String label) => find.descendant(
  of: find.widgetWithText(OxTextField, label),
  matching: find.byType(TextFormField),
);

Future<void> _reach(
  WidgetTester tester,
  Finder target, {
  required Finder scroll,
}) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 135, scrollable: scroll);
  }
  await tester.ensureVisible(target);
  await tester.pump();
}

Future<void> _enter(WidgetTester tester, Finder target, String text) async {
  await _reach(tester, target, scroll: _sheetScroll);
  await tester.enterText(target, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

Future<void> _tap(
  WidgetTester tester,
  String label, {
  Finder? scroll,
  bool settle = true,
}) => _tapFinder(tester, find.text(label), scroll: scroll, settle: settle);

Future<void> _tapFinder(
  WidgetTester tester,
  Finder target, {
  Finder? scroll,
  bool settle = true,
}) async {
  await _reach(tester, target, scroll: scroll ?? _pageScroll);
  await tester.tap(target);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

OxAgentCredential _credential(
  String id,
  String label, {
  String agentId = _agentId,
  String instance = _instance,
  String remoteId = '45',
  bool paused = false,
}) => OxAgentCredential(
  id: id,
  agentId: agentId,
  label: label,
  origin: Uri.parse(instance),
  identity: OxAgentSocialIdentity(remoteId: remoteId, handle: '@observer'),
  revision: 1,
  paused: paused,
);

OxAgentAccount _account({
  String agentId = _agentId,
  String label = _alias,
  OxAgentCredential? credential,
  bool credentialAvailable = true,
}) => OxAgentAccount(
  id: 'account-$agentId',
  agentId: agentId,
  label: label,
  origin: Uri.parse(_instance),
  identity: const OxAgentSocialIdentity(remoteId: '45', handle: '@observer'),
  revision: 1,
  paused: false,
  allowRead: false,
  allowDrafts: true,
  allowAutomation: false,
  credentialId: credential?.id,
  credentialLabel: credential?.label,
  credentialAvailable: credentialAvailable,
);

typedef _ConnectionAttempt = ({
  String agentId,
  String instance,
  String label,
  bool read,
  bool drafts,
  bool workflow,
  OxAgentAccount? replace,
});

class _ActivityAccounts extends OxAgentAccountsService {
  _ActivityAccounts(this.fixture)
    : super(OxAgentAccountStore(null), isAgentActive: (id) => id == _agentId);

  final _FakeAccounts fixture;
  int draftReads = 0;

  @override
  Future<OxAgentAccountActivityDetail?> activityById(
    String agentId,
    String activityId,
  ) async {
    final entry = fixture.activity.firstOrNull;
    if (entry == null || agentId != _agentId || activityId != '${entry.id}') {
      return null;
    }
    return (activity: entry, draft: fixture.drafts.single);
  }

  @override
  Future<OxAgentDraftReview> reviewDraft(String agentId, String draftId) {
    draftReads++;
    return fixture.reviewDraft(agentId, draftId);
  }

  void clearActivity() {
    fixture.activity.clear();
    notifyListeners();
  }
}

class _FakeAccounts extends ChangeNotifier implements OxAgentAccounts {
  final bound = <OxAgentAccount>[];
  final drafts = <OxAgentAccountDraft>[];
  final activity = <OxAgentAccountActivity>[];
  final connectionAttempts = <_ConnectionAttempt>[];
  final published = <OxAgentDraftReview>[];
  final discarded = <OxAgentAccountDraft>[];
  final dashboardGates = <String, Future<OxAgentAccountsDashboard>>{};

  Completer<void>? connectGate;
  Completer<void>? publishGate;
  Object? connectError;
  Object? dashboardError;
  int canceledAttempts = 0;
  OxAgentDraftState publishState = OxAgentDraftState.published;

  @override
  Future<OxAgentAccountsDashboard> dashboard(String agentId) async {
    if (dashboardError case final error?) throw error;
    if (dashboardGates[agentId] case final pending?) return pending;
    return (
      accounts: bound.where((item) => item.agentId == agentId).toList(),
      drafts: drafts.where((item) => item.agentId == agentId).toList(),
      activity: agentId == _agentId
          ? activity.reversed.toList()
          : <OxAgentAccountActivity>[],
    );
  }

  @override
  Future<OxAgentAccount> connect({
    required String agentId,
    required String instance,
    required String label,
    required String accessToken,
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
    OxAgentAccount? replace,
    void Function()? checkCurrent,
  }) async {
    checkCurrent?.call();
    connectionAttempts.add((
      agentId: agentId,
      instance: instance,
      label: label,
      read: allowRead,
      drafts: allowDrafts,
      workflow: allowAutomation,
      replace: replace,
    ));
    await connectGate?.future;
    try {
      checkCurrent?.call();
    } on OxAgentAccountException {
      canceledAttempts++;
      rethrow;
    }
    if (connectError case final error?) throw error;
    final account = OxAgentAccount(
      id: replace?.id ?? 'bound-${bound.length}',
      agentId: agentId,
      label: label,
      origin: Uri.parse(instance),
      identity: const OxAgentSocialIdentity(
        remoteId: '45',
        handle: '@observer',
      ),
      revision: (replace?.revision ?? 0) + 1,
      paused: replace?.paused ?? false,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: allowAutomation,
    );
    if (replace == null) {
      bound.add(account);
    } else {
      bound[bound.indexOf(replace)] = account;
    }
    notifyListeners();
    return account;
  }

  @override
  Future<void> updatePermissions(
    OxAgentAccount account, {
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
  }) async {
    _replaceAccount(
      account,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: allowAutomation,
    );
  }

  @override
  Future<void> setPaused(OxAgentAccount account, bool paused) async =>
      _replaceAccount(account, paused: paused);

  void _replaceAccount(
    OxAgentAccount account, {
    bool? allowRead,
    bool? allowDrafts,
    bool? allowAutomation,
    bool? paused,
    bool? credentialAvailable,
  }) {
    bound[bound.indexOf(account)] = OxAgentAccount(
      id: account.id,
      agentId: account.agentId,
      label: account.label,
      origin: account.origin,
      identity: account.identity,
      revision: account.revision + 1,
      paused: paused ?? account.paused,
      allowRead: allowRead ?? account.allowRead,
      allowDrafts: allowDrafts ?? account.allowDrafts,
      allowAutomation: allowAutomation ?? account.allowAutomation,
      credentialId: account.credentialId,
      credentialLabel: account.credentialLabel,
      credentialAvailable: credentialAvailable ?? account.credentialAvailable,
    );
    notifyListeners();
  }

  @override
  Future<void> revoke(OxAgentAccount account) async {
    bound.remove(account);
    notifyListeners();
  }

  void seedDraft({
    OxAgentAccount? account,
    OxAgentDraftState state = OxAgentDraftState.pending,
    String? detail,
  }) {
    final target = account ?? _account();
    bound.add(target);
    drafts.add(
      OxAgentAccountDraft(
        id: 'note',
        agentId: _agentId,
        accountId: target.id,
        accountLabel: '公开草稿',
        visibility: OxAgentPostVisibility.unlisted,
        state: state,
        createdAtMs: _time,
        attempt: 0,
        detail: detail,
      ),
    );
  }

  @override
  Future<OxAgentDraftReview> reviewDraft(String agentId, String draftId) async {
    final draft = drafts.singleWhere(
      (item) => item.agentId == agentId && item.id == draftId,
    );
    final account = bound
        .where((item) => item.id == draft.accountId)
        .firstOrNull;
    return (account: account, draft: draft, text: _body);
  }

  @override
  Future<OxAgentAccountDraft> publish(OxAgentDraftReview review) async {
    published.add(review);
    await publishGate?.future;
    final remoteId = publishState == OxAgentDraftState.published
        ? '72841'
        : null;
    final updated = _replaceDraft(
      review.draft,
      publishState,
      remoteId: remoteId,
      detail: remoteId == null ? '实例未返回确认。' : null,
    );
    addActivity(
      OxAgentAccountActor.user,
      OxAgentAccountAction.publish,
      result: remoteId == null
          ? OxAgentAccountResult.uncertain
          : OxAgentAccountResult.succeeded,
      remoteId: remoteId,
    );
    return updated;
  }

  @override
  Future<void> discardDraft(OxAgentAccountDraft draft) async {
    discarded.add(draft);
    _replaceDraft(draft, OxAgentDraftState.discarded);
    addActivity(OxAgentAccountActor.user, OxAgentAccountAction.discard);
  }

  OxAgentAccountDraft _replaceDraft(
    OxAgentAccountDraft draft,
    OxAgentDraftState state, {
    String? remoteId,
    String? detail,
  }) {
    final updated = OxAgentAccountDraft(
      id: draft.id,
      agentId: draft.agentId,
      accountId: draft.accountId,
      accountLabel: draft.accountLabel,
      visibility: draft.visibility,
      state: state,
      createdAtMs: draft.createdAtMs,
      attempt: draft.attempt + 1,
      remoteId: remoteId,
      detail: detail,
    );
    drafts[drafts.indexOf(draft)] = updated;
    return updated;
  }

  void addActivity(
    OxAgentAccountActor actor,
    OxAgentAccountAction action, {
    OxAgentAccountResult result = OxAgentAccountResult.succeeded,
    String? remoteId,
    String? detail,
  }) {
    activity.add(
      OxAgentAccountActivity(
        id: activity.length + 1,
        accountLabel: _alias,
        action: action,
        result: result,
        actor: actor,
        atMs: _time + activity.length * 1000,
        remoteId: remoteId,
        detail: detail,
      ),
    );
    notifyListeners();
  }
}

class _FakeCredentialAccounts extends _FakeAccounts
    implements OxAgentCredentials {
  final saved = <OxAgentCredential>[];
  final credentialReads = <String>[];
  Object? credentialReadError;
  Object? bindError;

  @override
  Future<List<OxAgentCredential>> credentialsFor(String agentId) async {
    credentialReads.add(agentId);
    if (credentialReadError case final error?) throw error;
    return saved.toList();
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
  }) async {
    checkCurrent?.call();
    if (bindError case final error?) throw error;
    final account = OxAgentAccount(
      id: replace?.id ?? 'bound-${bound.length}',
      agentId: agentId,
      label: label.isEmpty ? credential.identity.handle : label,
      origin: credential.origin,
      identity: credential.identity,
      revision: (replace?.revision ?? 0) + 1,
      paused: replace?.paused ?? false,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: allowAutomation,
      credentialId: credential.id,
      credentialLabel: credential.label,
    );
    if (replace == null) {
      bound.add(account);
    } else {
      bound[bound.indexOf(replace)] = account;
    }
    notifyListeners();
    return account;
  }

  @override
  Future<void> setCredentialPaused(
    OxAgentCredential credential,
    bool paused,
  ) async {
    saved[saved.indexOf(credential)] = OxAgentCredential(
      id: credential.id,
      agentId: credential.agentId,
      label: credential.label,
      origin: credential.origin,
      identity: credential.identity,
      revision: credential.revision + 1,
      paused: paused,
    );
    final linked = bound
        .where((account) => account.credentialId == credential.id)
        .toList();
    if (linked.isEmpty) notifyListeners();
    for (final account in linked) {
      _replaceAccount(account, credentialAvailable: !paused);
    }
  }

  @override
  Future<OxAgentCredential> createMastodonCredential({
    required String agentId,
    required String label,
    required String instance,
    required String accessToken,
    void Function()? checkCurrent,
  }) => throw UnimplementedError();

  @override
  Future<OxAgentCredential> rotateMastodonCredential(
    OxAgentCredential credential,
    String accessToken, {
    void Function()? checkCurrent,
  }) => throw UnimplementedError();

  @override
  Future<void> revokeCredential(OxAgentCredential credential) =>
      throw UnimplementedError();
}
