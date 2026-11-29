import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:sqlite3/sqlite3.dart';

const _graphName = 'model_quantized.onnx';
const _tokenizerName = 'tokenizer.json';
const _note = '制作糖霜先把细糖粉过筛两遍。';
const _question = '调糖霜前糖粉需要怎么处理？';

void main() {
  final official = Platform.environment['OX_BGE_TEST_ZIP'];
  final custom = Platform.environment['OX_CUSTOM_BGE_TEST_ZIP'];

  test(
    '自定义模型在没有官方模型时可用，按 Agent 和图校验值建立独立索引',
    () async {
      final dir = Directory.systemTemp.createTempSync('ox-custom-bge-');
      addTearDown(() => dir.deleteSync(recursive: true));
      OxAppProviders open() => OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      final app = open();
      addTearDown(app.dispose);
      final store = app.memoryStore;
      final library = OxBgePackage(
        '${File(store.markdownPath!).parent.path}/recall',
      );

      final id = await library.installInWorker(
        archivePath: custom!,
        custom: true,
        operation: OxBgeInstall(),
        progress: (_, _) {},
      );
      expect(OxBgePackage.isCustomModel(id), isTrue);
      expect(library.installed, isFalse);
      expect(app.embeddingModel, OxLocalLsa.model);
      final metadata = (await library.listCustomModels()).single;
      expect(metadata.id, id);
      final package = OxBgePackage(library.root, modelId: id);
      await package.verifyForUse();

      void add(String agent, String id, String content) => store.upsert(
        OxMemoryRecord(
          id: id,
          agentId: agent,
          layer: OxMemoryLayer.l2,
          content: content,
        ),
      );

      add('baker', 'sugar', _note);
      add('baker', 'cup', '白瓷茶杯放在玻璃柜左侧。');
      add('guest', 'other', _note);
      app.setEmbeddingModel(id);
      Future<void> recall(String agent, String expectedId) async {
        final result = await store.recall(
          agent,
          _question,
          model: app.embeddingModel,
          compareBge: true,
        );
        expect(result.bgeProblem, isNull);
        expect(result.hits.first.id, expectedId);
        expect(
          result.comparison!.bgeCandidates.first.similarity,
          greaterThan(.62),
        );
      }

      await recall('baker', 'sugar');
      await recall('guest', 'other');
      expect(
        (await store.recall('baker', _question, model: id)).description,
        contains(metadata.name),
      );
      final restored = open()..restoreFromDisk();
      addTearDown(restored.dispose);
      expect(restored.embeddingModel, id);

      final graph = _extract(custom, _graphName);
      final zip = _archive(
        dir,
        _extract(custom, _tokenizerName),
        (BytesBuilder(copy: false)
              ..add(graph)
              ..add(_text(6, '第二个修订'))) // ModelProto.doc_string
            .takeBytes(),
      );
      final next = await library.installCustomArchive(zip);
      expect(next.id, isNot(id));
      expect(app.embeddingModel, id);
      app.setEmbeddingModel(next.id);
      await recall('baker', 'sugar');
      await library.install(archivePath: official!);
      await library.verifyForUse();
      app.setEmbeddingModel(OxBgePackage.model);
      await recall('baker', 'sugar');
      app.setEmbeddingModel(id);
      await recall('baker', 'sugar');

      final db = sqlite3.open('${library.root}/embeddings.sqlite');
      addTearDown(db.close);
      final keys = db.select('SELECT agent, model, active FROM builds');
      expect(keys, hasLength(4));
      expect(
        keys
            .where((row) => (row['model'] as String).contains(id))
            .map((row) => row['agent']),
        unorderedEquals(['baker', 'guest']),
      );
      expect(
        keys
            .where((row) => (row['model'] as String).contains(next.id))
            .single['agent'],
        'baker',
      );
      expect(
        keys
            .where(
              (row) => (row['model'] as String).contains(OxBgePackage.version),
            )
            .single['agent'],
        'baker',
      );
      expect(keys.map((row) => row['active']).toSet(), hasLength(4));

      final file = File('${package.directory.path}/$_graphName');
      final data = file.readAsBytesSync();
      data[data.length - 1] ^= 1;
      file.writeAsBytesSync(data, flush: true);
      final fallback = await store.recall(
        'baker',
        '糖霜',
        model: id,
        compareBge: true,
      );
      expect(fallback.bgeProblem, contains('SHA-256'));
      expect(fallback.hits.single.id, 'sugar');
      expect(fallback.comparison!.bgeCandidates, isEmpty);
      expect(app.embeddingModel, id);
      expect((await library.installCustomArchive(custom)).id, id);
      await recall('baker', 'sugar');
    },
    skip: official == null || custom == null
        ? '设置 OX_BGE_TEST_ZIP 和 OX_CUSTOM_BGE_TEST_ZIP。'
        : false,
  );

  test('拒绝路径、校验和、外部权重及无效的真实 CPU 输出，取消后清理暂存目录', () async {
    final dir = Directory.systemTemp.createTempSync('ox-bge-reject-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final library = OxBgePackage('${dir.path}/recall');
    final tokenizer = _extract(official!, _tokenizerName);
    final graph = _constantGraph();
    Future<void> reject(String path, String reason) async {
      await expectLater(
        library.installInWorker(
          archivePath: path,
          custom: true,
          operation: OxBgeInstall(),
          progress: (_, _) {},
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            '提示',
            contains(reason),
          ),
        ),
      );
      expect(await library.listCustomModels(), isEmpty);
      expect(Directory('${library.root}/models/custom').listSync(), isEmpty);
    }

    await reject(_archive(dir, tokenizer, graph, extra: '../outside'), '根目录');
    expect(File('${dir.path}/outside').existsSync(), isFalse);
    await reject(
      _archive(dir, tokenizer, graph, base: 'other'),
      'bge-small-zh-v1.5',
    );
    await reject(
      _archive(dir, tokenizer, graph, graphHash: 'a' * 64),
      'SHA-256',
    );
    await reject(
      _archive(dir, tokenizer, _constantGraph(external: true)),
      '权重写入图文件',
    );
    await reject(
      _archive(dir, tokenizer, _constantGraph(width: 511)),
      'CPU 推理失败',
    );
    await reject(
      _archive(dir, tokenizer, _constantGraph(first: double.nan)),
      '归一化校验',
    );
    await reject(_archive(dir, tokenizer, graph), '相同的句向量');
    final operation = OxBgeInstall();
    await expectLater(
      library.installCustomArchive(
        _archive(dir, tokenizer, graph),
        operation: operation,
        progress: (done, total) {
          if (done == total) operation.cancel();
        },
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '提示',
          contains('已取消安装'),
        ),
      ),
    );
    expect(Directory('${library.root}/models/custom').listSync(), isEmpty);
  }, skip: official == null ? '设置 OX_BGE_TEST_ZIP 以提供固定分词器。' : false);

  testWidgets('从向量模型页面启用自定义模型并切回官方模型', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-bge-selection-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..restoreFromDisk();
    addTearDown(app.dispose);
    final store = app.memoryStore;
    store.upsert(
      OxMemoryRecord(
        id: 'sugar',
        agentId: app.currentAgentId,
        layer: OxMemoryLayer.l2,
        content: _note,
      ),
    );
    final package = OxBgePackage(
      '${File(store.markdownPath!).parent.path}/recall',
    );
    final installed = await tester.runAsync(() async {
      await package.install(archivePath: official!);
      return package.installCustomArchive(custom!);
    });
    tester.view.physicalSize = const Size(850, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: MemoryWorkbenchPage(providers: app)),
    );
    await tester.tap(find.text('向量模型'));
    await tester.pumpAndSettle();

    Future<void> until(bool Function() ready) async {
      await tester.runAsync(() async {
        final wait = Stopwatch()..start();
        while (!ready()) {
          if (wait.elapsed > const Duration(seconds: 5)) fail('等待模型操作超时');
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text(OxBgePackage.model));
    await until(() => find.text(installed!.name).evaluate().isNotEmpty);
    expect(find.text('导入自定义模型 ZIP'), findsOneWidget);
    expect(app.embeddingModel, OxLocalLsa.model);
    await tester.tap(find.text(installed!.name));
    await until(() => app.embeddingModel == installed.id);

    await tester.tap(find.text(installed.name));
    await until(() => find.text('使用此模型').evaluate().isNotEmpty);
    await tester.tap(find.text('使用此模型'));
    await until(() => app.embeddingModel == OxBgePackage.model);
  }, skip: official == null || custom == null);
}

