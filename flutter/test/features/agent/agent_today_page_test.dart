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
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';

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
}
