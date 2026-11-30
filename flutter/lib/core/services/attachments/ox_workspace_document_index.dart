import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import '../chat_features/ox_search_text.dart';
import 'ox_attachment_bytes.dart';
import 'ox_document_extract.dart';
import 'ox_workspace_original_files.dart';
import 'ox_workspace_store.dart';

typedef OxWorkspaceDocumentSection = ({
  String location,
  String text,
  String? memberPath,
  int? page,
});

typedef OxWorkspaceDocumentPreview = ({
  List<OxWorkspaceDocumentSection> sections,
  bool partial,
  String? error,
});

typedef OxWorkspaceDocumentHit = ({
  OxWorkspaceFile file,
  int section,
  String location,
  String snippet,
});

typedef _Source = ({
  String key,
  String digest,
  String path,
  String name,
  int bytes,
  int modified,
  int changed,
  bool pdf,
});

typedef _Match = ({String key, int section, String location, String snippet});

/// 可从原件重建的全文索引。调用方提供本次查询可见的工作区文件。
final class OxWorkspaceDocumentIndex {
  OxWorkspaceDocumentIndex(this._originals);

  final OxWorkspaceOriginalFiles _originals;
  Future<void> _tail = Future.value();
  String get _dbPath => '${_originals.statePath}.workspace-search-v1.sqlite3';

  static bool supports(OxWorkspaceFile file) =>
      file.original?.imported == true &&
      (file.displayKind == OxWorkspaceFileKind.pdf ||
          OxDocumentExtract.supportsName(file.name));

  Future<void> prepare(OxWorkspaceFile file) async {
    if (supports(file)) await preview(file);
  }

  Future<OxWorkspaceDocumentPreview> preview(OxWorkspaceFile file) =>
      _serialize(() async {
        final source = await _source(file);
        if (source == null) return _unavailable('找不到原件，请重新导入。');
        final path = _dbPath;
        final cached = await compute(_read, (path: path, source: source));
        if (cached != null) return cached;
        final extract = await _extract(source);
        if (extract.error == null) {
          await compute(_write, (path: path, source: source, preview: extract));
        }
        return extract;
      });

  Future<List<OxWorkspaceDocumentHit>> search(
    List<OxWorkspaceFile> files,
    String query,
  ) => _serialize(() async {
    if (query.isEmpty || query.length > 512 || query.contains('\u0000')) {
      return [];
    }
    final byFile = <OxWorkspaceFile, _Source>{};
    for (final file in files) {
      final source = await _source(file);
      if (source != null) byFile[file] = source;
    }
    if (byFile.isEmpty) return [];
    final path = _dbPath;
    final sources = {for (final source in byFile.values) source.key: source};
    final ready = await compute(_indexed, (
      path: path,
      sources: sources.values.toList(),
    ));
    for (final source in sources.values) {
      if (ready.contains(source.key)) continue;
      final preview = await _extract(source);
      if (preview.error != null) continue;
      await compute(_write, (path: path, source: source, preview: preview));
      ready.add(source.key);
    }
    final matches = await compute(_matches, (
      path: path,
      keys: ready,
      query: query,
    ));
    final grouped = <String, List<OxWorkspaceFile>>{};
    for (final entry in byFile.entries) {
      (grouped[entry.value.key] ??= []).add(entry.key);
    }
    return [
      for (final match in matches)
        for (final file in grouped[match.key] ?? const <OxWorkspaceFile>[])
          (
            file: file,
            section: match.section,
            location: match.location,
            snippet: match.snippet,
          ),
    ];
  });

  Future<void> forget(OxWorkspaceOriginal source) => _serialize(() async {
    final path = _dbPath;
    if (!await File(path).exists()) return;
    await compute(_remove, (path: path, digest: source.sha256!));
  });

