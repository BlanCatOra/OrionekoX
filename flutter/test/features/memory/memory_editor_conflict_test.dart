import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

void main() {
  const note = OxMemoryRecord(
    id: 'library',
    agentId: 'ox',
    layer: OxMemoryLayer.l2,
    content: '书架初稿',
    sourceSession: '目录',
  );
  late Directory dir;
  late OxPersistenceService disk;
  late OxAppProviders app;
  late OxMemoryStore other;

  OxMemoryStore reopen() =>
      OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-memory-editor-');
    disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    app = OxAppProviders(persistence: disk);
    other = reopen();
  });
  tearDown(() {
    other.dispose();
    app.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    String content, {
    String? layer,
  }) async {
    await tester.pumpWidget(
      MaterialApp(home: MemoryWorkbenchPage(providers: app)),
    );
    await tester.pumpAndSettle();
    if (layer != null) await tap(tester, layer);
    await tap(tester, content);
  }

  String body(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField).first).controller!.text;

  testWidgets('核对期间再次更新仍保留草稿，加载后按最新正文和来源续写版本', (tester) async {
    app.memoryStore.upsert(note);
    await open(tester, note.content);
    await tester.enterText(find.byType(TextField).first, '纸上备忘');
    await tester.enterText(find.byType(TextField).last, '草稿的来源');
    await tap(tester, 'L3');
    other.upsert(
      note.copyWith(content: '书架新版', sourceSession: '展室甲'),
      replacing: note,
    );
    await tap(tester, '保存');
    expect(body(tester), '纸上备忘');
    expect(find.text('已保存的正文 · 第 2 版'), findsOneWidget);
    expect(find.text('来源标注 · 展室甲'), findsOneWidget);
    final second = other.recordsOf('ox').single;
    other.upsert(
      second.copyWith(content: '书架再版', sourceSession: '展室乙'),
      replacing: second,
    );
    await tap(tester, '加载最新');
    expect(body(tester), '纸上备忘');
    expect(find.text('已保存的正文 · 第 3 版'), findsOneWidget);
    expect(find.text('来源标注 · 展室乙'), findsOneWidget);
    await tap(tester, '加载最新');
    expect(body(tester), '书架再版');
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '展室乙',
    );
    expect(find.text('另存副本'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '从再版续写');
    await tap(tester, '保存');
    final saved = other.recordsForSharing('ox').single;
    expect(saved.id, note.id);
    expect(saved.layer, OxMemoryLayer.l2);
    expect(saved.sourceSession, '展室乙');
    expect(saved.history.map((v) => v.content), [note.content, '书架新版', '书架再版']);
    expect(saved.content, '从再版续写');
  });

  testWidgets('整理撤销时只另存用户选择的草稿，原来源、同标识的其他记录和整理回执各自保留', (tester) async {
    final store = app.memoryStore;
    for (var i = 0; i < 3; i++) {
      store.appendL0(
        agentId: 'ox',
        sourceSession: '展览',
        turnId: 'turn-$i',
        content: '周末参观展厅',
      );
    }
    final scanning = store.startDreaming('ox', store.dreamingReview('ox'));
    await tester.runAsync(
      () => store.scanDreaming('ox', scanning, active: () => true),
    );
    final review = store.dreamingReview('ox');
    final digest = review.pending.single.digest;
    store.decideDreaming('ox', review, digest, accept: true);
    final record = store.recordsOf('ox').singleWhere((row) => row.isLongTerm);
    final sibling = record.copyWith(layer: OxMemoryLayer.l3, content: '另一层的目录');
    final neighbour = record.copyWith(agentId: 'garden', content: '另一馆的目录');
    store.upsert(sibling);
    store.upsert(neighbour);
    await open(tester, record.content, layer: 'L2 (1)');
    await tester.enterText(find.byType(TextField).first, '另存展厅笔记');
    await tap(tester, 'L3');
    other.undoDreaming('ox', other.dreamingReview('ox'), digest);
    await tap(tester, '保存');
    expect(find.textContaining('已从 L2 移除'), findsOneWidget);
    expect(find.text('加载最新'), findsNothing);
    expect(body(tester), '另存展厅笔记');
    await tap(tester, '另存副本');
    final cold = reopen();
    addTearDown(cold.dispose);
    final copy = cold.search('ox', '展厅笔记').single;
    expect(copy.id, isNot(record.id));
    final saved = cold.resolveRecallHit('ox', copy)!;
    expect(saved.layer, OxMemoryLayer.l3);
    expect(saved.history, isEmpty);
    expect(cold.sourceOf('ox', saved)!.sourceTurnId, record.sourceTurnId);
    expect(cold.recordsForLink('ox', id: record.id, layer: 'L2'), isEmpty);
    expect(
      cold.recordsForLink('ox', id: record.id).single.toJson(),
      sibling.toJson(),
    );
    expect(cold.recordsOf('garden').single.toJson(), neighbour.toJson());
    expect(cold.dreamingReview('ox').confirmed, isEmpty);
  });

  testWidgets('大字窄窗中取消陈旧删除，已保存正文、草稿中的层级和来源都未写回', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 650);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    app.memoryStore.upsert(note);
    await open(tester, note.content);
    await tester.enterText(find.byType(TextField).first, '放弃的草稿');
    other.upsert(note.copyWith(content: '别处的最新正文'), replacing: note);
    final file = File(other.markdownPath!);
    final before = file.readAsBytesSync();
    await tap(tester, '删除');
    expect(body(tester), '放弃的草稿');
    expect(find.text('另存副本'), findsOneWidget);
    await tap(tester, '取消编辑');
    expect(file.readAsBytesSync(), before);
    expect(find.text('别处的最新正文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final legacy in [false, true]) {
    testWidgets(legacy ? '旧版导入记忆的副本独立记录来源和版本' : 'L0 副本不会让原会话的轮次变成多条来源', (
      tester,
    ) async {
      final record = legacy
          ? note.copyWith(
              sourceSession: '',
              sourceTurnId: 'old-turn',
              javaSource: OxJavaMemorySource('owner', 'memory.md', {
                'id': 'old-note',
                'version': 5,
              }),
            )
          : note.copyWith(
              layer: OxMemoryLayer.l0,
              sourceSession: 's_catalog',
              sourceTurnId: 'page',
            );
      app.memoryStore.upsert(record);
      await open(tester, record.content);
      await tester.enterText(find.byType(TextField).first, '另一份校订');
      other.upsert(record.copyWith(content: '原件后续校订'), replacing: record);
      await tap(tester, '保存');
      await tap(tester, '另存副本');
      final rows = other.recordsForSharing('ox');
      final copy = rows.singleWhere((row) => row.id != record.id);
      expect(copy.version, 1);
      expect(copy.javaSource, isNull);
      expect(copy.history, isEmpty);
      expect(copy.sourceTurnId, isEmpty);
      expect(copy.sourceSession, '手动录入');
      if (legacy) {
        expect(
          rows.singleWhere((row) => row.id == record.id).javaSource!.publicId,
          'old-note',
        );
      } else {
        expect(
          other.findL0('ox', 'page', sourceSession: 's_catalog')!.id,
          record.id,
        );
      }
    });
  }

  testWidgets('核对期间原 Agent 被归档，加载和另存仍只使用原归属', (tester) async {
    const owner = OxAgentSummary(id: 'folio', name: '文库');
    app.upsertAgent(owner);
    app.setAgent(owner.id);
    final opened = note.copyWith(agentId: owner.id);
    app.memoryStore.upsert(opened);
    await open(tester, opened.content);
    await tester.enterText(find.byType(TextField).first, '文库的手写草稿');
    other.upsert(opened.copyWith(content: '文库另一份正文'), replacing: opened);
    await tap(tester, '保存');
    app.setAgent('ox');
    await app.saveAgent(owner.copyWith(archived: true));
    await tester.pumpAndSettle();
    expect(find.text('保存到「文库」'), findsOneWidget);
    for (final label in ['加载最新', '另存副本']) {
      await tap(tester, label);
      expect(find.text('此 Agent 已不可用。'), findsOneWidget);
      expect(body(tester), '文库的手写草稿');
      expect(other.recordsForSharing('folio').single.content, '文库另一份正文');
      expect(other.recordsOf('ox'), isEmpty);
    }
  });

  testWidgets('保存不相关的更新时保持原文、未记录的会话和原消息标识', (tester) async {
    final old = note.copyWith(
      content: '档案全文\n',
      sourceSession: '',
      sourceTurnId: 'archive',
    );
    app.memoryStore.upsert(old);
    await open(tester, old.content);
    other.upsert(note.copyWith(id: 'another', content: '另一本档案'));
    await tap(tester, '保存');
    expect(find.text('编辑记忆'), findsNothing);
    final saved = other
        .recordsForSharing('ox')
        .singleWhere((row) => row.id == old.id);
    expect(saved.toJson(), old.toJson());
    expect(other.search('ox', '另一本档案').single.id, 'another');
  });
}
