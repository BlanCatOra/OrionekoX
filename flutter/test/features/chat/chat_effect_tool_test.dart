import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/tools/ox_chat_effect_tool.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_effect_layer.dart';

void main() {
  test('校验字样、动效模式、主题色和时长', () {
    final defaults = OxChatEffectTool.parse({'glyph': '👩‍🚀星光'});
    expect(defaults.mode, OxChatEffectMode.fall);
    expect(defaults.tone, OxChatEffectTone.accent);
    expect(defaults.duration, const Duration(milliseconds: 1300));
    for (final args in [
      {'glyph': 'a' * 9},
      {'glyph': '一行\n两行'},
      {'glyph': '✨', 'duration_ms': 2201},
      {'glyph': '✨', 'mode': 'unsupported'},
      {'glyph': '✨', 'tone': 'red'},
      {'glyph': '✨', 'url': 'https://example.com'},
    ]) {
      expect(() => OxChatEffectTool.parse(args), throwsFormatException);
    }
  });

  testWidgets('工具调用在聊天绘制一次，结束后历史不恢复字样', (tester) async {
    final stream = _EffectStream();
    final (providers, runtime) = await _openChat(tester, stream);
    final sent = runtime.sendMessageWithActiveConfig('播放场景中的短特效');
    await tester.pump();
    expect(await sent, isTrue);
    await tester.pump(const Duration(milliseconds: 80));

    final layer = find.byType(OxChatEffectLayer);
    expect(layer, findsOneWidget);
    expect(
      find.descendant(of: layer, matching: find.text('星光')),
      findsOneWidget,
    );
    final hitTesting = find.descendant(
      of: layer,
      matching: find.byType(IgnorePointer),
    );
    expect(tester.widget<IgnorePointer>(hitTesting).ignoring, isTrue);
    expect(
      tester.widget<OxChatEffectLayer>(layer).effect.mode,
      OxChatEffectMode.burst,
    );
    expect(stream.offered, contains(OxChatEffectTool.name));
    expect(stream.results, ['shown', 'throttled']);
    expect(find.text('续写正常回复。'), findsOneWidget);
    expect(
      jsonEncode(runtime.messages.map((row) => row.toJson()).toList()),
      isNot(contains('星光')),
    );

    await tester.pump(const Duration(milliseconds: 900));
    expect(layer, findsNothing);
    final owner = runtime.activeSessionId;
    runtime.createSession('其他聊天');
    runtime.switchSession(owner);
    await tester.pump();
    expect(layer, findsNothing);
    expect(
      providers.toolsForAgent(providers.currentAgent).map((tool) => tool.name),
      contains(OxChatEffectTool.name),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('原会话切出再打开时，迟到的特效保持跳过', (tester) async {
    final release = Completer<void>();
    final stream = _EffectStream(release: release.future);
    final (_, runtime) = await _openChat(tester, stream);
    final existing = runtime.activeSessionId;
    final sending = runtime.sendMessageWithActiveConfig('发送本轮');
    await tester.pump();
    expect(stream.offered, contains(OxChatEffectTool.name));
    runtime.createSession('另一个会话');
    runtime.switchSession(existing);
    await tester.pump();
    release.complete();
    await tester.pump();
    expect(await sending, isTrue);
    expect(stream.results, ['skipped', 'skipped']);
    expect(find.byType(OxChatEffectLayer), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('减弱动效时模型清单省略特效工具', (tester) async {
    final stream = _EffectStream();
    final (_, runtime) = await _openChat(tester, stream, reduceMotion: true);
    final sending = runtime.sendMessageWithActiveConfig('发送本轮');
    await tester.pump();
    expect(await sending, isTrue);
    expect(stream.offered, isNot(contains(OxChatEffectTool.name)));
    expect(find.byType(OxChatEffectLayer), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<(OxAppProviders, OxChatRuntimeController)> _openChat(
  WidgetTester tester,
  _EffectStream stream, {
  bool reduceMotion = false,
}) async {
  final providers = OxAppProviders()..ensureBuiltinTools();
  providers
    ..upsertProvider(
      const OxProviderConfig(
        id: 'local-stub',
        name: 'Local stub',
        endpoint: 'http://127.0.0.1:1/v1',
        models: ['gpt-4.1-mini'],
        selectedModel: 'gpt-4.1-mini',
      ),
    )
    ..upsertAgent(
      const OxAgentSummary(
        id: 'trial-agent',
        name: 'Trial agent',
        providerId: 'local-stub',
        model: 'gpt-4.1-mini',
      ),
    );
  final runtime = OxChatRuntimeController(
    appProviders: providers,
    streamService: stream,
    seedInitialDemo: false,
    seedCardGreeting: false,
  )..updateActiveSessionBinding(agentId: 'trial-agent');
  addTearDown(() {
    runtime.dispose();
    providers.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: OxMotionScope(
        config: OxMotionConfig(reduceMotion: reduceMotion),
        child: ChatWorkbenchPage(providers: providers, runtime: runtime),
      ),
    ),
  );
  return (providers, runtime);
}

class _EffectStream extends OxChatStreamService {
  _EffectStream({this.release});

  final Future<void>? release;
  final offered = <String>[];
  final results = <String>[];
  var _requests = 0;

  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    _requests++;
    if (_requests == 1) {
      final declarations = body['tools'] as List? ?? const [];
      offered.addAll(
        declarations.map((tool) => tool['function']['name'] as String),
      );
      if (release != null) await release;
      for (var i = 0; i < 2; i++) {
        onToolCall?.call(
          sessionId,
          OxStreamToolCallDelta(
            index: i,
            id: 'effect-$i',
            name: OxChatEffectTool.name,
            arguments: '{"glyph":"星光","mode":"burst","duration_ms":700}',
          ),
        );
      }
    } else {
      final messages = body['messages'] as List;
      for (final row in messages.where((m) => m['role'] == 'tool')) {
        final output = row['content'] as String;
        if (output.startsWith('{')) {
          results.add(jsonDecode(output)['status'] as String);
        }
      }
      onDelta(sessionId, '续写正常回复。');
    }
    await onDone(sessionId);
  }
}
