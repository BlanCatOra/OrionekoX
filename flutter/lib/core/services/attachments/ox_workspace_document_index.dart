import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier, compute;
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import '../chat_features/ox_search_text.dart';
import 'ox_attachment_bytes.dart';
import 'ox_document_extract.dart';
import 'ox_workspace_audio_media.dart';
import 'ox_workspace_audio_transcription.dart';
import 'ox_workspace_ocr.dart';
import 'ox_workspace_original_files.dart';
import 'ox_workspace_store.dart';

part 'ox_workspace_audio_index.dart';
part 'ox_workspace_video_index.dart';

typedef OxWorkspaceAudioRange = ({int startMs, int endMs});

typedef OxWorkspaceDocumentSection = ({
  String location,
  String text,
  String? memberPath,
  int? page,
  OxWorkspaceOcrPage? ocr,
  OxWorkspaceAudioRange? audio,
  int? subtitleTrackId,
});

final class OxWorkspaceDocumentPreview {
  const OxWorkspaceDocumentPreview({
    this.sections = const [],
    this.partial = false,
    this.error,
    this.ocrPageCount,
    this.sourceTextPartial = false,
    this.audio,
    this.video,
  });

  final List<OxWorkspaceDocumentSection> sections;
  final bool partial, sourceTextPartial;
  final String? error;
  final int? ocrPageCount;
  final OxWorkspaceAudioIndexProgress? audio;
  final OxWorkspaceVideoInfo? video;
}

typedef OxWorkspaceDocumentHit = ({
  OxWorkspaceFile file,
  int section,
  int? page,
  int? sourcePage,
  String? memberPath,
  bool hasText,
  int? audioStartMs,
  int? subtitleTrackId,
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
  bool image,
  bool audio,
  bool video,
});

typedef _Match = ({
  String key,
  int section,
  int? page,
  String? memberPath,
  bool hasText,
  int? audioStartMs,
  int? subtitleTrackId,
  String location,
  String snippet,
});

/// 可从原件重建的全文索引。调用方提供本次查询可见的工作区文件。
final class OxWorkspaceDocumentIndex extends ChangeNotifier {
  OxWorkspaceDocumentIndex(this._originals);

  final OxWorkspaceOriginalFiles _originals;
  Future<void> _tail = Future.value();
  bool _disposed = false;
  _AudioJob? _audioJob;
  final _transcriptRevisions = <String, int>{};
  static const _ocrBatch = 4;
  String get _dbPath => '${_originals.statePath}.workspace-search-v1.sqlite3';

  static bool supports(OxWorkspaceFile file) =>
      file.original?.imported == true &&
      (file.displayKind == OxWorkspaceFileKind.pdf ||
          file.displayKind == OxWorkspaceFileKind.image ||
          file.displayKind == OxWorkspaceFileKind.audio ||
          file.displayKind == OxWorkspaceFileKind.video ||
          OxDocumentExtract.supportsName(file.name));

  int transcriptRevision(OxWorkspaceFile file) =>
      file.displayKind.isTimedMedia && file.original?.imported == true
      ? _transcriptRevisions[_audioKey(file)] ?? 0
      : 0;

  void _expireTranscript(OxWorkspaceFile file) {
    if (file.displayKind.isTimedMedia && file.original?.imported == true) {
      final key = _audioKey(file);
      _transcriptRevisions.update(key, (value) => value + 1, ifAbsent: () => 1);
    }
  }

  Future<void> prepare(OxWorkspaceFile file) async {
    if (file.displayKind != OxWorkspaceFileKind.audio && supports(file)) {
      await preview(file);
    }
  }

  Future<OxWorkspaceDocumentPreview> preview(OxWorkspaceFile file) =>
      _serialize(() async {
        final source = await _source(file);
        if (source == null) return _unavailable('找不到原件，请重新导入。');
        final path = _dbPath;
        final cached = await compute(_read, (path: path, source: source));
        if (cached != null) return cached;
        final extract = await _extract(source);
        if (extract.error == null && !source.audio) {
          await compute(_write, (path: path, source: source, preview: extract));
        }
        return extract;
      });

