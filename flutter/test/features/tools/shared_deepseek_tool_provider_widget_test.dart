import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/features/tools/tools_page.dart';

void main() {
  testWidgets('ToolsPage 展示共享工具服务设置与计费提示并持久化开关', (tester) async {
    final providers = OxAppProviders()..ensureBuiltinTools();
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'openai_main',
        name: 'OpenAI Chat',
        protocol: 'openai',
        endpoint: 'https://api.openai.com/v1',
        apiKey: 'sk-openai-chat-key',
        models: ['gpt-4o'],
        selectedModel: 'gpt-4o',
        webSettings: oxNoWeb,
      ),
    );
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'deepseek_official',
        name: 'DeepSeek 官方',
        protocol: 'openai',
        endpoint: 'https://api.deepseek.com',
        apiKey: 'sk-deepseek-tool-key',
        models: ['deepseek-chat'],
        selectedModel: 'deepseek-chat',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(
            builder: (context) => ToolsPage(providers: providers),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.scrollUntilVisible(
      find.text('共享工具服务'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('共享工具服务'), findsOneWidget);
    expect(find.textContaining('消耗该 DeepSeek 账户余额'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('DeepSeek 官方'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('DeepSeek 官方'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(providers.sharedToolProviderId, 'deepseek_official');
    await tester.scrollUntilVisible(
      find.text('语音合成（TTS）'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('图片 OCR'), findsOneWidget);
    expect(find.text('语音合成（TTS）'), findsOneWidget);
  });
}
