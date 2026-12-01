import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';

class _Loopback extends HttpOverrides {}

const hidden = '原信最后写着雨后翻晒';
OxChatMessage row(int n) => OxChatMessage(
  id: 'paper_$n',
  isUser: n.isEven,
  text: n == 0 ? '${'夏日的树荫。' * 36}$hidden' : '第 $n 份纸样',
  rawMarkdown: '第 $n 份原稿',
  createdAtMs: 1700000000000 + n,
  inputSource: n == 0 ? OxChatInputSource.voice : OxChatInputSource.chat,
  attachments: n != 0
      ? []
      : const [
          OxChatAttachment(
            id: 'card',
            name: '纸样.txt',
            kind: OxAttachmentKind.file,
            sizeLabel: '9 B',
            bytes: 9,
            mime: 'text/plain',
            path: 'paper/sheet.txt',
          ),
        ],
  toolChain: n != 1
      ? []
      : const [
          OxToolCallTrace(
            id: 'read_1',
            callId: 'pair_1',
            toolName: '查看纸样',
            argsSummary: '第一页',
            outputSummary: '纤维完整',
            durationMs: 6,
            success: true,
          ),
        ],
  replayContentBlocks: n != 1
      ? []
      : [
          {'type': 'text', 'text': '工具轮保留块'},
        ],
  turnId: n == 1 ? 'paper_0' : '',
);

OxChatRuntimeController openState([OxPersistenceService? storage]) =>
    OxChatRuntimeController(
      persistence: storage,
      seedInitialDemo: false,
      seedCardGreeting: false,
    );
