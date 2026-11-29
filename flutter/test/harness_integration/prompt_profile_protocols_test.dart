import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

Future<void> _send(OxChatRuntimeController chat, String text, {bool voice = false}) async {
  final done = Completer<void>();
  void finish() {
    if (!done.isCompleted &&
        chat.messages.lastOrNull?.text == '已归档' &&
        chat.messages.last.deliveryState == 'sent') {
      done.complete();
    }
  }

  chat.addListener(finish);
  try {
    final accepted = voice
        ? await chat.sendVoiceMessage(text,
            sessionId: chat.activeSessionId, agentId: chat.activeSession.agentId,
            onBound: (_, _) {})
        : await chat.sendMessageWithActiveConfig(text);
    expect(accepted, isTrue);
    await done.future.timeout(const Duration(seconds: 8));
  } finally {
    chat.removeListener(finish);
  }
}

List<({String role, String text})> _wire(
  String protocol,
  Map<String, dynamic> req,
) {
  final system = switch (protocol) {
    'anthropic' => req['system'],
    'openai-responses' => req['instructions'],
    'gemini' when req['systemInstruction'] is Map =>
      req['systemInstruction']['parts'][0]['text'],
    _ => null,
  };
  final rows =
      req[switch (protocol) {
            'gemini' => 'contents',
            'openai-responses' => 'input',
            _ => 'messages',
          }]
          as List;
  return [
    if (system is String) (role: 'system', text: system),
    for (final row in rows)
      (
        role: row['role'] == 'model' ? 'assistant' : row['role'] as String,
        text: switch (row['content'] ?? row['parts']) {
          String v => v,
          List parts => parts.map((p) => p['text'] ?? '').join(),
          _ => '',
        },
      ),
  ];
}

