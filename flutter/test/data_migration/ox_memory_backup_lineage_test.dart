import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_memory_tool_sources.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_message_source.dart';

const _owner = 'catalog';
const _title = '馆藏目录';

typedef _Device = ({OxAppProviders app, OxChatRuntimeController chat});

void main() {
  late Directory root;
  late Set<_Device> openDevices;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-memory-backup-');
    openDevices = {};
  });

  void close(_Device device) {
    openDevices.remove(device);
    device.chat.dispose();
    device.app.dispose();
  }

  tearDown(() {
    for (final device in openDevices.toList()) {
      close(device);
    }
    root.deleteSync(recursive: true);
  });

  _Device open(String name) {
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${root.path}/$name.json'),
    )..restoreFromDisk();
    app.ensureBuiltinTools();
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    final device = (app: app, chat: chat);
    openDevices.add(device);
    return device;
  }

  Future<File> export(
    _Device source,
    String name, {
    OxBackupScope scope = OxBackupScope.all,
  }) async {
    source.chat.flushDraftNow();
    await source.app.flushPersistence(throwOnError: true);
    final document = await source.app.backupService.exportDocument(
      scope,
      agentId: _owner,
    );
    return File('${root.path}/$name.oxbak').writeAsString(document.json);
  }

  Future<OxBackupPreflight> restore(_Device target, File archive) async {
    final raw = await archive.readAsString();
    final preview = await target.app.backupService.preflightDocument(raw);
    expect(preview.ok, isTrue, reason: preview.message);
    await target.app.importBackupJson(
      raw,
      reviewedWorkspace: preview.workspace,
      reviewedWaifu: preview.waifu,
      reviewedChatSources: preview.chatSourceCopies,
      reviewedMemoryDeletion: preview.memoryDeletion,
    );
    await target.app.flushPersistence(throwOnError: true);
    return preview;
  }

  void message(_Device device, String id, String text) {
    device.chat.messages.add(OxChatMessage(id: id, isUser: true, text: text));
  }

  OxMemoryRecord note({
    required String id,
    required OxMemoryLayer layer,
    required String content,
    required String session,
    required String turn,
    required String source,
  }) => OxMemoryRecord(
    id: id,
    agentId: _owner,
    layer: layer,
    content: content,
    sourceSession: session,
    sourceTurnId: turn,
    sourceMessageDigest: OxMemoryRecord.digestSourceMessage(source),
  );

  test('合并同条记忆的两次层级移动后可核对原始版本，旧备份不会恢复旧层索引', () async {
    final source = open('source');
    final originalStore = source.app.memoryStore;
    source.app.upsertAgent(const OxAgentSummary(id: _owner, name: '目录员'));
    source.chat.createSession(_title, agentId: _owner);
    final session = source.chat.activeSessionId;
    const firstText = '纸本索引位于一号馆。';
    const revisedText = '纸本索引已移至二号馆。';
    message(source, 'first', firstText);
    final original = note(
      id: 'map',
      layer: OxMemoryLayer.l2,
      content: 'atlas obsoletefolio',
      session: session,
      turn: 'first',
      source: firstText,
    );
    final core = note(
      id: 'core',
      layer: OxMemoryLayer.l3,
      content: 'catalog formerdesk',
      session: session,
      turn: 'first',
      source: firstText,
    );
    originalStore.saveNote(original);
    originalStore.saveNote(core);
    const corpus = [
      'train station',
      'train rail commute',
      'station metro',
      'rail metro',
      'station track passenger',
      'passenger commute',
      'orchid petal',
    ];
    for (final (index, body) in corpus.indexed) {
      originalStore.saveNote(
        OxMemoryRecord(
          id: 'corpus-$index',
          agentId: _owner,
          layer: OxMemoryLayer.l2,
          content: body,
        ),
      );
    }
    final called = await source.app.toolExecutor.execute(
      callId: 'read-before-move',
      toolName: 'memory_search',
      arguments: {'record_id': original.id, 'layer': original.layer.key},
      context: (agentId: _owner, sessionId: session),
    );
    expect(called.ok, isTrue, reason: called.error);
    final call = OxMemoryToolSources.restore(
      jsonDecode(jsonEncode(called.memorySources!.toJson())),
    )!;
    final older = await export(source, 'older');

    var target = open('target');
    target.app.upsertAgent(const OxAgentSummary(id: _owner, name: '本机目录员'));
    target.app.upsertAgent(const OxAgentSummary(id: 'other', name: '地图员'));
    await restore(target, older);
    close(target);
    target = open('target');
    expect(
      target.chat.sessions.where((entry) => entry.id == session),
      hasLength(1),
    );
    target.chat.createSession('副本', agentId: _owner);
    final localSession = target.chat.activeSessionId;
    target.chat.renameSession(localSession, _title);
    message(target, 'first', '同名聊天中的另一条消息。');
    target.chat.flushDraftNow();
    const unrelated = OxMemoryRecord(
      id: 'map',
      agentId: 'other',
      layer: OxMemoryLayer.l3,
      content: 'unrelated alpinelibrary',
    );
    target.app.memoryStore.saveNote(unrelated);

    message(source, 'second', revisedText);
    final promoted = originalStore
        .saveNote(
          original.copyWith(
            layer: OxMemoryLayer.l3,
            content: 'passenger track correctedfolio',
            sourceTurnId: 'second',
            sourceMessageDigest: OxMemoryRecord.digestSourceMessage(
              revisedText,
            ),
          ),
          replacing: original,
        )
        .saved;
    const repeated = 'catalog interlibrary';
    for (var index = 0; index < 3; index++) {
      final turn = 'review-$index';
      message(source, turn, repeated);
      originalStore.appendL0(
        agentId: _owner,
        sourceSession: session,
        turnId: turn,
        content: repeated,
      );
    }
    final evidence = source.chat.dreamingChatSource(_owner);
    final scanning = originalStore.startDreaming(
      _owner,
      originalStore.dreamingReview(_owner),
    );
    await originalStore.scanDreaming(
      _owner,
      scanning,
      chatSource: evidence,
      active: () => true,
    );
    final reviewed = originalStore.dreamingReview(_owner);
    final updated = originalStore
        .decideDreaming(
          _owner,
          reviewed,
          reviewed.pending.single.digest,
          accept: true,
          replacing: core,
          chatSource: evidence,
        )!
        .saved;
    final demoted = originalStore
        .saveNote(
          updated.copyWith(
            layer: OxMemoryLayer.l2,
            updatedAt: '2026-01-09 09:00',
          ),
          replacing: updated,
        )
        .saved;
    final newer = await export(source, 'newer');

    await restore(target, newer);
    close(target);
    target = open('target');

    Future<void> verify(_Device device) async {
      final store = device.app.memoryStore;
      final rows = store.readCurrentRecords(_owner);
      expect(
        rows.where((record) => record.id == original.id).single.toJson(),
        promoted.toJson(),
      );
      expect(
        rows.where((record) => record.id == core.id).single.toJson(),
        demoted.toJson(),
      );
      expect(
        store.readCurrentRecords('other').single.toJson(),
        unrelated.toJson(),
      );
      expect(
        device.chat.sessions.where((entry) => entry.title == _title),
        hasLength(2),
      );
      final historical = call
          .versionOf(call.records.single)!
          .locateHistorical(_owner, rows);
      expect(historical?.version, original.currentVersion);
      expect(historical?.record.layer, OxMemoryLayer.l3);
      final oldVersion = historical!.version;
      expect(
        locateMemoryMessageSource(
          device.app,
          device.chat,
          agent: _owner,
          session: oldVersion.sourceSession,
          turn: oldVersion.sourceTurnId,
          digest: oldVersion.sourceMessageDigest,
        )?.message.text,
        firstText,
      );
      final current = historical.record.currentVersion;
      expect(
        locateMemoryMessageSource(
          device.app,
          device.chat,
          agent: _owner,
          session: current.sourceSession,
          turn: current.sourceTurnId,
          digest: current.sourceMessageDigest,
        )?.message.text,
        revisedText,
      );
      expect(
        device.chat
            .locateMessageForReading(
              agentId: _owner,
              sessionId: localSession,
              messageId: 'first',
            )
            ?.message
            .text,
        '同名聊天中的另一条消息。',
      );

      final receipt = store.dreamingReview(_owner).confirmed.single;
      final savedReview = store.reviewDreamingUpdate(_owner, receipt)!;
      expect(savedReview.applied, demoted.currentVersion);
      expect(savedReview.previous, core.currentVersion);
      expect(savedReview.record.layer, OxMemoryLayer.l2);
      final chatSource = device.chat.dreamingChatSource(_owner);
      final savedEvidence = OxDreamingEvidence(rows, chatSource);
      expect(
        savedEvidence.verifiesVersion(savedReview.applied, owner: _owner),
        isTrue,
      );
      expect(
        savedEvidence.verifiesVersion(savedReview.previous!, owner: _owner),
        isTrue,
      );

      expect(store.search(_owner, 'obsoletefolio'), isEmpty);
      expect(store.search(_owner, 'formerdesk'), isEmpty);
      expect(store.search(_owner, 'alpinelibrary'), isEmpty);
      expect(store.search(_owner, 'correctedfolio').single.layer, 'L3');
      expect(
        store.search(_owner, 'metro').map((hit) => hit.id),
        unorderedEquals(['corpus-2', 'corpus-3']),
      );
      final semantic = await store.recall(
        _owner,
        'metro',
        model: OxLocalLsa.model,
      );
      expect(semantic.description, contains('本地 LSA'));
      final semanticHit = semantic.hits.singleWhere((hit) => hit.id == 'map');
      expect(semanticHit.similarity, greaterThan(0));
      expect(semanticHit.layer, 'L3');
      expect(
        semantic.hits.map((hit) => hit.id),
        unorderedEquals(['corpus-2', 'corpus-3', 'corpus-5', 'map']),
      );

      Future<OxMemoryToolSources?> lookup(String query) async {
        final reply = await device.app.toolExecutor.execute(
          callId: 'find-$query',
          toolName: 'memory_search',
          arguments: {'query': query},
          context: (agentId: _owner, sessionId: session),
        );
        expect(reply.ok, isTrue, reason: reply.error);
        return reply.memorySources;
      }

      expect((await lookup('correctedfolio'))!.records, [
        (id: 'map', layer: 'L3'),
        (id: 'corpus-2', layer: 'L2'),
        (id: 'corpus-1', layer: 'L2'),
      ]);
      expect(await lookup('obsoletefolio'), isNull);
      expect(await lookup('formerdesk'), isNull);
      expect(await lookup('alpinelibrary'), isNull);
    }

    await verify(target);
    await restore(target, older);
    await restore(target, newer);
    await restore(target, older);
    close(target);
    await verify(open('target'));
  });

  test('同标识跨层笔记的历史正文不同，导入后各自保留且检索可区分', () async {
    final source = open('source');
    final sourceStore = source.app.memoryStore;
    final seed = note(
      id: 'local-and-imported',
      layer: OxMemoryLayer.l2,
      content: 'bazalt oldsource',
      session: 'source-shelf',
      turn: 'source-turn',
      source: 'source message',
    );
    sourceStore.saveNote(seed);
    final moved = sourceStore
        .saveNote(
          seed.copyWith(layer: OxMemoryLayer.l3, content: 'bazalt newedition'),
          replacing: seed,
        )
        .saved;
    final target = open('target');
    final local = seed.copyWith(content: 'calcite localedition');
    target.app.memoryStore.saveNote(local);
    await restore(target, await export(source, 'moved'));
    close(target);

    final store = open('target').app.memoryStore;
    expect(
      store.readCurrentRecords(_owner).map((record) => record.toJson()),
      unorderedEquals([local.toJson(), moved.toJson()]),
    );
    expect(store.search(_owner, 'localedition').single.layer, 'L2');
    expect(store.search(_owner, 'newedition').single.layer, 'L3');
    expect(store.search(_owner, 'oldsource'), isEmpty);
  });

  test('指定 Agent 的旧备份保留本机已校订的同层记忆及其暂停状态', () async {
    final target = open('target');
    target.app.upsertAgent(const OxAgentSummary(id: _owner, name: '目录员'));
    final store = target.app.memoryStore;
    const original = OxMemoryRecord(
      id: 'shelf',
      agentId: _owner,
      layer: OxMemoryLayer.l2,
      content: 'north annex',
    );
    store.saveNote(original);
    final backup = await export(
      target,
      'before-edit',
      scope: OxBackupScope.selectedAgent,
    );
    final edited = store
        .saveNote(
          original.copyWith(content: 'maps readingroom'),
          replacing: original,
        )
        .saved;
    final paused = store.setRecallPaused(edited, paused: true);
    await restore(target, backup);
    close(target);

    final reopened = open('target').app.memoryStore;
    expect(
      reopened.readCurrentRecords(_owner).single.toJson(),
      paused.toJson(),
    );
    expect(reopened.search(_owner, 'north'), isEmpty);
    expect(
      reopened.search(_owner, 'readingroom', includePaused: false),
      isEmpty,
    );
    expect(reopened.search(_owner, 'readingroom').single.recallPaused, isTrue);
  });

  for (final move in [false, true]) {
    test('冷启动后重新导入旧备份仍排除已删除版本（跨层 $move）', () async {
      final target = open('target');
      target.app.upsertAgent(const OxAgentSummary(id: _owner, name: '目录员'));
      final store = target.app.memoryStore;
      const original = OxMemoryRecord(
        id: 'shelf',
        agentId: _owner,
        layer: OxMemoryLayer.l2,
        content: 'atlas archiveleaf',
        sourceSession: '原标注',
      );
      store.saveNote(original);
      final oldFile = await export(
        target,
        'before-deletion',
        scope: move ? OxBackupScope.all : OxBackupScope.selectedAgent,
      );
      final corrected = store
          .saveNote(
            original.copyWith(sourceSession: '更正后的标注'),
            replacing: original,
          )
          .saved;
      final latest = store
          .saveNote(
            corrected.copyWith(
              content: 'atlas revisedleaf',
              layer: move ? OxMemoryLayer.l3 : OxMemoryLayer.l2,
            ),
            replacing: corrected,
          )
          .saved;
      store.deleteReviewed(
        store.previewDeletion(latest),
        includeRelated: false,
      );
      final markdown = File(store.markdownPath!).readAsStringSync();
      expect(markdown, contains('<!-- Deleted lineages:'));
      expect(markdown, isNot(contains('archiveleaf')));
      expect(markdown, isNot(contains('revisedleaf')));
      await target.app.flushPersistence(throwOnError: true);
      close(target);

      final reopened = open('target');
      final preview = await restore(reopened, oldFile);
      expect(preview.memoryDeletion.skippedIncoming, 1);
      close(reopened);
      final cold = open('target').app.memoryStore;
      cold.rebuildIndex(_owner);
      expect(cold.recordsOf(_owner), isEmpty);
      expect(cold.recordsForSharing(_owner), isEmpty);
      expect(cold.search(_owner, 'atlas'), isEmpty);
    });
  }

  test('指定 Agent 的删除记录跨设备恢复并保留独立笔记', () async {
    const otherOwner = 'other-catalog';
    const original = OxMemoryRecord(
      id: 'shelf',
      agentId: _owner,
      layer: OxMemoryLayer.l2,
      content: 'atlas existingfolio',
    );
    final source = open('source');
    final target = open('target');
    source.app.upsertAgent(const OxAgentSummary(id: _owner, name: '目录员'));
    source.app.upsertAgent(const OxAgentSummary(id: otherOwner, name: '索引员'));
    final sourceStore = source.app.memoryStore;
    sourceStore.saveNote(original);
    final oldFile = await export(
      source,
      'before-deletion',
      scope: OxBackupScope.selectedAgent,
    );
    await restore(target, oldFile);
    final independent = original.copyWith(layer: OxMemoryLayer.l3);
    final otherAgentNote = original.copyWith(agentId: otherOwner);
    final matchingSource = original.copyWith(
      id: 'source-note',
      sourceSession: '馆藏 A',
    );
    final differentSource = matchingSource.copyWith(sourceSession: '馆藏 B');
    sourceStore.saveNote(otherAgentNote);
    sourceStore.saveNote(matchingSource);
    target.app.memoryStore.saveNote(independent);
    target.app.memoryStore.saveNote(otherAgentNote);
    target.app.memoryStore.saveNote(differentSource);
    sourceStore.remove(_owner, original.id, original.layer);
    sourceStore.remove(_owner, matchingSource.id, matchingSource.layer);
    sourceStore.remove(otherOwner, otherAgentNote.id, otherAgentNote.layer);

    final deletionFile = await export(
      source,
      'deleted',
      scope: OxBackupScope.selectedAgent,
    );
    final data =
        jsonDecode(deletionFile.readAsStringSync())['data']['memoryStore']
            as Map;
    expect(data['agents'], isEmpty);
    expect((data['deletedLineages'] as Map).keys, [_owner]);
    expect(deletionFile.readAsStringSync(), isNot(contains('existingfolio')));
    final deletionPreview = await restore(target, deletionFile);
    expect(deletionPreview.memoryDeletion.removedLocal, 1);
    close(target);

    final cold = open('target');
    expect((await restore(cold, oldFile)).memoryDeletion.skippedIncoming, 1);
    final store = cold.app.memoryStore;
    store.rebuildIndex(_owner);
    expect(
      store.recordsOf(_owner).map((row) => row.toJson()),
      unorderedEquals([independent.toJson(), differentSource.toJson()]),
    );
    expect(
      store.search(_owner, 'existingfolio').map((hit) => (hit.id, hit.layer)),
      unorderedEquals([(independent.id, 'L3'), (differentSource.id, 'L2')]),
    );
    expect(
      store.recordsOf(otherOwner).single.toJson(),
      otherAgentNote.toJson(),
    );
  });

  for (final deleteOnCopy in [false, true]) {
    test('同一版本在来源重定位前后可核对删除（删除副本 $deleteOnCopy）', () async {
      const session = 's_main';
      const turn = 'original-turn';
      const sourceText = '请核对甲馆原件。';
      const localText = '请核对乙馆原件。';
      final source = open('source');
      final target = open('target');
      for (final device in [source, target]) {
        device.app.upsertAgent(const OxAgentSummary(id: _owner, name: '目录员'));
        device.chat.updateActiveSessionBinding(agentId: _owner);
      }
      message(source, turn, sourceText);
      message(target, turn, localText);
      final original = note(
        id: 'shelf',
        layer: OxMemoryLayer.l2,
        content: 'atlas archivedleaf',
        session: session,
        turn: turn,
        source: sourceText,
      );
      final independent = original.copyWith(
        content: 'atlas localleaf',
        sourceMessageDigest: OxMemoryRecord.digestSourceMessage(localText),
      );
      source.app.memoryStore.saveNote(original);
      target.app.memoryStore.saveNote(independent);
      target.chat.flushDraftNow();
      await target.app.flushPersistence(throwOnError: true);
      target.app.onWorkflowBackupRestored = (state) {
        if (state != null) target.chat.refreshWorkflowSessions(state);
      };
      final oldFile = await export(source, 'source-before-delete');
      expect(
        (await restore(target, oldFile)).chatSourceCopies,
        contains(session),
      );
      close(target);
      final reopened = open('target');
      final store = reopened.app.memoryStore;
      final copy = store
          .recordsOf(_owner)
          .singleWhere((row) => row.id != original.id);
      expect(copy.lineageAliases, isNotEmpty);
      final deleting = deleteOnCopy ? reopened : source;
      final accepting = deleteOnCopy ? source : reopened;
      final removed = deleteOnCopy ? copy : original;
      deleting.app.memoryStore.remove(_owner, removed.id, removed.layer);
      final file = await export(
        deleting,
        'deletion',
        scope: OxBackupScope.selectedAgent,
      );
      expect((await restore(accepting, file)).memoryDeletion.removedLocal, 1);
      expect(
        (await restore(reopened, oldFile)).memoryDeletion.skippedIncoming,
        1,
      );
      expect(store.recordsOf(_owner).single.toJson(), independent.toJson());
      expect(store.search(_owner, 'archivedleaf'), isEmpty);
      expect(source.app.memoryStore.search(_owner, 'archivedleaf'), isEmpty);
    });
  }

  for (final move in [false, true]) {
    test('导入同谱系记忆沿用本机的召回选择（跨层 $move）', () async {
      final target = open('target');
      target.app.upsertAgent(const OxAgentSummary(id: _owner, name: '目录员'));
      const original = OxMemoryRecord(
        id: 'shelf',
        agentId: _owner,
        layer: OxMemoryLayer.l2,
        content: 'atlas orchidfield',
      );
      const other = OxMemoryRecord(
        id: 'other',
        agentId: _owner,
        layer: OxMemoryLayer.l2,
        content: 'index elm',
      );
      final local = target.app.memoryStore;
      local.saveNote(original);
      final beforePause = await export(
        target,
        'before-pause',
        scope: OxBackupScope.selectedAgent,
      );
      local.setRecallPaused(original, paused: true);
      local.saveNote(other);
      local.setRecallPaused(other, paused: true);
      final source = open('source');
      await restore(source, beforePause);
      final incoming = source.app.memoryStore;
      final newer = move
          ? incoming
                .saveNote(
                  original.copyWith(
                    layer: OxMemoryLayer.l3,
                    content: 'atlas fernfield',
                  ),
                  replacing: original,
                )
                .saved
          : original;
      incoming.saveNote(
        other.copyWith(content: 'index maple', sourceSession: '另一份原文'),
      );
      final file = await export(
        source,
        'incoming',
        scope: OxBackupScope.selectedAgent,
      );
      await restore(target, file);
      close(target);

      final cold = open('target').app.memoryStore;
      final saved = cold
          .recordsOf(_owner)
          .singleWhere((row) => row.id == original.id);
      expect(saved.toJson(), newer.copyWith(recallPaused: true).toJson());
      expect(cold.search(_owner, 'atlas', includePaused: false), isEmpty);
      expect(
        cold.search(_owner, 'maple', includePaused: false).single.id,
        other.id,
      );
      expect(cold.recordsForSharing(_owner).map((row) => row.id), [other.id]);
    });
  }

  for (final differentOwner in [false, true]) {
    test('备份的同标识来源另存会话，保留两份原文、整理和历史回执（跨 Agent $differentOwner）', () async {
      const origin = 's_main';
      const originTurn = 'source-first';
      const originalText = '按旧目录登记。';
      const localText = '请核对本馆的纸本目录。';
      const recommendation = 'catalog interlibrary';
      final localOwner = differentOwner ? 'map-room' : _owner;
      final source = open('source');
      final target = open('target');

      void bind(_Device device, String owner) {
        device.app.upsertAgent(OxAgentSummary(id: owner, name: '目录员'));
        device.chat.updateActiveSessionBinding(agentId: owner);
        device.chat.renameSession(origin, _title);
      }

      bind(source, _owner);
      bind(target, localOwner);
      message(source, originTurn, originalText);
      message(target, originTurn, localText);
      final original = note(
        id: 'note',
        layer: OxMemoryLayer.l2,
        content: 'index archivedleaf',
        session: origin,
        turn: originTurn,
        source: originalText,
      );
      final local = note(
        id: original.id,
        layer: OxMemoryLayer.l2,
        content: 'index localleaf',
        session: origin,
        turn: originTurn,
        source: localText,
      ).copyWith(agentId: localOwner);
      final store = source.app.memoryStore;
      store.saveNote(original);
      target.app.memoryStore.saveNote(local);
      final read = await source.app.toolExecutor.execute(
        callId: 'history-note',
        toolName: 'memory_search',
        arguments: {'record_id': original.id, 'layer': original.layer.key},
        context: (agentId: _owner, sessionId: origin),
      );
      expect(read.ok, isTrue, reason: read.error);
      source.chat.messages.add(
        OxChatMessage(
          id: 'reply-history',
          isUser: false,
          text: '已核对纸本索引。',
          turnId: originTurn,
          toolChain: [
            OxToolCallTrace(
              id: 'history-note',
              toolName: 'memory_search',
              argsSummary: '读取目录',
              outputSummary: '已核对纸本索引。',
              durationMs: 1,
              success: true,
              memorySources: read.memorySources,
            ),
          ],
        ),
      );
      for (var index = 0; index < 3; index++) {
        final turn = 'repeated-$index';
        message(source, turn, recommendation);
        store.appendL0(
          agentId: _owner,
          turnId: turn,
          sourceSession: origin,
          content: recommendation,
        );
        if (!differentOwner) {
          final body = '本馆的第 $index 条登记。';
          message(target, turn, body);
          target.app.memoryStore.appendL0(
            agentId: localOwner,
            turnId: turn,
            sourceSession: origin,
            content: body,
          );
        }
        source.chat.messages.add(
          OxChatMessage(
            id: 'reply-$index',
            isUser: false,
            text: '已登记。',
            turnId: turn,
          ),
        );
      }
      final readSource = source.chat.dreamingChatSource(_owner);
      final scan = store.startDreaming(_owner, store.dreamingReview(_owner));
      await store.scanDreaming(
        _owner,
        scan,
        chatSource: readSource,
        active: () => true,
      );
      final forms = store.dreamingReview(_owner);
      final updated = store
          .decideDreaming(
            _owner,
            forms,
            forms.pending.single.digest,
            accept: true,
            replacing: original,
            chatSource: readSource,
          )!
          .saved;
      final moved = store
          .saveNote(
            updated.copyWith(layer: OxMemoryLayer.l3),
            replacing: updated,
          )
          .saved;
      final compacted = source.chat.compactLocalSessionHistory(keepRecent: 2);
      expect(compacted.ok, isTrue, reason: compacted.message);
      expect(
        source.chat
            .locateMessageForReading(
              agentId: _owner,
              sessionId: origin,
              messageId: originTurn,
            )
            ?.archived,
        isTrue,
      );
      expect(source.chat.selectQuote(source.chat.messages.last), isNull);
      expect(source.chat.currentQuote?.excerpt, '已登记。');
      target.chat.flushDraftNow();
      await target.app.flushPersistence(throwOnError: true);
      target.app.onWorkflowBackupRestored = (state) {
        if (state != null) target.chat.refreshWorkflowSessions(state);
      };
      final file = await export(source, 'collision');
      final raw = await file.readAsString();
      final preview = await target.app.backupService.preflightDocument(raw);
      expect(preview.ok, isTrue, reason: preview.message);
      expect(preview.chatSourceSummary, contains('保留本机原话'));
      final copiedSession = preview.chatSourceCopies[origin]!;
      final initial = target.app.persistence!.loadSync();
      await expectLater(
        target.app.importBackupJson(raw, reviewedChatSources: const {}),
        throwsA(isA<OxBackupChatSourcesChanged>()),
      );
      expect(target.app.persistence!.loadSync(), initial);
      await restore(target, file);
      expect(
        target.chat.sessions.any((session) => session.id == copiedSession),
        isTrue,
      );
      expect(target.chat.activeSessionId, origin);
      target.chat.flushDraftNow();
      close(target);

      void verify(_Device device) {
        final memory = device.app.memoryStore;
        expect(
          device.chat.sessions.where((session) => session.title == _title),
          hasLength(2),
        );
        final a = memory
            .recordsForLink(localOwner, id: local.id, layer: 'L2')
            .single;
        expect(a.toJson(), local.toJson());
        expect(
          locateMemoryMessageSource(
            device.app,
            device.chat,
            agent: a.agentId,
            session: a.sourceSession,
            turn: a.sourceTurnId,
            digest: a.sourceMessageDigest,
          )?.message.text,
          localText,
        );
        final rows = memory.readCurrentRecords(_owner);
        final imported = rows.singleWhere(
          (row) => row.layer == OxMemoryLayer.l3,
        );
        expect(imported.id, startsWith('mem_backup_'));
        expect(imported.version, moved.version);
        expect(imported.content, recommendation);
        expect(imported.sourceSession, copiedSession);
        final historical = imported.history.single;
        expect(historical.number, original.version);
        expect(historical.sourceSession, copiedSession);
        expect(historical.content, original.content);
        final reading = locateMemoryMessageSource(
          device.app,
          device.chat,
          agent: _owner,
          session: historical.sourceSession,
          turn: historical.sourceTurnId,
          digest: historical.sourceMessageDigest,
        );
        expect(reading?.archived, isTrue);
        expect(reading?.message.text, originalText);
        final archivedReply = device.chat.locateMessageForReading(
          agentId: _owner,
          sessionId: copiedSession,
          messageId: 'reply-history',
        )!;
        final receipt = archivedReply.message.toolChain.single.memorySources!;
        expect(receipt.records.single.id, imported.id);
        expect(
          receipt
              .versionOf(receipt.records.single)!
              .locateHistorical(_owner, rows)
              ?.version,
          historical,
        );
        final review = memory.dreamingReview(_owner).confirmed.single;
        expect(review.update?.id, imported.id);
        final reviewed = memory.reviewDreamingUpdate(_owner, review)!;
        expect(reviewed.applied.number, moved.version);
        expect(reviewed.previous, historical);
        final available = OxDreamingEvidence(
          rows,
          device.chat.dreamingChatSource(_owner),
        );
        expect(
          available.verifiesVersion(reviewed.applied, owner: _owner),
          isTrue,
        );
        expect(available.verifiesVersion(historical, owner: _owner), isTrue);
        expect(
          review.sources.every((ref) => ref.session == copiedSession),
          isTrue,
        );
        expect(
          review.sources.map(
            (ref) => available.sourceFor(ref, owner: _owner)?.text,
          ),
          List.filled(3, recommendation),
        );
        expect(memory.search(_owner, 'archivedleaf'), isEmpty);
        expect(memory.search(localOwner, 'localleaf').single.id, local.id);
        expect(
          device.app.persistence!
              .loadSync()['chatQuoteDrafts'][copiedSession]['session'],
          copiedSession,
        );
      }

      final cold = open('target');
      verify(cold);
      final snapshot = cold.app.memoryStore.backupSnapshot();
      final second = await restore(cold, file);
      expect(second.chatSourceCopies, preview.chatSourceCopies);
      close(cold);
      final last = open('target');
      verify(last);
      expect(last.app.memoryStore.backupSnapshot(), snapshot);
    });
  }
}
