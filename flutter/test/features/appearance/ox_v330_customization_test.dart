import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/chat_style_panel.dart';
import 'package:orionekox/features/appearance/widgets/theme_editor_panel.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';

Widget _host(Widget child, {bool dark = false}) {
  final tokens = dark ? OxThemes.obsidianGlass : OxThemes.paperInk;
  return OxMotionScope(
    config: const OxMotionConfig(reduceMotion: true),
    child: MaterialApp(
      theme: OxThemes.toMaterialTheme(tokens),
      home: OxThemeScope(
        tokens: tokens,
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

void main() {
  testWidgets('消息时间独立于头像，预览和冷开的聊天都保留两侧时间', (tester) async {
    final folder = Directory.systemTemp.createTempSync('ox-message-time-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    final providers = OxAppProviders(persistence: disk)..updateUserNickname('书页访客');
    final chat = OxChatRuntimeController(
      appProviders: providers, seedInitialDemo: false, resumeHarness: false,
    );
    addTearDown(chat.dispose);
    addTearDown(providers.dispose);
    chat.messages.addAll([
      OxChatMessage(id: 'ask', isUser: true, text: '打开第一册。', timestampLabel: '10:41'),
      OxChatMessage(id: 'reply', isUser: false, text: '图册已打开。', timestampLabel: '10:42'),
    ]);
    chat.saveDraft('封底');
    chat.flushDraftNow();
    await tester.pumpWidget(_host(ChatStylePanel(providers: providers)));
    await tester.pumpAndSettle();
    Future<void> toggle(String name) async {
      final action = find.bySemanticsLabel(name).last;
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
    }

    expect(find.text('书页访客'), findsOneWidget);
    await toggle('显示头像与昵称');
    expect(find.text('书页访客'), findsNothing);
    expect(find.text('18:30'), findsOneWidget);
    expect(find.text('18:31'), findsOneWidget);
    await toggle('显示消息时间戳');
    expect(find.text('18:30'), findsNothing);
    expect(find.text('18:31'), findsNothing);
    await toggle('显示消息时间戳');

    final restored = OxAppProviders(persistence: disk)..restoreFromDisk();
    final history = OxChatRuntimeController(
      appProviders: restored, seedInitialDemo: false, resumeHarness: false,
    );
    addTearDown(history.dispose);
    addTearDown(restored.dispose);
    final tokens = OxThemes.paperInk;
    await tester.pumpWidget(MaterialApp(
      theme: OxThemes.toMaterialTheme(tokens),
      home: OxThemeScope(
        tokens: tokens,
        child: Scaffold(body: ChatWorkbenchPage(
          providers: restored, runtime: history, showTopBar: false,
        )),
      ),
    ));
    await tester.pumpAndSettle();
    expect(restored.showChatAvatars, isFalse);
    expect(restored.showChatTimestamps, isTrue);
    expect(find.text('书页访客'), findsNothing);
    final userTime = find.text('10:41');
    final replyTime = find.text('10:42');
    expect(userTime, findsOneWidget);
    expect(replyTime, findsOneWidget);
    expect(tester.getCenter(userTime).dx, greaterThan(tester.getCenter(replyTime).dx));
    expect(tester.getTopLeft(replyTime).dy,
        lessThan(tester.getTopLeft(find.text('图册已打开。', findRichText: true)).dy));
    restored.updateShowChatTimestamps(false);
    await tester.pumpAndSettle();
    expect(userTime, findsNothing);
    expect(replyTime, findsNothing);
    restored.updateShowChatAvatars(true);
    restored.updateShowChatTimestamps(true);
    await tester.pumpAndSettle();
    expect(find.text('书页访客'), findsOneWidget);
    expect(userTime, findsOneWidget);
    expect(replyTime, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('v3.3.0 深度自定义、渐变取色器与参数控制套件', () {
    testWidgets('ChatStylePanel 支持切换气泡风格、消息密度与信息显示开关', (tester) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      await tester.pumpWidget(_host(ChatStylePanel(providers: providers)));
      await tester.pumpAndSettle();

      expect(find.text('气泡风格'), findsOneWidget);
      await tester.tap(find.text('圆角气泡'));
      await tester.pumpAndSettle();
      expect(providers.chatBubbleStyle, 'bubble');

      await tester.tap(find.text('舒展'));
      await tester.pumpAndSettle();
      expect(providers.chatDensity, 'relaxed');

      final stats = find.bySemanticsLabel('显示耗时与 Token 用量').last;
      await tester.ensureVisible(stats);
      await tester.tap(stats);
      await tester.pumpAndSettle();
      expect(providers.showChatTokenStats, isFalse);
    });

    testWidgets('ThemeEditorPanel 色板弹层使用带渐变轨道的统一 OxParameterSlider',
        (tester) async {
      var cfg = OxAppearanceConfig.forVariant(OxThemeVariant.paperInk);
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => ThemeEditorPanel(
              config: cfg,
              onChanged: (next) => setState(() => cfg = next),
            ),
          ),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();

      // 点击「强调色」色卡打开 HSL 取色面板
      await tester.tap(find.text('强调色'));
      await tester.pumpAndSettle();

      expect(find.text('色相'), findsOneWidget);
      expect(find.text('饱和度'), findsOneWidget);
      expect(find.text('亮度'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('取色样本按实际合成颜色保持文字对比度', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 1050);
      addTearDown(tester.view.reset);
      var changes = 0;

      Color backgroundOf(Finder label) => (tester.widgetList<DecoratedBox>(
        find.ancestor(of: label, matching: find.byType(DecoratedBox)),
      ).firstWhere((box) => box.decoration is BoxDecoration)
          .decoration as BoxDecoration).color!;

      void expectReadable(Finder label) {
        final text = tester.widget<Text>(label);
        expect(OxContrastAudit.contrastRatio(text.style!.color!, backgroundOf(label)),
            greaterThanOrEqualTo(4.5), reason: text.data);
      }

      Finder sampleWith(String hex) =>
          find.byWidgetPredicate((widget) => widget is Text && widget.data == hex);

      for (final dark in [false, true]) {
        await tester.pumpWidget(_host(
          ThemeEditorPanel(
            config: OxAppearanceConfig.forVariant(OxThemeVariant.paperInk)
                .copyWith(accentHex: 0xFF9E3B24),
            onChanged: (_) => changes++,
          ),
          dark: dark,
        ));
        await tester.tap(find.text('强调色'));
        await tester.pumpAndSettle();
        const presets = ['砖红', '浅蓝', '终端绿', '琥珀黄', '深绿'];
        for (final preset in presets) {
          expectReadable(find.text(preset));
        }
        final positions = presets.map((label) => tester.getRect(find.text(label))).toList();
        final blueControl = find.widgetWithText(OxKeyboardAction, '浅蓝');
        expect(tester.getSize(blueControl).height, greaterThanOrEqualTo(44));
        await tester.tap(find.text('浅蓝'));
        await tester.pumpAndSettle();
        expect(presets.map((label) => tester.getRect(find.text(label))), positions);
        final choice = find.descendant(
          of: blueControl,
          matching: find.byWidgetPredicate((widget) =>
              widget is Semantics && widget.properties.label == '浅蓝'),
        );
        expect(tester.widget<Semantics>(choice).properties.selected, isTrue);
        final blue = sampleWith('#6BA6FF');
        expect(backgroundOf(blue), const Color(0xFF6BA6FF));
        expectReadable(blue);

        for (final hex in ['#777777', '#004A2525', '#809F44F0']) {
          await tester.enterText(find.byType(TextField), hex);
          await tester.pumpAndSettle();
          final sample = sampleWith(hex);
          expect(sample, findsOneWidget);
          expectReadable(sample);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(changes, 0);
    });

    testWidgets('导入的半透明色可原样确认，调色保留不透明度并支持显式修改', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 1050);
      addTearDown(tester.view.reset);
      var config = OxAppearanceConfig.forVariant(OxThemeVariant.paperInk)
          .copyWith(accentHex: 0x8016597D);
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (_, update) => ThemeEditorPanel(
              config: config,
              onChanged: (next) => update(() => config = next),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      String value() =>
          tester.widget<TextField>(find.byType(TextField)).controller!.text;
      await tap('强调色');
      expect(value(), '#8016597D');
      await tap('应用');
      expect(config.accentHex, 0x8016597D);
      await tap('强调色');
      final hue = tester.widget<OxParameterSlider>(
        find.widgetWithText(OxParameterSlider, '色相'),
      );
      hue.onChanged(32);
      await tester.pump();
      expect(value(), startsWith('#80'));
      await tap('深绿');
      expect(value(), '#802E6B47');
      await tester.enterText(find.byType(TextField), '#226644');
      await tap('应用');
      expect(config.accentHex, 0x80226644);

      await tap('强调色');
      final opacity = tester.widget<OxParameterSlider>(
        find.widgetWithText(OxParameterSlider, '不透明度'),
      );
      opacity.onChanged(0.25);
      await tester.pump();
      expect(value(), '#40226644');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(config.accentHex, 0x80226644);
      await tap('强调色');
      await tester.enterText(find.byType(TextField), '#00226644');
      await tap('应用');
      expect(config.accentHex, 0x00226644);
      await tap('强调色');
      expect(value(), '#00226644');
      await tester.enterText(find.byType(TextField), 'rgba(34, 102, 68, 1)');
      await tap('应用');
      expect(config.accentHex, 0xFF226644);
      await tap('强调色');
      expect(value(), '#226644');
    });

    testWidgets('ProvidersPage 高级参数展示英文采样滑块与模型搜索过滤', (tester) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'openrouter_demo',
          name: 'OpenRouter Demo',
          endpoint: 'https://openrouter.ai/api/v1',
          models: <String>[
            'openai/gpt-5',
            'anthropic/claude-sonnet-4.5',
            'google/gemini-2.5-pro',
            'deepseek/deepseek-r1',
            'qwen/qwen3-max',
            'meta-llama/llama-4-maverick',
            'x-ai/grok-4',
          ],
          selectedModel: 'openai/gpt-5',
          apiKey: 'sk-or-demo',
          userAdded: true,
        ),
      );
      providers.setActiveProvider('openrouter_demo');

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: MaterialApp(
            theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
            home: OxThemeScope(
              tokens: OxThemes.paperInk,
              child: ProvidersPage(providersState: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final picker = find.bySemanticsLabel('默认模型');
      await tester.ensureVisible(picker);
      expect(find.text('x-ai/grok-4'), findsNothing);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      final filter = find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is OxTextField && widget.hint == '搜索模型',
        ),
        matching: find.byType(EditableText),
      );
      await tester.enterText(filter, 'grok');
      await tester.pumpAndSettle();
      expect(find.text('x-ai/grok-4'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('关闭面板'));
      await tester.pumpAndSettle();

      // 展开高级参数验证统一英文专业术语
      final advFinder = find.text('协议与高级参数');
      await tester.scrollUntilVisible(
        advFinder,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(advFinder);
      await tester.pumpAndSettle();

      final tempFinder = find.text('Temperature');
      await tester.scrollUntilVisible(
        tempFinder,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tempFinder, findsOneWidget);
      expect(find.text('Top P'), findsOneWidget);
      expect(find.text('Top K'), findsNothing);
      expect(find.text('核采样'), findsNothing);
    });
  });
}
