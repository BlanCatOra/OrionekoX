import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/chat_features/ox_collection_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/agent_template_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/agent/personality_quiz_page.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/attachments_page.dart';
import 'package:orionekox/features/chat/message_branches_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/quote_forward_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/features/collection/collection_page.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/data_security/credentials_page.dart';
import 'package:orionekox/features/data_security/danger_zone_page.dart';
import 'package:orionekox/features/data_security/data_overview_page.dart';
import 'package:orionekox/features/data_security/privacy_settings_page.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/dev_gallery/state_gallery_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_timeline_page.dart';
import 'package:orionekox/features/memory/recall_test_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_chat/ox_chat.dart';

/// 将半透明前景合成到不透明背景色上，用于精确计算实际视觉对比度。
Color _alphaBlendOver(Color fg, Color bg) {
  final a = fg.a;
  if (a >= 0.999) return fg;
  return Color.from(
    alpha: 1.0,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
}

double _relativeLuminance(Color c) {
  double linearize(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linearize(c.r) +
      0.7152 * linearize(c.g) +
      0.0722 * linearize(c.b);
}

double _contrastRatio(Color fg, Color bg) {
  final solidBg = bg.a < 0.999 ? _alphaBlendOver(bg, const Color(0xFF000000)) : bg;
  final solidFg = _alphaBlendOver(fg, solidBg);
  final l1 = _relativeLuminance(solidFg);
  final l2 = _relativeLuminance(solidBg);
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

void main() {
  test('纸墨浅深色操作与状态文字在实际表面可读', () {
    expect(OxThemes.paperInk.colors.canvas, const Color(0xFFFFFCF0));
    expect(OxThemes.paperInkDark.colors.canvas, const Color(0xFF100F0F));
    for (final t in [OxThemes.paperInk, OxThemes.paperInkDark]) {
      final c = t.colors;
      expect(_contrastRatio(c.accentOn, c.accent), greaterThanOrEqualTo(4.5));
      for (final background in [c.canvas, c.surface, c.surfaceElevated]) {
        for (final ink in [c.inkPrimary, c.inkMuted, c.accentInk, c.danger, c.success, c.warning, c.info]) {
          expect(_contrastRatio(ink, background), greaterThanOrEqualTo(4.5));
        }
      }
    }
  });

  group('四套内置主题 WCAG AA/AAA 对比度数学校验', () {
    final themes = <String, OxThemeTokens>{
      'paperInk': OxThemes.paperInk,
      'obsidianGlass': OxThemes.obsidianGlass,
      'terminalMono': OxThemes.terminalMono,
      'orreryAstral': OxThemes.orreryAstral,
    };

    for (final entry in themes.entries) {
      test('${entry.key} 正文、次级、弱化、主按钮与开关轨道对比度达标', () {
        final t = entry.value;
        final c = t.colors;
        final surface = _alphaBlendOver(c.surface, c.canvas);

        final primaryOnSurface = _contrastRatio(c.inkPrimary, surface);
        final primaryOnCanvas = _contrastRatio(c.inkPrimary, c.canvas);
        final secondaryOnSurface = _contrastRatio(c.inkSecondary, surface);
        final mutedOnSurface = _contrastRatio(c.inkMuted, surface);
        final mutedOnCanvas = _contrastRatio(c.inkMuted, c.canvas);
        final ctaOnAccent = _contrastRatio(c.accentOn, c.accent);
        final accentInkOnSurface = _contrastRatio(c.accentInk, surface);

        expect(
          primaryOnSurface,
          greaterThanOrEqualTo(12.0),
          reason: '${entry.key} inkPrimary/surface=$primaryOnSurface',
        );
        expect(
          primaryOnCanvas,
          greaterThanOrEqualTo(11.0),
          reason: '${entry.key} inkPrimary/canvas=$primaryOnCanvas',
        );
        expect(
          secondaryOnSurface,
          greaterThanOrEqualTo(6.5),
          reason: '${entry.key} inkSecondary/surface=$secondaryOnSurface',
        );
        expect(
          mutedOnSurface,
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} inkMuted/surface=$mutedOnSurface',
        );
        expect(
          mutedOnCanvas,
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} inkMuted/canvas=$mutedOnCanvas',
        );
        expect(
          ctaOnAccent,
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} accentOn/accent=$ctaOnAccent',
        );
        expect(
          accentInkOnSurface,
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} accentInk/surface=$accentInkOnSurface',
        );

        if (t.brightness == Brightness.light) {
          final trackOnSurface = _contrastRatio(c.controlTrack, surface);
          expect(
            trackOnSurface,
            greaterThanOrEqualTo(2.7),
            reason: '${entry.key} controlTrack/surface=$trackOnSurface',
          );
        }
      });
    }
  });

  group('360dp 窄屏 + 1.35x 字号 + 减弱动效 全子页零溢出压力测试', () {
    Widget wrapStress(Widget child, OxThemeVariant variant) {
      return MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 800),
          textScaler: TextScaler.linear(1.35),
        ),
        child: MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(variant),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: child,
            ),
          ),
        ),
      );
    }

    testWidgets('核心升级页面与 v0.4 组件画廊在深浅四主题窄屏大字零异常', (tester) async {
      final providers = OxAppProviders();
      final pages = <({String name, Widget page, OxThemeVariant variant})>[
        (
          name: 'OxComponentGalleryPage',
          page: const OxComponentGalleryPage(),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'OxStateGalleryPage',
          page: const OxStateGalleryPage(),
          variant: OxThemeVariant.obsidianGlass,
        ),
        (
          name: 'AgentDetailPage',
          page: AgentDetailPage(providers: providers),
          variant: OxThemeVariant.terminalMono,
        ),
        (
          name: 'AgentStatsPage',
          page: const AgentStatsPage(),
          variant: OxThemeVariant.orreryAstral,
        ),
        (
          name: 'PersonaEditorPage',
          page: PersonaEditorPage(providers: providers),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'PersonalityQuizPage',
          page: PersonalityQuizPage(providers: providers),
          variant: OxThemeVariant.obsidianGlass,
        ),
        (
          name: 'AgentTemplatePage',
          page: AgentTemplatePage(providers: providers),
          variant: OxThemeVariant.terminalMono,
        ),
        (
          name: 'MessageDetailPage',
          page: const MessageDetailPage(),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'MessageBranchesPage',
          page: const MessageBranchesPage(),
          variant: OxThemeVariant.obsidianGlass,
        ),
        (
          name: 'QuoteForwardPage',
          page: const QuoteForwardPage(),
          variant: OxThemeVariant.orreryAstral,
        ),
        (
          name: 'AttachmentsPage',
          page: const AttachmentsPage(),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'CollectionPage',
          page: CollectionPage(providers: providers),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'CredentialsPage',
          page: CredentialsPage(providers: providers),
          variant: OxThemeVariant.obsidianGlass,
        ),
        (
          name: 'DangerZonePage',
          page: const DangerZonePage(),
          variant: OxThemeVariant.terminalMono,
        ),
        (
          name: 'DataOverviewPage',
          page: DataOverviewPage(providers: providers),
          variant: OxThemeVariant.orreryAstral,
        ),
        (
          name: 'PrivacySettingsPage',
          page: PrivacySettingsPage(providers: providers),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'MemorySourcePage',
          page: const MemorySourcePage(),
          variant: OxThemeVariant.obsidianGlass,
        ),
        (
          name: 'MemoryTimelinePage',
          page: const MemoryTimelinePage(),
          variant: OxThemeVariant.terminalMono,
        ),
        (
          name: 'BackupPage',
          page: BackupPage(providers: providers),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'ToolsPage',
          page: ToolsPage(providers: providers),
          variant: OxThemeVariant.obsidianGlass,
        ),
        (
          name: 'ProvidersPage',
          page: ProvidersPage(providersState: providers),
          variant: OxThemeVariant.terminalMono,
        ),
        (
          name: 'WorkspacePage',
          page: const WorkspacePage(),
          variant: OxThemeVariant.obsidianGlass,
        ),
        (
          name: 'ContextGovernancePage',
          page: const ContextGovernancePage(),
          variant: OxThemeVariant.orreryAstral,
        ),
        (
          name: 'RecallTestPage',
          page: RecallTestPage(providers: providers),
          variant: OxThemeVariant.paperInk,
        ),
        (
          name: 'MemoryDiffPage',
          page: const MemoryDiffPage(),
          variant: OxThemeVariant.terminalMono,
        ),
      ];

      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final entry in pages) {
        await tester.pumpWidget(wrapStress(entry.page, entry.variant));
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          tester.takeException(),
          isNull,
          reason: '${entry.name} (${entry.variant.name}) 在 360dp/1.35x 下抛出异常',
        );
      }
    });
  });

  group('状态持久化与采样参数保护回归', () {
    testWidgets('CollectionPage 在实时模式下新增与删除写回 OxCollectionStore', (
      tester,
    ) async {
      final providers = OxAppProviders();
      providers.collectionStore.upsert(
        const OxCollectionEntry(
          id: 'live_1',
          kind: OxCollectionKind.card,
          title: '实测收藏卡片',
          excerpt: '验证实时存储写入与删除',
          sourceName: '对话',
          timeBucket: '今天',
          savedAt: '刚刚',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.paperInk),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: CollectionPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('实测收藏卡片'), findsOneWidget);
      await tester.tap(find.text('实测收藏卡片'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(providers.collectionStore.entries, isEmpty);
    });

    testWidgets('PersonaEditorPage 与 PersonalityQuizPage 保存时保留采样参数', (
      tester,
    ) async {
      final providers = OxAppProviders();
      final current = providers.resolveAgent(providers.currentAgentId);
      providers.upsertAgent(
        current.copyWith(
          temperature: 0.25,
          maxTokens: 16384,
          toolPolicy: 'always',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.paperInk),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: PersonaEditorPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('共享资料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(providers.promptModules.first.title));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('保存模块'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存模块'));
      await tester.pumpAndSettle();

      final afterPersona = providers.resolveAgent(providers.currentAgentId);
      expect(afterPersona.temperature, closeTo(0.25, 0.001));
      expect(afterPersona.maxTokens, equals(16384));
      expect(afterPersona.toolPolicy, equals('always'));
    });

    testWidgets('WorkspacePage 实时保存写回 OxWorkspaceStore 并通过 OxCodeDiffView 展示差异', (
      tester,
    ) async {
      final providers = OxAppProviders();
      providers.workspaceStore.upsert(
        const OxWorkspaceFile(
          path: 'lib/sample.dart',
          kind: OxWorkspaceFileKind.code,
          origin: OxWorkspaceOrigin.agentModified,
          status: OxWorkspaceStatus.ready,
          content: 'final v = 1;',
          previousVersion: 'final v = 0;',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.obsidianGlass),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: WorkspacePage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 查看差异 -> 应通过 OxCodeDiffView 渲染
      await tester.tap(find.text('查看差异'));
      await tester.pumpAndSettle();
      expect(find.byType(OxCodeDiffView), findsOneWidget);

      // 编辑文件并保存 -> 应持久化写回 OxWorkspaceStore 并保留旧版
      await tester.tap(find.text('编辑文件'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'final v = 2;');
      await tester.tap(find.text('保存版本'));
      await tester.pumpAndSettle();

      final saved = providers.workspaceStore.byPath('lib/sample.dart');
      expect(saved, isNotNull);
      expect(saved!.content, equals('final v = 2;'));
      expect(saved.previousVersion, equals('final v = 1;'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ToolExecutionChainPage 实时开关写回注册表，MotionSettingsPage 棘轮写回动效倍率', (
      tester,
    ) async {
      final providers = OxAppProviders();
      providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'live_reader',
          description: '本地只读工具',
          source: OxToolSource.builtin,
          enabled: true,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.paperInk),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: ToolExecutionChainPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(providers.toolRegistry.byName('live_reader')?.enabled, isTrue);
      await tester.tap(find.text('自定义'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('live_reader'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final liveSwitch = find.descendant(
        of: find
            .ancestor(of: find.text('live_reader'), matching: find.byType(Row))
            .first,
        matching: find.byType(OxSwitch),
      );
      await tester.ensureVisible(liveSwitch);
      await tester.pumpAndSettle();
      await tester.tap(liveSwitch);
      await tester.pumpAndSettle();
      expect(providers.toolRegistry.byName('live_reader')?.enabled, isFalse);

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.terminalMono),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: MotionSettingsPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.5x'));
      await tester.pumpAndSettle();
      expect(providers.motion.durationScale, closeTo(1.5, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TerminalSettingsPage 弹簧步进器写回缓冲区，DiagnosticsPage 弹性展开高亮代码卡', (
      tester,
    ) async {
      final providers = OxAppProviders();
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.paperInk),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: TerminalSettingsPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(providers.terminalScrollback, equals(5000));
      await tester.tap(find.bySemanticsLabel('增加'));
      await tester.pumpAndSettle();
      expect(providers.terminalScrollback, equals(6000));

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.obsidianGlass),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: DiagnosticsPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('帧率采样'), findsOneWidget);
      expect(find.text('复制脱敏报告'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProvidersPage 高级参数弹簧步进器写回超时与重试，SessionSettingsPage 窄屏大字零溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'openai',
          name: 'OpenAI',
          endpoint: 'https://api.openai.com/v1',
          models: <String>['gpt-5.4'],
          selectedModel: 'gpt-5.4',
          apiKey: 'sk-test-wcag',
        ),
      );
      providers.setActiveProvider('openai');
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.orreryAstral),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
                child: ProvidersPage(providersState: providers),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialTimeout = providers.activeProvider!.timeoutSec;
      await tester.scrollUntilVisible(
        find.text('协议与高级参数'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('协议与高级参数'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('请求超时（秒）'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      final timeout = find.descendant(
        of: find.widgetWithText(OxTextField, '请求超时（秒）'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(timeout, '${initialTimeout + 5}');
      await tester.pumpAndSettle();
      final save = find.widgetWithText(OxButton, '保存');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(providers.activeProvider!.timeoutSec, equals(initialTimeout + 5));

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.terminalMono),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
                child: SessionSettingsPage(providers: providers),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('会话设置'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('BackupPage 导出快照展示高亮 OxCodeBlockCard，ShortcutsPage 倒角键帽零溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.paperInk),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
                child: BackupPage(providers: providers),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('导出为 .oxbak'));
      await tester.pumpAndSettle();
      expect(find.byType(OxCodeBlockCard), findsOneWidget);
      expect(find.text('snapshot.oxbak'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: OxThemeController(OxThemeVariant.obsidianGlass),
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
                child: const ShortcutsPage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ctrl+C'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