  static Set<int> _indexedPdfPages(OxWorkspaceDocumentPreview preview) => {
    for (final section in preview.sections)
      if (section.page case final page?
          when section.ocr != null || section.text.isNotEmpty)
        page,
  };

  static int pendingOcrPages(OxWorkspaceDocumentPreview preview) {
    final count = preview.ocrPageCount;
    if (count == null) return 0;
    return count -
        _indexedPdfPages(preview).where((page) => page <= count).length;
  }

  Future<OxWorkspaceDocumentPreview> continueOcr(OxWorkspaceFile file) =>
      _serialize(() async {
        final source = await _source(file);
        if (source == null || !source.pdf) {
          throw const FormatException('请重新打开 PDF 原件。');
        }
        final path = _dbPath;
        final previous = await compute(_read, (path: path, source: source));
        if (previous == null) throw const FormatException('请重新打开 PDF 后识别正文。');
        if (pendingOcrPages(previous) == 0) return previous;
        final indexed = _indexedPdfPages(previous);
        final pages = <int>[];
        for (
          var page = 1;
          page <= previous.ocrPageCount! && pages.length < _ocrBatch;
          page++
        ) {
          if (!indexed.contains(page)) pages.add(page);
        }
        await _verifySource(source);
        final result = await _scanOcr(source, pages: pages);
        if (result.pages.isEmpty) throw const FormatException('未能识别这批页面，请重试。');
        final preview = _mergePdfOcr(previous, result);
        await compute(_write, (path: path, source: source, preview: preview));
        _notifyIndexed();
        return preview;
      });

  Future<Uint8List> renderPdfPage(OxWorkspaceFile file, int page) async {
    final source = await _source(file);
    if (source == null || !source.pdf || page <= 0) {
      throw const FormatException('无法打开这页原件。');
    }
    await _verifySource(source);
    return OxWorkspaceOcr.renderPdfPage(
      path: source.path,
      digest: source.digest,
      byteCount: source.bytes,
      page: page,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _audioJob?.cancel();
    super.dispose();
  }

  void _notifyIndexed() {
    if (!_disposed) notifyListeners();
  }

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
      if (ready.contains(source.key) || source.audio) continue;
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
            page: file.displayKind == OxWorkspaceFileKind.pdf
                ? match.page
                : null,
            sourcePage: match.page,
            memberPath: match.memberPath,
            hasText: match.hasText,
            audioStartMs: match.audioStartMs,
            subtitleTrackId: match.subtitleTrackId,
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
      final suffix =
          OxWorkspaceFileKind.archiveSuffix(name) ??
          name.split('.').last.toLowerCase();
      final audio = file.displayKind == OxWorkspaceFileKind.audio;
      final video = file.displayKind == OxWorkspaceFileKind.video;
      return (
        key: audio || video ? _audioKey(file) : '${original.sha256}.$suffix',
        digest: original.sha256!,
        path: managed.path,
        name: name,
        bytes: stat.size,
        modified: stat.modified.microsecondsSinceEpoch,
        changed: stat.changed.microsecondsSinceEpoch,
        pdf: file.displayKind == OxWorkspaceFileKind.pdf,
        image: file.displayKind == OxWorkspaceFileKind.image,
        audio: audio,
        video: video,
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<OxWorkspaceDocumentPreview> _extract(_Source source) async {
    try {
      if (source.video) {
        await _verifySource(source);
        return await _readVideo(source);
      }
      if (source.audio) {
        await _verifySource(source);
        final durationMs = await _audioMedia(source).durationMs();
        return OxWorkspaceDocumentPreview(
          audio: OxWorkspaceAudioIndexProgress(durationMs: durationMs),
        );
      }
      if (source.pdf || source.image) {
        await _verifySource(source);
        return source.pdf ? await _readPdf(source) : await _readImage(source);
      }
      final document = await compute(_readDocument, source);
      return OxWorkspaceDocumentPreview(
        sections: [
          for (final item in document.sections)
            (
              location: item.location,
              text: item.text,
              memberPath: item.memberPath,
              page: item.page,
              ocr: null,
              audio: null,
              subtitleTrackId: null,
            ),
        ],
        partial: document.partial,
      );
    } on FormatException catch (error) {
      return _unavailable(error.message);
    } on FileSystemException {
      return _unavailable('无法读取原件，请重新导入。');
    }
  }

  static OxExtractedDocument _readDocument(_Source source) =>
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
      _prepareSchema(db);
      return operation(db);
    } finally {
      db.close();
    }
  }

