import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/ox_gui_activity_monitor.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/cross_platform/remote_gui_handoff_sheet.dart';

class _RealHttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

Future<void> _until(
  WidgetTester tester,
  bool Function() ready,
  String stage,
) async {
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < const Duration(seconds: 8)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
  }
  fail(stage);
}

Finder _text(String text) => find.text(text, findRichText: true);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  expect(target.hitTestable(), findsOneWidget);
  await tester.runAsync(() => tester.tap(target.hitTestable()));
  await tester.pumpAndSettle();
}

void main() {
  _RealHttpBinding();

  testWidgets('窄屏关注原 Agent 的共享对话，定位并只读观看指定电脑回合', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 860);
    final dispatcher = tester.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 2;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.view.reset);
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final now = DateTime.now().millisecondsSinceEpoch;
    final share = 'oxg_${'1' * 32}';
    final otherShare = 'oxg_${'2' * 32}';
    final receipt = 'R' * 43;
    final northToken = 'oxdt_${'A' * 43}';
    final southToken = 'oxdt_${'B' * 43}';
    const title = '潮汐巡检';
    const question = '请核对临水台阶';
    const partial = '正在测量台阶';
    const increment = '已记录测量数据。';
    const answer = '本轮台阶测量已归档。';
    final turnId = 'a' * 32;
    final releaseReplay = Completer<void>();
    final requestApproval = Completer<void>();
    final appendReplay = Completer<void>();
    final listedWith = <String>[];
    final history = <({String share, int after})>[];
    final replay = <Map<String, dynamic>>[];
    final mutations = <String>[];
    var activityStage = 'thinking';
    var waitingForApproval = false;
    var finished = false;
    var revoked = false;

    final host = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final path = request.uri.pathSegments;
        final action = path.last;
        final response = request.response
          ..headers.contentType = ContentType.json;
        final body = request.method == 'POST'
            ? jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>
            : const <String, dynamic>{};
        final alias = path.length > 3 ? path[3] : '';
        if (request.method == 'POST') expect(body['receipt'], receipt);
        switch (action) {
          case 'gui-shares':
            listedWith.add(
              request.headers.value(HttpHeaders.authorizationHeader) ?? '',
            );
            response.write(
              jsonEncode({
                'ok': true,
                'sessions': [
                  for (final (id, name) in [
                    (otherShare, '周末安排'),
                    (share, title),
                  ])
                    {
                      'session_id': id,
                      'title': name,
                      'harness': 'codex',
                      'model': 'fixture',
                      'receipt': receipt,
                      'after': finished ? 8 : 7,
                      'expires_in': 600,
                      'supports_turn_replay': true,
                      'supports_approvals': true,
                    },
                ],
              }),
            );
          case 'gui-activity':
            expect(alias, share);
            if (revoked) {
              response.statusCode = HttpStatus.notFound;
              response.write('{"ok":false,"code":"gui_share_unavailable"}');
              break;
            }
            final revision = switch ((
              finished,
              waitingForApproval,
              activityStage,
            )) {
              (true, _, _) => 'e',
              (_, true, _) => 'd',
              (_, _, 'thinking') => 'a',
              (_, _, 'tool') => 'b',
              _ => 'c',
            };
            response.write(
              jsonEncode({
                'ok': true,
                'session_id': alias,
                'revision': revision * 64,
                'turns': [
                  {
                    'turn_id': turnId,
                    'sequence': 7,
                    'status': finished
                        ? 'completed'
                        : waitingForApproval
                        ? 'waiting_for_approval'
                        : 'running',
                    if (!finished && !waitingForApproval)
                      'stage': activityStage,
                    if (!finished && waitingForApproval)
                      'approval_origin': 'desktop',
                    'started_at_ms': now,
                    'updated_at_ms': now,
                    'can_approve': false,
                  },
                ],
              }),
            );
          case 'gui-history':
            final after = body['after'] as int;
            history.add((share: alias, after: after));
            response.write(
              jsonEncode({
                'ok': true,
                'session_id': alias,
                'harness': 'codex',
                'after': finished ? 8 : 7,
                'retained_after': 0,
                'next_after': finished ? 8 : 6,
                'has_more': false,
                'continuations': [
                  for (var seq = after + 1; seq <= (finished ? 8 : 7); seq++)
                    {
                      'seq': seq,
                      'turn_id': seq == 7 ? turnId : '$seq' * 32,
                      'status': seq == 7 && !finished ? 'running' : 'completed',
                      'created_at': 100,
                      'finished_at': seq == 7 && !finished ? null : 101,
                      'user_text': seq == 7 ? question : '第 $seq 条历史问题',
                      'assistant_text': seq == 7
                          ? (finished ? '## $answer' : '')
                          : '已记录的历史正文。\n' * 12,
                    },
                ],
              }),
            );
          case 'gui-replay':
            replay.add(body);
            final focusedReplay = replay.length > 1;
            expect(alias, share);
            expect(body['turn_id'], turnId);
            response
              ..bufferOutput = false
              ..headers.contentType = ContentType(
                'application',
                'x-ndjson',
                charset: 'utf-8',
              )
              ..headers.set('x-ox-turn-id', turnId);
            response.writeln(
              jsonEncode({
                'type': 'text',
                'session_id': alias,
                'event_seq': 1,
                'text': '## $partial\n\n',
              }),
            );
            await response.flush();
            if (focusedReplay) {
              await requestApproval.future;
              response.writeln(
                jsonEncode({
                  'type': 'permission',
                  'session_id': alias,
                  'event_seq': 2,
                  'approval_origin': 'desktop',
                  'title': '仅电脑可以确认',
                  'detail': '核对资料',
                }),
              );
              await response.flush();
              await appendReplay.future;
              response.writeln(
                jsonEncode({
                  'type': 'text',
                  'session_id': alias,
                  'event_seq': 3,
                  'text': increment,
                }),
              );
              await response.flush();
            }
            await releaseReplay.future;
          default:
            mutations.add(action);
            response.statusCode = HttpStatus.notFound;
        }
        await response.close();
      });
      return server;
    }))!;
    addTearDown(() async {
      if (!requestApproval.isCompleted) requestApproval.complete();
      if (!appendReplay.isCompleted) appendReplay.complete();
      if (!releaseReplay.isCompleted) releaseReplay.complete();
      await host.close(force: true);
    });

    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    for (final (id, name, token) in [
      ('north', '北岸记录员', northToken),
      ('south', '南岸记录员', southToken),
    ]) {
      providers.upsertAgent(
        OxAgentSummary(
          id: id,
          name: name,
          harness: 'codex',
          harnessEndpoint: 'http://127.0.0.1:${host.port}/project',
          harnessToken: token,
        ),
      );
    }
    providers.setAgent('north');
    final monitor = providers.guiActivity..setForeground(true);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeHost(controller: providers.themeController, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () =>
                      OxRemoteGuiHandoffSheet.show(context, providers),
                  child: const Text('打开共享聊天'),
                ),
                for (final (id, label) in [
                  ('north', '北岸今天'),
                  ('south', '南岸今天'),
                ])
                  TextButton(
                    onPressed: () => showOxAgentToday(
                      context,
                      providers: providers,
                      agentId: id,
                    ),
                    child: Text(label),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    await _tap(tester, _text('打开共享聊天'));
    await _tap(tester, _text('北岸记录员'));
    final handoffSheet = find.byType(OxRemoteGuiHandoffSheet);
    final shareLists = find.descendant(
      of: handoffSheet,
      matching: find.byType(ListView),
    );
    await _until(tester, () {
      return tester.widgetList<ListView>(shareLists).any((list) {
        final delegate = list.childrenDelegate;
        if (delegate is! SliverChildListDelegate) return false;
        final keys = delegate.children.whereType<OxListTile>().map(
          (tile) => tile.key,
        );
        return keys.contains(ValueKey(otherShare)) &&
            keys.contains(ValueKey(share));
      });
    }, '共享列表未到达');
    await tester.scrollUntilVisible(
      _text(title),
      100,
      scrollable: find.descendant(
        of: handoffSheet,
        matching: find.byType(Scrollable),
      ),
    );
    await _tap(tester, _text(title));
    final partialText = find.textContaining(partial, findRichText: true);
    await _until(
      tester,
      () => partialText.evaluate().isNotEmpty,
      '未读到初次打开的流式正文',
    );
    expect(replay, hasLength(1));
    await _until(tester, () => _text('在今天显示').evaluate().isNotEmpty, '缺少关注入口');
    await _tap(tester, _text('在今天显示'));
    await _until(
      tester,
      () =>
          monitor.sourcesFor('north').firstOrNull?.state ==
          OxGuiActivitySourceState.live,
      '未收到关注进度',
    );
    expect(_text('停止显示'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('关闭面板'));

    Finder progressRow(String label) => find.byWidgetPredicate(
      (widget) =>
          widget is OxListTile &&
          widget.title == title &&
          widget.subtitle?.startsWith('电脑共享 · $label\n') == true,
    );
    providers.setAgent('south');
    await _tap(tester, _text('南岸今天'));
    expect(progressRow('电脑正在思考'), findsNothing);
    expect(_text(title), findsNothing);
    Navigator.of(tester.element(find.byType(AgentTodayPage))).pop();
    await tester.pumpAndSettle();
    await _tap(tester, _text('北岸今天'));
    expect(_text('任务进度'), findsOneWidget);
    expect(_text('等你处理'), findsNothing);
    expect(progressRow('电脑正在思考'), findsOneWidget);
    final activityRowState = tester.state(progressRow('电脑正在思考'));
    for (final (stage, label) in [
      ('tool', '电脑正在执行工具'),
      ('responding', '电脑正在生成回复'),
    ]) {
      activityStage = stage;
      final row = progressRow(label);
      await _until(tester, () => row.evaluate().isNotEmpty, '未收到共享阶段 $stage');
      expect(tester.state(row), same(activityRowState));
      expect(tester.widget<OxListTile>(row).subtitle, contains('\n更新于 '));
    }
    final waiting = progressRow('请在电脑审批');
    waitingForApproval = true;
    await _until(tester, () => waiting.evaluate().isNotEmpty, '未收到审批状态');
    expect(_text('等你处理'), findsNothing);

    monitor.setForeground(false);
    await tester.pumpAndSettle();
    expect(waiting, findsNothing);
    final offline = tester.widget<OxListTile>(progressRow('电脑连接中断'));
    expect(offline.subtitle, contains('\n最近同步 '));
    monitor.setForeground(true);
    await _until(tester, () => waiting.evaluate().isNotEmpty, '恢复后未收到审批状态');
    waitingForApproval = false;
    final responding = progressRow('电脑正在生成回复');
    await _until(tester, () => responding.evaluate().isNotEmpty, '未恢复生成状态');
    final beforeOpen = listedWith.length;
    await _tap(tester, responding);
    await _until(
      tester,
      () => partialText.evaluate().isNotEmpty,
      '未读到指定回合的流式正文',
    );
    final target = find.byKey(ValueKey(turnId));
    final detail = find.byType(OxRemoteGuiHandoffSheet);
    final timeline = find.descendant(
      of: detail,
      matching: find.byType(CustomScrollView),
    );
    final viewport = tester.getRect(timeline);
    expect(tester.getTopLeft(target).dy, closeTo(viewport.top, 12));
    expect(tester.getRect(_text(question)).overlaps(viewport), isTrue);
    expect(find.descendant(of: detail, matching: _text(title)), findsOneWidget);
    expect(
      find.descendant(of: detail, matching: _text('北岸记录员')),
      findsOneWidget,
    );
    for (final (stage, label) in [
      ('thinking', '电脑正在思考'),
      ('tool', '电脑正在执行工具'),
      ('responding', '电脑正在生成回复'),
    ]) {
      activityStage = stage;
      final stageText = find.descendant(of: target, matching: _text(label));
      await _until(
        tester,
        () => stageText.evaluate().isNotEmpty,
        '未同步轮次阶段 $stage',
      );
    }
    waitingForApproval = true;
    await tester.runAsync(() async => requestApproval.complete());
    const approvalLabel = '请在电脑处理审批。';
    final approval = find.bySemanticsLabel(approvalLabel);
    await _until(tester, () => approval.evaluate().isNotEmpty, '缺少电脑审批提示');
    expect(approval, findsOneWidget);
    expect(_text(approvalLabel), findsOneWidget);
    final approvalNode = tester.getSemantics(approval);
    expect(
      approvalNode,
      matchesSemantics(label: approvalLabel, isLiveRegion: true),
    );
    expect(tester.getRect(_text(approvalLabel)).overlaps(viewport), isTrue);
    await tester.runAsync(() async => appendReplay.complete());
    await _until(
      tester,
      () => find.textContaining(increment).evaluate().isNotEmpty,
      '未追加共享回复',
    );
    expect(approval, findsOneWidget);
    expect(tester.getSemantics(approval).id, approvalNode.id);
    expect(_text('电脑正在生成回复'), findsNothing);
    expect(_text('仅电脑可以确认'), findsNothing);
    expect(find.bySemanticsLabel('允许一次'), findsNothing);
    expect(listedWith.length, greaterThan(beforeOpen));
    expect(listedWith, everyElement('Bearer $northToken'));
    expect(replay.map((read) => read['turn_id']), [turnId, turnId]);
    expect(history.every((read) => read.share == share), isTrue);
    final beforeFinish = history.length;

    finished = true;
    await _until(
      tester,
      () => _text(answer).evaluate().isNotEmpty,
      '电脑状态更新后未回读同一轮',
    );
    expect(history.length, greaterThan(beforeFinish));
    expect(history.last.after, 6);
    expect(
      tester.getRect(_text(question)).overlaps(tester.getRect(timeline)),
      isTrue,
    );
    expect(partialText, findsNothing);
    expect(_text('## $answer'), findsNothing);
    expect(approval, findsNothing);
    expect(mutations, isEmpty);
    expect(replay, hasLength(2));
    revoked = true;
    await _until(
      tester,
      () => _text('这条共享对话已不可用。').evaluate().isNotEmpty,
      '电脑撤回分享后未清理详情',
    );
    expect(target, findsNothing);
    expect(_text(answer), findsNothing);
    await _tap(tester, _text('停止显示'));
    expect(monitor.sourcesFor('north'), isEmpty);
    expect(monitor.sourcesFor('south'), isEmpty);
    await _tap(tester, find.bySemanticsLabel('关闭面板'));
    expect(progressRow('电脑任务已完成'), findsNothing);
    expect(tester.takeException(), isNull);
    monitor.setForeground(false);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
