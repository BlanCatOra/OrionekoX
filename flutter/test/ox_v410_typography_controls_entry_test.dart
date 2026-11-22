import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_parameter_slider.dart';
import 'package:orionekox/features/appearance/widgets/chat_style_panel.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

Widget _host(
  Widget child, {
  OxThemeTokens? tokens,
  double textScale = 1.0,
}) {
  final t = tokens ?? OxThemes.paperInk;
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(360, 780),
      textScaler: TextScaler.linear(textScale),
    ),
    child: OxThemeScope(
      tokens: t,
      child: OxMotionScope(
        config: const OxMotionConfig(),
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: t.colors.canvas,
            body: child,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('v4.1.0 统一字号缩放、无刻度滑块与明确入口回归契约', () {
    test('OxTypographyTokens.scaled 完整缩放 pageTitle/timestamp 且 sp() 随字号比例变化', () {
      final base = OxThemes.paperInk.typography;
      final large = base.scaled(1.4);
      expect(
        large.resolvedPageTitle.fontSize!,
        greaterThan(base.resolvedPageTitle.fontSize!),
      );
      expect(
        large.resolvedTimestamp.fontSize!,
        greaterThan(base.resolvedTimestamp.fontSize!),
      );
      expect(large.sp(14.0), greaterThan(base.sp(14.0)));
      expect(large.sp(50.0, max: 58.0), lessThanOrEqualTo(58.0));
    });

    testWidgets('OxParameterSlider 在低分段 divisions=6 下仍采用无刻度纯净轨道', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          OxParameterSlider(
            label: '动效时长倍率',
            value: 1.0,
            min: 0.5,
            max: 2.0,
            divisions: 6,
            valueLabel: '1.0x',
            description: '统一控制页面转场与微动效节奏',
            onChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final themeWidget = tester.widget<SliderTheme>(
        find
            .ancestor(
              of: find.byType(Slider),
              matching: find.byType(SliderTheme),
            )
            .first,
      );
      expect(themeWidget.data.tickMarkShape, SliderTickMarkShape.noTickMark);
    });

    testWidgets('OxShell 窄屏顶栏展示明确抽屉菜单图标与对话页直达全局搜索入口', (
      tester,
    ) async {
      final providers = OxAppProviders();
      final router = OxRouter();
      addTearDown(() {
        providers.dispose();
        router.dispose();
      });
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: MaterialApp(
            home: OxShell(
              providers: providers,
              router: router,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      expect(find.text('OrionekoX'), findsOneWidget);
      expect(find.bySemanticsLabel('全局搜索'), findsOneWidget);
      expect(find.bySemanticsLabel('更多操作'), findsOneWidget);
    });

    testWidgets('ChatStylePanel 预览展示中文化字数统计且无溢出', (tester) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ChatStylePanel(providers: providers),
          ),
          tokens: OxThemes.obsidianGlass,
          textScale: 1.4,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0.9s · 128 字'), findsOneWidget);
      expect(find.textContaining('tok'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProvidersPage、OxV4DrawerPanel 与 OxV4AppsDeskPage 在 360dp×1.5x 零溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      final chatRuntime = OxChatRuntimeController(
        seedInitialDemo: false,
        appProviders: providers,
      );
      final pty = OxTerminalController();
      addTearDown(() {
        chatRuntime.dispose();
        pty.dispose();
        providers.dispose();
      });

      final allThemes = <OxThemeTokens>[
        OxThemes.paperInk,
        OxThemes.obsidianGlass,
        OxThemes.terminalMono,
        OxThemes.orreryAstral,
      ];

      for (final theme in allThemes) {
        final scaled = theme.copyWith(
          typography: theme.typography.scaled(1.5),
        );
        await tester.pumpWidget(
          _host(
            ProvidersPage(providersState: providers),
            tokens: scaled,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'ProvidersPage ${theme.id}',
        );

        await tester.pumpWidget(
          _host(
            OxV4DrawerPanel(
              activeDestination: OxV4NavDestination.chat,
              chatRuntime: chatRuntime,
              terminalController: pty,
              providers: providers,
              onSelectDestination: (_) {},
              onSelectChatSession: (_) {},
              onSelectTerminalSession: (_) {},
              onCreateNewChat: () {},
              onCreateNewTerminal: () {},
              onClose: () {},
            ),
            tokens: scaled,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'OxV4DrawerPanel ${theme.id}',
        );

        await tester.pumpWidget(
          _host(
            OxV4AppsDeskPage(providers: providers),
            tokens: scaled,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'OxV4AppsDeskPage ${theme.id}',
        );
      }
    });
  });
}
