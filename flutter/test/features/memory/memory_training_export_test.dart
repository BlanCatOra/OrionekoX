import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_training_export.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_training_export_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

const _picker = MethodChannel('orionekox/file_picker');

OxMemoryRecord _record(
  String id,
  String content, {
  OxMemoryLayer layer = OxMemoryLayer.l2,
  String owner = 'archive',
  String source = '',
  String turn = '',
  bool paused = false,
  OxJavaMemorySource? imported,
}) => OxMemoryRecord(
  agentId: owner,
  id: id,
  layer: layer,
  content: content,
  sourceSession: source,
  sourceTurnId: turn,
  recallPaused: paused,
  javaSource: imported,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('筛选当前 Agent 的正文与来源，已暂停的旧 L0 优先于会话投影', () {
    final store = OxMemoryStore();
    addTearDown(store.dispose);
    final note = _record('binding', '书脊用蓝布。');
    final core = _record('binding', '展品用暖光。', layer: OxMemoryLayer.l3);
    final sourceCopy = _record(
      'chat:scan:page',
      '一段完整对话',
      layer: OxMemoryLayer.l0,
      source: 's_scan',
      turn: 'page',
    );
    final activeCopy = sourceCopy.copyWith(
      id: 'chat:scan:part',
      sourceTurnId: 'part',
    );
    final imported = _record(
      'imported',
      '馆外展柜用冷光。',
      source: 's_legacy',
      turn: 'outdoor',
      imported: OxJavaMemorySource('museum', 'memory.md', {'id': 'note'}),
    );
    for (final row in [
      note,
      core,
      imported,
      _record(
        'l0_page',
        '同一来源已暂停',
        layer: OxMemoryLayer.l0,
        source: 's_scan',
        paused: true,
      ),
      _record(
        'deleted',
        '来源已删除',
        imported: OxJavaMemorySource('museum', 'memory.md', {
          'id': 'historic',
          'source_deleted': true,
        }),
      ),
      _record('missing', '来源已找不到', source: 's_missing', turn: 'old-turn'),
      _record('other', '其他 Agent 的正文', owner: 'library'),
    ]) {
      store.upsert(row);
    }
    List<OxMemoryRecord> read() => OxMemoryTrainingExport.readRecords(
      store: store,
      agentId: 'archive',
      conversationRecords: () => [
        sourceCopy,
        activeCopy,
        activeCopy.copyWith(agentId: 'library'),
      ],
      sourceCheck: (_) =>
          (record) => record.id != 'missing' && !record.hasImportedSource,
    );

    final excerpt = OxMemoryTrainingExcerpt(note, '蓝布');
    expect(
      read().map((row) => (row.layer, row.id)),
      unorderedEquals([
        (OxMemoryLayer.l2, 'binding'),
        (OxMemoryLayer.l3, 'binding'),
        (OxMemoryLayer.l2, 'imported'),
        (OxMemoryLayer.l0, activeCopy.id),
      ]),
    );
    expect(OxMemoryTrainingExport.containsExcerpts(read(), [excerpt]), isTrue);
    expect(OxMemoryTrainingExport.containsExcerpts([core], [excerpt]), isFalse);
    expect(
      OxMemoryTrainingExport.containsExcerpts(
        [note.copyWith(agentId: 'library')],
        [excerpt],
      ),
      isFalse,
    );
    store.upsert(note.copyWith(content: '书脊用灰布。'));
    expect(OxMemoryTrainingExport.containsExcerpts(read(), [excerpt]), isFalse);
  });

  test('Linux 文件保存使用预览字节，缺省 negative 按行省略', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final folder = await Directory.systemTemp.createTemp('ox-training-');
    addTearDown(() => folder.delete(recursive: true));
    final output = File('${folder.path}/samples.jsonl');
    await output.writeAsString('原内容');
    final first = _record('first', '卷名 "折页"\n编号 𠮷🧭');
    final second = _record('second', '相近正文\\目录');
    final a = OxMemoryTrainingExcerpt(first, first.content);
    final b = OxMemoryTrainingExcerpt(second, second.content);
    final document = OxMemoryTrainingExport([
      OxMemoryTrainingSample(anchor: ' 哪个卷名？ ', positive: a),
      OxMemoryTrainingSample(anchor: '另一个问法', positive: a, negative: b),
    ]);
    expect(document.lines.map(jsonDecode), [
      {'anchor': '哪个卷名？', 'positive': first.content},
      {
        'anchor': '另一个问法',
        'positive': first.content,
        'negative': second.content,
      },
    ]);
    expect(document.content, '${document.lines.join('\n')}\n');
    expect(
      () => OxMemoryTrainingExcerpt(first, '原文里没有的字'),
      throwsFormatException,
    );
    expect(
      () => OxMemoryTrainingSample(anchor: ' ', positive: a),
      throwsFormatException,
    );
    expect(
      () => OxMemoryTrainingSample(anchor: '问法', positive: a, negative: a),
      throwsFormatException,
    );
    expect(
      () => OxMemoryTrainingExport([
        OxMemoryTrainingSample(
          anchor: '问法',
          positive: a,
          negative: OxMemoryTrainingExcerpt(
            second.copyWith(agentId: 'library'),
            b.text,
          ),
        ),
      ]),
      throwsFormatException,
    );

    var choose = false;
    var writes = 0;
    messenger.setMockMethodCallHandler(_picker, (call) async {
      if (call.method == 'saveFile') {
        expect(
          call.arguments['suggestedName'],
          OxMemoryTrainingExport.filename,
        );
        return choose ? output.path : null;
      }
      expect(call.method, 'commitPreparedFile');
      expect(call.arguments['path'], output.path);
      await File(call.arguments['stagedPath'] as String).rename(output.path);
      writes++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_picker, null));
    expect(await document.save(), isFalse);
    expect(await output.readAsString(), '原内容');
    choose = true;
    expect(await document.save(), isTrue);
    expect(writes, 1);
    expect(await output.readAsBytes(), utf8.encode(document.content));
    expect(folder.listSync(), [isA<File>()]);
  });

  const positive = '馆内蓝印🧭\n题名「折页」';
  const body = '$positive\n附录不导出';
  const nearby = '目录索引：折页附录。';
  const question = '折页的馆内标记是什么？';
  late OxAppProviders providers;

  void setupRecords() {
    final folder = Directory.systemTemp.createTempSync('ox-training-page-');
    addTearDown(() => folder.deleteSync(recursive: true));
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${folder.path}/state.json'),
    );
    addTearDown(providers.dispose);
    providers.upsertAgent(const OxAgentSummary(id: 'archive', name: '档案间'));
    providers.upsertAgent(const OxAgentSummary(id: 'library', name: '图书室'));
    providers.setAgent('archive');
    for (final record in [
      _record('page', body, source: 'inventory'),
      _record('nearby', nearby, layer: OxMemoryLayer.l1),
      _record('paused', '暂停的正文', paused: true),
      _record('foreign', '另一位 Agent 的正文', owner: 'library'),
    ]) {
      providers.memoryStore.upsert(record);
    }
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final control = find.text(label);
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  Future<void> openExport(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => OxThemeScope(
          tokens: OxThemes.paperInkDark,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.35)),
            child: child!,
          ),
        ),
        home: MemoryWorkbenchPage(
          providers: providers,
          chatTitles: (_) => const {'inventory': '西廊清点'},
        ),
      ),
    );
    await tap(tester, '向量模型');
    await tap(tester, '导出训练样本');
    expect(find.byType(MemoryTrainingExportPage), findsOneWidget);
    expect(find.text('档案间'), findsOneWidget);
  }

  Future<void> sample(
    WidgetTester tester, {
    required String anchor,
    bool excerpt = false,
    bool negative = false,
  }) async {
    final input = find.byType(EditableText);
    await tester.enterText(input, anchor);
    await tap(tester, '正确片段');
    expect(find.text('另一位 Agent 的正文'), findsNothing);
    expect(find.text('暂停的正文'), findsNothing);
    await tap(tester, 'L2');
    await tester.enterText(input, '西廊清点');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    await tap(tester, body);
    if (excerpt) {
      final state = tester.state<EditableTextState>(
        find.descendant(
          of: find.byWidgetPredicate(
            (widget) => widget is SelectableText && widget.data == body,
          ),
          matching: find.byType(EditableText),
        ),
      );
      state.userUpdateTextEditingValue(
        state.textEditingValue.copyWith(
          selection: const TextSelection(
            baseOffset: 0,
            extentOffset: positive.length,
          ),
        ),
        SelectionChangedCause.drag,
      );
      await tester.pumpAndSettle();
      await tap(tester, '使用选中片段');
    } else {
      await tap(tester, '使用整条');
    }
    if (negative) {
      await tap(tester, '易混淆片段（可选）');
      await tap(tester, nearby);
      await tap(tester, '使用整条');
    }
    await tap(tester, '添加样本');
  }

  testWidgets('窄屏从向量模型选择局部原文和整条，逐行预览与 Android 保存字节一致', (tester) async {
    setupRecords();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var accepted = false;
    final writes = <MethodCall>[];
    messenger.setMockMethodCallHandler(_picker, (call) async {
      writes.add(call);
      return accepted;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_picker, null));

    await openExport(tester);
    await sample(tester, anchor: question, excerpt: true, negative: true);
    await sample(tester, anchor: '有哪两行内容？');
    await tap(tester, '预览 JSONL');
    expect(writes, isEmpty);
    final first = jsonEncode({
      'anchor': question,
      'positive': positive,
      'negative': nearby,
    });
    final second = jsonEncode({'anchor': '有哪两行内容？', 'positive': body});
    for (final line in [first, second]) {
      final raw = find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == line,
      );
      await tester.ensureVisible(raw);
      expect(raw, findsOneWidget);
    }
    await tap(tester, '保存 JSONL');
    expect(find.text('保存 JSONL'), findsOneWidget);
    expect(find.text('已保存训练样本'), findsNothing);
    accepted = true;
    await tap(tester, '保存 JSONL');
    expect(find.text('已保存训练样本'), findsOneWidget);
    expect(writes, hasLength(2));
    for (final call in writes) {
      expect(call.method, 'saveWorkspaceText');
      expect(call.arguments['name'], 'orionekox-memory-training.jsonl');
      expect(call.arguments['bytes'], utf8.encode('$first\n$second\n'));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览后正文修订或记忆库切换会拦截选择保存位置', (tester) async {
    setupRecords();
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_picker, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_picker, null));

    await openExport(tester);
    await sample(tester, anchor: question);
    await tap(tester, '预览 JSONL');
    providers.memoryStore.upsert(
      _record('page', '馆内标记采用绿色。', source: 'inventory'),
    );
    await tap(tester, '保存 JSONL');
    expect(find.text('所选记忆的正文或来源已更改，请重新选择片段。'), findsOneWidget);
    expect(calls, isEmpty);
    providers.setAgent('library');
    await tester.pumpAndSettle();
    expect(find.text('当前记忆库已切换，请重新打开训练样本。'), findsOneWidget);
    expect(find.text('保存 JSONL'), findsNothing);
    expect(calls, isEmpty);
  });
}
