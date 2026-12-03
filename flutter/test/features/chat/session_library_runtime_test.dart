import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _Storage extends OxPersistenceService {
  _Storage({required super.filePath});

  bool readOnly = false;

  @override
  void saveSync(Map<String, dynamic> state) {
    if (readOnly) throw const FileSystemException('read only');
    super.saveSync(state);
  }
}

void main() {
  test('正在回复或无法写盘时，批量归档不会改变选择、置顶与草稿', () {
    final dir = Directory.systemTemp.createTempSync('session-library-');
    final disk = _Storage(filePath: '${dir.path}/state.json');
    final chat = OxChatRuntimeController(
      persistence: disk,
      seedInitialDemo: false,
    );
    addTearDown(() {
      disk.readOnly = false;
      chat.dispose();
      dir.deleteSync(recursive: true);
    });
    final first = chat.activeSession;
    final second = chat.createSession('下一页');
    chat.saveDraft('尚未提交');
    chat.organizeSessions([first], OxSessionAction.pin);
    final before = disk.loadSync();
    void tryArchive() {
      expect(
        () => chat.organizeSessions([first, second], OxSessionAction.archive),
        throwsStateError,
      );
      expect(chat.recentSessions, [first, second]);
      expect(chat.activeSession, second);
      expect(chat.currentDraft, '尚未提交');
      expect(first.isPinned, isTrue);
      expect(disk.loadSync(), before);
    }

    chat.streamingSessionId = first.id;
    tryArchive();
    chat.streamingSessionId = null;
    disk.readOnly = true;
    tryArchive();
  });

  test('归档最后一个会话保留草稿，收到主动消息恢复可见且不抢焦点', () async {
    final dir = await Directory.systemTemp.createTemp('session-library-');
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': '已经到啦。'},
              'finish_reason': 'stop',
            },
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    final app = OxAppProviders(persistence: disk);
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '书目',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['reader'],
        selectedModel: 'reader',
      ),
    );
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(() async {
      chat.dispose();
      app.dispose();
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final initial = chat.activeSession;
    chat.saveDraft('原草稿');
    chat.organizeSessions([initial], OxSessionAction.pin);
    chat.organizeSessions([initial], OxSessionAction.archive);
    final fresh = chat.activeSession;
    expect(fresh.id, isNot(initial.id));
    expect(fresh.agentId, initial.agentId);
    expect(chat.messages, isEmpty);
    chat.saveDraft('新的草稿');
    chat.renameSession(initial.id, '留待明天');
    expect(initial.isArchived, isTrue);
    final task = (
      session: initial.id,
      agent: initial.agentId,
      turn: 'turn',
      message: 'reply',
    );
    expect(await chat.sendWorkflowMessage('到时间了。', task), isTrue);
    expect(chat.notificationMessage(task)!.text, '已经到啦。');
    expect(initial.isArchived, isFalse);
    expect(chat.recentSessions.first, initial);
    expect(chat.activeSession, fresh);
    expect(chat.currentDraft, '新的草稿');
    expect(disk.loadSync()['chatDrafts'][initial.id], '原草稿');
    final restored = OxChatRuntimeController(
      persistence: disk,
      seedInitialDemo: false,
    );
    expect(restored.recentSessions.first.isPinned, isTrue);
    expect(restored.activeSessionId, fresh.id);
    restored.dispose();
  });

  test('无效批量选择不会误改剩余会话', () {
    final chat = OxChatRuntimeController(seedInitialDemo: false);
    addTearDown(chat.dispose);
    final first = chat.activeSession;
    final deleted = chat.createSession('文档');
    chat.deleteSession(deleted.id);
    expect(
      () => chat.organizeSessions([first, deleted], OxSessionAction.archive),
      throwsStateError,
    );
    expect(first.isArchived, isFalse);
    expect(chat.activeSession, first);
  });
}
