import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:ox_chat/ox_chat.dart';

void main() {
  group('ox_chat 集成与终端 v4 空态回归', () {
    testWidgets('ChatWorkbenchPage 使用 OxEditorialMarkdown 渲染代码高亮、表格与流式光标', (
      tester,
    ) async {
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(seedInitialDemo: false);
      addTearDown(runtime.dispose);

      runtime.messages.addAll(<OxChatMessage>[
        OxChatMessage(
          id: 'u1',
          isUser: true,
          text: '请检查本地 SQLite 索引与 Dart 高亮渲染。',
          timestampLabel: '05:20',
        ),
        OxChatMessage(
          id: 'a1',
          isUser: false,
          deliveryState: 'streaming',
          timestampLabel: '05:20',
          text: '''
## 检视结果

> 本地 Markdown 与 SQLite FTS5 索引状态健康。

- [x] 已接入 `ox_chat` 语法高亮组件
- [ ] 待验证 4 套内置主题对比度

```dart
final palette = OxSyntaxPalette.paperInk;
final tokens = OxSyntaxHighlighter.tokenize('final x = 1;', language: 'dart');
print(tokens.length);
```

| 主题 | 对比度 | 状态 |
| --- | --- | --- |
| 浅色纸墨 | AAA 14.2:1 | 通过 |
| 深色玻璃 | AAA 16.4:1 | 通过 |
''',
        ),
      ]);

      for (final variant in OxThemeVariant.values) {
        final tokens = OxThemes.of(variant);
        await tester.pumpWidget(
          MaterialApp(
            home: OxThemeScope(
              tokens: tokens,
              child: OxMotionScope(
                config: const OxMotionConfig(reduceMotion: true),
                child: ChatWorkbenchPage(
                  providers: providers,
                  runtime: runtime,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(OxEditorialMarkdown), findsOneWidget);
        expect(find.byType(OxStreamingCaret), findsOneWidget);
        expect(find.text('Dart'), findsOneWidget);
        expect(find.text('3 行'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('TerminalSessionPage v4 模式支持空态仪器卡片与一键展开扩展快捷键栏', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: const Scaffold(
                body: TerminalSessionPage(v4ShellMode: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('LOCAL PTY'), findsOneWidget);
      expect(find.text('···'), findsOneWidget);
      expect(find.text('Ctrl+C'), findsNothing);

      await tester.tap(find.text('···'));
      await tester.pump();

      expect(find.text('Ctrl+C'), findsOneWidget);
      expect(find.text('收起'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
