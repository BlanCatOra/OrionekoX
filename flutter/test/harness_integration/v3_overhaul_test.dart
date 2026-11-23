import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_anthropic_protocol.dart';
import 'package:orionekox/core/services/providers/ox_gemini_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_responses_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/tools/ox_builtin_tools.dart';
import 'package:orionekox/core/widgets/ox_inline_svg_view.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  group('四协议多模态图片 Base64 序列化', () {
    const sampleB64 =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    final userMsg = <String, dynamic>{
      'role': 'user',
      'content': '请识别这张图',
      'images': <Map<String, String>>[
        <String, String>{'mime': 'image/png', 'data': sampleB64},
      ],
    };

    test('OpenAI Chat Completions 输出 image_url data URI', () {
      final body = const OxOpenAiProtocol().buildRequestBody(
        model: 'gpt-5.4',
        messages: <Map<String, dynamic>>[userMsg],
      );
      final msgs = body['messages'] as List<dynamic>;
      final content = (msgs.single as Map)['content'] as List<dynamic>;
      expect(content.length, 2);
      expect((content[0] as Map)['type'], 'text');
      expect((content[1] as Map)['type'], 'image_url');
      final url = ((content[1] as Map)['image_url'] as Map)['url'] as String;
      expect(url, 'data:image/png;base64,$sampleB64');
    });

    test('OpenAI Responses 输出 input_image data URI', () {
      final body = const OxOpenAiResponsesProtocol().buildRequestBody(
        model: 'gpt-5.4',
        messages: <Map<String, dynamic>>[userMsg],
      );
      final input = body['input'] as List<dynamic>;
      final content = (input.single as Map)['content'] as List<dynamic>;
      expect(content.length, 2);
      expect((content[0] as Map)['type'], 'input_text');
      expect((content[1] as Map)['type'], 'input_image');
      expect((content[1] as Map)['image_url'], 'data:image/png;base64,$sampleB64');
    });

    test('Anthropic Messages 输出 base64 image block', () {
      final body = const OxAnthropicProtocol().buildRequestBody(
        model: 'claude-sonnet-4-6',
        messages: <Map<String, dynamic>>[userMsg],
      );
      final msgs = body['messages'] as List<dynamic>;
      final content = (msgs.single as Map)['content'] as List<dynamic>;
      expect(content.length, 2);
      expect((content[0] as Map)['type'], 'image');
      final source = (content[0] as Map)['source'] as Map;
      expect(source['type'], 'base64');
      expect(source['media_type'], 'image/png');
      expect(source['data'], sampleB64);
      expect((content[1] as Map)['type'], 'text');
    });

    test('Gemini GenerateContent 输出 inlineData part', () {
      final body = const OxGeminiProtocol().buildRequestBody(
        model: 'gemini-2.5-pro',
        messages: <Map<String, dynamic>>[userMsg],
      );
      final contents = body['contents'] as List<dynamic>;
      final parts = (contents.single as Map)['parts'] as List<dynamic>;
      expect(parts.length, 2);
      final inline = (parts[0] as Map)['inlineData'] as Map;
      expect(inline['mimeType'], 'image/png');
      expect(inline['data'], sampleB64);
      expect((parts[1] as Map)['text'], '请识别这张图');
    });
  });

  group('上游 /models 响应实时解析', () {
    test('解析 OpenAI / OpenRouter 列表及最大输出上限', () {
      final raw = jsonEncode(<String, dynamic>{
        'data': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'deepseek-chat',
            'max_output_tokens': 8192,
          },
          <String, dynamic>{
            'id': 'deepseek-reasoner',
            'top_provider': <String, dynamic>{'max_completion_tokens': 65536},
          },
        ],
      });
      final parsed = parseUpstreamModelsPayload(raw, protocolId: 'openai');
      expect(parsed.models, <String>['deepseek-chat', 'deepseek-reasoner']);
      expect(parsed.maxOutputTokens, 65536);
    });

    test('解析 Gemini /models 过滤 generateContent 并去除 models/ 前缀', () {
      final raw = jsonEncode(<String, dynamic>{
        'models': <Map<String, dynamic>>[
          <String, dynamic>{
            'name': 'models/gemini-2.5-pro',
            'outputTokenLimit': 65536,
            'supportedGenerationMethods': <String>['generateContent'],
          },
          <String, dynamic>{
            'name': 'models/text-embedding-004',
            'outputTokenLimit': 2048,
            'supportedGenerationMethods': <String>['embedContent'],
          },
        ],
      });
      final parsed = parseUpstreamModelsPayload(raw, protocolId: 'gemini');
      expect(parsed.models, <String>['gemini-2.5-pro']);
      expect(parsed.maxOutputTokens, 65536);
    });

    test('解析 Ollama /api/tags 模型列表', () {
      final raw = jsonEncode(<String, dynamic>{
        'models': <Map<String, dynamic>>[
          <String, dynamic>{'name': 'qwen3:8b'},
          <String, dynamic>{'name': 'llama4:scout'},
        ],
      });
      final parsed = parseUpstreamModelsPayload(raw, protocolId: 'openai');
      expect(parsed.models, <String>['qwen3:8b', 'llama4:scout']);
    });
  });

  group('内置工具真实执行与 OX.md 清单', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('v3_tools_');
      providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      )..ensureBuiltinTools();
    });

    tearDown(() async {
      providers.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('注册全部 10 个内置工具并生成真实 OX.md 上下文', () {
      expect(providers.builtinToolsEnabled, isTrue);
      expect(
        providers.toolRegistry.tools.length,
        greaterThanOrEqualTo(OxBuiltinTools.specs.length),
      );
      final oxMd = OxBuiltinTools.buildOxMdContext(
        registry: providers.toolRegistry,
        memoryCount: 0,
        deskAppCount: 0,
      );
      expect(oxMd, contains('OX.md'));
      expect(oxMd, contains('memory_add'));
      expect(oxMd, contains('desk_pet_set_svg'));
      expect(oxMd, contains('shell_exec'));
    });

    test('真实执行 memory_add / memory_search / desk_note_add / desk_todo_add / desk_pet_set_svg',
        () async {
      final addMem = await providers.toolExecutor.execute(
        callId: 'c1',
        toolName: 'memory_add',
        arguments: <String, dynamic>{
          'content': '偏好浅色主题与精简排版',
          'layer': 'L2',
        },
      );
      expect(addMem.ok, isTrue);
      expect(providers.memoryStore.recordsOf(providers.currentAgentId), hasLength(1));

      final searchMem = await providers.toolExecutor.execute(
        callId: 'c2',
        toolName: 'memory_search',
        arguments: <String, dynamic>{'query': '浅色'},
      );
      expect(searchMem.ok, isTrue);
      expect(searchMem.output, contains('浅色主题'));

      final addNote = await providers.toolExecutor.execute(
        callId: 'c3',
        toolName: 'desk_note_add',
        arguments: <String, dynamic>{'title': '今日安排', 'content': '完成发版验证'},
      );
      expect(addNote.ok, isTrue);

      final addTodo = await providers.toolExecutor.execute(
        callId: 'c4',
        toolName: 'desk_todo_add',
        arguments: <String, dynamic>{'title': '上线清单', 'item': '核对 SHA-256'},
      );
      expect(addTodo.ok, isTrue);

      const svg =
          '<svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="36" fill="#9E3B24"/></svg>';
      final setPet = await providers.toolExecutor.execute(
        callId: 'c5',
        toolName: 'desk_pet_set_svg',
        arguments: <String, dynamic>{'name': '赤墨团子', 'svg': svg},
      );
      expect(setPet.ok, isTrue);
      expect(
        providers.homeAppsStore.apps.any(
          (a) => a.title == '赤墨团子' && a.content.contains('<svg'),
        ),
        isTrue,
      );
    });

    test('新装默认未配置服务商，配置有效密钥后变为已配置', () {
      expect(providers.hasConfiguredProvider, isFalse);
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'deepseek',
          name: 'DeepSeek',
          endpoint: 'https://api.deepseek.com/v1',
          models: <String>['deepseek-chat'],
          selectedModel: 'deepseek-chat',
          apiKey: 'sk-test-1234567890',
        ),
      );
      expect(providers.hasConfiguredProvider, isTrue);
      expect(providers.activeProvider?.id, 'deepseek');
    });

    test('本地上下文摘要压缩合并早期消息并保留最近消息', () {
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);

      for (var i = 1; i <= 8; i++) {
        runtime.messages.add(
          OxChatMessage(
            id: 'm_$i',
            isUser: i.isOdd,
            text: '第 $i 条真实对话记录内容',
          ),
        );
      }

      final res = runtime.compactLocalSessionHistory(keepRecent: 4);
      expect(res.ok, isTrue);
      expect(res.removedCount, 4);
      expect(runtime.messages, hasLength(5));
      expect(runtime.messages.first.text, contains('结构化上下文压缩摘要'));
      expect(runtime.messages.first.text, contains('Goal'));
      expect(runtime.messages.last.text, '第 8 条真实对话记录内容');
    });
  });

  group('零依赖 SVG 矢量画布渲染', () {
    testWidgets('OxInlineSvgView 正常渲染多图元 SVG 无异常', (tester) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      const svg = '''
<svg viewBox="0 0 100 100">
  <rect x="8" y="8" width="84" height="84" rx="16" fill="#F4EFE4" stroke="#9E3B24" stroke-width="2"/>
  <circle cx="50" cy="48" r="24" fill="#9E3B24"/>
  <ellipse cx="42" cy="44" rx="4" ry="5" fill="#FFFFFF"/>
  <polygon points="30,28 38,14 44,28" fill="#1C1B18"/>
  <path d="M 40 58 Q 50 68 60 58" stroke="#FFFFFF" stroke-width="3" fill="none"/>
  <line x1="22" y1="50" x2="32" y2="52" stroke="#1C1B18" stroke-width="1.5"/>
</svg>
''';
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: const Scaffold(
              body: Center(
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: OxInlineSvgView(svg: svg),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OxInlineSvgView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
