import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/accessibility_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Ox v4 UX/动效重构回归契约', () {
    testWidgets('OxSegmentedControl 在宽容器中渲染滑块栏且窄屏大字号自动降级为芯片组',
        (tester) async {
      String selected = 'a';

      Future<void> mountControl({
        required double width,
        double textScale = 1.0,
      }) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: Size(width, 400),
              textScaler: TextScaler.linear(textScale),
            ),
            child: MaterialApp(
              theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
              home: OxThemeScope(
                tokens: OxThemes.paperInk,
                child: OxMotionScope(
                  config: const OxMotionConfig(),
                  child: Scaffold(
                    body: StatefulBuilder(
                      builder: (context, setState) {
                        return Center(
                          child: SizedBox(
                            width: width,
                            child: OxSegmentedControl<String>(
                              items: const <OxSegmentItem<String>>[
                                OxSegmentItem(value: 'a', label: '浅色纸墨'),
                                OxSegmentItem(value: 'b', label: '深色玻璃'),
                                OxSegmentItem(value: 'c', label: '深色终端'),
                              ],
                              selectedValue: selected,
                              onChanged: (next) =>
                                  setState(() => selected = next),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      // 宽容器下渲染滑动胶囊栏，无需退化为芯片组。
      await mountControl(width: 360);
      await tester.pumpAndSettle();
      expect(find.byType(OxChoiceChipGroup<String>), findsNothing);

      await tester.tap(find.text('深色玻璃'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(selected, 'b');

      // 窄容器（190dp）与 2.0x 大字号下自动降级为 OxChoiceChipGroup 防止截断/溢出。
      await mountControl(width: 190, textScale: 2.0);
      await tester.pumpAndSettle();
      expect(find.byType(OxChoiceChipGroup<String>), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxSwitch 满足最小触控区域并在 reduceMotion 下即时生效',
        (tester) async {
      bool enabled = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
          home: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    return Center(
                      child: OxSwitch(
                        value: enabled,
                        semanticLabel: '测试开关',
                        onChanged: (next) => setState(() => enabled = next),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byType(OxSwitch));
      expect(size.width, greaterThanOrEqualTo(48.0));
      expect(size.height, greaterThanOrEqualTo(44.0));

      await tester.tap(find.byType(OxSwitch));
      await tester.pump();
      expect(enabled, isTrue);
    });

    testWidgets('设置中心四分组收纳与开发者诊断折叠画廊可达且可返回', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();

      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      expect(find.text('偏好'), findsOneWidget);
      expect(find.text('模型与智能体'), findsOneWidget);
      expect(find.text('工作空间与数据'), findsOneWidget);

      final settingsScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('系统'),
        220.0,
        scrollable: settingsScroll,
      );
      expect(find.text('系统'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('开发者诊断'),
        220.0,
        scrollable: settingsScroll,
      );
      await tester.ensureVisible(find.text('开发者诊断'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开发者诊断'));
      await tester.pumpAndSettle();
      expect(find.byType(DiagnosticsPage), findsOneWidget);

      final diagScroll = find
          .descendant(
            of: find.byType(DiagnosticsPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('开发者调试与视觉画廊'),
        220.0,
        scrollable: diagScroll,
      );
      await tester.tap(find.text('开发者调试与视觉画廊'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('组件画廊'),
        160.0,
        scrollable: diagScroll,
      );
      await tester.tap(find.text('组件画廊'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(OxComponentGalleryPage), findsOneWidget);

      await tester.tap(find.byType(OxTopBarBackAction).last);
      await tester.pumpAndSettle();
      expect(find.byType(DiagnosticsPage), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('应用桌面编辑态的单列宽/双列宽角标置于底部且不遮挡卡片标题',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();

      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('添加精选四件套'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      final titleFinder = find.text('倒数日');
      final singleBadgeFinder = find.text('单列宽');
      final doubleBadgeFinder = find.text('双列宽');

      expect(titleFinder, findsOneWidget);
      expect(singleBadgeFinder, findsWidgets);
      expect(doubleBadgeFinder, findsWidgets);

      final Rect titleRect = tester.getRect(titleFinder);
      final Rect singleBadgeRect = tester.getRect(singleBadgeFinder.first);
      expect(titleRect.overlaps(singleBadgeRect), isFalse);
      expect(singleBadgeRect.top, greaterThan(titleRect.bottom));

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('二级设置页面统一使用 OxSwitch/OxSegmentedControl 且无原始 Switch 溢出',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final themeCtrl = OxThemeController();
      final providers = OxAppProviders();
      final List<Widget> pages = [
        AccessibilityPage(providers: providers),
        AppearanceCenterPage(themeController: themeCtrl),
        AgentDetailPage(providers: providers),
        BackupPage(providers: providers),
        NotificationsPage(providers: providers),
        CrossPlatformPage(providers: providers),
      ];

      Widget wrapPage(Widget page) {
        return MaterialApp(
          theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
          home: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: OxMotionScope(
              config: const OxMotionConfig(),
              child: Scaffold(body: page),
            ),
          ),
        );
      }

      for (final page in pages) {
        await tester.pumpWidget(wrapPage(page));
        await tester.pumpAndSettle();
        expect(find.byType(Switch), findsNothing);
        expect(tester.takeException(), isNull);
      }

      expect(
        find.byWidgetPredicate((w) => w is OxChoiceChipGroup),
        findsOneWidget,
      );
      expect(find.byType(OxAnimatedTabBody), findsOneWidget);

      await tester.pumpWidget(wrapPage(BackupPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.byType(OxSegmentedControl<ExportScope>), findsOneWidget);

      await tester.pumpWidget(wrapPage(AccessibilityPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.byType(OxSwitch), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      themeCtrl.dispose();
      providers.dispose();
    });

    testWidgets('OxFadeSlideIn 支持减弱动态零计时器跳过且提前卸载无泄漏', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
          home: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: const OxMotionScope(
              config: OxMotionConfig(),
              child: Scaffold(
                body: OxFadeSlideIn(
                  delay: Duration(milliseconds: 180),
                  child: Text('延迟滑入元素'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('延迟滑入元素'), findsOneWidget);

      // 在延迟定时器触发前卸载组件，确保 Timer 干净取消。
      await tester.pumpWidget(const SizedBox.shrink());

      // 减弱动态模式下直接显示子元素且无计时器残留。
      await tester.pumpWidget(
        MaterialApp(
          theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
          home: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: const OxMotionScope(
              config: OxMotionConfig(reduceMotion: true),
              child: Scaffold(
                body: OxFadeSlideIn(
                  delay: Duration(milliseconds: 180),
                  child: Text('直切元素'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('直切元素'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('外观中心使用分段控件切换预设且编辑态便笺标题让位删除按钮', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();

      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加精选四件套'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      final noteHintFinder = find.text('点按可写');
      final removeNoteFinder = find.bySemanticsLabel('移除便笺');
      if (noteHintFinder.evaluate().isNotEmpty &&
          removeNoteFinder.evaluate().isNotEmpty) {
        final hintRect = tester.getRect(noteHintFinder.first);
        final removeRect = tester.getRect(removeNoteFinder.first);
        expect(hintRect.overlaps(removeRect), isFalse);
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
          home: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: OxMotionScope(
              config: const OxMotionConfig(),
              child: AppearanceCenterPage(
                themeController: providers.themeController,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(OxSegmentedControl<OxThemeVariant>),
        findsOneWidget,
      );
      expect(find.text('浅色纸墨'), findsWidgets);
      expect(find.text('深色玻璃'), findsWidgets);
      expect(find.text('深色终端'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('模型接入页默认收起协议与高级参数，点击后展开协议选项与请求超时', (tester) async {
      final providers = OxAppProviders();
      await tester.pumpWidget(
        MaterialApp(
          theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
          home: OxThemeHost(
            controller: providers.themeController,
            child: OxMotionScope(
              config: const OxMotionConfig(),
              child: ProvidersPage(providersState: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('协议与高级参数'), findsOneWidget);
      expect(find.text('Anthropic Messages'), findsNothing);

      final toggle = find.text('协议与高级参数');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(find.text('Anthropic Messages'), findsWidgets);
      expect(find.text('请求超时'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      providers.dispose();
    });
  });
}
