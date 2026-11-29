import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/providers/ox_request_parameters.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _HttpBinding();

  test('从请求与旧资料读取时只保留协议允许的标量', () {
    final uri = Uri.parse(
      'https://host.example/v1beta/models/gemini-model:generateContent?key=private',
    );
    final params = OxRequestParameters.capture('gemini', {
      'model': 'wrong-body-model',
      'contents': [
        {'text': '私人正文'},
      ],
      'metadata': {'token': 'private'},
      'generationConfig': {
        'temperature': {'raw': '私人正文'},
        'topK': 16,
        'thinkingConfig': {
          'includeThoughts': true,
          'thinkingBudget': 'private',
          'thinkingLevel': 'HIGH',
          'unlisted': 'private',
        },
      },
    }, uri)!;
    expect(params.fields, {
      'model': 'gemini-model',
      'generationConfig.topK': 16,
      'generationConfig.thinkingConfig.includeThoughts': true,
      'generationConfig.thinkingConfig.thinkingLevel': 'HIGH',
    });
    expect(
      OxRequestParameters.capture(
        'gemini',
        {},
        Uri.parse('https://host.example/run?model=private'),
      ),
      isNull,
    );
    expect(
      OxRequestParameters.read({
        'protocol': 'openai',
        'fields': {
          'model': 'https://host.example/key',
          'reasoning_effort': 'private',
          'authorization': 'private',
          'temperature': double.infinity,
        },
      }),
      isNull,
    );
    expect(
      OxRequestParameters.read({
        'protocol': 'unknown',
        'fields': {'top_p': 0.4},
      }),
      isNull,
    );
    final before = OxChatMessage(
      id: 'old',
      isUser: false,
      text: '旧回复',
    ).toJson();
    expect(OxChatMessage.fromJson(before).firstRequest, isNull);
    for (final extra in [
      {'backend': 'codex'},
      {'isUser': true},
      {'fromTranscript': true},
    ]) {
      final row = OxChatMessage.fromJson({
        ...before,
        'firstRequest': params.toJson(),
        ...extra,
      });
      expect(row.firstRequest, isNull);
      expect(row.toJson().containsKey('firstRequest'), isFalse);
    }
  });

  test('本地连接失败时没有首次请求参数', () async {
    final runtime = OxChatRuntimeController(seedInitialDemo: false);
    addTearDown(runtime.dispose);
    await runtime.sendLiveSse(
      endpoint: Uri.parse('file:///chat'),
      headers: const {},
      prompt: '查阅记录',
      model: 'test-model',
    );
    expect(runtime.messages.last.deliveryState, 'failed');
    expect(runtime.messages.last.firstRequest, isNull);
    expect(runtime.messages.last.firstCoreMemory, isNull);
    expect(runtime.messages.last.firstPromptProfile, isNull);
  });

  testWidgets('正式聊天发送并冷启后在消息详情展开本轮实际参数', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-sent-parameters-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(
      filePath: '${dir.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    disk.saveSync({'onboardingCompleted': true});
    final server = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    addTearDown(() => server.close(force: true));
    Map<String, dynamic>? wire;
    await tester.runAsync(() async {
      server.listen((request) async {
        wire = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"已确认本轮设置。"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
    });

    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    await tester.pumpWidget(OxApp(persistence: disk, providers: app));
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final config = OxProviderConfig(
      id: 'local-test',
      name: '本地测试',
      endpoint: 'http://127.0.0.1:${server.port}/v1',
      models: const ['catalog-model'],
      selectedModel: 'catalog-model',
      apiKey: 'fixture-access',
      temperature: 0.8,
      maxTokens: 1234,
      extraBody: '{"temperature":0.25,"model":"wire-model","reasoning_effort":"high","metadata":{"note":"private-note"}}',
    );
    await tester.runAsync(() => app.saveProvider(config));
    const profiles = OxPromptProfiles(
      enabled: true,
      profiles: [
        OxPromptProfile(
          id: 'layout',
          name: '纸张核对',
          version: 3,
          blocks: [
            OxProfileBlock(
              key: 'system',
              content: '列出纸张规格。',
              role: 'developer',
              position: 'before_system',
            ),
            OxProfileBlock(
              key: 'examples',
              content: '暂不展示的示例。',
              enabled: false,
            ),
            OxProfileBlock(
              key: 'style',
              content: '使用简短句子。',
              role: 'user',
              position: 'before_user',
            ),
            OxProfileBlock(key: 'guard', content: ''),
          ],
        ),
      ],
      rules: [OxProfileRule(profileId: 'layout', source: 'chat')],
    );
    app.upsertAgent(
      OxAgentSummary(
        id: 'reader',
        name: '记录员',
        providerId: config.id,
        model: config.selectedModel,
        promptProfiles: profiles,
      ),
    );
    runtime.updateActiveSessionBinding(agentId: 'reader');
    final sourceSession = runtime.activeSessionId;
    const sourceId = 'paper-origin';
    const sourceText = '项目纸张方案仍需核对。';
    runtime.messages.add(
      OxChatMessage(id: sourceId, isUser: true, text: sourceText),
    );
    final l0 = app.memoryStore.appendL0(
      agentId: 'reader',
      turnId: sourceId,
      sourceSession: sourceSession,
      content: sourceText,
    );
    final preference = OxMemoryRecord(
      id: 'paper',
      layer: OxMemoryLayer.l3,
      agentId: 'reader',
      content: '纸张选择雾白',
      sourceSession: sourceSession,
      sourceTurnId: sourceId,
    );
    app.ensureBuiltinTools();
    app.memoryStore.upsert(preference);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '核对本次发送参数');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('发送'));
    for (
      var i = 0;
      i < 100 && runtime.messages.lastOrNull?.deliveryState != 'sent';
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(wire?['model'], 'wire-model');
    expect(wire?['temperature'], 0.25);
    final reply = runtime.messages.last;
    expect(reply.text, '已确认本轮设置。');
    expect(reply.firstRequest?.fields['temperature'], 0.25);
    final wireMessages = wire!['messages'] as List;
    expect(wireMessages.first, {'role': 'developer', 'content': '列出纸张规格。'});
    expect(wireMessages[wireMessages.length - 2], {
      'role': 'user',
      'content': '使用简短句子。',
    });
    expect(wireMessages.last['content'], '核对本次发送参数');
    expect(jsonEncode(wireMessages), isNot(contains('暂不展示的示例。')));
    final profile = reply.firstPromptProfile!;
    expect(profile.toJson(), {
      'id': 'layout',
      'name': '纸张核对',
      'version': 3,
      'source': 'exact',
      'enabled': ['system', 'style', 'guard'],
      'placements': [
        {'key': 'system', 'role': 'developer', 'position': 'before_system'},
        {'key': 'style', 'role': 'user', 'position': 'before_user'},
      ],
    });
    expect(reply.toJson()['firstPromptProfile'], profile.toJson());
    final memory = reply.firstCoreMemory!;
    expect(memory.owner, 'reader');
    expect(memory.sources.single.id, preference.id);
    expect(jsonEncode(wire!['messages']), contains(preference.content));
    expect(jsonEncode(memory.toJson()), isNot(contains(preference.content)));
    expect(reply.toJson()['firstCoreMemory'], memory.toJson());
    for (final extra in [{'backend': 'codex'}, {'isUser': true}, {'fromTranscript': true}]) {
      final restored = OxChatMessage.fromJson({...reply.toJson(), ...extra});
      expect(restored.firstCoreMemory, isNull);
      expect(restored.firstPromptProfile, isNull);
    }
    final historical = reply.toJson()
      ..remove('firstCoreMemory')
      ..remove('firstPromptProfile');
    expect(OxChatMessage.fromJson(historical).firstCoreMemory, isNull);
    expect(OxChatMessage.fromJson(historical).firstPromptProfile, isNull);
    final saved = reply.firstRequest!.toJson();
    for (final private in [
      '核对本次发送参数',
      'fixture-access',
      'private-note',
      '127.0.0.1',
      '列出纸张规格。',
      '使用简短句子。',
      preference.content,
    ]) {
      expect(jsonEncode(saved), isNot(contains(private)));
      expect(jsonEncode(profile.toJson()), isNot(contains(private)));
    }

    final revised = OxPromptProfiles(
      enabled: true,
      profiles: const [
        OxPromptProfile(
          id: 'binding',
          name: '装订核对',
          version: 2,
          blocks: [OxProfileBlock(key: 'system', content: '标出装订规格。')],
        ),
      ],
      rules: [
        OxProfileRule(
          profileId: 'binding',
          provider: config.id,
          providerDefault: true,
        ),
      ],
    );
    expect(
      await tester.runAsync(
        () => app.savePromptProfiles('reader', profiles, revised),
      ),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final cold = OxAppProviders(persistence: disk);
    addTearDown(cold.dispose);
    await tester.pumpWidget(OxApp(persistence: disk, providers: cold));
    await tester.pumpAndSettle();
    final more = find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == '更多',
    );
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    final detail = find.text('查看消息详情');
    await tester.ensureVisible(detail);
    await tester.tap(detail);
    await tester.pumpAndSettle();
    expect(find.text('temperature  0.25'), findsNothing);
    final params = find.text('首次请求参数');
    await tester.ensureVisible(params);
    await tester.tap(params);
    await tester.pumpAndSettle();
    expect(find.text('model  wire-model'), findsOneWidget);
    expect(find.text('temperature  0.25'), findsOneWidget);
    expect(find.text('max_tokens  1234'), findsOneWidget);
    expect(find.text('reasoning_effort  high'), findsOneWidget);
    final profileDetails = find.text('首次请求提示词配置');
    expect(find.text('纸张核对 · v3'), findsNothing);
    await tester.ensureVisible(profileDetails);
    await tester.tap(profileDetails);
    await tester.pumpAndSettle();
    expect(find.text('纸张核对 · v3'), findsOneWidget);
    expect(find.text('来源 匹配规则'), findsOneWidget);
    expect(find.text('系统 · developer · 系统指令前'), findsOneWidget);
    expect(find.text('写作风格 · user · 本轮输入前'), findsOneWidget);
    expect(find.text('行为规则 · 已启用，本轮未加入'), findsOneWidget);
    expect(find.text('装订核对 · v2'), findsNothing);
    expect(find.text('列出纸张规格。'), findsNothing);
    await tester.tap(profileDetails);
    await tester.pumpAndSettle();
    final entry = find.text('首次请求常驻记忆');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('L3 · 常驻核心'), findsOneWidget);
    expect(find.text('记录 paper'), findsOneWidget);
    expect(find.text('发送时 v1'), findsOneWidget);
    expect(find.text('当前 v1'), findsOneWidget);
    expect(find.text(preference.content), findsOneWidget);
    cold.memoryStore.upsert(preference.copyWith(content: '纸张选择象牙色'));
    cold.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('已编辑'), findsOneWidget);
    expect(find.text('当前 v2'), findsOneWidget);
    expect(find.text('纸张选择象牙色'), findsOneWidget);
    expect(find.text(preference.content), findsNothing);
    final edited = cold.memoryStore
        .recordsForLink(preference.agentId, id: preference.id, layer: 'L3')
        .single;
    cold.memoryStore.saveNote(
      edited.copyWith(layer: OxMemoryLayer.l2),
      replacing: edited,
    );
    cold.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('已移至 L2'), findsOneWidget);
    final sentVersion = find.text('查看发送时版本');
    await tester.ensureVisible(sentVersion);
    await tester.tap(sentVersion);
    await tester.pumpAndSettle();
    expect(find.text(preference.content), findsOneWidget);
    final reviewed = cold.memoryStore.previewDeletion(l0);
    expect(reviewed.related.single.id, preference.id);
    cold.memoryStore.deleteReviewed(reviewed, includeRelated: true);
    cold.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('已删除或移出 L3'), findsOneWidget);
    expect(find.text('纸张选择象牙色'), findsNothing);
    final coldRuntime = tester
        .widget<ChatWorkbenchPage>(
          find.byType(ChatWorkbenchPage, skipOffstage: false),
        )
        .runtime!;
    expect(
      await tester.runAsync(
        () => coldRuntime.sendMessageWithActiveConfig('请再次核对纸张方案'),
      ),
      isTrue,
    );
    final nextWire = jsonEncode(wire!['messages']);
    expect(nextWire, contains(sourceText));
    expect(nextWire, isNot(contains(preference.content)));
    expect(nextWire, isNot(contains('纸张选择象牙色')));
    expect(coldRuntime.messages.last.firstCoreMemory!.sources, isEmpty);
    expect(nextWire, contains('标出装订规格。'));
    expect(nextWire, isNot(contains('列出纸张规格。')));
    final nextProfile = coldRuntime.messages.last.firstPromptProfile!;
    expect(nextProfile.profile!.id, 'binding');
    expect(nextProfile.profile!.source, 'provider_default');
    expect(
      coldRuntime.messages
          .firstWhere((m) => m.id == reply.id)
          .firstPromptProfile!
          .toJson(),
      profile.toJson(),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
