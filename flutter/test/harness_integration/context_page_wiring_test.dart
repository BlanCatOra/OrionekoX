import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:ox_motion/ox_motion.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';

/// 记录 context / compact 调用的 Harness。
class _RecordingHarness extends OxHarnessService {
  final Map<String, Map<String, dynamic>> contexts =
      <String, Map<String, dynamic>>{};
  final List<String> contextOwners = <String>[];
  final List<String> compactOwners = <String>[];
  Completer<void>? contextGate;
  Completer<void>? compactGate;

  @override
  Future<OxHarnessContextResult> context(
    OxHarnessConnectionConfig config,
    String owner,
  ) async {
    contextOwners.add(owner);
    if (contextGate != null) await contextGate!.future;
    return OxHarnessContextResult(
      ok: true,
      message: '',
      context: contexts[owner] ?? <String, dynamic>{},
    );
  }

  @override
  Future<String> compact(OxHarnessConnectionConfig config, String owner) async {
    compactOwners.add(owner);
    if (compactGate != null) await compactGate!.future;
    return '原生压缩完成';
  }

  @override
  OxHarnessTurnHandle turn({
    required OxHarnessConnectionConfig config,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    String system = '',
    String? systemTemplate,
    Map<String, OxHarnessAttachmentsForRow> attachments =
        const <String, OxHarnessAttachmentsForRow>{},
  }) {
    final call = OxHarnessCall();
    final done = Completer<void>();
    scheduleMicrotask(() {
      callbacks.onDone('answer', 'native');
      done.complete();
    });
    return OxHarnessTurnHandle(call, done.future);
  }
}

void main() {
  late Directory dir;
  late _RecordingHarness service;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('harness_context_ui_');
    service = _RecordingHarness();
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      harnessService: service,
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'h',
        name: 'Harness',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:9000',
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    runtime.updateActiveSessionBinding(agentId: 'h');
  });

  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(
            builder: (context) => ContextGovernancePage(runtime: runtime),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('上下文页面接线', () {
    testWidgets('传入 runtime 时显示刷新与压缩操作', (tester) async {
      await pumpPage(tester);
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('压缩'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有真实数据时显示真实空态而不是示例值', (tester) async {
      await pumpPage(tester);
      // 绑定 runtime 的产品页面不再回填示例数据。
      expect(find.textContaining('示例数据'), findsNothing);
      expect(find.text('尚未查询上下文'), findsWidgets);
      // 不出现猜测的预算数值。
      expect(find.textContaining('128000'), findsNothing);
    });

    testWidgets('有真实数据时显示真实 token 与预算', (tester) async {
      final owner = runtime.activeSessionId;
      service.contexts[owner] = <String, dynamic>{
        'prompt_tokens': 321,
        'context_budget': 4096,
      };
      await runtime.refreshHarnessContext();
      await pumpPage(tester);

      // 真实数值同时出现在副标题与预算卡上。
      expect(find.textContaining('321 / 4096'), findsWidgets);
      expect(find.textContaining('示例数据'), findsNothing);
    });

    testWidgets('主机只返回输入量或窗口时不绘制百分比，完整字符用量保留单位', (tester) async {
      await pumpPage(tester);
      for (final item in [
        ({'prompt_tokens': 0}, '0 tok', false),
        ({'context_budget': 700000}, '窗口 700000 tok', false),
        (
          {
            'context_budget': -1,
            'prompt_tokens': 120,
            'context_budget_chars': 900,
          },
          '120 tok',
          false,
        ),
        (
          {'prompt_chars': 180, 'context_budget_chars': 240},
          '180 / 240 字符',
          true,
        ),
        (<String, int>{}, '主机未返回上下文用量', false),
      ]) {
        service.contexts[runtime.activeSessionId] = item.$1;
        await runtime.refreshHarnessContext();
        await tester.pumpAndSettle();
        expect(find.text(item.$2), findsOneWidget);
        expect(
          find.byType(OxSpringProgressBar),
          item.$3 ? findsOneWidget : findsNothing,
        );
        if (item.$3) expect(find.text('已用 75.0%'), findsOneWidget);
      }
    });

    testWidgets('切换会话后不展示上一条压缩请求的回执', (tester) async {
      service.compactGate = Completer<void>();
      await pumpPage(tester);
      await tester.tap(find.text('压缩'));
      await tester.pump();
      runtime.createSession('另一本笔记', agentId: 'h');
      await tester.pump();
      service.compactGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('原生压缩完成'), findsNothing);
      expect(find.text('压缩'), findsOneWidget);
    });

    testWidgets('点击刷新触发真实 context 调用', (tester) async {
      await pumpPage(tester);
      final before = service.contextOwners.length;
      await tester.tap(find.text('刷新'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));

      expect(service.contextOwners.length, greaterThan(before));
      expect(service.contextOwners.last, runtime.activeSessionId);
    });

    testWidgets('点击压缩触发真实 compact 调用', (tester) async {
      await pumpPage(tester);
      await tester.tap(find.text('压缩'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));

      expect(service.compactOwners, hasLength(1));
      expect(service.compactOwners.single, runtime.activeSessionId);
    });

    testWidgets('切会话后页面显示新会话的上下文', (tester) async {
      final first = runtime.activeSessionId;
      service.contexts[first] = <String, dynamic>{'prompt_tokens': 100};
      await runtime.refreshHarnessContext();

      runtime.createSession('second', agentId: 'h');
      final second = runtime.activeSessionId;
      service.contexts[second] = <String, dynamic>{'prompt_tokens': 900};
      await runtime.refreshHarnessContext();

      await pumpPage(tester);
      expect(find.textContaining('900'), findsWidgets);

      runtime.switchSession(first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('100'), findsWidgets);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpPage(tester);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: MaterialApp(
            home: OxThemeHost(
              controller: providers.themeController,
              child: Builder(
                builder: (context) => ContextGovernancePage(runtime: runtime),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 runtime 时保持原有演示数据', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: Builder(builder: (context) => const ContextGovernancePage()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 200));

      // 没有 runtime 时不显示刷新与压缩。
      expect(find.text('刷新'), findsNothing);
      expect(find.text('压缩'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