  Future<T> _serialize<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<_Source?> _source(OxWorkspaceFile file) async {
    if (!file.status.usable || !supports(file)) return null;
    final original = file.original!;
    try {
      final managed = await _originals.resolve(original);
      if (managed == null) return null;
      final stat = await managed.stat();
      final name = file.name;
      final suffix = name.toLowerCase().endsWith('.tar.gz')
          ? 'tar.gz'
          : name.split('.').last.toLowerCase();
      return (
        key: '${original.sha256}.$suffix',
        digest: original.sha256!,
        path: managed.path,
        name: name,
        bytes: stat.size,
        modified: stat.modified.microsecondsSinceEpoch,
        changed: stat.changed.microsecondsSinceEpoch,
        pdf: file.displayKind == OxWorkspaceFileKind.pdf,
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<OxWorkspaceDocumentPreview> _extract(_Source source) async {
    try {
      if (source.pdf) return await _pdfText(source);
      final document = await compute(_readArchive, source);
      return (
        sections: [
          for (final item in document.sections)
            (
              location: item.location,
              text: item.text,
              memberPath: item.memberPath,
              page: item.page,
            ),
        ],
        partial: document.partial,
        error: null,
      );
    } on FormatException catch (error) {
      return _unavailable(error.message);
    } on FileSystemException {
      return _unavailable('无法读取原件，请重新导入。');
    }
  }

  static OxExtractedDocument _readArchive(_Source source) =>
      OxDocumentExtract.read(
        path: source.path,
        name: source.name,
        expectedBytes: source.bytes,
        expectedSha: source.digest,
      );

  static T _database<T>(String path, T Function(Database) operation) {
    try {
      return _openDatabase(path, operation);
    } on SqliteException catch (error) {
      // SQLite 的 CORRUPT 和 NOTADB 只影响这份可重建索引。
      if (error.resultCode != 11 && error.resultCode != 26) rethrow;
      for (final file in [path, '$path-journal', '$path-wal', '$path-shm']) {
        if (FileSystemEntity.typeSync(file, followLinks: false) ==
            FileSystemEntityType.file) {
          File(file).deleteSync();
        }
      }
      return _openDatabase(path, operation);
    }
  }

  static T _openDatabase<T>(String path, T Function(Database) operation) {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA busy_timeout = 2000');
      db.execute('PRAGMA secure_delete = ON');
      db.execute('''
        CREATE TABLE IF NOT EXISTS documents (
          key TEXT PRIMARY KEY, digest TEXT NOT NULL, bytes INTEGER NOT NULL,
          modified INTEGER NOT NULL, changed INTEGER NOT NULL, partial INTEGER NOT NULL
        )
      ''');
      db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS sections USING fts5(
          document_key UNINDEXED, ordinal UNINDEXED, page UNINDEXED,
          location, member, text, tokenize='trigram'
        )
      ''');
      return operation(db);
    } finally {
      db.close();
    }
  }

  static Row? _version(Database db, _Source source) => db.select(
    'SELECT partial FROM documents WHERE key = ? AND bytes = ? AND modified = ? AND changed = ?',
    [source.key, source.bytes, source.modified, source.changed],
  ).firstOrNull;

  static Set<String> _indexed(({String path, List<_Source> sources}) input) =>
      _database(
        input.path,
        (db) => {
          for (final source in input.sources)
            if (_version(db, source) != null) source.key,
        },
      );

  static OxWorkspaceDocumentPreview? _read(
    ({String path, _Source source}) input,
  ) => _database(input.path, (db) {
    final source = input.source;
    final version = _version(db, source);
    if (version == null) return null;
    final rows = db.select(
      'SELECT location, member, page, text FROM sections WHERE document_key = ? ORDER BY ordinal',
      [source.key],
    );
    return (
      sections: [for (final row in rows) _section(row)],
      partial: version['partial'] == 1,
      error: null,
    );
  });

  static OxWorkspaceDocumentSection _section(Row row) => (
    location: row['location'] as String,
    memberPath: row['member'] as String?,
    page: row['page'] as int?,
    text: row['text'] as String,
  );

  static void _write(
    ({String path, _Source source, OxWorkspaceDocumentPreview preview}) input,
  ) => _database(input.path, (db) {
    final source = input.source;
    final preview = input.preview;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DELETE FROM sections WHERE document_key = ?', [source.key]);
      db.execute('INSERT OR REPLACE INTO documents VALUES (?, ?, ?, ?, ?, ?)', [
        source.key,
        source.digest,
        source.bytes,
        source.modified,
        source.changed,
        preview.partial ? 1 : 0,
      ]);
      final insert = db.prepare(
        'INSERT INTO sections VALUES (?, ?, ?, ?, ?, ?)',
      );
      try {
        for (final (ordinal, item) in preview.sections.indexed) {
          insert.execute([
            source.key,
            ordinal,
            item.page,
            item.location,
            item.memberPath,
            item.text,
          ]);
        }
      } finally {
        insert.close();
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  });

  static void _remove(({String path, String digest}) input) =>
      _database(input.path, (db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
            'DELETE FROM sections WHERE document_key IN (SELECT key FROM documents WHERE digest = ?)',
            [input.digest],
          );
          db.execute('DELETE FROM documents WHERE digest = ?', [input.digest]);
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
      });

  static List<_Match> _matches(
    ({String path, Set<String> keys, String query}) input,
  ) {
    final keys = input.keys;
    final query = input.query;
    if (keys.isEmpty) return [];
    final pattern = OxSearchText.literal(query);
    final phrase = '"${query.replaceAll('"', '""')}"';
    final short = query.runes.length < 3;
    final scope = keys.toList(growable: false);
    return _database(input.path, (db) {
      final found = <_Match>[];
      const limit = 240;
      for (
        var start = 0;
        start < scope.length && found.length < limit;
        start += 400
      ) {
        final batch = scope.skip(start).take(400).toList(growable: false);
        final slots = List.filled(batch.length, '?').join(',');
        final predicate = short
            ? '(instr(lower(text), lower(?)) > 0 OR instr(lower(member), lower(?)) > 0 OR instr(lower(location), lower(?)) > 0)'
            : 'sections MATCH ?';
        final rows = db.select(
          'SELECT document_key, ordinal, page, location, member, text FROM sections '
          'WHERE $predicate AND document_key IN ($slots) ORDER BY document_key, ordinal LIMIT ?',
          [
            if (short) ...[query, query, query] else phrase,
            ...batch,
            limit - found.length,
          ],
        );
        for (final row in rows) {
          final section = _section(row);
          final match = pattern.firstMatch(section.text);
          found.add((
            key: row['document_key'] as String,
            section: row['ordinal'] as int,
            location: sectionLocation(section),
            snippet: match != null
                ? OxSearchText.snippet(section.text, match)
                : '',
          ));
        }
      }
      return found;
    });
  }

  static String sectionLocation(OxWorkspaceDocumentSection section) {
    final member = section.memberPath;
    return member == null || member == section.location
        ? section.location
        : '$member · ${section.location}';
  }

  static OxWorkspaceDocumentPreview _unavailable(String error) =>
      (sections: const [], partial: false, error: error);

  static Future<OxWorkspaceDocumentPreview> _pdfText(_Source source) async {
    final digest = await readAttachmentDigest(
      path: source.path,
      expectedBytes: source.bytes,
      checkSize: (_) {},
    );
    if (digest != source.digest) {
      throw const FormatException('PDF 原件已更改，请重新导入。');
    }
    final (List<String>, bool) result;
    if (Platform.isAndroid) {
      const channel = MethodChannel('orionekox/file_picker');
      try {
        final data = await channel.invokeMapMethod<String, Object?>(
          'readWorkspacePdf',
          {'digest': source.digest, 'byteCount': source.bytes},
        );
        final pages = data?['pages'];
        if (pages is! List) return _unavailable('无法读取 PDF 正文。');
        result = (pages.cast<String>(), data?['partial'] == true);
      } on PlatformException catch (error) {
        return _unavailable(error.message ?? '无法读取 PDF 正文。');
      } on MissingPluginException {
        return _unavailable('当前设备暂无法提取 PDF 正文。');
      }
    } else if (Platform.isLinux) {
      try {
        result = await _readWithPoppler(source.path);
      } on ProcessException {
        return _unavailable('安装 Poppler 后可检索 PDF 正文。');
      }
    } else {
      return _unavailable('当前设备暂无法提取 PDF 正文。');
    }

    return (
      sections: [
        for (final (index, text) in result.$1.indexed)
          (
            location: '第 ${index + 1} 页',
            text: text.trim(),
            memberPath: null,
            page: index + 1,
          ),
      ],
      partial: result.$2,
      error: null,
    );
  }

  static Future<(List<String>, bool)> _readWithPoppler(String path) async {
    const maxPages = 512;
    const maxBytes = 2 * 1024 * 1024;
    final process = await Process.start('pdftotext', [
      '-enc',
      'UTF-8',
      '-layout',
      '-f',
      '1',
      '-l',
      '$maxPages',
      path,
      '-',
    ]);
    final stderr = process.stderr.drain<void>();
    var partial = false;
    final timer = Timer(const Duration(seconds: 20), () {
      partial = true;
      process.kill(ProcessSignal.sigkill);
    });
    final output = BytesBuilder(copy: false);
    try {
      await for (final chunk in process.stdout) {
        final remaining = maxBytes - output.length;
        if (chunk.length > remaining) {
          output.add(chunk.take(remaining).toList(growable: false));
          partial = true;
          process.kill(ProcessSignal.sigkill);
          break;
        }
        output.add(chunk);
      }
      final code = await process.exitCode;
      if (code != 0 && !partial) throw const FormatException('PDF 已加密或无法读取。');
      if (output.length == 0 && partial) {
        throw const FormatException('PDF 正文读取超时。');
      }
      final pages = utf8
          .decode(output.takeBytes(), allowMalformed: partial)
          .split('\f');
      if (pages.isNotEmpty && pages.last.isEmpty) pages.removeLast();
      return (pages, partial || pages.length == maxPages);
    } finally {
      timer.cancel();
      await stderr;
    }
  }
}
