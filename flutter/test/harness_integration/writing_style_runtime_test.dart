import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('每种风格有三档指令、关闭与独立作用域，重名普通模块保留', () {
    const collision = OxPromptModule(
      id: 'ox_style_deai',
      title: '原有模块',
      category: '自定义',
      content: '原有正文。',
    );
    for (final style in OxWritingStyle.values) {
      final distinct = <String>{};
      for (final level in [
        OxStyleLevel.weak,
        OxStyleLevel.medium,
        OxStyleLevel.strong,
      ]) {
        final modules = OxPromptModule.withWritingLevels(
          [collision],
          {style: level},
        );
        expect(modules.length, 2);
        expect(modules[0], same(collision));
        expect(modules.last.id, isNot(collision.id));
        final roundTrip = OxPromptModule.fromJson(modules.last.toJson());
        final global = OxPromptModule.writingLevels([roundTrip]);
        final on = OxWritingStyle.resolve(global, {});
        distinct.add(on.text);
        expect(on.text, contains(style.instruction(level)));
        expect(
          OxWritingStyle.resolve(global, {style: OxStyleLevel.off}).text,
          isEmpty,
        );
        final overridden = OxPromptModule.withWritingLevels(modules, {
          style: level,
        });
        expect(overridden.length, 2);
        expect(overridden.last.id, modules.last.id);
        expect(OxPromptModule.withWritingLevels(overridden, {style: null}), [
          collision,
        ]);
      }
      expect(distinct.length, 3);
    }
  });

  test('重复角色导入保留本机强度，恢复全局与另一编辑器的变更可共存', () async {
    final root = Directory.systemTemp.createTempSync('writing_style_');
    addTearDown(() => root.deleteSync(recursive: true));
    final store = OxPersistenceService(filePath: '${root.path}/state.json');
    final app = OxAppProviders(persistence: store);
    addTearDown(app.dispose);
    final plan = OxOperitRoleImporter.parseDocuments([
      jsonEncode({
        'characterCards': [
          {'id': 'catalog', 'name': '目录员', 'characterSetting': '保留版次。'},
        ],
        'promptTags': [],
      }),
    ]);
    final id = plan.cards.single.id;
    expect((await app.importOperitRoleCards(plan)).added, 1);
    final original = app.resolveAgent(id);
    await app.saveWritingStyles({OxWritingStyle.lowInfo: OxStyleLevel.strong});
    await app.saveWritingStyles({
      OxWritingStyle.deai: OxStyleLevel.weak,
    }, agentId: id);
    await app.saveAgentProfile(
      original,
      original.copyWith(
        promptModules: OxPromptModule.withWritingLevels(
          original.promptModules,
          {OxWritingStyle.highInfo: OxStyleLevel.strong},
        ),
      ),
    );
    final preview = app.previewSystemPrompt(app.resolveAgent(id));
    expect(preview.notes, contains(OxWritingStyle.densityNote));
    expect(preview.text, contains(OxWritingStyle.lowInfo.medium));
    expect(preview.text, contains(OxWritingStyle.highInfo.medium));
    expect(preview.text, contains(OxWritingStyle.deai.weak));
    expect((await app.importOperitRoleCards(plan)).added, 0);
    final fresh = OxAppProviders(persistence: store)..restoreFromDisk();
    addTearDown(fresh.dispose);
    expect(fresh.agents.where((a) => a.id == id), hasLength(1));
    expect(
      fresh.previewSystemPrompt(fresh.resolveAgent(id)).text,
      preview.text,
    );
    await fresh.saveWritingStyles({OxWritingStyle.highInfo: null}, agentId: id);
    final reverted = fresh.previewSystemPrompt(fresh.resolveAgent(id));
    expect(reverted.notes, isNot(contains(OxWritingStyle.densityNote)));
    expect(reverted.text, contains(OxWritingStyle.lowInfo.strong));
    expect(reverted.text, isNot(contains(OxWritingStyle.highInfo.medium)));
  });

  test('十五组相同输入各发送两次，逐项核对五类写作指令的应用与撤销', () async {
    const cases = <OxWritingStyle, List<String>>{
      OxWritingStyle.deai: ['介绍周末的馆藏展览。', '告诉读者何时还书。', '写一段展签开头。'],
      OxWritingStyle.defensive: [
        '这本书的出版年暂未查到，该怎样表述？',
        '怎样告诉读者目录里的页码仅适用纸本？',
        '用一句话解释尚不能确认的作者署名。',
      ],
      OxWritingStyle.webnovel: [
        '写一位读者发现夹页书信的一刻。',
        '写两人在旧书摊告别的动作。',
        '写管理员等候迟来读者的场景。',
      ],
      OxWritingStyle.lowInfo: [
        '把重复三次的闭馆通知合成一句。',
        '重写两段意思相同的展览介绍。',
        '将书目推荐压到两个要点。',
      ],
      OxWritingStyle.highInfo: [
        '向小学生说明什么是索书号。',
        '把预约、取书和续借拆成三步。',
        '向第一次来馆的人解释馆际互借。',
      ],
    };
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, dynamic>>[];
    server.listen((request) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>,
      );
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"已收到"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    final app = OxAppProviders();
    addTearDown(app.dispose);
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['catalog'],
        selectedModel: 'catalog',
      ),
    );
    const owner = OxAgentSummary(
      id: 'reader',
      name: '编目员',
      providerId: 'local',
      toolPolicy: 'never',
    );
    app.upsertAgent(owner);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    for (final entry in cases.entries) {
      for (final question in entry.value.indexed) {
        final level = [
          OxStyleLevel.weak,
          OxStyleLevel.medium,
          OxStyleLevel.strong,
        ][question.$1];
        for (final on in [true, false]) {
          expect(
            await app.saveWritingStyles({
              entry.key: on ? level : null,
            }, agentId: owner.id),
            isTrue,
          );
          chat.createSession('对照', agentId: owner.id);
          final done = Completer<void>();
          void finish() {
            if (!done.isCompleted &&
                chat.messages.lastOrNull?.text == '已收到' &&
                chat.messages.last.deliveryState == 'sent') {
              done.complete();
            }
          }

          chat.addListener(finish);
          expect(await chat.sendMessageWithActiveConfig(question.$2), isTrue);
          await done.future.timeout(const Duration(seconds: 5));
          chat.removeListener(finish);
          final messages = requests.last['messages'] as List;
          expect(messages.last['content'], question.$2);
          final prompt = messages.first['content'] as String;
          expect(
            prompt,
            app.previewSystemPrompt(app.resolveAgent(owner.id)).text,
          );
          expect(prompt.contains(entry.key.instruction(level)), on);
          expect(prompt.contains('## 写作风格'), on);
        }
      }
    }
    expect(requests.length, 30);
  });

  for (final protocol in ['openai', 'anthropic', 'gemini']) {
    test('普通聊天由 $protocol 实际接收所属 Agent 的风格、变量与预算', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Map<String, dynamic>>[];
      final paths = <String>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        final response = request.response;
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final frames = switch (protocol) {
          'anthropic' => [
            '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"已收录"}}',
            '{"type":"message_delta","delta":{"stop_reason":"end_turn"}}',
            '{"type":"message_stop"}',
          ],
          'gemini' => [
            '{"candidates":[{"content":{"role":"model","parts":[{"text":"已收录"}]},"finishReason":"STOP"}]}',
          ],
          _ => [
            '{"choices":[{"delta":{"content":"已收录"},"finish_reason":"stop"}]}',
            '[DONE]',
          ],
        };
        for (final frame in frames) {
          response.write('data: $frame\n\n');
        }
        await response.close();
      });
      final app = OxAppProviders();
      addTearDown(app.dispose);
      app.upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '本机目录',
          protocol: protocol,
          authType: 'none',
          maxTokens: 617,
          endpoint:
              'http://127.0.0.1:${server.port}/${protocol == 'gemini' ? 'v1beta' : 'v1'}',
          models: const ['catalog'],
          selectedModel: 'catalog',
        ),
      );
      const a = OxAgentSummary(
        id: 'a',
        name: '甲',
        providerId: 'local',
        toolPolicy: 'never',
        maxTokens: 617,
      );
      const b = OxAgentSummary(
        id: 'b',
        name: '乙',
        providerId: 'local',
        toolPolicy: 'never',
        maxTokens: 617,
      );
      app.upsertAgent(a);
      app.upsertAgent(b);
      await app.savePromptModule(
        const OxPromptModule(
          id: 'catalog',
          title: '目录',
          category: '自定义',
          content: '{{char}}书卷{{missing}}',
          tokenBudget: 2,
        ),
      );
      await app.saveWritingStyles({
        OxWritingStyle.deai: OxStyleLevel.weak,
        OxWritingStyle.lowInfo: OxStyleLevel.strong,
      });
      await app.saveWritingStyles({
        OxWritingStyle.deai: OxStyleLevel.off,
        OxWritingStyle.highInfo: OxStyleLevel.strong,
      }, agentId: a.id);
      final runtime = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      for (final owner in [a, b]) {
        runtime.createSession('目录', agentId: owner.id);
        final done = Completer<void>();
        void observe() {
          if (runtime.messages.lastOrNull?.text == '已收录' &&
              runtime.messages.last.deliveryState == 'sent' &&
              !done.isCompleted) {
            done.complete();
          }
        }

        runtime.addListener(observe);
        expect(await runtime.sendMessageWithActiveConfig('收录一条。'), isTrue);
        await done.future.timeout(const Duration(seconds: 5));
        runtime.removeListener(observe);
        final req = requests.last;
        final sent = switch (protocol) {
          'anthropic' => req['system'],
          'gemini' => req['systemInstruction']['parts'][0]['text'],
          _ => req['messages'][0]['content'],
        } as String;
        final preview = app.previewSystemPrompt(app.resolveAgent(owner.id));
        expect(sent, preview.text);
        expect(sent, contains('${owner.name}书'));
        expect(sent, isNot(contains('卷')));
        expect(sent, isNot(contains('missing')));
        expect(sent, isNot(contains('按中档生效')));
        expect(
          sent,
          owner == a
              ? contains(OxWritingStyle.highInfo.medium)
              : isNot(contains(OxWritingStyle.highInfo.medium)),
        );
        expect(
          sent,
          owner == a
              ? isNot(contains(OxWritingStyle.deai.weak))
              : contains(OxWritingStyle.deai.weak),
        );
        expect(
          sent,
          contains(
            owner == a
                ? OxWritingStyle.lowInfo.medium
                : OxWritingStyle.lowInfo.strong,
          ),
        );
        expect('## 写作风格'.allMatches(sent), hasLength(1));
        final cap = protocol == 'gemini'
            ? req['generationConfig']['maxOutputTokens']
            : (req['max_tokens'] ?? req['max_completion_tokens']);
        expect(cap, 617);
      }
      expect(
        paths,
        everyElement(switch (protocol) {
          'anthropic' => '/v1/messages',
          'gemini' => '/v1beta/models/catalog:streamGenerateContent',
          _ => '/v1/chat/completions',
        }),
      );
      expect(requests, hasLength(2));
    });
  }
}
