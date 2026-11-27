import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'memory_editor_finders.dart';

void main() {
  const note = OxMemoryRecord(
    id: 'library',
    agentId: 'ox',
    layer: OxMemoryLayer.l2,
    content: '书架初稿',
    sourceSession: '目录',
  );
  const origin = OxMemoryRecord(
    id: 'origin',
    agentId: 'ox',
    layer: OxMemoryLayer.l0,
    content: '月台原始记录',
    sourceSession: 's_platform',
    sourceTurnId: 'turn',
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
      tester.widget<TextField>(memoryEditorBody).controller!.text;

  testWidgets('核对期间再次更新仍保留草稿，加载后按最新正文和来源续写版本', (tester) async {
    app.memoryStore.upsert(note);
    await open(tester, note.content);
    await tester.enterText(memoryEditorBody, '纸上备忘');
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
    await tester.enterText(memoryEditorBody, '从再版续写');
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
    await tester.enterText(memoryEditorBody, '另存展厅笔记');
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
    await tester.enterText(memoryEditorBody, '放弃的草稿');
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

  testWidgets('L0 删除前逐层核对关联，取消保留草稿，确认只移除所示范围', (tester) async {
    final store = app.memoryStore;
    store.upsert(origin);
    final related = [
      for (final layer in [
        OxMemoryLayer.l1,
        OxMemoryLayer.l2,
        OxMemoryLayer.l3,
      ])
        origin.copyWith(
          id: layer.key,
          layer: layer,
          content: '检索关联 ${layer.key}',
        ),
    ];
    final others = [
      related[0].copyWith(
        id: 'session-only',
        sourceTurnId: '',
        content: '检索保留会话标注',
      ),
      related[1].copyWith(
        id: 'turn-only',
        sourceSession: '',
        content: '检索保留旧轮次标注',
      ),
      related[1].copyWith(
        id: 'other-session',
        sourceSession: 's_elsewhere',
        content: '检索保留其他会话',
      ),
      related[2].copyWith(agentId: 'orchard', content: '检索保留其他 Agent'),
      related[2].copyWith(
        id: 'imported',
        content: '检索保留导入记录',
        javaSource: OxJavaMemorySource('old', 'core.md', {'id': 'old'}),
      ),
    ];
    for (final row in [...related, ...others]) {
      store.upsert(row);
    }
    final file = File(store.markdownPath!);
    final before = file.readAsBytesSync();
    final revision = store.revision;
    await open(tester, origin.content, layer: 'L0 (1)');
    await tester.enterText(memoryEditorBody, '用户正在编辑的草稿');
    await tap(tester, '删除');
    expect(find.text('同一轮次的关联记忆 3 条'), findsOneWidget);
    expect(find.text('L1 1 条 · L2 1 条 · L3 1 条'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('确认删除记忆'), findsOneWidget);
    await tap(tester, '取消');
    expect(body(tester), '用户正在编辑的草稿');
    expect(file.readAsBytesSync(), before);
    expect(store.revision, revision);
    expect(store.search('ox', '检索关联'), hasLength(3));

    await tap(tester, '删除');
    await tap(tester, '一并删除关联记忆');
    final cold = reopen();
    addTearDown(cold.dispose);
    cold.rebuildIndex('ox');
    expect(cold.recordsOf('ox').map((r) => r.id).toSet(), {
      'session-only',
      'turn-only',
      'other-session',
      'imported',
    });
    expect(cold.search('ox', '检索关联'), isEmpty);
    expect(store.search('ox', '检索保留'), hasLength(4));
    expect(cold.recordsOf('orchard').single.toJson(), others[3].toJson());
    expect(store.revision, revision + 1);
  });

  testWidgets('关联正文在确认窗口内变化时保留草稿，重新核对可仅删除 L0', (tester) async {
    final store = app.memoryStore;
    final related = origin.copyWith(
      id: 'linked',
      layer: OxMemoryLayer.l2,
      content: '原来的关联正文',
    );
    store.upsert(origin);
    store.upsert(related);
    await open(tester, origin.content, layer: 'L0 (1)');
    await tester.enterText(memoryEditorBody, '尚未保存的草稿');
    await tap(tester, '删除');
    expect(find.text('同一轮次的关联记忆 1 条'), findsOneWidget);
    final updated = related.copyWith(content: '海港关联正文新版');
    other.upsert(updated, replacing: related);
    final file = File(store.markdownPath!);
    final before = file.readAsBytesSync();
    await tap(tester, '一并删除关联记忆');
    expect(file.readAsBytesSync(), before);
    expect(body(tester), '尚未保存的草稿');
    expect(find.text('关联记忆已更改。请重新核对删除范围。'), findsOneWidget);
    expect(store.search('ox', '海港关联').single.id, related.id);
    expect(store.search('ox', '月台原始').single.id, origin.id);

    await tap(tester, '删除');
    await tap(tester, '仅删除 L0');
    final cold = reopen();
    addTearDown(cold.dispose);
    expect(cold.recordsOf('ox').single.content, updated.content);
    expect(cold.search('ox', '海港关联').single.id, related.id);
    expect(cold.search('ox', '月台原始'), isEmpty);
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
      await tester.enterText(memoryEditorBody, '另一份校订');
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
    await tester.enterText(memoryEditorBody, '文库的手写草稿');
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
