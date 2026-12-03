import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/chat/widgets/ox_cassette_archive_deck.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/memory/widgets/ox_memory_contour_map.dart';

Widget _host(
  Widget child, {
  OxThemeVariant variant = OxThemeVariant.orreryAstral,
  double textScale = 1.0,
}) {
  return MaterialApp(
    home: OxThemeHost(
      controller: OxThemeController(variant),
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: child,
      ),
    ),
  );
}

void main() {
  group('记忆等高海图与星仪模式切换', () {
    const samplePeaks = <OxContourPeak>[
      OxContourPeak(
        id: 'p1',
        code: 'I · PERMANENT',
        label: '常驻核心约束',
        count: 3,
        elevationMeters: 164,
        coordLabel: '31.2°N · 121.5°E',
        normPosition: Offset(0.30, 0.36),
        excerpts: <String>['统一使用 material_ui 包导入'],
      ),
      OxContourPeak(
        id: 'p2',
        code: 'II · RECENT',
        label: '近期活跃记忆',
        count: 2,
        elevationMeters: 120,
        coordLabel: '35.7°N · 139.7°E',
        normPosition: Offset(0.70, 0.42),
        excerpts: <String>['360dp 窄屏无溢出契约'],
      ),
    ];

    testWidgets('OxMemoryContourMap 渲染与点击切峰在 360dp 1.3x 下无溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      OxContourPeak? selected;
      await tester.pumpWidget(
        _host(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: OxMemoryContourMap(
                totalCount: 5,
                peaks: samplePeaks,
                onSelectPeak: (p) => selected = p,
              ),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('记忆等高海图'), findsOneWidget);
      expect(find.text('ELEV +164m'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('近期活跃记忆，海拔 120 米'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(selected?.id, 'p2');
      expect(find.text('ELEV +120m'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MemoryWorkbenchPage 可在记忆库、召回测试与向量模型之间自由切换', (tester) async {
      await tester.pumpWidget(_host(const MemoryWorkbenchPage()));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('记忆库'), findsOneWidget);
      await tester.tap(find.text('召回测试'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('检索'), findsOneWidget);

      await tester.tap(find.text('向量模型'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('重建索引'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('磁带会话归档与主题滚动聚焦画廊', () {
    testWidgets('OxCassetteArchiveDeck 支持 A/B 翻面与点击打开真实会话', (tester) async {
      String? openedId;
      await tester.pumpWidget(
        _host(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: OxCassetteArchiveDeck(
                tracks: const <OxCassetteTrack>[
                  OxCassetteTrack(
                    id: 's1',
                    title: '架构与令牌规范',
                    agent: 'Ox 助手',
                    timestamp: '今天 10:12',
                  ),
                  OxCassetteTrack(
                    id: 's2',
                    title: '窄屏排版验证',
                    agent: '架构审阅者',
                    timestamp: '昨天',
                  ),
                  OxCassetteTrack(
                    id: 's3',
                    title: '早期归档讨论',
                    agent: '文献助手',
                    timestamp: '3 天前',
                  ),
                ],
                onOpenTrack: (id) => openedId = id,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('AUDIO ARCHIVE · RECENT'), findsOneWidget);
      await tester.tap(find.text('架构与令牌规范'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(openedId, 's1');

      await tester.tap(find.text('B 面'));
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.text('AUDIO ARCHIVE · EARLIER'), findsOneWidget);
      expect(find.text('早期归档讨论'), findsOneWidget);

      // 水平滑动磁带视窗走带，确保机械计数更新且无任何异常
      await tester.tap(find.text('A 面'));
      await tester.pump(const Duration(milliseconds: 180));
      await tester.drag(
        find.bySemanticsLabel(RegExp('磁带走带视窗')),
        const Offset(110, 0),
      );
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);
    });

    testWidgets('SessionListPage 渲染纯净会话历史且支持多选管理', (tester) async {
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      runtime.createSession('测试会话 A');
      await tester.pumpWidget(
        _host(SessionListPage(runtime: runtime)),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('会话历史'), findsOneWidget);
      expect(find.byType(OxCassetteArchiveDeck), findsNothing);
      await tester.tap(find.text('多选'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('完成'), findsOneWidget);
      expect(tester.takeException(), isNull);
      runtime.dispose();
      providers.dispose();
    });

    testWidgets('ThemePresetsPage 滚动聚焦标本画廊在 360dp 1.3x 下正常切换主题', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: ctrl,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: ThemePresetsPage(controller: ctrl),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byType(OxScrollFocusStrip), findsOneWidget);
      await tester.scrollUntilVisible(find.text('主题参数'), 120, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('主题参数'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('orreryAstral'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('orreryAstral'), findsOneWidget);
      await tester.tap(find.text('orreryAstral'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(ctrl.value, OxThemeVariant.orreryAstral);
      expect(tester.takeException(), isNull);
    });
  });

  group('对话编辑级思考胶囊与回答复制按钮', () {
    testWidgets('渲染已填充多轮对话、可折叠思考过程胶囊与复制反馈', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      runtime.messages.addAll(<OxChatMessage>[
        OxChatMessage(
          id: 'u1',
          isUser: true,
          text: '帮我确认今晚的界面精修重点。',
          timestampLabel: '21:14',
        ),
        OxChatMessage(
          id: 'a1',
          isUser: false,
          thinkingText: '核对星仪素纸对比度、等高海图与磁带归档交互契约。',
          text: '已整理三项核心精修：\n\n1. 星仪投影与等高海图切换\n2. 磁带双卷盘会话归档\n3. 主题滚动聚焦画廊',
          timestampLabel: '21:15',
        ),
      ]);

      await tester.pumpWidget(
        _host(
          ChatWorkbenchPage(providers: providers, runtime: runtime),
        ),
      );
      await tester.pump(const Duration(milliseconds: 180));

      expect(find.text('思考过程 · 展开'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('选择文本'));
      await tester.pumpAndSettle();
      expect(find.text('复制原文'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('关闭面板'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('思考过程 · 展开'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('思考过程 · 收起'), findsOneWidget);
      expect(find.textContaining('核对星仪素纸对比度'), findsOneWidget);
      expect(tester.takeException(), isNull);

      runtime.dispose();
      providers.dispose();
    });
  });
}