  static void _prepareSchema(Database db) {
    const schemaVersion = 7;
    int version() =>
        db.select('PRAGMA user_version').single['user_version'] as int;
    if (version() >= schemaVersion) return;
    db.execute('BEGIN IMMEDIATE');
    try {
      final current = version();
      if (current >= schemaVersion) {
        db.execute('COMMIT');
        return;
      }
      if (current < 2) {
        db.execute('ALTER TABLE documents ADD COLUMN ocr_page_count INTEGER');
        db.execute(
          'ALTER TABLE documents ADD COLUMN text_partial INTEGER NOT NULL DEFAULT 0',
        );
        db.execute('''
          CREATE TABLE IF NOT EXISTS ocr_pages (
            document_key TEXT NOT NULL, ordinal INTEGER NOT NULL, content TEXT NOT NULL,
            PRIMARY KEY (document_key, ordinal)
          )
        ''');
        db.execute("DELETE FROM sections WHERE document_key LIKE '%.pdf'");
        db.execute("DELETE FROM documents WHERE key LIKE '%.pdf'");
      }
      if (current < 3) {
        _createAudioTables(db);
      }
      if (current < 4) {
        _createVideoTables(db);
      }
      if (current < 6) {
        // 补读旧索引只收录名称的压缩包成员。
        final suffixes = OxWorkspaceFileKind.archiveSuffixes
            .map((suffix) => '.$suffix')
            .toList(growable: false);
        final archiveKeys = suffixes.map((_) => 'digest || ?').join(', ');
        final oldArchives = 'key IN ($archiveKeys)';
        db.execute(
          'DELETE FROM sections WHERE document_key IN '
          '(SELECT key FROM documents WHERE $oldArchives)',
          suffixes,
        );
        db.execute('DELETE FROM documents WHERE $oldArchives', suffixes);
      } else {
        // 只重建含旧版 Office 成员的归档索引。
        const legacyArchives =
            'SELECT document_key FROM sections WHERE '
            "substr(lower(member), -4) IN ('.doc', '.ppt', '.xls')";
        db.execute('DELETE FROM documents WHERE key IN ($legacyArchives)');
        db.execute('DELETE FROM sections WHERE document_key IN ($legacyArchives)');
      }
      db.execute('PRAGMA user_version = $schemaVersion');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  static Row? _version(Database db, _Source source) => db.select(
    'SELECT partial, ocr_page_count, text_partial FROM documents '
    'WHERE key = ? AND bytes = ? AND modified = ? AND changed = ?',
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
      'SELECT s.location, s.member, s.page, s.text, ocr_pages.content AS ocr, '
      'audio_sections.start_ms, audio_sections.end_ms, audio_sections.track_id '
      'FROM sections AS s LEFT JOIN ocr_pages ON ocr_pages.document_key = s.document_key '
      'AND ocr_pages.ordinal = s.ordinal LEFT JOIN audio_sections '
      'ON audio_sections.document_key = s.document_key AND audio_sections.ordinal = s.ordinal '
      'WHERE s.document_key = ? ORDER BY s.ordinal',
      [source.key],
    );
    final video = source.video ? _readVideoInfo(db, source.key) : null;
    if (source.video && video == null) return null;
    return OxWorkspaceDocumentPreview(
      sections: [
        for (final row in rows)
          _section(
            row,
            row['ocr'] is String
                ? OxWorkspaceOcrPage.read(jsonDecode(row['ocr'] as String))
                : null,
            switch ((row['start_ms'], row['end_ms'])) {
              (final int start, final int end) => (startMs: start, endMs: end),
              _ => null,
            },
          ),
      ],
      partial: version['partial'] == 1,
      ocrPageCount: version['ocr_page_count'] as int?,
      sourceTextPartial: version['text_partial'] == 1,
      audio: source.audio || video != null
          ? _readAudioProgress(db, source.key) ?? _unstartedVideoSpeech(video)
          : null,
      video: video,
    );
  });