Uint8List _extract(String archive, String name) {
  final input = InputFileStream(archive);
  try {
    final header = ZipDirectory()
        .headers(input, verify: true)
        .firstWhere((entry) => entry.filename == name);
    final output = OutputMemoryStream();
    header.file!.decompress(output);
    return output.getBytes();
  } finally {
    input.closeSync();
  }
}

String _archive(
  Directory dir,
  Uint8List tokenizer,
  Uint8List graph, {
  String? graphHash,
  String? extra,
  String base = OxBgePackage.model,
}) {
  final manifest = jsonEncode({
    'schema': 1,
    'name': '本机检索模型',
    'base': base,
    'tokenizerRevision': OxBgePackage.tokenizerRevision,
    'graphFormat': 'onnx-int8',
    'dimension': 512,
    'maxTokens': 512,
    'pooling': 'cls',
    'files': {
      _graphName: {
        'bytes': graph.length,
        'sha256': graphHash ?? sha256.convert(graph).toString(),
      },
      _tokenizerName: {
        'bytes': tokenizer.length,
        'sha256': sha256.convert(tokenizer).toString(),
      },
    },
  });
  final archive = Archive()
    ..addFile(ArchiveFile.string('manifest.json', manifest))
    ..addFile(ArchiveFile.bytes(_graphName, graph))
    ..addFile(ArchiveFile.bytes(_tokenizerName, tokenizer));
  if (extra != null) archive.addFile(ArchiveFile.string(extra, 'unexpected'));
  return (File(
    '${dir.path}/sample.zip',
  )..writeAsBytesSync(ZipEncoder().encode(archive))).path;
}