void main() {
  for (final origin in ['chat', 'voice']) {
    test('$origin 发起后按 tool 来源重新匹配并保存输入来源', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, dynamic>>[];
    server.listen((req) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>,
      );
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final delta = requests.length == 1
          ? {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'read-catalog',
                  'type': 'function',
                  'function': {
                    'name': 'memory_search',
                    'arguments': '{"query":"馆藏铅印本","limit":1}',
                  },
                },
              ],
            }
          : {'content': '已归档'};
      req.response.write(
        'data: ${jsonEncode({
          'choices': [
            {'delta': delta, 'finish_reason': requests.length == 1 ? 'tool_calls' : 'stop'},
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await req.response.close();
    });
    final app = OxAppProviders()..ensureBuiltinTools();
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
    final lib = OxPromptProfiles.fromJson({
      'enabled': true,
      'profiles': [
        for (final source in ['chat', 'voice', 'tool'])
          {
            'id': source,
            'name': source,
            'blocks': [
              {'key': 'persona', 'content': '来源指令-$source'},
              if (source != 'tool') {'key': 'memory_core', 'enabled': false},
            ],
          },
      ],
      'rules': [
        for (final source in ['chat', 'voice', 'tool'])
          {'profile_id': source, 'source': source},
      ],
    });
    app.upsertAgent(
      OxAgentSummary(
        id: 'a',
        name: '编目员',
        providerId: 'local',
        promptProfiles: lib,
      ),
    );
    app.memoryStore.upsert(
      OxMemoryRecord(
        id: 'known',
        agentId: 'a',
        layer: OxMemoryLayer.l2,
        content: '馆藏铅印本',
      ),
    );
    app.memoryStore.upsert(const OxMemoryRecord(
      id: 'binding', agentId: 'a', layer: OxMemoryLayer.l3, content: '目录采用皮面装订',
    ));
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('校对', agentId: 'a');
    await _send(chat, '核对本地书目。', voice: origin == 'voice');
    expect(requests, hasLength(2));
    final first = _wire('openai', requests.first).map((r) => r.text).join();
    final second = _wire('openai', requests.last).map((r) => r.text).join();
    expect(first, contains('来源指令-$origin'));
    expect(first, isNot(contains('目录采用皮面装订')));
    expect(second, contains('目录采用皮面装订'));
    expect(chat.messages.last.firstCoreMemory!.sources, isEmpty);
    final firstProfile = chat.messages.last.firstPromptProfile!;
    expect(firstProfile.profile!.id, origin);
    expect(firstProfile.profile!.source, 'exact');
    expect(firstProfile.enabledBlocks, ['persona']);
    final otherOrigin = origin == 'chat' ? 'voice' : 'chat';
    expect(first, isNot(contains('来源指令-$otherOrigin')));
    final saved = chat.messages.first.toJson();
    expect(saved['inputSource'] ?? 'chat', origin);
    expect(OxChatMessage.fromJson(saved).toJson()['inputSource'] ?? 'chat', origin);
    expect(first, isNot(contains('来源指令-tool')));
    expect(second, contains('来源指令-tool'));
    expect(second, isNot(contains('来源指令-$origin')));
    expect(
      (requests.last['messages'] as List)
          .where((m) => m['role'] == 'tool')
          .single['content'],
      contains('馆藏铅印本'),
    );
    expect(chat.messages.last.toolChain.map((c) => c.toolName), [
      'memory_search',
    ]);
  });
  }
  test('已明确关闭工具能力的模型收到未声明调用后结束，工具不会执行', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, dynamic>>[];
    server.listen((req) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>,
      );
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final call = {
        'index': 0,
        'id': 'read-book',
        'type': 'function',
        'function': {'name': 'memory_search', 'arguments': '{"query":"atlas"}'},
      };
      req.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {
                'tool_calls': [call],
              },
              'finish_reason': 'tool_calls',
            },
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await req.response.close();
    });
    final app = OxAppProviders()..ensureBuiltinTools();
    addTearDown(app.dispose);
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机',
        endpoint: 'http://127.0.0.1:${server.port}',
        models: const ['catalog'],
        selectedModel: 'catalog',
        modelCapabilities: const {
          'catalog': OxModelCapabilities(supportsTools: false),
        },
      ),
    );
    final lib = const OxPromptProfiles()
        .importText(
          '{"id":"p","name":"编目","blocks":[{"key":"tools","content":"可用工具说明"},{"key":"system","content":"按书名整理"}]}',
        )
        .setFallback('p')
        .change(enabled: true);
    app.upsertAgent(
      OxAgentSummary(
        id: 'a',
        name: '编目员',
        providerId: 'local',
        promptProfiles: lib,
      ),
    );
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('目录', agentId: 'a');
    final done = Completer<void>();
    chat.addListener(() {
      if (!done.isCompleted &&
          chat.messages.lastOrNull?.deliveryState == 'failed') {
        done.complete();
      }
    });
    expect(await chat.sendMessageWithActiveConfig('查询目录'), isTrue);
    await done.future.timeout(const Duration(seconds: 6));
    expect(requests, hasLength(1));
    expect(requests.single.containsKey('tools'), isFalse);
    expect(jsonEncode(requests.single), isNot(contains('可用工具说明')));
    expect(chat.messages.last.toolChain, isEmpty);
    expect(chat.messages.last.text, contains('不支持工具调用'));
  });
  for (final protocol in [
    'openai',
    'anthropic',
    'gemini',
    'openai-responses',
  ]) {
    test('真实 $protocol 请求保留十一类语义顺序和来源，按协议兑现角色、位置与预算', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final posted = <Map<String, dynamic>>[];
      server.listen((r) async {
        posted.add(
          jsonDecode(await utf8.decoder.bind(r).join()) as Map<String, dynamic>,
        );
        r.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final frames = switch (protocol) {
          'openai-responses' => [
            '{"type":"response.output_text.delta","delta":"已归档"}',
            '{"type":"response.completed","response":{"status":"completed"}}',
          ],
          'anthropic' => [
            '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"已归档"}}',
            '{"type":"message_delta","delta":{"stop_reason":"end_turn"}}',
            '{"type":"message_stop"}',
          ],
          'gemini' => [
            '{"candidates":[{"content":{"role":"model","parts":[{"text":"已归档"}]},"finishReason":"STOP"}]}',
          ],
          _ => [
            '{"choices":[{"delta":{"content":"已归档"},"finish_reason":"stop"}]}',
            '[DONE]',
          ],
        };
        for (final text in frames) {
          r.response.write('data: $text\n\n');
        }
        await r.response.close();
      });
      final app = OxAppProviders()..ensureBuiltinTools();
      addTearDown(app.dispose);
      app.upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '本机',
          protocol: protocol,
          endpoint:
              'http://127.0.0.1:${server.port}/${protocol == 'gemini' ? 'v1beta' : 'v1'}',
          models: const ['catalog-A'],
          selectedModel: 'catalog-A',
          reasoningEffort: 'xhigh',
        ),
      );
      const id = 'archivist';
      final saved = const OxPromptProfiles()
          .importText(
            File('test/fixtures/prompt_profiles/catalog-v3.json')
                .readAsStringSync(),
          )
          .setFallback('catalog')
          .change(enabled: true, includeRecall: true);
      final agent = OxAgentSummary(
        id: id,
        name: '目录员',
        providerId: 'local',
        systemPrompt: '保留纸本版本。',
        promptProfiles: saved,
      );
      app.upsertAgent(agent);
      void remember(
        String rid,
        OxMemoryLayer layer,
        String content, {
        String owner = id,
        String source = '',
      }) {
        app.memoryStore.upsert(
          OxMemoryRecord(
            id: rid,
            agentId: owner,
            layer: layer,
            content: content,
            sourceSession: source,
          ),
        );
      }

      remember('core', OxMemoryLayer.l3, '获准的常驻偏好。');
      remember('hit', OxMemoryLayer.l2, 'atlas 馆藏目录。');
      remember('foreign', OxMemoryLayer.l2, 'atlas 另一位用户的记录。', owner: 'other');
      remember('gone', OxMemoryLayer.l2, 'atlas 已移除的来源。', source: 's_removed');
      for (var i = 0; i < 10; i++) {
        remember('raw-$i', OxMemoryLayer.l0, 'atlas');
        remember('unavailable-$i', OxMemoryLayer.l2, 'atlas', source: 's_unused_$i');
      }
      expect(
        app.memoryStore.search(id, 'atlas', limit: 8).map((hit) => hit.id),
        isNot(contains('hit')),
      );
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      OxMemoryRecord? summary;
      if (protocol == 'openai') {
        chat.createSession('往期目录', agentId: id);
        chat.messages.addAll([
          for (var i = 0; i < 4; i++)
            OxChatMessage(
              id: 'archive-line-$i',
              isUser: i.isEven,
              text: i == 0 ? 'atlas 保管清单在蓝色夹册。' : '已记录 $i。',
            ),
        ]);
        expect(chat.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
        summary = app.memorySessionSummaries(id).single;
      }
      chat.createSession('馆藏', agentId: id);
      await _send(chat, 'atlas');
      final receipt = chat.messages.last.firstCoreMemory!;
      expect(receipt.owner, id);
      expect(receipt.sources.single.id, 'core');
      expect(receipt.uncertain, isFalse);
      var frames = _wire(protocol, posted.single);
      final first = frames.map((r) => r.text).join('\n');
      final tokens = [
        '块 system 目录员',
        '块 persona 目录员',
        '块 world 目录员',
        '获准的常驻偏好。',
        '块 tools 目录员',
        '块 examples 目录员',
        '块 style 目录员',
        '块 guard 目录员',
        '块 post_world 目录员',
        'atlas 馆藏目录。',
      ];
      var pos = -1;
      for (final t in tokens) {
        expect(first.indexOf(t), greaterThan(pos), reason: t);
        pos = first.indexOf(t);
      }
      for (final s in [
        '另一位用户',
        '已移除的来源',
        '块 memory_core',
        '块 memory_top',
        '块 user',
      ]) {
        expect(first, isNot(contains(s)));
      }
      expect(frames.last, (role: 'user', text: 'atlas'));
      expect(
        frames.where((frame) => frame.role == 'system').map((frame) => frame.text).join(),
        isNot(contains('atlas 馆藏目录。')),
      );
      expect('获准的常驻偏好。'.allMatches(first), hasLength(1));
      if (summary != null) {
        expect(first, contains('atlas 保管清单在蓝色夹册。'));
        final row = chat.inspectFirstRecallMemory(chat.messages.last)!
            .singleWhere((row) => row.source.id == summary!.id);
        expect(row.source.layer, OxMemoryLayer.l1);
        expect(row.current?.sourceSession, summary.sourceSession);
        expect(row.sent?.text, summary.content.trim());
        final result = await app.toolExecutor.execute(
          callId: 'search-previous-summary',
          toolName: 'memory_search',
          arguments: {'query': '蓝色夹册'},
          context: (agentId: id, sessionId: chat.activeSessionId),
        );
        expect(result.ok, isTrue);
        expect(result.memorySources?.records.single.id, summary.id);

        final requestSession = chat.activeSessionId;
        chat.createSession('第二次核对', agentId: id);
        final anotherSession = chat.activeSessionId;
        const originalText = 'atlas 保管清单在蓝色夹册。';
        chat.messages.add(OxChatMessage(
          id: 'confirmed-line',
          isUser: true,
          text: originalText,
        ));
        chat.switchSession(requestSession);
        final archive = app.memoryStore.appendL0(
          agentId: id,
          content: originalText,
          sourceSession: 'paper-journal',
          turnId: 'entry',
        );
        final provenance = OxDreamingProvenance(
          oxDreamingDigest(originalText),
          [
            OxDreamingSource('', OxMemoryLayer.l0, summary.sourceSession, 'archive-line-0'),
            OxDreamingSource('', OxMemoryLayer.l0, anotherSession, 'confirmed-line'),
            OxDreamingSource(archive.id, archive.layer, archive.sourceSession, archive.sourceTurnId),
          ],
        );
        final related = OxMemoryRecord(
          id: 'reviewed-related',
          layer: OxMemoryLayer.l2,
          agentId: id,
          content: 'atlas 核对完成，目录卡另册登记。',
          sourceSession: summary.sourceSession,
          sourceTurnId: 'archive-line-0',
          dreaming: provenance,
        );
        final reviewedCore = related.copyWith(
          id: 'reviewed-core',
          layer: OxMemoryLayer.l3,
          content: '每次借阅保留目录卡副本。',
        );
        for (final record in [related, reviewedCore]) {
          app.memoryStore.saveNote(record.copyWith(content: '旧版 ${record.id}', clearDreaming: true));
          app.memoryStore.saveNote(record);
        }
        await _send(chat, 'atlas');
        final reviewedReply = chat.messages.last;
        final reviewedPrompt = _wire(protocol, posted.last).map((r) => r.text).join('\n');
        expect(reviewedPrompt, contains(related.content));
        expect(reviewedPrompt, contains(reviewedCore.content));
        expect(
          reviewedReply.firstRecallMemory?.sources.map((s) => s.id),
          contains(related.id),
        );
        expect(
          reviewedReply.firstCoreMemory?.sources.map((s) => s.id),
          contains(reviewedCore.id),
        );

        Future<OxToolExecutionResult> search(Map<String, dynamic> arguments) =>
            app.toolExecutor.execute(
              callId: 'reviewed-source-search',
              toolName: 'memory_search',
              arguments: arguments,
              context: (agentId: id, sessionId: requestSession),
            );
        final pageArgs = {'record_id': related.id, 'layer': related.layer.key};
        expect((await search(pageArgs)).output, contains(related.content));
        expect((await search({'query': '目录卡'})).output, contains(related.id));

        chat.switchSession(anotherSession);
        chat.editMessage('confirmed-line', '原文已经更新。');
        chat.switchSession(requestSession);
        for (final (record, inspected) in [
          (related, chat.inspectFirstRecallMemory(reviewedReply)),
          (reviewedCore, chat.inspectFirstCoreMemory(reviewedReply)),
        ]) {
          final row = inspected!.singleWhere((r) => r.source.id == record.id);
          expect(row.state, '整理来源不可用');
          expect(row.current, isNull);
          expect(row.sent, isNull);
          final saved = app.memoryStore.recordsForLink(id, id: record.id).single;
          expect(saved.content, record.content);
          expect(saved.history.single.content, '旧版 ${record.id}');
          expect(saved.recallPaused, isFalse);
        }
        expect((await search(pageArgs)).ok, isFalse);
        expect((await search({'limit': 50})).output, isNot(contains(related.content)));
        expect((await search({'query': '目录卡'})).output, isNot(contains(related.id)));

        await _send(chat, 'atlas');
        final unavailablePrompt = _wire(protocol, posted.last).map((r) => r.text).join('\n');
        expect(unavailablePrompt, isNot(contains(related.content)));
        expect(unavailablePrompt, isNot(contains(reviewedCore.content)));

        final coreBeforePause = app.memoryStore.recordsForLink(id, id: reviewedCore.id).single;
        app.memoryStore.setRecallPaused(coreBeforePause, paused: true);
        chat.switchSession(anotherSession);
        chat.editMessage('confirmed-line', originalText);
        chat.switchSession(requestSession);
        expect((await search(pageArgs)).output, contains(related.content));
        expect((await search({'record_id': reviewedCore.id, 'layer': 'L3'})).ok, isFalse);

        app.memoryStore.remove(id, archive.id, archive.layer);
        app.memoryStore.upsert(archive.copyWith(agentId: 'other'));
        expect((await search(pageArgs)).ok, isFalse);
        app.memoryStore.upsert(archive);
        expect((await search(pageArgs)).output, contains(related.content));
        final recent = app.memoryStore.recordsForLink(id, id: related.id).single;
        final manual = app.memoryStore.saveNote(
          recent.copyWith(
            content: '目录卡已转入纸本台账。',
            sourceSession: '纸本台账',
            sourceTurnId: '',
            clearDreaming: true,
          ),
          replacing: recent,
        ).saved;
        final historical = chat.inspectFirstRecallMemory(reviewedReply)!
            .singleWhere((row) => row.source.id == related.id);
        expect(historical.sent?.text, related.content);
        expect(historical.sent?.origin?.dreaming, provenance.sources);
        expect(historical.current?.content, manual.content);
        chat.deleteSession(summary.sourceSession);
        expect(app.memorySessionSummary(id, summary.id), isNull);
        expect((await search(pageArgs)).output, contains(manual.content));
        final unlinked = chat.inspectFirstRecallMemory(reviewedReply)!
            .singleWhere((row) => row.source.id == related.id);
        expect(unlinked.sent, isNull);
        expect(unlinked.sentUnavailable, '发送时版本 · 整理来源不可用');
        expect(unlinked.current?.content, manual.content);
        final after = chat.inspectFirstRecallMemory(reviewedReply)!
            .singleWhere((row) => row.source.id == summary!.id);
        expect(after.current, isNull);
      }
      final advanced = const OxPromptProfiles()
          .importText(
            jsonEncode({
              'id': 'roles',
              'name': '位置',
              'version': 1,
              'blocks': [
                {
                  'key': 'world',
                  'content': '前置分册',
                  'role': 'developer',
                  'position': 'before_system',
                },
                {
                  'key': 'examples',
                  'content': '示例回复',
                  'role': 'assistant',
                  'position': 'before_user',
                },
                {
                  'key': 'guard',
                  'content': '临近输入',
                  'role': 'system',
                  'position': 'before_user',
                },
                {'key': 'style', 'content': '甲乙丙丁戊', 'token_budget': 2},
              ],
            }),
          )
          .setFallback('roles')
          .change(enabled: true);
      expect(await app.savePromptProfiles(id, saved, advanced), isTrue);
      await _send(chat, '下一卷');
      frames = _wire(protocol, posted.last);
      expect(frames.first.role, protocol == 'openai' ? 'developer' : 'system');
      expect(frames.first.text, contains('前置分册'));
      if (protocol != 'openai') {
        expect(
          frames.first.text.indexOf('前置分册'),
          lessThan(frames.first.text.indexOf('保留纸本版本。')),
        );
      }
      expect(
        frames.indexWhere((r) => r.text == '示例回复'),
        greaterThan(frames.indexWhere((r) => r.text == '已归档')),
      );
      expect(frames[frames.length - 3], (role: 'assistant', text: '示例回复'));
      expect(frames[frames.length - 2], (
        role: protocol == 'openai' ? 'system' : 'user',
        text: '临近输入',
      ));
      expect(frames.last, (role: 'user', text: '下一卷'));
      expect(frames.map((r) => r.text).join(), contains('甲乙'));
      expect(frames.map((r) => r.text).join(), isNot(contains('甲乙丙')));
      final placed = chat.messages.last.firstPromptProfile!;
      expect(placed.profile!.id, 'roles');
      expect(placed.profile!.source, 'global_default');
      expect(placed.placements, [
        (key: 'world', role: frames.first.role, position: 'before_system'),
        (key: 'style', role: 'system', position: 'after_system'),
        (
          key: 'examples',
          role: protocol == 'gemini' ? 'model' : 'assistant',
          position: 'before_user',
        ),
        (
          key: 'guard',
          role: frames[frames.length - 2].role,
          position: 'before_user',
        ),
      ]);
      final last = const OxPromptProfiles()
          .importText(
            '{"id":"minimal","name":"单角色","endpoint_mode":"user_only","blocks":[{"key":"system","content":"只有用户角色"}]}',
          )
          .setFallback('minimal')
          .change(enabled: true);
      expect(await app.savePromptProfiles(id, advanced, last), isTrue);
      chat.createSession('单角色', agentId: id);
      await _send(chat, '继续');
      final reduced = _wire(protocol, posted.last);
      expect(reduced.map((r) => r.role), everyElement('user'));
      expect(reduced.map((r) => r.text), contains('只有用户角色'));
      expect(reduced.last.text, '继续');
      expect(posted.last.containsKey('tools'), isFalse);
      expect(posted.last.containsKey('tool_choice'), isFalse);
      final systemOnly = const OxPromptProfiles()
          .importText(
            '{"id":"system","name":"系统指令","endpoint_mode":"system_only","blocks":[{"key":"system","content":"卷首说明","role":"developer","position":"before_system"}]}',
          )
          .setFallback('system')
          .change(enabled: true);
      expect(await app.savePromptProfiles(id, last, systemOnly), isTrue);
      chat.createSession('系统角色', agentId: id);
      await _send(chat, '核对卷首');
      frames = _wire(protocol, posted.last);
      expect(frames.first.role, 'system');
      expect(frames.first.text, contains('卷首说明'));
      expect(frames.last, (role: 'user', text: '核对卷首'));
      expect(posted, hasLength(summary == null ? 4 : 6));
    });
  }
}
