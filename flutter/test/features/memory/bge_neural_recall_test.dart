import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_bge_index.dart';
import 'package:orionekox/core/services/memory/ox_bge_tokenizer.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

void main() {
  final archive = Platform.environment['OX_BGE_TEST_ZIP'];
  late Directory dir;
  late OxMemoryStore store;
  late OxBgePackage package;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-embedding-');
    store = OxMemoryStore.withStateFile('${dir.path}/state.json', () => {});
    package = OxBgePackage('${File(store.markdownPath!).parent.path}/recall');
  });
  tearDown(() {
    store.dispose();
    dir.deleteSync(recursive: true);
  });

  void add(
    String agent,
    String id,
    String content, {
    OxMemoryLayer layer = OxMemoryLayer.l2,
  }) {
    store.upsert(
      OxMemoryRecord(
        id: id,
        agentId: agent,
        layer: layer,
        content: content,
        sourceSession: 'fixture',
      ),
    );
  }

  test('未安装时查询保留当前 Agent 的真实全文结果', () async {
    add('orchard', 'manual', 'lunar calibration manual');
    add('outside', 'other', 'another lunar manual');
    final found = await store.recall(
      'orchard',
      'lunar',
      model: OxBgePackage.model,
    );
    expect(found.hits.map((e) => e.id), ['manual']);
    expect(found.description, contains('全文检索'));
    expect(package.installed, isFalse);
  });

  test('固定中文 WordPiece 保留大小写、组合字符和标记边界', () {
    final tokenizer = OxBgeTokenizer(
      jsonEncode({
        'normalizer': {
          'clean_text': true,
          'handle_chinese_chars': true,
          'lowercase': false,
          'strip_accents': null,
        },
        'added_tokens': [
          {'content': '[MASK]', 'special': true},
        ],
        'model': {
          'type': 'WordPiece',
          'unk_token': '[UNK]',
          'max_input_chars_per_word': 100,
          'continuing_subword_prefix': '##',
          'vocab': {
            '[CLS]': 101,
            '[SEP]': 102,
            '[UNK]': 100,
            '[MASK]': 103,
            '中': 5,
            '词': 6,
            'cat': 7,
            '##s': 8,
            '，': 9,
          },
        },
      }),
    );
    expect(tokenizer.encode('中词，cats[MASK]CAT'), [
      101,
      5,
      6,
      9,
      7,
      8,
      103,
      100,
      102,
    ]);
    expect(tokenizer.encode('中词，cats', limit: 4), [101, 5, 6, 102]);
  });

  for (final bodyStarted in [false, true]) {
    test(
      '下载在${bodyStarted ? '响应途中' : '响应头之前'}停顿时可立即取消',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final waiting = Completer<void>();
        server.listen((request) async {
          if (bodyStarted) {
            request.response
              ..bufferOutput = false
              ..contentLength = OxBgePackage.files.first.bytes
              ..add([1]);
            await request.response.flush();
          } else {
            waiting.complete();
          }
        });
        final operation = OxBgeInstall();
        final route = _DownloadRoute(
          Uri.parse('http://127.0.0.1:${server.port}/model'),
        );
        final install = HttpOverrides.runWithHttpOverrides(
          () => package.install(
            operation: operation,
            progress: (_, _) {
              if (bodyStarted && !waiting.isCompleted) waiting.complete();
            },
          ),
          route,
        );
        final result = install.then<Object?>(
          (_) => null,
          onError: (Object e) => e,
        );
        try {
          await waiting.future.timeout(const Duration(seconds: 5));
          operation.cancel();
          final error = await result.timeout(const Duration(seconds: 2));
          expect(
            error,
            isA<FormatException>().having(
              (e) => e.message,
              '操作',
              contains('已取消安装'),
            ),
          );
          expect(package.installed, isFalse);
          expect(package.directory.listSync(), isEmpty);
        } finally {
          await server.close(force: true);
          await result;
        }
      },
      skip: archive == null
          ? 'Set OX_BGE_TEST_ZIP for CPU module checks.'
          : false,
    );
  }

  test(
    '导入时校验每个已声明文件的内容，失败保留正文与旧模型状态',
    () async {
      final zip = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'model_quantized.onnx',
            List<int>.filled(OxBgePackage.files.first.bytes, 1),
          ),
        );
      final bad = File('${dir.path}/changed.zip')
        ..writeAsBytesSync(ZipEncoder().encode(zip));
      add('garden', 'note', '树叶准备压成标本。');
      await expectLater(
        package.install(archivePath: bad.path),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            '原因',
            contains('SHA-256'),
          ),
        ),
      );
      expect(package.installed, isFalse);
      expect(store.recordsOf('garden').single.content, '树叶准备压成标本。');
      expect(package.directory.listSync(), isEmpty);
    },
    skip: archive == null
        ? 'Set OX_BGE_TEST_ZIP to enable CPU module tests.'
        : false,
  );

  test(
    '真实权重完成 CPU 检索、内容失效、按 Agent 隔离与重建恢复',
    () async {
      await package.install(archivePath: archive!);
      expect(package.installed, isTrue);
      final tokenizer = package.tokenizer();
      expect(tokenizer.encode('补办身份证要去哪里？'), [
        101,
        6133,
        1215,
        6716,
        819,
        6395,
        6206,
        1343,
        1525,
        7027,
        8043,
        102,
      ]);
      expect(tokenizer.encode('Hello, élan！ Á [MASK] 𠀀，层序。'), [
        101,
        100,
        117,
        100,
        8013,
        100,
        103,
        100,
        8024,
        2231,
        2415,
        511,
        102,
      ]);

      add('garden', 'orchid', '窗台上的蝴蝶兰每逢周日浇水。');
      add('garden', 'concert', '演出入场时出示纸质票。');
      add('outside', 'collision', '看音乐会用的是内部凭证。');
      for (var i = 0; i < 18; i++) {
        add('garden', 'jar$i', '玻璃罐样品编号 $i。');
      }
      final first = await store.recall(
        'garden',
        '看音乐会要出示什么凭证？',
        model: OxBgePackage.model,
      );
      expect(first.description, contains('512 维'));
      expect(first.hits.first.id, 'concert');
      expect(first.hits.first.similarity, greaterThan(.42));
      expect(first.hits.map((e) => e.id), isNot(contains('collision')));
      final db = sqlite3.open('${package.root}/embeddings.sqlite');
      addTearDown(db.close);
      final original = db
          .select("SELECT active FROM builds WHERE agent='garden'")
          .single['active'];
      late OxMemoryRecallJob job;
      job = OxMemoryRecallJob(
        onProgress: (done, total) {
          if (done == 4) job.cancel();
        },
      );
      await expectLater(
        store.recall(
          'garden',
          '',
          model: OxBgePackage.model,
          rebuild: true,
          job: job,
        ),
        throwsA(isA<OxMemoryStorageException>()),
      );
      final partial = db
          .select("SELECT active,pending FROM builds WHERE agent='garden'")
          .single;
      expect(partial['active'], original);
      expect(partial['pending'], isNotNull);
      final checked =
          db.select('SELECT count(*) AS n FROM vectors WHERE gen=?', [
                partial['pending'],
              ]).single['n']
              as int;
      expect(checked, inInclusiveRange(4, 19));
      store.dispose();
      store = OxMemoryStore.withStateFile('${dir.path}/state.json', () => {});
      final resumed = await store.recall(
        'garden',
        '看音乐会要出示什么凭证？',
        model: OxBgePackage.model,
      );
      expect(resumed.hits.first.id, 'concert');
      final live = db
          .select("SELECT active,pending FROM builds WHERE agent='garden'")
          .single;
      expect(live['active'], partial['pending']);
      expect(live['pending'], isNull);
      expect(
        db.select('SELECT count(*) AS n FROM vectors WHERE gen=?', [
          original,
        ]).single['n'],
        0,
      );
      final published = store
          .recordsOf('garden')
          .singleWhere((r) => r.id == 'concert');
      store.upsert(
        OxMemoryRecord(
          id: published.id,
          agentId: 'garden',
          layer: published.layer,
          content: '水箱下面垫着软木板。',
          sourceSession: 'fixture',
        ),
        replacing: published,
      );
      final changed = await store.recall(
        'garden',
        '看音乐会要出示什么凭证？',
        model: OxBgePackage.model,
      );
      expect(
        changed.hits.map((e) => e.snippet),
        isNot(contains('演出入场时出示纸质票。')),
      );
      expect(
        db
            .select("SELECT active FROM builds WHERE agent='garden'")
            .single['active'],
        isNot(live['active']),
      );
      final damaged = File('${package.directory.path}/tokenizer.json');
      damaged.writeAsBytesSync(List<int>.filled(damaged.lengthSync(), 0));
      final fallback = await store.recall(
        'garden',
        '玻璃罐',
        model: OxBgePackage.model,
      );
      expect(fallback.description, contains('SHA-256'));
      final health = await package.inspect(verifyFiles: true);
      expect(health.installed, isFalse);
      expect(health.problem, contains('SHA-256'));
      expect(fallback.hits.every((h) => h.similarity == null), isTrue);
      await package.install(archivePath: archive);
      expect(
        (await store.recall(
          'garden',
          '音乐会',
          model: OxBgePackage.model,
        )).description,
        contains('512 维'),
      );
    },
    skip: archive == null
        ? 'Set OX_BGE_TEST_ZIP to the verified model archive.'
        : false,
  );
  test(
    '正文在重建期间变化时保留原代，并隔离其他版本和维度',
    () async {
      await package.install(archivePath: archive!);
      final engine = OxBgeIndex();
      final rows = <OxBgeRow>[(id: 'stone', layer: 'L2', content: '石楠种在西墙旁。')];
      Future<void> run(bool current) async {
        await engine.search(
          package: package,
          agent: 'plants',
          rows: rows,
          query: '',
          rebuild: false,
          cancelled: () => false,
          sourceIsCurrent: () => current,
          progress: (_, _) {},
        );
      }

      await run(true);
      final db = sqlite3.open('${package.root}/embeddings.sqlite');
      addTearDown(db.close);
      Map state() => db
          .select(
            "SELECT active,pending FROM builds WHERE agent = 'plants' AND dim=512",
          )
          .single;
      final old = state()['active'];
      db.execute(
        "INSERT INTO builds (agent,model,dim,active,corpus) VALUES ('plants','other-model',384,'previous','previous')",
      );
      rows.add((id: 'fern', layer: 'L2', content: '蕨类放在漏光的棚子下面。'));
      await expectLater(run(false), throwsA(isA<OxMemoryStorageException>()));
      expect(state()['active'], old);
      final staged = state()['pending'];
      expect(staged, isNotNull);
      await run(true);
      expect(state()['active'], staged);
      expect(state()['pending'], isNull);
      expect(
        db.select('SELECT active FROM builds WHERE dim=384').single['active'],
        'previous',
      );
    },
    skip: archive == null
        ? 'Set OX_BGE_TEST_ZIP to check generation publication.'
        : false,
  );
}

class _DownloadRoute extends HttpOverrides {
  _DownloadRoute(this.uri);
  final Uri uri;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _LocalDownload(super.createHttpClient(context), uri);
}

class _LocalDownload implements HttpClient {
  _LocalDownload(this.client, this.uri);
  final HttpClient client;
  final Uri uri;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => client.getUrl(uri);
  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;
  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
