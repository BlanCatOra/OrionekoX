import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ox_cpu_embedding/ox_cpu_embedding.dart';
import 'package:sqlite3/sqlite3.dart';

import 'ox_bge_package.dart';
import 'ox_bge_tokenizer.dart';
import 'ox_memory_markdown_file.dart';

typedef OxBgeRow = ({String id, String layer, String content});

class OxBgeIndex {
  String? _fingerprint;

  Future<List<({int row, double similarity})>> search({
    required OxBgePackage package,
    required String agent,
    required List<OxBgeRow> rows,
    required String query,
    required bool rebuild,
    required bool Function() cancelled,
    required bool Function() sourceIsCurrent,
    required void Function(int, int) progress,
  }) async {
    final runtime = OxCpuEmbeddingSession.runtimeVersion;
    if (runtime == null) throw const FormatException('未安装兼容的 ONNX Runtime CPU');
    if (!package.installed) throw const FormatException('模型未安装或文件不完整');
    final fileVersions = [
      for (final spec in OxBgePackage.files)
        File('${package.directory.path}/${spec.name}').statSync(),
    ];
    final stamp = jsonEncode([
      package.directory.path,
      for (final stat in fileVersions)
        [
          stat.size,
          stat.changed.microsecondsSinceEpoch,
          stat.modified.microsecondsSinceEpoch,
        ],
    ]);
    if (_fingerprint != stamp || rebuild) {
      package.verify();
      _fingerprint = stamp;
    }
    const dimension = OxBgePackage.dimension;
    final model = 'onnx-cpu/$runtime/${OxBgePackage.version}/cls512-query-zh-1';
    final library = [agent, model, dimension];
    final hashes = [
      for (final row in rows)
        sha256.convert(utf8.encode(row.content)).toString(),
    ];
    final corpus = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              for (var i = 0; i < rows.length; i++)
                [rows[i].layer, rows[i].id, hashes[i]],
            ]),
          ),
        )
        .toString();
    final db = sqlite3.open('${package.root}/embeddings.sqlite');
    OxCpuEmbeddingSession? session;
    OxBgeTokenizer? tokenizer;
    Float32List embed(String value) {
      final ids = (tokenizer ??= package.tokenizer()).encode(value);
      final vector = (session ??= package.open()).embed(ids);
      final norm = vector.fold(0.0, (sum, v) => sum + v * v);
      if (!norm.isFinite || (norm - 1).abs() > .001) {
        throw const FormatException('模型输出未通过归一化校验');
      }
      return vector;
    }

    try {
      db.execute('PRAGMA busy_timeout=3000');
      db.execute(
        'CREATE TABLE IF NOT EXISTS builds(agent TEXT,model TEXT,dim INTEGER,active TEXT,corpus TEXT,pending TEXT,target TEXT,full INTEGER NOT NULL DEFAULT 0,PRIMARY KEY(agent,model,dim))',
      );
      db.execute(
        'CREATE TABLE IF NOT EXISTS vectors(agent TEXT,model TEXT,dim INTEGER,gen TEXT,layer TEXT,id TEXT,hash TEXT,vec BLOB NOT NULL,PRIMARY KEY(agent,model,dim,gen,layer,id))',
      );
      const owner = 'agent=? AND model=? AND dim=?';
      db.execute('BEGIN IMMEDIATE');
      late Row state;
      late String gen;
      late bool indexing;
      try {
        db.execute(
          'INSERT OR IGNORE INTO builds(agent,model,dim) VALUES(?,?,?)',
          library,
        );
        state = db.select('SELECT * FROM builds WHERE $owner', library).single;
        indexing =
            rebuild || state['corpus'] != corpus || state['target'] == corpus;
        if (indexing &&
            (state['target'] != corpus || (rebuild && state['full'] != 1))) {
          db.execute(
            'UPDATE builds SET pending=lower(hex(randomblob(16))),target=?,full=? WHERE $owner',
            [corpus, rebuild ? 1 : 0, ...library],
          );
          state = db
              .select('SELECT * FROM builds WHERE $owner', library)
              .single;
        }
        gen = (indexing ? state['pending'] : state['active']) as String;
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }

      final vectors = <Float32List>[];
      for (var i = 0; i < rows.length; i++) {
        if (cancelled()) {
          throw const OxMemoryStorageException('已暂停重建，完成的记忆可在下次继续使用。');
        }
        final row = rows[i];
        final key = [row.layer, row.id, hashes[i]];
        final clauses =
            'SELECT vec FROM vectors WHERE $owner AND gen=? AND layer=? AND id=? AND hash=?';
        Uint8List? read(String? generation) {
          if (generation == null) return null;
          final result = db.select(clauses, [...library, generation, ...key]);
          final data = result.isEmpty ? null : result.first['vec'];
          return data is Uint8List && data.length == dimension * 4
              ? data
              : null;
        }

        var data = read(gen);
        if (data == null) {
          if (!indexing) throw const FormatException('向量索引不完整，请重建索引');
          data = state['full'] == 0 ? read(state['active'] as String?) : null;
          data ??= embed(row.content).buffer.asUint8List();
          db.execute(
            'INSERT OR REPLACE INTO vectors(agent,model,dim,gen,layer,id,hash,vec) VALUES(?,?,?,?,?,?,?,?)',
            [...library, gen, ...key, data],
          );
        }
        vectors.add(Float32List.view(Uint8List.fromList(data).buffer));
        if (indexing && ((i + 1) % 4 == 0 || i + 1 == rows.length)) {
          progress(i + 1, rows.length);
          await Future<void>.delayed(Duration.zero);
        }
      }
      if (cancelled()) {
        throw const OxMemoryStorageException('已暂停重建，完成的记忆可在下次继续使用。');
      }
      if (indexing) {
        if (!sourceIsCurrent()) {
          throw const OxMemoryStorageException('索引建立期间记忆正文已更新，请重试。');
        }
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
            'UPDATE builds SET active=pending,corpus=target,pending=NULL,target=NULL,full=0 WHERE $owner AND pending=?',
            [...library, gen],
          );
          final published = db
              .select('SELECT active FROM builds WHERE $owner', library)
              .single['active'];
          if (published != gen) {
            throw const OxMemoryStorageException('另一处已开始重建此索引，请重试。');
          }
          db.execute(
            'DELETE FROM vectors WHERE $owner AND gen<>? AND gen<>COALESCE((SELECT pending FROM builds WHERE $owner),?)',
            [...library, gen, ...library, gen],
          );
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
      }
      if (query.isEmpty || vectors.isEmpty) return [];
      final queryVector = embed('${OxBgePackage.queryInstruction}$query');
      final hits = <({int row, double similarity})>[];
      for (var i = 0; i < vectors.length; i++) {
        var similarity = 0.0;
        final v = vectors[i];
        for (var j = 0; j < dimension; j++) {
          similarity += v[j] * queryVector[j];
        }
        if (similarity.isFinite) {
          hits.add((row: i, similarity: similarity.clamp(-1.0, 1.0)));
        }
      }
      hits.sort((a, b) {
        final score = b.similarity.compareTo(a.similarity);
        return score == 0 ? a.row.compareTo(b.row) : score;
      });
      return hits;
    } finally {
      session?.close();
      db.close();
    }
  }
}
