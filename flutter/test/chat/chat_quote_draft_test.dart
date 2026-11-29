import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _RejectQuotedTurn extends OxPersistenceService {
  _RejectQuotedTurn(String path) : super(filePath: path);
  @override
  void saveChatQuoteSync(
    String session, {
    String? previous,
    Map<String, dynamic>? next,
    Map<String, dynamic> chat = const {},
  }) {
    if (chat.isNotEmpty) throw const FileSystemException('写入失败');
    super.saveChatQuoteSync(
      session,
      previous: previous,
      next: next,
      chat: chat,
    );
  }
}

void main() {
  late Directory dir;
  late OxPersistenceService disk;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;

  OxChatRuntimeController open() => OxChatRuntimeController(
    appProviders: providers,
    persistence: disk,
    seedInitialDemo: false,
    seedCardGreeting: false,
    resumeHarness: false,
  );
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('quoted_reply_');
    disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    providers = OxAppProviders(persistence: disk);
    chat = open();
  });
  tearDown(() async {
    chat.dispose();
    providers.dispose();
    await dir.delete(recursive: true);
  });

  OxChatMessage row(String id, String text) {
    final message = OxChatMessage(id: id, text: text, isUser: false);
    chat.messages.add(message);
    chat.flushDraftNow();
    return message;
  }

  test('切句引用只收已显示的前 140 个字素，换会话和冷启动保留原选择', () {
    final owner = chat.activeSessionId;
    final text = '${'一' * 139}👩🏽‍🚀!';
    final source = row('first', '$text\n幕后保留');
    final now = DateTime.now().millisecondsSinceEpoch;
    source.replySegments = [
      OxReplySegment(text, now - 100),
      OxReplySegment('幕后保留', now + 600000),
    ];
    final short = row('short', '首句\n还在等待');
    short.replySegments = [
      OxReplySegment('首句', now - 100),
      OxReplySegment('还在等待', now + 600000),
    ];
    final unshown = row('future', '隐藏内容');
    unshown.replySegments = [OxReplySegment('隐藏内容', now + 600000)];
    expect(chat.selectQuote(short), isNull);
    expect(chat.currentQuote!.excerpt, '首句');
    short.replySegments = [];
    expect(chat.currentQuote!.excerpt, '首句');
    expect(chat.selectQuote(unshown), isNotNull);
    expect(chat.currentQuote!.excerpt, '首句');
    expect(chat.selectQuote(source), isNull);
    expect(chat.currentQuote!.excerpt, '${'一' * 139}👩🏽‍🚀…');
    chat.saveDraft('未发文字');
    chat.createSession('另一本', agentId: chat.activeSession.agentId);
    expect(chat.currentQuote, isNull);
    final other = row('first', '另一会话的同一 ID');
    expect(chat.selectQuote(source), isNotNull);
    expect(chat.selectQuote(other), isNull);
    final otherId = chat.activeSessionId;
    chat.switchSession(owner);
    expect(chat.currentDraft, '未发文字');
    chat.dispose();
    chat = open();
    expect(chat.currentQuote!.excerpt, '${'一' * 139}👩🏽‍🚀…');
    chat.switchSession(otherId);
    expect(chat.currentQuote!.excerpt, other.text);
    chat.editMessage('first', '修订后的内容');
    expect(chat.currentQuote, isNull);
    chat.switchSession(owner);
    chat.deleteMessage('first');
    expect(chat.currentQuote, isNull);
    expect(disk.loadForBackupExportSync()['chatQuoteDrafts'], isEmpty);
  });

  test('旧窗口不能取消或发送另一窗口选的新引用，配置拒绝保留草稿', () async {
    final a = row('a', '第一页'), b = row('b', '第二页');
    expect(chat.selectQuote(a), isNull);
    final other = open();
    addTearDown(other.dispose);
    expect(other.currentQuote!.excerpt, a.text);
    expect(chat.selectQuote(b), isNull);
    expect(other.dismissQuote(), isNotNull);
    expect(other.currentQuote!.excerpt, b.text);
    expect(chat.selectQuote(a), isNull);
    final accepted = <String>[];
    expect(
      await other.sendComposerDraft(
        '翻页',
        onAccepted: () => accepted.add('other'),
      ),
      isFalse,
    );
    expect(other.currentQuote!.excerpt, a.text);
    expect(accepted, isEmpty);
    final owner = chat.activeSession.agentId;
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'unconfigured',
        name: '空白',
        endpoint: '',
        models: [],
        selectedModel: '',
      ),
    );
    providers.upsertAgent(
      OxAgentSummary(id: owner, name: '书目', providerId: 'unconfigured'),
    );
    chat.saveDraft('待发送');
    expect(
      await chat.sendComposerDraft(
        '待发送',
        onAccepted: () => accepted.add('main'),
      ),
      isFalse,
    );
    expect(chat.currentQuote!.excerpt, a.text);
    expect(chat.currentDraft, '待发送');
    expect(chat.messages.where((m) => m.isUser), isEmpty);
  });

  test('划选引用和表情持久化到原回复版本', () {
    final source = row('reply', '开头 **选择这里**\n下一行');
    expect(chat.selectQuote(source, selectedText: '选择这里\n下一行'), isNull);
    expect(chat.toggleMessageReaction(source, '👍'), isNull);
    chat.dispose();
    chat = open();

    final saved = chat.messages.last;
    expect(chat.currentQuote?.excerpt, '选择这里\n下一行');
    expect(saved.reaction, '👍');
    expect(chat.toggleMessageReaction(saved, '👍'), isNull);
    expect(saved.reaction, isNull);
    expect(chat.toggleMessageReaction(saved, '❤️'), isNull);
    chat.editMessage('reply', '修订版本');
    expect(chat.currentQuote, isNull);
    expect(chat.messages.last.reaction, isNull);
  });

  test('本机 HTTP 确认聊天引用入历史即消费，语音与工作流沿用原输入', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bodies = <String>[];
    final lastTurn = Completer<void>();
    final release = Completer<void>();
    server.listen((r) async {
      final decoded = jsonDecode(await utf8.decoder.bind(r).join());
      bodies.add((decoded['messages'] as List).last['content'] as String);
      if (bodies.length == 3) {
        lastTurn.complete();
        await release.future;
      }
      r.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      r.response.write(
        'data: {"choices":[{"delta":{"content":"完成"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      );
      await r.response.close();
    });
    final owner = chat.activeSession.agentId;
    providers.upsertProvider(
      OxProviderConfig(
        id: 'library',
        name: '书目',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        selectedModel: 'local',
        models: const ['local'],
      ),
    );
    providers.upsertAgent(
      OxAgentSummary(
        id: owner,
        name: '书目',
        providerId: 'library',
        model: 'local',
      ),
    );
    final source = row('a', '第一册'), next = row('b', '第二册');
    chat.selectQuote(source);
    chat.saveDraft('正文');
    expect(
      await chat.sendVoiceMessage(
        '语音输入',
        sessionId: chat.activeSessionId,
        agentId: owner,
        onBound: (_, _) {},
      ),
      isTrue,
    );
    expect(chat.currentQuote!.excerpt, '第一册');
    expect(
      await chat.sendWorkflowMessage('任务输入', (
        session: chat.activeSessionId,
        agent: owner,
        message: 'reply-job',
        turn: 'job',
      )),
      isTrue,
    );
    expect(chat.currentDraft, '正文');
    expect(chat.currentQuote!.excerpt, '第一册');
    var accepted = 0;
    final sending = chat.sendComposerDraft('正文', onAccepted: () => accepted++);
    await lastTurn.future.timeout(const Duration(seconds: 5));
    expect(accepted, 1);
    expect(chat.currentQuote, isNull);
    expect(
      (disk.loadSync()['chatQuoteDrafts'] as Map).containsKey(
        chat.activeSessionId,
      ),
      isFalse,
    );
    expect(chat.messages.where((m) => m.isUser).last.text, '> 书目: 第一册\n\n正文');
    chat.stopStream();
    chat.selectQuote(next);
    release.complete();
    await sending;
    expect(chat.currentQuote!.excerpt, '第二册');
    expect(bodies, ['语音输入', '任务输入', '> 书目: 第一册\n\n正文']);
    expect(accepted, 1);
  });
  test('完整备份按会话归属恢复引用，设置和单 Agent 导出不含聊天草稿', () {
    final source = row('binding', '案头的图册');
    chat.selectQuote(source);
    final original = disk.loadForBackupExportSync();
    final service = OxBackupService(readState: () => original);
    expect(
      (service.exportSnapshot(OxBackupScope.settingsOnly)['data'] as Map)
          .containsKey('chatQuoteDrafts'),
      isFalse,
    );
    final agent = chat.activeSession.agentId, session = chat.activeSessionId;
    expect(
      (service.exportSnapshot(
                OxBackupScope.selectedAgent,
                agentId: agent,
              )['data']
              as Map)
          .containsKey('chatQuoteDrafts'),
      isFalse,
    );
    final archive = service.exportSnapshot(OxBackupScope.all);
    final serialized = jsonEncode(archive);
    final blank = OxBackupService(readState: () => {});
    final restored = blank.prepareImport(serialized).state;
    expect(restored['chatQuoteDrafts'], original['chatQuoteDrafts']);
    final occupied = OxBackupService(
      readState: () => {
        'chatSessions': [
          {'id': session, 'agentId': 'elsewhere', 'title': '另一本'},
        ],
        'chatQuoteDrafts': {
          session: {
            'selection': 'other',
            'agent': 'elsewhere',
            'session': session,
          },
        },
      },
    );
    final planned = occupied.prepareImport(serialized).state;
    expect(planned['chatQuoteDrafts'][session]['selection'], 'other');
  });

  test('正文入库失败后不提交调用记录，引用和文字都可重试', () async {
    chat.dispose();
    providers.dispose();
    disk = _RejectQuotedTurn('${dir.path}/attempt.json');
    providers = OxAppProviders(persistence: disk);
    chat = open();
    final agent = chat.activeSession.agentId;
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'draft',
        name: '草稿',
        endpoint: 'http://127.0.0.1:1/v1',
        models: ['local'],
        selectedModel: 'local',
      ),
    );
    providers.upsertAgent(
      OxAgentSummary(
        id: agent,
        name: '书目',
        providerId: 'draft',
        model: 'local',
      ),
    );
    final source = row('folio', '第一册');
    chat.selectQuote(source);
    chat.saveDraft('下次阅读');
    chat.flushDraftNow();
    var accepted = false;
    expect(
      await chat.sendComposerDraft('下次阅读', onAccepted: () => accepted = true),
      isFalse,
    );
    expect(accepted, isFalse);
    expect(chat.currentDraft, '下次阅读');
    expect(chat.currentQuote!.excerpt, source.text);
    expect(chat.messages.map((row) => row.id), [source.id]);
    expect(
      (disk.loadSync()['chatMessages'] as Map)[chat.activeSessionId],
      hasLength(1),
    );
  });
}