/// 构造最小 ONNX 测试图，保留 BGE 输入并由 Identity 输出可控的常量。
Uint8List _constantGraph({
  int width = 512,
  double first = 1,
  bool external = false,
}) {
  List<int> valueInfo(String name, int type, List<List<int>> dimensions) => [
    ..._text(1, name),
    ..._message(
      2,
      _message(1, [
        ..._number(1, type),
        ..._message(2, [for (final dim in dimensions) ..._message(1, dim)]),
      ]),
    ),
  ];
  final data = ByteData(width * 4)..setFloat32(0, first, Endian.little);
  return Uint8List.fromList([
    ..._number(1, 8), // ModelProto.ir_version
    ..._message(8, _number(2, 13)), // ModelProto.opset_import
    ..._message(7, [
      // ModelProto.graph
      ..._message(1, [
        ..._text(1, 'values'),
        ..._text(2, 'sentence_embedding'),
        ..._text(4, 'Identity'),
      ]),
      ..._text(2, 'embedding_test'),
      ..._message(5, [
        // TensorProto initializer
        ..._number(1, 1),
        ..._number(1, width),
        ..._number(2, 1), // FLOAT
        ..._text(8, 'values'),
        ..._message(9, data.buffer.asUint8List()),
      ]),
      ..._message(5, [
        ..._number(1, 2),
        ..._number(2, 3), // INT8
        ..._text(8, 'int8_weights'),
        if (external) ...[
          ..._message(13, [..._text(1, 'location'), ..._text(2, '../outside')]),
          ..._number(14, 1),
        ] else
          ..._message(9, [1, 2]),
      ]),
      for (final name in ['input_ids', 'attention_mask', 'token_type_ids'])
        ..._message(
          11,
          valueInfo(name, 7, [_number(1, 1), _text(2, 'tokens')]),
        ),
      ..._message(
        12,
        valueInfo('sentence_embedding', 1, [_number(1, 1), _number(1, width)]),
      ),
    ]),
  ]);
}

List<int> _varint(int value) =>
    value < 128 ? [value] : [(value & 127) | 128, ..._varint(value >> 7)];
List<int> _number(int field, int value) => [
  ..._varint(field << 3),
  ..._varint(value),
];
List<int> _message(int field, List<int> bytes) => [
  ..._varint((field << 3) | 2),
  ..._varint(bytes.length),
  ...bytes,
];
List<int> _text(int field, String value) => _message(field, utf8.encode(value));
