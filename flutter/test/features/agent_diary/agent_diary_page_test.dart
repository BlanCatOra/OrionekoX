import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent_diary/agent_diary_page.dart';
import 'package:ox_chat/ox_chat.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

const _north = OxAgentSummary(id: 'north', name: '北岸记录员');
const _south = OxAgentSummary(id: 'south', name: '南岸记录员');
const _northTitle = '北岸札记';
const _southTitle = '南岸札记';
const _markdown = '## 样品登记\n\n**详细观察**\n\n```text\n天气晴\n```';
const _channel = MethodChannel('orionekox/agent-diary');

void main() {
  late Directory directory;
  late _GateVault vault;
  late _DiaryProviders providers;
  late OxAgentDiaryStore store;
  late GlobalKey<NavigatorState> navigation;
  late Future<bool> Function() authenticate;
  late Future<bool> Function() protect;
  late int authRequests;
  late bool lockSupported;
  late List<({String token, bool enabled})> screenRequests;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('agent-diary-page-');
    vault = _GateVault();
    authenticate = () async => true;
    protect = () async => true;
    authRequests = 0;
    lockSupported = true;
    screenRequests = [];
    store = OxAgentDiaryStore(
      null,
      resolveDirectory: () async => directory.path,
      vault: vault,
      canAuthenticate: () async => lockSupported,
      authenticate: () {
        authRequests++;
        return authenticate();
      },
    );
    await store.isProtected(_north.id);
    providers = _DiaryProviders(store)
      ..upsertAgent(_north)
      ..upsertAgent(_south);
    navigation = GlobalKey<NavigatorState>();
  });

  tearDown(() async {
    providers.dispose();
    await directory.delete(recursive: true);
  });

  Future<OxAgentDiaryReceipt> append(OxAgentSummary agent) => store.append(
    agentId: agent.id,
    id: 'entry',
    title: agent.id == _north.id ? _northTitle : _southTitle,
    markdown: _markdown,
  );

  Future<void> mount(
    WidgetTester tester,
    Widget page, {
    double fontScale = 1,
  }) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method != 'protectScreen') throw MissingPluginException();
      final token = call.arguments['token'] as String;
      final enabled = call.arguments['enabled'] as bool;
      screenRequests.add((token: token, enabled: enabled));
      return !enabled || await protect();
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigation,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(fontScale)),
          child: OxThemeHost(
            controller: providers.themeController,
            child: child!,
          ),
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  AgentDiaryPage book(OxAgentSummary agent) =>
      AgentDiaryPage(providers: providers, agentId: agent.id);

  Widget launcher({String? entryId, DateTime? day}) => Scaffold(
    body: Builder(
      builder: (context) => OxButton(
        label: '打开日记',
        onPressed: () => showOxAgentDiary(
          context,
          providers: providers,
          agentId: _north.id,
          entryId: entryId,
          day: day,
        ),
      ),
    ),
  );

  Finder action(String label) => find.byWidgetPredicate(
    (widget) => widget is OxIconButton && widget.semanticLabel == label,
  );

  Finder dateLabel(OxAgentDiaryReceipt receipt) {
    final date = DateTime.fromMillisecondsSinceEpoch(receipt.createdAtMs);
    return find.text(
      '${date.year}年${date.month}月${date.day}日',
      skipOffstage: false,
    );
  }

  testWidgets('详情与工作区打开各自所选的 Agent 日记', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.reset);
    await append(_north);
    await append(_south);
    providers.setAgent(_south.id);
    await mount(
      tester,
      AgentDetailPage(providers: providers, agentId: _north.id),
    );

    await tap(tester, find.text('日记'));
    expect(find.text('北岸记录员的日记'), findsOneWidget);
    expect(find.text(_northTitle), findsOneWidget);
    expect(find.text(_southTitle), findsNothing);
    navigation.currentState!.pop();
    await tester.pumpAndSettle();

    await mount(tester, AgentWorkspacePage(providers: providers));
    final card = find.ancestor(
      of: find.text(_south.name),
      matching: find.byType(OxCard),
    );
    await tap(tester, find.descendant(of: card, matching: find.text('日记')));
    expect(find.text('南岸记录员的日记'), findsOneWidget);
    expect(find.text(_southTitle), findsOneWidget);
    expect(find.text(_northTitle), findsNothing);

    await tap(tester, find.text(_southTitle));
    expect(find.byType(OxEditorialMarkdown), findsOneWidget);
    await tap(tester, action('删除日记'));
    await tap(tester, find.text('取消'));
    expect(find.text(_southTitle), findsOneWidget);
    await tap(tester, action('删除日记'));
    await tap(tester, find.text('删除'));
    expect(find.text('暂无日记'), findsOneWidget);
    final otherBook = (await store.open(_north.id))!;
    expect((await otherBook.list()).single.title, _northTitle);
    otherBook.close();
  });

  testWidgets('精确跳转在解锁后展开首批之外的日记，并可切回完整分页', (tester) async {
    final receipt = await append(_north);
    for (var i = 1; i <= 41; i++) {
      await store.append(
        agentId: _north.id,
        id: 'recent-$i',
        title: '近期札记 $i',
        markdown: _markdown,
      );
    }
    await store.setProtected(_north.id, true);
    authRequests = 0;
    final date = DateTime.fromMillisecondsSinceEpoch(receipt.createdAtMs);
    final previousDay = DateTime(date.year, date.month, date.day - 1);
    await mount(tester, launcher(entryId: receipt.id, day: previousDay));

    await tap(tester, find.text('打开日记'));
    final route = ModalRoute.of(tester.element(find.byType(AgentDiaryPage)))!;
    expect(route.allowSnapshotting, isFalse);
    expect(find.text('日记已锁定'), findsOneWidget);
    expect(find.text(_northTitle), findsNothing);
    expect(dateLabel(receipt), findsNothing);
    expect(screenRequests.single.enabled, isTrue);
    expect(authRequests, 0);
    expect(vault.reads, 0);

    await tap(tester, find.text('解锁日记'));
    expect(authRequests, 1);
    expect(vault.readSizes, [1]);
    expect(find.text(_northTitle), findsOneWidget);
    expect(find.text('近期札记 41'), findsNothing);
    expect(
      tester.widget<OxEditorialMarkdown>(find.byType(OxEditorialMarkdown)).text,
      _markdown,
    );

    await tap(tester, action('查看全部日记'));
    expect(authRequests, 1);
    expect(vault.readSizes, [1, 41]);
    expect(find.text('近期札记 41'), findsOneWidget);
    expect(find.text(_northTitle), findsNothing);
    final loadMore = find.text('加载更早的日记');
    await tester.scrollUntilVisible(loadMore, 400);
    await tap(tester, loadMore);
    await tester.scrollUntilVisible(find.text(_northTitle), 160);
    expect(find.text(_northTitle), findsOneWidget);
    expect(vault.readSizes, [1, 41, 42]);
  });

  testWidgets('指定日期的受保护日记在验证后按日期读取', (tester) async {
    final receipt = await append(_north);
    await store.setProtected(_north.id, true);
    authRequests = 0;
    final date = DateTime.fromMillisecondsSinceEpoch(receipt.createdAtMs);
    await mount(
      tester,
      launcher(day: DateTime(date.year, date.month, date.day - 1)),
    );

    await tap(tester, find.text('打开日记'));
    expect(find.text('日记已锁定'), findsOneWidget);
    expect(find.text('当天暂无日记'), findsNothing);
    expect(action('查看全部日记'), findsNothing);
    expect(vault.reads, 0);
    await tap(tester, find.text('解锁日记'));
    expect(authRequests, 1);
    expect(find.text('当天暂无日记'), findsOneWidget);
    expect(vault.reads, 0);

    await tap(tester, action('查看全部日记'));
    expect(find.text(_northTitle), findsOneWidget);
    expect(vault.reads, 1);
    expect(authRequests, 1);
  });

  testWidgets('取消设备验证后不读取日记，完成验证后等前台恢复', (tester) async {
    await append(_north);
    expect(await store.setProtected(_north.id, true), isTrue);
    authRequests = 0;
    authenticate = () async => false;
    await mount(tester, book(_north));

    expect(screenRequests.single.enabled, isTrue);
    await tap(tester, find.text('解锁日记'));
    expect(authRequests, 1);
    expect(vault.reads, 0);
    expect(find.text('未完成设备验证。'), findsOneWidget);
    expect(find.text(_northTitle), findsNothing);

    final credential = Completer<bool>();
    authenticate = () => credential.future;
    await tester.tap(find.text('解锁日记'));
    await tester.pump();
    expect(authRequests, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    credential.complete(true);
    await tester.pump();
    expect(vault.reads, 0);
    expect(find.text(_northTitle), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(vault.reads, 1);
    expect(find.text(_northTitle), findsOneWidget);
  });

  testWidgets('缺少截图保护回执时保留锁定并禁止读取', (tester) async {
    await append(_north);
    await store.setProtected(_north.id, true);
    await mount(tester, book(_north));
    final screen = Completer<bool>();
    protect = () => screen.future;
    await tester.tap(find.text('解锁日记'));
    await tester.pump();
    expect(screenRequests, hasLength(2));
    expect(vault.reads, 0);
    expect(find.text(_northTitle), findsNothing);
    screen.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('日记已锁定'), findsOneWidget);
    expect(find.text('暂时无法保护日记画面。'), findsOneWidget);
    expect(vault.reads, 0);
  });

  testWidgets('后台与路由覆盖清空标题、日期和正文', (tester) async {
    final receipt = await append(_north);
    await store.setProtected(_north.id, true);
    await mount(tester, book(_north));
    await tap(tester, find.text('解锁日记'));
    await tap(tester, find.text(_northTitle));
    expect(dateLabel(receipt), findsOneWidget);
    expect(find.byType(OxEditorialMarkdown), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(dateLabel(receipt), findsNothing);
    expect(find.text(_northTitle, skipOffstage: false), findsNothing);
    expect(find.byType(OxEditorialMarkdown, skipOffstage: false), findsNothing);
    expect(screenRequests.every((request) => request.enabled), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('日记已锁定'), findsOneWidget);
    expect(dateLabel(receipt), findsNothing);

    await tap(tester, find.text('解锁日记'));
    final originalToken = screenRequests.last.token;
    unawaited(
      navigation.currentState!.push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('另一页'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_northTitle, skipOffstage: false), findsNothing);
    expect(dateLabel(receipt), findsNothing);
    expect(screenRequests.last, (token: originalToken, enabled: false));
    navigation.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('日记已锁定'), findsOneWidget);
  });

  testWidgets('旧书页的迟到验证不会打开另一位 Agent 的日记', (tester) async {
    await append(_north);
    await append(_south);
    await store.setProtected(_north.id, true);
    await store.setProtected(_south.id, true);
    final selected = ValueNotifier(_north);
    addTearDown(selected.dispose);
    await mount(
      tester,
      ValueListenableBuilder(
        valueListenable: selected,
        builder: (_, agent, _) => book(agent),
      ),
    );
    final credential = Completer<bool>();
    authenticate = () => credential.future;
    await tester.tap(find.text('解锁日记'));
    await tester.pump();
    final firstToken = screenRequests.single.token;

    selected.value = _south;
    await tester.pumpAndSettle();
    expect(find.text('南岸记录员的日记'), findsOneWidget);
    expect(screenRequests, contains((token: firstToken, enabled: false)));
    final secondToken = screenRequests
        .lastWhere((request) => request.enabled)
        .token;
    expect(secondToken, isNot(firstToken));
    credential.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('日记已锁定'), findsOneWidget);
    expect(find.text(_northTitle, skipOffstage: false), findsNothing);
    expect(find.text(_southTitle), findsNothing);
    expect(vault.reads, 0);
  });

  testWidgets('Agent 归档后丢弃已经发出的日记读取', (tester) async {
    final receipt = await append(_north);
    await store.setProtected(_north.id, true);
    await mount(tester, book(_north));
    final read = Completer<void>();
    vault.readGate = read;
    await tester.tap(find.text('解锁日记'));
    await tester.pump();
    expect(vault.reads, 1);

    providers.upsertAgent(_north.copyWith(archived: true));
    await tester.pumpAndSettle();
    read.complete();
    await tester.pumpAndSettle();
    expect(find.text('Agent 资料已不可用'), findsOneWidget);
    expect(dateLabel(receipt), findsNothing);
    expect(find.text(_northTitle, skipOffstage: false), findsNothing);
    expect(find.byType(OxEditorialMarkdown, skipOffstage: false), findsNothing);
  });

  testWidgets('启用锁立即合上书页，关闭锁需要再验证', (tester) async {
    final receipt = await append(_north);
    await mount(tester, book(_north));
    expect(find.text(_northTitle), findsOneWidget);
    final credential = Completer<bool>();
    authenticate = () => credential.future;
    await tester.tap(action('启用日记锁'));
    await tester.pump();
    expect(authRequests, 1);
    expect(dateLabel(receipt), findsNothing);
    expect(find.text(_northTitle), findsNothing);
    credential.complete(true);
    await tester.pumpAndSettle();
    expect(await store.isProtected(_north.id), isTrue);
    expect(find.text('日记已锁定'), findsOneWidget);
    expect(find.text(_northTitle), findsNothing);

    authenticate = () async => true;
    await tap(tester, action('关闭日记锁'));
    expect(authRequests, 2);
    expect(await store.isProtected(_north.id), isFalse);
    expect(find.text(_northTitle), findsOneWidget);
  });

  testWidgets('320dp 与两倍字号可以阅读、确认删除和查看设备锁状态', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);
    await append(_north);
    lockSupported = false;
    await mount(tester, book(_north), fontScale: 2);
    expect(tester.widget<OxIconButton>(action('设备锁不可用')).onPressed, isNull);
    await tap(tester, find.text(_northTitle));
    expect(
      tester.widget<OxEditorialMarkdown>(find.byType(OxEditorialMarkdown)).text,
      _markdown,
    );
    expect(find.text('样品登记', findRichText: true), findsOneWidget);
    expect(find.text('复制'), findsNothing);
    await tap(tester, action('删除日记'));
    await tap(tester, find.text('取消'));
  });
}

class _DiaryProviders extends OxAppProviders {
  _DiaryProviders(this._diary);

  final OxAgentDiaryStore _diary;

  @override
  OxAgentDiaryStore get agentDiaryStore => _diary;
}

class _GateVault extends SyntheticKeyedVault {
  Completer<void>? readGate;
  final readSizes = <int>[];

  int get reads => readSizes.length;

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async {
    readSizes.add(entries.length);
    await readGate?.future;
    return super.unwrapBatch(entries);
  }
}