({bool ok, String message}) restore(
  OxChatRuntimeController runtime,
  String id,
) => runtime.restoreLocalCompaction(
  sessionId: 's_main',
  agentId: 'ox',
  summaryId: id,
);
String exportState(Map<String, dynamic> data) =>
    OxBackupService(readState: () => data).exportJson(OxBackupScope.all);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late File stateFile;
  late OxPersistenceService storage;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('compact_paper_');
    stateFile = File('${dir.path}/state.json');
    storage = OxPersistenceService(filePath: stateFile.path);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('按容量压缩短对话时，预估含摘要开销并保留完整最近一轮', () async {
    final runtime = openState(storage);
    addTearDown(runtime.dispose);
    final messages = [
      '把周五的混音工程移到工作盘，保留原轨道和未导出的工程。',
      '已核对原轨道与备份，工程文件计划放在 mixing/session.yaml。',
      '请确认同名工程是否已经存在，最后再整理本周的交付文件。',
      '工作盘有上一版工程，计划在新目录保存这次的交付。',
      '把上次的交付内容列一下。',
      '上次只交付了导出的音轨。',
    ];
    final originals = [
      for (var i = 0; i < messages.length; i++)
        OxChatMessage(id: 'studio_$i', isUser: i.isEven, text: messages[i]),
    ];
    runtime.messages.addAll(originals);
    final preview = runtime.localCompactionPreview;
    expect(preview.archivedRows, 4);
    final expectedMaximum = preview.retainedTokens + preview.summaryTokenBudget;
    expect(expectedMaximum, lessThan(preview.historyTokens));

    final result = await runtime.requestLocalSessionCompaction();
    expect(result.ok, isTrue, reason: result.message);
    expect(runtime.localCompactionPreview.historyTokens, lessThanOrEqualTo(expectedMaximum));
    final summary = runtime.messages.first;
    expect(summary.text, contains('混音工程'));
    expect(summary.localOriginalCount, 4);
    expect(runtime.messages.skip(1), originals.skip(4));
    expect(restore(runtime, summary.id).ok, isTrue);
    expect(runtime.messages.map((m) => m.toJson()), originals.map((m) => m.toJson()));
  });

  test('可压缩正文太少时保留对话', () async {
    final runtime = openState();
    addTearDown(runtime.dispose);
    final messages = [
      for (var i = 0; i < 4; i++)
        OxChatMessage(id: 'short_$i', isUser: i.isEven, text: i.isEven ? '喝茶？' : '好。'),
    ];
    runtime.messages.addAll(messages);
    expect(runtime.localCompactionPreview.archivedRows, 0);
    expect((await runtime.requestLocalSessionCompaction()).ok, isFalse);
    expect(runtime.messages, messages);
  });

  test('多次压缩和冷启动保留完整原文、工具配对、附件、最近消息和草稿', () async {
    var runtime = openState(storage);
    final originals = List.generate(10, row);
    originals[7].text = '${originals[7].text}。' * 24;
    runtime.messages.addAll(originals.take(6));
    runtime.saveDraft('尚待提交的批注');
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final first = runtime.messages.first.id;
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isFalse);
    runtime.messages.addAll(originals.skip(6).take(2));
    final preview = runtime.localCompactionPreview;
    expect(preview.archivedRows, 3);
    expect(preview.archivedOriginals, 6);
    final repeat = runtime.compactLocalSessionHistory(keepRecent: 2);
    expect(repeat.ok, isTrue);
    expect(repeat.message, '归档原文共 6 条 · 保留最近 2 条消息');
    final summary = runtime.messages.first;
    expect(summary.localOriginalCount, 6);
    final layers = runtime.memoryConversationRecords('ox');
    final raw = layers.where((m) => m.layer == OxMemoryLayer.l0);
    expect(raw.map((m) => m.sourceTurnId), hasLength(8));
    expect(raw.singleWhere((m) => m.sourceTurnId == 'paper_0').content, contains(hidden));
    final summaries = layers.where((m) => m.layer == OxMemoryLayer.l1);
    expect(summaries.single.sourceTurnId, summary.id);
    final archived = raw.singleWhere((m) => m.sourceTurnId == 'paper_0');
    final readDreaming = runtime.dreamingChatSource('ox');
    expect(readDreaming(archived), (
      session: 's_main', turn: 'paper_0', text: originals.first.text,
    ));
    expect(readDreaming(summaries.single)?.text, summary.text);
    expect(readDreaming(archived.copyWith(agentId: 'cedar')), isNull);
    expect(runtime.memorySourceAvailable(raw.last), isTrue);
    expect(runtime.memoryConversationRecords('another-agent'), isEmpty);
    expect(restore(runtime, first).ok, isFalse);
    for (final format in OxExportFormat.values) {
      final visible = runtime.exportMessages(format);
      expect(visible, contains('结构化上下文压缩摘要'));
      expect(visible, isNot(contains(hidden)));
      expect(visible, isNot(contains('pair_1')));
    }
    expect(summary.toJson().containsKey('localCompaction'), isFalse);
    runtime.messages.addAll(originals.skip(8));
    runtime.flushDraftNow();
    runtime.dispose();
    runtime = openState(OxPersistenceService(filePath: stateFile.path));
    addTearDown(runtime.dispose);
    expect(runtime.messages.first.localOriginalCount, 6);
    expect(runtime.dreamingChatSource('ox')(archived)?.text, originals.first.text);
    expect(
      runtime.memoryConversationRecords('ox')
          .singleWhere((m) => m.sourceTurnId == 'paper_0').content,
      originals.first.text,
    );
    final store = OxMemoryStore.withStateFile(stateFile.path, () => {});
    addTearDown(store.dispose);
    store.saveNote(const OxMemoryRecord(
      id: 'other', agentId: 'ox', layer: OxMemoryLayer.l2, content: 'Other note',
    ));
    final recall = await store.recall(
      'ox',
      '结构化上下文压缩摘要',
      model: 'sqlite-fts5',
      literalFallback: true,
      sessionSummaries: [
        ...runtime.memoryConversationRecords('ox'),
        summaries.single.copyWith(agentId: 'cedar', id: 'other-agent-summary'),
      ],
    );
    expect(recall.documents, 2);
    expect(recall.hits.single.id, summaries.single.id);
    expect(recall.hits.single.layer, 'L1');
    expect(store.recordsOf('ox').single.id, 'other');
    final oldRow = runtime.localOriginalAt(
      sessionId: 's_main',
      agentId: 'ox',
      summaryId: summary.id,
      index: 1,
    );
    expect(oldRow!.toJson(), originals[1].toJson());
    expect(restore(runtime, summary.id).ok, isTrue);
    expect(
      runtime.messages.map((m) => m.toJson()),
      originals.map((m) => m.toJson()),
    );
    expect(runtime.currentDraft, '尚待提交的批注');
    expect(stateFile.readAsStringSync(), isNot(contains('localCompaction')));
    expect(restore(runtime, summary.id).ok, isFalse);
  });

  test('过期的预览不能恢复其他 Agent 或会话，删除摘要和会话移除所属原文', () {
    final runtime = openState(storage);
    addTearDown(runtime.dispose);
    runtime.messages.addAll(List.generate(6, row));
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final summary = runtime.messages.first;
    runtime.createSession('另一份手札', agentId: 'cedar');
    expect(restore(runtime, summary.id).ok, isFalse);
    expect(
      runtime.localOriginalAt(
        sessionId: 's_main',
        agentId: 'ox',
        summaryId: summary.id,
        index: 0,
        requireActiveSession: false,
      )?.text,
      row(0).text,
    );
    expect(
      runtime.localOriginalAt(
        sessionId: 's_main',
        agentId: 'cedar',
        summaryId: summary.id,
        index: 0,
        requireActiveSession: false,
      ),
      isNull,
    );
    expect(
      runtime.localOriginalAt(
        sessionId: 's_main',
        agentId: 'ox',
        summaryId: summary.id,
        index: 0,
      ),
      isNull,
    );
    runtime.switchSession('s_main');
    runtime.updateActiveSessionBinding(agentId: 'cedar');
    expect(restore(runtime, summary.id).ok, isFalse);
    expect(
      runtime
          .localOriginalAt(
            sessionId: 's_main',
            agentId: 'cedar',
            summaryId: summary.id,
            index: 0,
          )!
          .text,
      contains(hidden),
    );
    runtime.deleteMessage(summary.id);
    expect(stateFile.readAsStringSync(), isNot(contains(hidden)));
    runtime.messages.addAll([row(8), row(9), row(10)]);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    runtime.deleteSession('s_main');
    expect(stateFile.readAsStringSync(), isNot(contains('localCompaction')));
  });

  test('读不到可提交的状态时压缩和恢复均不发布，存储恢复后可重试', () {
    final runtime = openState(storage);
    addTearDown(runtime.dispose);
    runtime.messages.addAll(List.generate(6, row));
    runtime.flushDraftNow();
    final saved = File('${dir.path}/readable.json');
    void failDisk() {
      stateFile.renameSync(saved.path);
      Directory(stateFile.path).createSync();
    }

    void recoverDisk() {
      Directory(stateFile.path).deleteSync();
      saved.renameSync(stateFile.path);
    }

    failDisk();
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isFalse);
    expect(runtime.messages.first.text, contains(hidden));
    expect(saved.readAsStringSync(), isNot(contains('localCompaction')));
    recoverDisk();
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final id = runtime.messages.first.id;
    failDisk();
    expect(restore(runtime, id).ok, isFalse);
    expect(runtime.messages.first.localOriginalCount, 4);
    expect(saved.readAsStringSync(), contains(hidden));
    recoverDisk();
    expect(restore(runtime, id).ok, isTrue);
  });

  test('全量备份带原文，设置和单 Agent 排除；合并保留本机压缩或恢复的决定', () {
    final runtime = openState(storage);
    addTearDown(runtime.dispose);
    runtime.messages.addAll(List.generate(6, row));
    runtime.flushDraftNow();
    final before = storage.loadSync();
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final compacted = storage.loadSync();
    final backup = OxBackupService(readState: storage.loadForBackupExportSync);
    for (final scope in [
      OxBackupScope.settingsOnly,
      OxBackupScope.selectedAgent,
    ]) {
      expect(backup.exportJson(scope, agentId: 'ox'), isNot(contains(hidden)));
    }
    final raw = backup.exportJson(OxBackupScope.all);
    expect(raw, contains(hidden));
    final empty = OxBackupService(readState: () => {});
    expect(empty.preflight(raw).ok, isTrue);
    expect(empty.merge(raw)['chatMessages'], compacted['chatMessages']);
    final mergedOld = backup.merge(exportState(before));
    expect(mergedOld['chatMessages'], compacted['chatMessages']);
    final visible = OxBackupService(readState: () => before);
    expect(visible.merge(raw)['chatMessages'], before['chatMessages']);
    final savedFirst = runtime.messages.first;
    runtime.messages.addAll([row(6), row(7), row(8)]);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final newer = backup.exportJson(OxBackupScope.all);
    final merged = OxBackupService(readState: () => compacted).merge(newer);
    final mergedJson = exportState(merged);
    expect(empty.preflight(mergedJson).ok, isTrue);
    final cold = openState();
    addTearDown(cold.dispose);
    cold.refreshWorkflowSessions(merged);
    expect(cold.messages.where((r) => r.isLocalSummary).length, 1);
    expect(cold.messages.first.id, savedFirst.id);
    expect(cold.messages.map((m) => m.text).join(), isNot(contains(hidden)));
    final counts = cold.messages.first.localOriginalCount;
    expect(counts, 7);
    expect(restore(cold, savedFirst.id).ok, isTrue);
    expect(cold.messages.map((m) => m.id), List.generate(9, (n) => row(n).id));
    expect(cold.messages.length, 9);
    final wrong = jsonDecode(raw) as Map;
    wrong['data']['chatMessages']['s_main'][0]['localCompaction']['agent'] =
        'stranger';
    expect(empty.preflight(jsonEncode(wrong)).ok, isFalse);
    final foreign = jsonDecode(jsonEncode(compacted)) as Map<String, dynamic>;
    foreign['chatSessions'][0]['agentId'] = 'stranger';
    foreign['chatMessages']['s_main'][0]['localCompaction']['agent'] =
        'stranger';
    expect(
      backup.merge(exportState(foreign))['chatMessages'],
      storage.loadSync()['chatMessages'],
    );
  });

  test('导入摘要保持已有消息和本机后续回复的位置', () {
    final source = openState(storage);
    addTearDown(source.dispose);
    source.messages.addAll(List.generate(6, row));
    expect(source.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final snapshot = storage.loadSync();
    final local = jsonDecode(jsonEncode(snapshot)) as Map<String, dynamic>;
    local['chatMessages']['s_main'] = [row(4).toJson(), row(6).toJson()];
    final imported = OxBackupService(readState: () => local)
        .merge(exportState(snapshot));
    final runtime = openState();
    addTearDown(runtime.dispose);
    runtime.refreshWorkflowSessions(imported);
    expect(runtime.messages.map((m) => m.id), [
      source.messages.first.id,
      'paper_4',
      'paper_5',
      'paper_6',
    ]);
    expect(restore(runtime, source.messages.first.id).ok, isTrue);
    expect(
      runtime.messages.map((m) => m.id),
      List.generate(7, (n) => row(n).id),
    );
  });

  test(
    '生成期间导入扩展的摘要，保留进行中的回复对象和已提交原文',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final source = openState(storage);
      addTearDown(source.dispose);
      source.messages.addAll(List.generate(6, row));
      expect(source.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
      final before = storage.loadSync();
      source.messages.addAll([row(6), row(7)]);
      expect(source.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
      final archive = exportState(storage.loadSync());

      final runtime = openState()..refreshWorkflowSessions(before);
      addTearDown(runtime.dispose);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final request = server.first;
      final turn = runtime.sendLiveSse(
        endpoint: Uri.parse(
          'http://127.0.0.1:${server.port}/v1/chat/completions',
        ),
        headers: {},
        prompt: '补记',
      );
      final connection = await request.timeout(const Duration(seconds: 5));
      await connection.drain<void>();
      final reply = runtime.messages.last;
      final merged = OxBackupService(readState: () => before).merge(archive);
      runtime.refreshWorkflowSessions(merged);
      expect(runtime.messages.last, same(reply));
      expect(runtime.messages.first.localOriginalCount, 6);
      expect(runtime.messages.map((m) => m.id), isNot(contains('paper_4')));
      connection.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      connection.response.write(
        'data: {"choices":[{"delta":{"content":"已登记"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      );
      await connection.response.close();
      await turn;
      expect(reply.text, '已登记');
      expect(restore(runtime, runtime.messages.first.id).ok, isTrue);
      expect(
        runtime.messages.take(8).map((m) => m.id),
        List.generate(8, (n) => row(n).id),
      );
    }, _Loopback()),
  );

  testWidgets('压缩页查看逐条正文和附件、工具，确认才恢复；旧摘要给可读状态', (tester) async {
    final runtime = openState();
    addTearDown(runtime.dispose);
    runtime.messages.addAll(List.generate(7, row));
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: ContextGovernancePage(runtime: runtime),
        ),
      ),
    );
    Future<void> press(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    expect(find.textContaining('正文预计压至约'), findsOneWidget);
    expect(find.text('归档 2 条原文 · 保留最近 5 条消息'), findsOneWidget);
    final before = runtime.localCompactionPreview.historyTokens;
    await press('立即压缩上下文');
    final after = runtime.localCompactionPreview.historyTokens;
    expect(after, lessThan(before));
    expect(find.text('正文估算 $before → $after tok'), findsOneWidget);
    await press('查看压缩前原文');
    expect(find.textContaining(hidden), findsOneWidget);
    expect(find.text('附件 · 纸样.txt'), findsOneWidget);
    await press('下一条');
    expect(find.text('查看纸样 · 成功'), findsOneWidget);
    expect(runtime.messages.length, 6);
    expect(runtime.messages.first.localOriginalCount, 2);
    await press('恢复 2 条原文');
    expect(runtime.messages.length, 7);
    expect(find.text('查看压缩前原文'), findsNothing);
    expect(find.text('正文估算 $before → $after tok'), findsNothing);
    runtime.messages.insert(
      0,
      OxChatMessage(
        id: 'compact_100',
        isUser: false,
        text: '【结构化上下文压缩摘要 · 共收拢 2 条历史消息】',
      ),
    );
    runtime.highlightMessage('compact_100');
    await tester.pumpAndSettle();
    expect(find.text('旧版压缩摘要'), findsOneWidget);
    expect(find.text('这份摘要没有保存原文。'), findsOneWidget);
    expect(restore(runtime, 'compact_100').ok, isFalse);
    expect(tester.takeException(), isNull);
  });
}