  static OxWorkspaceDocumentSection _section(
    Row row, [
    OxWorkspaceOcrPage? ocr,
    OxWorkspaceAudioRange? audio,
  ]) => (
    location: row['location'] as String,
    memberPath: row['member'] as String?,
    page: row['page'] as int?,
    text: row['text'] as String,
    ocr: ocr,
    audio: audio,
    subtitleTrackId: row['track_id'] as int?,
  );

  static void _write(
    ({String path, _Source source, OxWorkspaceDocumentPreview preview}) input,
  ) => _database(input.path, (db) {
    final source = input.source;
    final preview = input.preview;
    db.execute('BEGIN IMMEDIATE');
    try {
      if (source.video) _deleteAudioRows(db, source.key);
      db.execute('DELETE FROM sections WHERE document_key = ?', [source.key]);
      db.execute('DELETE FROM ocr_pages WHERE document_key = ?', [source.key]);
      db.execute(
        'INSERT OR REPLACE INTO documents VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          source.key,
          source.digest,
          source.bytes,
          source.modified,
          source.changed,
          preview.partial ? 1 : 0,
          preview.ocrPageCount,
          preview.sourceTextPartial ? 1 : 0,
        ],
      );
      if (preview.video case final video?) {
        db.execute('INSERT OR REPLACE INTO video_sources VALUES (?, ?)', [
          source.key,
          jsonEncode(video.toJson()),
        ]);
      }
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
          if (item.ocr case final ocr?) {
            db.execute('INSERT INTO ocr_pages VALUES(?, ?, ?)', [
              source.key,
              ordinal,
              jsonEncode(ocr.toJson()),
            ]);
          }
          if (item.audio case final clip?) {
            _writeTimedSection(
              db,
              source.key,
              ordinal,
              clip,
              item.subtitleTrackId,
            );
          }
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
          db.execute(
            'DELETE FROM ocr_pages WHERE document_key IN (SELECT key FROM documents WHERE digest = ?)',
            [input.digest],
          );
          _removeAudioByDigest(db, input.digest);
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
    final literalScan =
        query.runes.length < 3 || OxSearchText.needsLiteralCandidates(query);
    final scope = keys.toList(growable: false);
    return _database(input.path, (db) {
      db.createFunction(
        functionName: 'ox_workspace_contains',
        argumentCount: const AllowedArgumentCount(1),
        deterministic: true,
        function: (args) => switch (args[0]) {
          final String text when pattern.hasMatch(text) => 1,
          _ => 0,
        },
      );
      const matchesOriginal =
          '(ox_workspace_contains(text) OR ox_workspace_contains(member) '
          'OR ox_workspace_contains(location))';
      final found = <_Match>[];
      const limit = 240;
      for (
        var start = 0;
        start < scope.length && found.length < limit;
        start += 400
      ) {
        final batch = scope.skip(start).take(400).toList(growable: false);
        final slots = List.filled(batch.length, '?').join(',');
        final predicate = literalScan
            ? matchesOriginal
            : 'sections MATCH ? AND $matchesOriginal';
        final rows = db.select(
          'SELECT sections.document_key, sections.ordinal, page, location, member, text, '
          'audio_sections.start_ms, audio_sections.track_id FROM sections LEFT JOIN audio_sections '
          'ON audio_sections.document_key = sections.document_key AND audio_sections.ordinal = sections.ordinal '
          'WHERE $predicate AND sections.document_key IN ($slots) '
          'ORDER BY sections.document_key, sections.ordinal LIMIT ?',
          [
            if (!literalScan) phrase,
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
            page: section.page,
            memberPath: section.memberPath,
            hasText: section.text.trim().isNotEmpty,
            audioStartMs: row['start_ms'] as int?,
            subtitleTrackId: section.subtitleTrackId,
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
      OxWorkspaceDocumentPreview(error: error);

  static Future<void> _verifySource(_Source source) async {
    final digest = await readAttachmentDigest(
      path: source.path,
      expectedBytes: source.bytes,
      checkSize: (_) {},
    );
    if (digest != source.digest) {
      throw const FormatException('原件已更改，请重新导入。');
    }
  }

  static Future<OxWorkspaceOcrResult> _scanOcr(
    _Source source, {
    List<int>? pages,
  }) => OxWorkspaceOcr.read(
    path: source.path,
    digest: source.digest,
    byteCount: source.bytes,
    pdf: source.pdf,
    pages: pages,
  );

  static OxWorkspaceDocumentSection _ocrSection(
    OxWorkspaceOcrPage page, {
    required bool pdf,
  }) => (
    location: pdf ? '第 ${page.number} 页 · 识别文字' : '图中文字',
    text: page.text,
    memberPath: null,
    page: pdf ? page.number : null,
    ocr: page,
    audio: null,
    subtitleTrackId: null,
  );

  static Future<OxWorkspaceDocumentPreview> _readImage(_Source source) async {
    final scanned = await _scanOcr(source);
    return OxWorkspaceDocumentPreview(
      sections: [
        for (final page in scanned.pages) _ocrSection(page, pdf: false),
      ],
      partial: scanned.partial,
    );
  }

  static Future<OxWorkspaceDocumentPreview> _readPdf(_Source source) async {
    OxWorkspaceDocumentPreview native;
    try {
      native = await _pdfText(source);
    } on FormatException catch (error) {
      native = _unavailable(error.message);
    }
    final blank = native.sections
        .where((section) => section.text.isEmpty)
        .map((section) => section.page!)
        .take(_ocrBatch)
        .toList(growable: false);
    if (native.error == null &&
        native.sections.isNotEmpty &&
        blank.isEmpty &&
        !native.partial) {
      return native;
    }
    try {
      final scanned = await _scanOcr(
        source,
        pages: native.sections.isEmpty ? null : blank,
      );
      return _mergePdfOcr(native, scanned);
    } on FormatException catch (error) {
      if (native.sections.isEmpty) return _unavailable(error.message);
      return OxWorkspaceDocumentPreview(
        sections: native.sections,
        partial: true,
        ocrPageCount: native.sections.last.page,
        sourceTextPartial: native.sourceTextPartial,
      );
    }
  }

  static OxWorkspaceDocumentPreview _mergePdfOcr(
    OxWorkspaceDocumentPreview previous,
    OxWorkspaceOcrResult scanned,
  ) {
    final pages = {
      for (final section in previous.sections) section.page!: section,
    };
    for (final page in scanned.pages) {
      final current = pages[page.number];
      if (current == null || current.text.isEmpty && current.ocr == null) {
        pages[page.number] = _ocrSection(page, pdf: true);
      }
    }
    final ordered = pages.values.toList()
      ..sort((a, b) => a.page!.compareTo(b.page!));
    final ready = ordered
        .where(
          (section) =>
              section.page! <= scanned.pageCount &&
              (section.text.isNotEmpty || section.ocr != null),
        )
        .length;
    return OxWorkspaceDocumentPreview(
      sections: ordered,
      partial:
          previous.sourceTextPartial ||
          scanned.partial ||
          ready < scanned.pageCount,
      ocrPageCount: scanned.pageCount,
      sourceTextPartial: previous.sourceTextPartial,
    );
  }

  static Future<OxWorkspaceDocumentPreview> _pdfText(_Source source) async {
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

    return OxWorkspaceDocumentPreview(
      sections: [
        for (final (index, text) in result.$1.indexed)
          (
            location: '第 ${index + 1} 页',
            text: text.trim(),
            memberPath: null,
            page: index + 1,
            ocr: null,
            audio: null,
            subtitleTrackId: null,
          ),
      ],
      partial: result.$2,
      sourceTextPartial: result.$2,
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
