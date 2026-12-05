import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/chat_features/ox_sent_prompt_snapshot.dart';
import 'package:orionekox/features/chat/widgets/sent_prompt_preview_sheet.dart';

void main() {
  test('OxSentPromptSnapshot parses OpenAI Chat & scrubs base64', () {
    final fakeBase64 = 'A' * 600;
    final snap = OxSentPromptSnapshot.fromRequestBody(
      protocol: 'openai',
      model: 'gpt-4o',
      requestBody: {
        'model': 'gpt-4o',
        'messages': [
          {'role': 'system', 'content': 'You are helpful.'},
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': 'Look at this image'},
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/png;base64,$fakeBase64'},
              },
            ],
          },
        ],
        'tools': [
          {
            'type': 'function',
            'function': {'name': 'skill_read', 'parameters': {}},
          },
        ],
      },
    );

    expect(snap.protocol, 'openai');
    expect(snap.model, 'gpt-4o');
    expect(snap.systemPrompts, ['You are helpful.']);
    expect(snap.toolNames, ['skill_read']);
    expect(snap.messages.length, 1);
    expect(snap.messages.first.text, 'Look at this image');
    expect(snap.messages.first.mediaPlaceholders, ['[图片附件]']);
    expect(snap.sanitizedRequestJson, isNot(contains(fakeBase64)));
    expect(snap.sanitizedRequestJson, contains('binary data-uri omitted'));

    final restored = OxSentPromptSnapshot.read(snap.toJson());
    expect(restored, isNotNull);
    expect(restored!.toPlainText(), contains('You are helpful.'));
    expect(restored.toPlainText(), contains('Look at this image'));
  });

  test('OxSentPromptSnapshot parses Responses, Anthropic, and Gemini', () {
    final responses = OxSentPromptSnapshot.fromRequestBody(
      protocol: 'openai-responses',
      model: 'gpt-5',
      requestBody: {
        'instructions': 'Resp system',
        'input': [
          {'role': 'user', 'content': 'Hi responses'},
        ],
        'tools': [
          {'type': 'function', 'name': 'shell_exec'},
        ],
      },
    );
    expect(responses.systemPrompts, ['Resp system']);
    expect(responses.messages.single.text, 'Hi responses');
    expect(responses.toolNames, ['shell_exec']);

    final anthropic = OxSentPromptSnapshot.fromRequestBody(
      protocol: 'anthropic',
      model: 'claude-sonnet-4',
      requestBody: {
        'system': [
          {'type': 'text', 'text': 'Claude system'},
        ],
        'messages': [
          {'role': 'user', 'content': 'Hi Claude'},
        ],
        'tools': [
          {'name': 'memory_search'},
        ],
      },
    );
    expect(anthropic.systemPrompts, ['Claude system']);
    expect(anthropic.messages.single.text, 'Hi Claude');
    expect(anthropic.toolNames, ['memory_search']);

    final gemini = OxSentPromptSnapshot.fromRequestBody(
      protocol: 'gemini',
      model: 'gemini-2.5-pro',
      requestBody: {
        'systemInstruction': {
          'parts': [
            {'text': 'Gemini system'},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': 'Hi Gemini'},
            ],
          },
        ],
        'tools': [
          {
            'functionDeclarations': [
              {'name': 'web_search'},
            ],
          },
        ],
      },
    );
    expect(gemini.systemPrompts, ['Gemini system']);
    expect(gemini.messages.single.text, 'Hi Gemini');
    expect(gemini.toolNames, ['web_search']);
  });

  testWidgets('SentPromptSnapshotTile opens full prompt sheet', (tester) async {
    final snap = OxSentPromptSnapshot.fromRequestBody(
      protocol: 'openai',
      model: 'gpt-4o',
      requestBody: {
        'messages': [
          {'role': 'system', 'content': 'Sys prompt text'},
          {'role': 'user', 'content': 'User hello'},
        ],
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: Scaffold(
            body: SentPromptSnapshotTile(snap),
          ),
        ),
      ),
    );

    expect(find.text('查看完整提示词'), findsOneWidget);
    await tester.tap(find.text('查看完整提示词'));
    await tester.pumpAndSettle();

    expect(find.text('完整发送提示词'), findsOneWidget);
    expect(find.text('Sys prompt text'), findsOneWidget);
    expect(find.text('User hello'), findsOneWidget);
  });
}
