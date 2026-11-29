import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agents/ox_agent_day_timeline.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/features/agent/agent_reading_page.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

const _north = OxAgentSummary(id: 'north', name: '北岸记录员');
const _south = OxAgentSummary(id: 'south', name: '南岸记录员');
const _source = OxWorkspaceFile(
  path: '河道笔记 (2).md',
  sourceName: '河道笔记.md',
  content: '北岸的石阶低于堤顶。',
);
const _reflection = '堤顶适合作为潮位观察点。';

class _Providers extends OxAppProviders {
  _Providers(this.clock) : super(initialTheme: OxThemeVariant.obsidianGlass);

  final DateTime Function() clock;

  late final _reading = OxAgentReadingStore(null, workspaceStore, now: clock);

  @override
  OxAgentReadingStore get agentReading => _reading;
}

void main() {
  testWidgets('确认时源文件变化会拒绝，阅读记录归属与日期可从个人空间核对', (tester) async {
    final day = DateTime(2026, 9, 17);
    final yesterday = DateUtils.addDaysToDate(day, -1);
    var now = yesterday.add(const Duration(hours: 22));
    final providers = _Providers(() => now)
      ..upsertAgent(_north)
      ..upsertAgent(_south)
      ..setAgent(_south.id);
    addTearDown(providers.dispose);
    providers.workspaceStore
      ..upsert(const OxWorkspaceFile(path: '河道笔记.md', content: '南岸的观测点已迁移。'))
      ..upsert(_source)
      ..upsert(
        const OxWorkspaceFile(
          path: '测站照片.png',
          kind: OxWorkspaceFileKind.image,
        ),
      );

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
          clock: () => day.add(const Duration(hours: 18)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder text(String value) => find.text(value, findRichText: true);

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(text('阅读清单'));
    expect(text('暂无阅读资料'), findsOneWidget);
    await tap(text('添加资料'));
    expect(text('添加给 北岸记录员'), findsOneWidget);
    expect(text(_source.sourceName!), findsNWidgets(2));
    expect(text('测站照片.png'), findsNothing);
    expect(text(_source.content), findsNothing);
    await tap(text('共享文件 · ${_source.path}'));
    expect(text('将“${_source.path}”（共享文件）加入 北岸记录员 的阅读清单？'), findsOneWidget);

    providers.workspaceStore.updateContent(_source.path, '北岸测得的潮位与潮汐表一致。');
    await tap(text('加入清单'));
    expect(text('所选资料已发生变化，请重新选择。'), findsOneWidget);
    expect(await providers.agentReading.items(_north.id), isEmpty);

    await tap(text('添加资料'));
    await tap(text('共享文件 · ${_source.path}'));
    await tap(text('加入清单'));
    final item = (await providers.agentReading.items(_north.id)).single;
    expect(item.path, _source.path);
    expect(await providers.agentReading.items(_south.id), isEmpty);
    expect(text('待读 · 共享文件 · ${_source.path}'), findsOneWidget);

    now = yesterday.add(const Duration(hours: 23));
    final page = (await providers.agentReading.readPage(
      _north.id,
      itemId: item.id,
    ))!;
    await tester.pumpAndSettle();
    expect(text('阅读中 · 0% · 共享文件 · ${_source.path}'), findsOneWidget);

    now = day.add(const Duration(hours: 9));
    await providers.agentReading.finish(
      _north.id,
      item.id,
      page.token,
      _reflection,
    );
    await tester.pumpAndSettle();
    expect(text('已读 · 共享文件 · ${_source.path}'), findsOneWidget);

    final todayTimeline = await OxAgentDayTimeline.read(
      agentId: _north.id,
      day: day,
      reading: providers.agentReading,
    );
    final yesterdayTimeline = await OxAgentDayTimeline.read(
      agentId: _north.id,
      day: yesterday,
      reading: providers.agentReading,
    );
    expect(
      todayTimeline.events.whereType<OxAgentDayReading>().single.event.finished,
      isTrue,
    );
    expect(
      yesterdayTimeline.events
          .whereType<OxAgentDayReading>()
          .single
          .event
          .finished,
      isFalse,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(find.bySemanticsLabel('前一天'));
    await tap(text(_source.sourceName!));
    expect(text('读后感'), findsOneWidget);
    expect(text(_reflection), findsOneWidget);

    providers.workspaceStore.updateContent(_source.path, '另一个文件版本。');
    await tester.pumpAndSettle();
    expect(text('原文版本已不可用。'), findsOneWidget);
    expect(text(_reflection), findsOneWidget);

    final delete = find.widgetWithText(OxButton, '删除阅读记录');
    await tester.scrollUntilVisible(
      delete,
      120,
      scrollable: find
          .descendant(
            of: find.ancestor(
              of: text('原文版本已不可用。'),
              matching: find.byType(ListView),
            ),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first,
    );
    await tap(delete);
    expect(text('清除“${_source.path}”（共享文件）的阅读记录，包括进度和读后感？'), findsOneWidget);
    await tap(text('取消'));
    expect(await providers.agentReading.find(_north.id, item.id), isNotNull);
    await tap(delete);
    await tap(delete.last);
    expect(await providers.agentReading.find(_north.id, item.id), isNull);
    expect(providers.workspaceStore.byPath(_source.path)?.content, '另一个文件版本。');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('同名专属与共享资料分别加入并打开各自原文', (tester) async {
    const path = '潮汐记录.md';
    const dedicated = OxWorkspaceFile(
      path: path,
      ownerId: 'north',
      content: '北岸潮位观测记录。',
    );
    const original = OxWorkspaceFile(
      path: '旧观测表.pdf',
      ownerId: 'north',
      kind: OxWorkspaceFileKind.pdf,
      original: OxWorkspaceOriginal(
        sourceAgentId: 'north',
        relativePath: '旧观测表.pdf',
        byteCount: 1024,
      ),
    );
    final providers = _Providers(() => DateTime(2026, 9, 17, 14))
      ..upsertAgent(_north)
      ..upsertAgent(_south)
      ..setAgent(_south.id);
    addTearDown(providers.dispose);
    final workspace = providers.workspaceStore
      ..upsert(dedicated)
      ..upsert(
        const OxWorkspaceFile(
          path: path,
          ownerId: 'south',
          content: '南岸潮位观测记录。',
        ),
      )
      ..upsert(
        const OxWorkspaceFile(path: path, content: '# 共享潮汐图', isArtifact: true),
      )
      ..upsert(original);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 900);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeHost(controller: providers.themeController, child: child!),
        home: AgentReadingPage(providers: providers, agentId: _north.id),
      ),
    );
    await tester.pumpAndSettle();

    Finder text(String value) => find.text(value, findRichText: true);
    Finder rows([String? subtitle]) => find.byWidgetPredicate(
      (widget) =>
          widget is OxListTile &&
          widget.title == path &&
          (subtitle == null || widget.subtitle == subtitle),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(text('添加资料'));
    expect(rows(), findsNWidgets(2));
    expect(text(original.path), findsNothing);
    await tap(rows('专属文件'));
    expect(text('将“$path”（专属文件）加入 ${_north.name} 的阅读清单？'), findsOneWidget);
    workspace.updateContent(path, '# 共享潮汐图修订版');
    await tap(text('加入清单'));
    expect(rows('待读 · 专属文件'), findsOneWidget);

    await tap(text('添加资料'));
    await tap(rows('共享文件'));
    await tap(text('加入清单'));
    final items = await providers.agentReading.items(_north.id);
    expect(items.map((item) => (item.workspaceOwnerId, item.path)), [
      (_north.id, path),
      ('', path),
    ]);
    expect(await providers.agentReading.items(_south.id), isEmpty);

    await tap(rows('待读 · 专属文件'));
    expect(text('专属文件'), findsOneWidget);
    await tap(text('查看原文'));
    final page = tester.widget<WorkspacePage>(find.byType(WorkspacePage));
    expect(page.agentId, _north.id);
    expect(page.searchHit?.file, same(dedicated));
    expect(text(dedicated.content), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    workspace.remove(path, ownerId: _north.id);
    await tester.pumpAndSettle();
    expect(text('原文版本已不可用。'), findsOneWidget);
    expect(text('查看原文'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tap(rows('待读 · 共享文件'));
    await tap(text('查看原文'));
    expect(text('共享潮汐图修订版'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
