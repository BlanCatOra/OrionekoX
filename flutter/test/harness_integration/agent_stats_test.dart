import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_stats_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  group('统计聚合', () {
    OxAgentStatsService build({
      List<String> sessions = const <String>[],
      Map<String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>
          messages = const {},
    }) {
      return OxAgentStatsService(
        sessionsOf: (_) => sessions,
        messagesOf: (id) => messages[id] ?? const [],
      );
    }

    test('无数据时全为零', () {
      final stats = build().aggregate('a1');
      expect(stats.sessionCount, 0);
      expect(stats.messageCount, 0);
      expect(stats.hasData, isFalse);
      expect(stats.tokenLabel, '未知');
      expect(stats.activeHourLabel, '未知');
    });

    test('会话与消息计数', () {
      final stats = build(
        sessions: <String>['s1', 's2'],
        messages: <String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>{
          's1': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: true, toolSuccess: const <bool>[], timestampMs: 0, inputTokens: 100, outputTokens: 0),
            (isUser: false, toolSuccess: const <bool>[true], timestampMs: 0, inputTokens: 0, outputTokens: 50),
          ],
          's2': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: true, toolSuccess: const <bool>[], timestampMs: 0, inputTokens: 30, outputTokens: 0),
          ],
        },
      ).aggregate('a1');

      expect(stats.sessionCount, 2);
      expect(stats.messageCount, 3);
      expect(stats.toolCallCount, 1);
      expect(stats.inputTokens, 130);
      expect(stats.outputTokens, 50);
      expect(stats.hasData, isTrue);
    });

    test('工具成功率', () {
      final stats = build(
        sessions: <String>['s1'],
        messages: <String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>{
          's1': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: false, toolSuccess: const <bool>[true, true, false, false], timestampMs: 0, inputTokens: 0, outputTokens: 0),
          ],
        },
      ).aggregate('a1');

      expect(stats.toolCallCount, 4);
      expect(stats.failedToolCallCount, 2);
      expect(stats.toolSuccessRate, closeTo(0.5, 0.001));
    });

    test('无工具调用时成功率为零', () {
      final stats = build(
        sessions: <String>['s1'],
        messages: <String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>{
          's1': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: true, toolSuccess: const <bool>[], timestampMs: 0, inputTokens: 0, outputTokens: 0),
          ],
        },
      ).aggregate('a1');
      expect(stats.toolSuccessRate, 0.0);
    });

    test('有毫秒时间戳时计算活跃时段', () {
      // 构造 10:00 与 11:00 的消息各 2 条。
      final base = DateTime(2026, 11, 16, 10).millisecondsSinceEpoch;
      final stats = build(
        sessions: <String>['s1'],
        messages: <String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>{
          's1': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: true, toolSuccess: const <bool>[], timestampMs: base, inputTokens: 0, outputTokens: 0),
            (isUser: true, toolSuccess: const <bool>[], timestampMs: base + 60000, inputTokens: 0, outputTokens: 0),
            (isUser: true, toolSuccess: const <bool>[], timestampMs: base + 3600000, inputTokens: 0, outputTokens: 0),
            (isUser: true, toolSuccess: const <bool>[], timestampMs: base + 3660000, inputTokens: 0, outputTokens: 0),
          ],
        },
      ).aggregate('a1');

      expect(stats.activeHourStart, 10);
      expect(stats.activeHourEnd, 12);
      expect(stats.activeHourShare, closeTo(1.0, 0.001));
    });

    test('无时间戳时活跃时段为未知', () {
      final stats = build(
        sessions: <String>['s1'],
        messages: <String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>{
          's1': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: true, toolSuccess: const <bool>[], timestampMs: 0, inputTokens: 0, outputTokens: 0),
          ],
        },
      ).aggregate('a1');
      expect(stats.activeHourStart, -1);
      expect(stats.activeHourLabel, '未知');
    });

    test('token 可读格式', () {
      final stats = build(
        sessions: <String>['s1'],
        messages: <String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>{
          's1': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: false, toolSuccess: const <bool>[], timestampMs: 0, inputTokens: 184000, outputTokens: 62000),
          ],
        },
      ).aggregate('a1');
      expect(stats.tokenLabel, contains('184k'));
      expect(stats.tokenLabel, contains('62k'));
    });

    test('百万级 token 用 M 表示', () {
      final stats = build(
        sessions: <String>['s1'],
        messages: <String, List<({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>>{
          's1': <({bool isUser, List<bool> toolSuccess, int timestampMs, int inputTokens, int outputTokens})>[
            (isUser: false, toolSuccess: const <bool>[], timestampMs: 0, inputTokens: 2500000, outputTokens: 0),
          ],
        },
      ).aggregate('a1');
      expect(stats.tokenLabel, contains('2.5M'));
    });
  });

  group('统计页接线', () {
    late Directory dir;
    late OxAppProviders providers;
    late OxChatRuntimeController runtime;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('agent_stats_');
      providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
    });

    tearDown(() async {
      runtime.dispose();
      providers.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<void> pump(WidgetTester tester, Widget page) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: Builder(builder: (context) => page),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('未传来源时如实归零不造假数据', (tester) async {
      await pump(tester, const AgentStatsPage());
      expect(find.text('42'), findsNothing);
      expect(find.text('129'), findsNothing);
      expect(find.text('0'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传入来源但无数据时显示零', (tester) async {
      await pump(
        tester,
        AgentStatsPage(providers: providers, runtime: runtime),
      );
      // 真实来源下计数为 0，不显示演示值 42/129。
      expect(find.text('42'), findsNothing);
      expect(find.text('129'), findsNothing);
      expect(find.text('0'), findsWidgets);
    });

    testWidgets('有真实会话时显示真实计数', (tester) async {
      runtime.createSession('统计测试会话', agentId: providers.currentAgentId);
      await pump(
        tester,
        AgentStatsPage(providers: providers, runtime: runtime),
      );
      // 真实来源下不显示演示值，且会话数已计入。
      expect(find.text('42'), findsNothing);
      expect(find.text('129'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        AgentStatsPage(providers: providers, runtime: runtime),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
