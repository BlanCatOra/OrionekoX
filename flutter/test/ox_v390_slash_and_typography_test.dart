import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:ox_chat/ox_chat.dart';

void main() {
  group('v3.9.0 斜杠命令托盘、个性化引导与等比代码排版回归契约', () {
    testWidgets('ChatWorkbenchPage 展示助手头像引导、一键模板、斜杠命令托盘与长文计数', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      providers.updateUserNickname('林晚');
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'deepseek',
          name: 'DeepSeek',
          endpoint: 'https://api.deepseek.com/v1',
          models: <String>['deepseek-chat', 'deepseek-reasoner'],
          selectedModel: 'deepseek-reasoner',
          apiKey: 'sk-test-v390',
        ),
      );
      providers.setActiveProvider('deepseek');

      final runtime = OxChatRuntimeController(seedInitialDemo: false);
      addTearDown(runtime.dispose);

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: MaterialApp(
              home: Scaffold(
                body: ChatWorkbenchPage(
                  providers: providers,
                  runtime: runtime,
                  showTopBar: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 个性化空态头像 + 昵称问候 + 快捷模板
      expect(find.byType(OxAvatar), findsWidgets);
      expect(find.textContaining('你好，林晚'), findsOneWidget);
      expect(find.text('代码审查'), findsOneWidget);

      // 点击「代码审查」回填输入框
      await tester.tap(find.text('代码审查'));
      await tester.pumpAndSettle();
      final textField = tester.widget<TextField>(find.byType(TextField).last);
      expect(textField.controller!.text, contains('审查这段代码'));

      // 键入 / 呼出斜杠命令托盘并支持实时筛选
      await tester.enterText(find.byType(TextField).last, '/');
      await tester.pumpAndSettle();
      expect(find.text('/model'), findsOneWidget);
      expect(find.text('/export'), findsOneWidget);
      expect(find.text('/compact'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, '/ex');
      await tester.pumpAndSettle();
      expect(find.text('/export'), findsOneWidget);
      expect(find.text('/model'), findsNothing);

      // 输入超过 120 字时展示等宽字符计数
      final longPrompt = '这是一段用于测试长文本输入字符计数的示例提示词。' * 7;
      await tester.enterText(find.byType(TextField).last, longPrompt);
      await tester.pumpAndSettle();
      expect(find.text('${longPrompt.length} 字'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxCodeBlockCard 随传入 monoStyle.fontSize 等比缩放', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxCodeBlockCard(
              code: 'final x = 42;\nprint(x);',
              language: 'dart',
              surfaceColor: const Color(0xFF121620),
              headerColor: const Color(0xFF1A202E),
              borderColor: const Color(0xFF283042),
              mutedColor: const Color(0xFF8C97AB),
              copyBadgeBg: const Color(0xFF283042),
              copyBadgeFg: const Color(0xFFEAF0FA),
              successColor: const Color(0xFF4ADE80),
              palette: OxSyntaxPalette.resolve(
                themeId: 'obsidian_glass',
                brightness: Brightness.dark,
              ),
              monoStyle: const TextStyle(fontSize: 16.0),
              labelStyle: const TextStyle(fontSize: 14.0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rich = tester.widget<RichText>(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('final x = 42'),
        ),
      );
      double? foundSize;
      void walk(InlineSpan span) {
        if (span is TextSpan) {
          if (span.style?.fontSize == 16.0) foundSize = 16.0;
          for (final child in span.children ?? const <InlineSpan>[]) {
            walk(child);
          }
        }
      }
      walk(rich.text);
      expect(foundSize, closeTo(16.0, 0.1));
      expect(tester.takeException(), isNull);
    });
  });
}
