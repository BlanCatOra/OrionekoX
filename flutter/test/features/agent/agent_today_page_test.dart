import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/agents/ox_agent_day_timeline.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

const _north = OxAgentSummary(id: 'north', name: '北岸记录员');
const _south = OxAgentSummary(id: 'south', name: '南岸记录员');

class _Providers extends OxAppProviders {
  _Providers(this._diary, OxAgentAccountsService accounts)
    : super(
        providedAgentAccounts: accounts,
        initialTheme: OxThemeVariant.obsidianGlass,
      );

  final OxAgentDiaryStore _diary;

  @override
  OxAgentDiaryStore get agentDiaryStore => _diary;
}

OxWorkspaceFile _artifact(String path, String owner, DateTime at) {
  return OxWorkspaceFile(
    path: path,
    kind: OxWorkspaceFileKind.code,
    content: 'Parcel index for the reading room.',
    isArtifact: true,
    artifactSource: (
      agentId: owner,
      sessionId: 'reading',
      messageId: path,
      digest: 'a' * 64,
    ),
    publication: OxWorkspacePublication(
      id: 'b' * 64,
      publishedAtMs: at.millisecondsSinceEpoch,
      versionDigest: 'c' * 64,
    ),
  );
}

void main() {
  Finder text(String name) => find.text(name, findRichText: true);

  late Directory directory;
  late _Providers providers;
  late OxAgentDiaryStore diary;
  late OxAgentAccountsService accounts;
  late DateTime day;
  late DateTime clock;
  late OxAgentDayTimeline timeline;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ox_agent_today_');
    final vault = SyntheticKeyedVault();
    diary = OxAgentDiaryStore(
      null,
      vault: vault,
      resolveDirectory: () async => '${directory.path}/diary',
      canAuthenticate: () async => true,
      authenticate: () async => true,
    );
    final diaryEntry = await diary.append(
      agentId: _north.id,
      id: 'note-1',
      title: '北岸札记',
      markdown: '登记了三包阅读材料。',
    );
    day = DateUtils.dateOnly(
      DateTime.fromMillisecondsSinceEpoch(diaryEntry.createdAtMs),
    );
    clock = day.add(const Duration(hours: 18));
    await diary.append(
      agentId: _south.id,
      id: 'note-2',
      title: '另一位记录员的日记',
      markdown: '今天登记的别册。',
    );
    final accountStore = OxAgentAccountStore(
      null,
      vault: vault,
      resolveDirectory: () async => '${directory.path}/accounts',
      now: () => day.add(const Duration(hours: 8)),
    );
    accounts = OxAgentAccountsService(
      accountStore,
      isAgentActive: (id) => providers.activeAgentById(id) != null,
    );
    providers = _Providers(diary, accounts)
      ..upsertAgent(_north)
      ..upsertAgent(_south);
    final account = await accountStore.saveAccount(
      agentId: _north.id,
      origin: Uri.parse('https://social.example'),
      label: '阅读社',
      identity: const OxAgentSocialIdentity(remoteId: '21', handle: 'archiver'),
      accessToken: 'fixture-reading-access',
      allowRead: true,
      allowDrafts: false,
      allowAutomation: false,
    );
    await accountStore.recordHome(
      account,
      actor: OxAgentAccountActor.agent,
      sessionId: 'reading',
      result: OxAgentAccountResult.succeeded,
      detail: 'read_count=2',
    );
    providers.workspaceStore
      ..upsert(_artifact('today.md', _north.id, day))
      ..upsert(
        _artifact(
          'yesterday.md',
          _north.id,
          day.subtract(const Duration(seconds: 1)),
        ),
      )
      ..upsert(_artifact('other.md', _south.id, day))
      ..upsert(
        _artifact('tomorrow.md', _north.id, DateUtils.addDaysToDate(day, 1)),
      );
    timeline = await OxAgentDayTimeline.read(
      agentId: _north.id,
      day: day,
      workspace: providers.workspaceStore,
      diary: diary,
      accounts: accounts,
    );
  });

  tearDown(() async {
    providers.dispose();
    await directory.delete(recursive: true);
  });

  testWidgets('按本地日期合并实际来源并打开原记录，锁定后占位没有日记标识', (tester) async {
    expect(
      timeline.events.whereType<OxAgentDayArtifact>().single.file.path,
      'today.md',
    );
    expect(
      timeline.events.whereType<OxAgentDayDiary>().single.stamp.id,
      'note-1',
    );
    expect(timeline.events.whereType<OxAgentDayCommunity>(), hasLength(2));
    final timestamps = timeline.events.map((event) => event.atMs).toList();
    expect(timestamps, [...timestamps]..sort((a, b) => b.compareTo(a)));

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 1040);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: OxThemeHost(
            controller: providers.themeController,
            child: child!,
          ),
        ),
        home: AgentTodayPage(
          providers: providers,
          agentId: _north.id,
          clock: () => clock,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(text('今天'), findsOneWidget);
    expect(text('today.md'), findsOneWidget);
    expect(text('yesterday.md'), findsNothing);
    expect(text('other.md'), findsNothing);
    expect(text('tomorrow.md'), findsNothing);
    expect(text('北岸札记'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.bySemanticsLabel('前一天'));
    await tester.pumpAndSettle();
    expect(text('yesterday.md'), findsOneWidget);
    expect(text('today.md'), findsNothing);
    await tester.tap(text('回到今天'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(text('写了一篇日记'));
    await tester.tap(text('写了一篇日记'));
    await tester.pumpAndSettle();
    expect(text('北岸札记'), findsOneWidget);
    expect(text('另一位记录员的日记'), findsNothing);
      await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.runAsync(() => diary.setProtected(_north.id, true));
    await tester.pumpAndSettle();
    expect(text('日记已加锁'), findsOneWidget);
    expect(text('写了一篇日记'), findsNothing);
    expect(text('北岸札记'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('任务行显示来源和阶段，工作流使用原轮去重并保留运行记录', (tester) async {
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    final store = OxWorkflowStore.open(null);
    final workflows = OxWorkflowRuntime(store, chat);
    addTearDown(() {
      workflows.dispose();
      chat.dispose();
    });
    const workflowSessionTitle = '自动核对用会话';
    chat.createSession(workflowSessionTitle, agentId: _north.id);
    final session = chat.activeSessionId;
    OxWorkflowRun enqueue(String name) => store.enqueue(
      store
          .save(
            name: name,
            agent: _north.id,
            session: session,
            prompt: '核对借阅记录。',
            trigger: OxWorkflowTrigger.manual,
          )
          .id,
    );
    final run = enqueue('核对借阅');
    expect(store.claim(run.id, time: clock), isTrue);
    enqueue('核对归还');
    final runTask = (
      agent: _north.id,
      session: session,
      message: run.replyId,
      turn: run.questionId,
    );
    chat.messages.add(
      OxChatMessage(
        id: runTask.message,
        turnId: runTask.turn,
        isUser: false,
        text: '',
        deliveryState: 'streaming',
      ),
    );
    const ubuntu = (
      agent: 'north',
      session: 'ubuntu',
      message: 'ubuntu-reply',
      turn: 'ubuntu-turn',
    );
    final source = Object();
    providers.agentPresence.updateConversationTasks(source, [
      (
        task: runTask,
        sessionTitle: workflowSessionTitle,
        source: OxAgentConversationSource.api,
        stage: OxAgentTaskStage.responding,
        updatedAtMs: clock.millisecondsSinceEpoch,
      ),
      (
        task: ubuntu,
        sessionTitle: '检查本地图册',
        source: OxAgentConversationSource.ubuntu,
        stage: OxAgentTaskStage.tool,
        updatedAtMs: clock.millisecondsSinceEpoch,
      ),
    ]);
    final opened = <OxChatTaskRef>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeHost(controller: providers.themeController, child: child!),
        home: AgentTodayPage(
          providers: providers,
          agentId: _north.id,
          workflows: workflows,
          openChat: opened.add,
          clock: () => clock,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder row(String title) => find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title == title,
    );
    final active = row('核对借阅');
    expect(
      tester.widget<OxListTile>(active).subtitle,
      startsWith('工作流 · API 对话 · 正在生成回复\n更新于 '),
    );
    expect(
      tester.widget<OxListTile>(row('核对归还')).subtitle,
      startsWith('工作流 · 等待运行'),
    );
    expect(row(workflowSessionTitle), findsNothing);
    final local = row('检查本地图册');
    expect(
      tester.widget<OxListTile>(local).subtitle,
      startsWith('本机 Ubuntu · 正在执行工具\n更新于 '),
    );

    await tester.ensureVisible(active);
    await tester.pump();
    await tester.tap(active.hitTestable());
    await tester.pumpAndSettle();
    expect(text('运行记录'), findsWidgets);
    expect(opened, isEmpty);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(local);
    await tester.pump();
    await tester.tap(local.hitTestable());
    await tester.pumpAndSettle();
    expect(opened, [ubuntu]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
