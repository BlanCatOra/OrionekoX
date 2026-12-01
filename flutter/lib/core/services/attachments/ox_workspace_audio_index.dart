part of 'ox_workspace_document_index.dart';

final class OxWorkspaceAudioIndexProgress {
  const OxWorkspaceAudioIndexProgress({
    required this.durationMs,
    this.throughMs = 0,
    this.engineId,
    this.engineLabel,
  });

  final int durationMs, throughMs;
  final String? engineId, engineLabel;
  bool get complete => throughMs >= durationMs;
}

String formatWorkspaceAudioTime(int milliseconds) {
  final seconds = milliseconds ~/ 1000;
  final minutes = (seconds ~/ 60).remainder(60).toString().padLeft(2, '0');
  final rest = seconds.remainder(60).toString().padLeft(2, '0');
  final hours = seconds ~/ 3600;
  return hours == 0 ? '$minutes:$rest' : '$hours:$minutes:$rest';
}

final class _AudioJob {
  _AudioJob(this.file, this.transcriber, this.checkCurrent);

  final OxWorkspaceFile file;
  final OxWorkspaceAudioTranscriber transcriber;
  final void Function() checkCurrent;
  bool _cancelled = false;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    transcriber.close();
  }

  void check() {
    if (_cancelled) throw const FormatException('转写已停止。');
    checkCurrent();
  }
}

extension OxWorkspaceAudioIndexing on OxWorkspaceDocumentIndex {
  Future<OxWorkspaceAudioPlayback> playAudio(
    OxWorkspaceFile file, {
    required int startMs,
    required int durationMs,
    required void Function() checkCurrent,
  }) async {
    checkCurrent();
    final source = await _source(file);
    if (_disposed || source == null || (!source.audio && !source.video)) {
      throw const FormatException('找不到媒体原件，请重新导入。');
    }
    await OxWorkspaceDocumentIndex._verifySource(source);
    checkCurrent();
    final playback = await _audioMedia(source)
        .play(startMs: startMs, durationMs: durationMs);
    try {
      checkCurrent();
      return playback;
    } catch (_) {
      await playback.stop().onError((_, _) {});
      rethrow;
    }
  }

  Future<void> transcribeAudio(
    OxWorkspaceFile file, {
    required String engineId,
    required OxWorkspaceAudioTranscriber transcriber,
    required void Function() checkCurrent,
    required void Function(
      OxWorkspaceAudioIndexProgress progress,
      List<OxWorkspaceDocumentSection> added,
    )
    onProgress,
  }) async {
    if (_disposed || _audioJob != null) {
      transcriber.close();
      throw const FormatException('已有录音正在转写。');
    }
    final job = _AudioJob(file, transcriber, checkCurrent);
    _audioJob = job;
    try {
      job.check();
      final source = await _source(file);
      if (source == null || (!source.audio && !source.video)) {
        throw const FormatException('找不到媒体原件，请重新导入。');
      }
      if (source.video && (await preview(file)).video?.hasAudio != true) {
        throw const FormatException('视频没有可转写的音轨。');
      }
      await OxWorkspaceDocumentIndex._verifySource(source);
      final media = _audioMedia(source);
      final initial = await _serialize(
        () => compute(_cachedAudioProgress, (path: _dbPath, source: source)),
      );
      if (initial?.complete == true) return;
      if (initial?.engineId case final previous? when previous != engineId) {
        throw FormatException('请用 ${initial!.engineLabel} 继续转写。');
      }
      final duration = initial?.durationMs ?? await media.durationMs();
      var start = initial?.throughMs ?? 0;
      while (start < duration) {
        job.check();
        // 重叠读取上一段结尾，保留跨片段讲话的开头。
        final decodeStart = start < 1200 ? 0 : start - 1200;
        final end = (start + 28800).clamp(0, duration);
        final pcm = await media.pcm(startMs: decodeStart, endMs: end);
        job.check();
        final segments = await transcriber.transcribe(
          pcm,
          startMs: decodeStart,
        );
        job.check();
        final added = _audioSections(segments, decodeStart, start, end);
        final progress = OxWorkspaceAudioIndexProgress(
          durationMs: duration,
          throughMs: end,
          engineId: engineId,
          engineLabel: transcriber.label,
        );
        await _serialize(() async {
          job.check();
          final live = await _source(file);
          if (live != source) throw const FormatException('录音原件已变化，请重新导入。');
          job.check();
          await compute(_appendAudioSections, (
            path: _dbPath,
            source: source,
            start: start,
            progress: progress,
            added: added,
          ));
        });
        start = end;
        _notifyIndexed();
        if (!job._cancelled) onProgress(progress, added);
      }
    } finally {
      job.cancel();
      if (identical(_audioJob, job)) _audioJob = null;
    }
  }

  void cancelAudio(OxWorkspaceFile file) {
    final job = _audioJob;
    if (job != null && identical(job.file, file)) job.cancel();
  }

  Future<void> forgetAudio(OxWorkspaceFile file) {
    cancelAudio(file);
    _expireTranscript(file);
    return _serialize(() async {
      final path = _dbPath;
      if (file.original?.imported != true ||
          !file.displayKind.isTimedMedia ||
          !await File(path).exists()) {
        return;
      }
      await compute(_eraseAudio, (path: path, key: _audioKey(file)));
    });
  }

  Future<void> resetAudio(OxWorkspaceFile file) async {
    if (identical(_audioJob?.file, file)) {
      throw const FormatException('请先停止转写。');
    }
    if (file.displayKind == OxWorkspaceFileKind.video) {
      _expireTranscript(file);
      await _serialize(
        () => compute(_clearVideoSpeech, (path: _dbPath, key: _audioKey(file))),
      );
    } else {
      await forgetAudio(file);
    }
    _notifyIndexed();
  }
}

String _audioKey(OxWorkspaceFile file) {
  final key = sha256.convert(
    utf8.encode(jsonEncode([file.ownerId, file.path])),
  );
  return '${file.original!.sha256}.${file.displayKind.name}.$key';
}

OxWorkspaceAudioMedia _audioMedia(_Source source) => OxWorkspaceAudioMedia(
  path: source.path,
  name: source.name,
  digest: source.digest,
  byteCount: source.bytes,
  video: source.video,
);

void _createAudioTables(Database db) {
  db.execute('''
    CREATE TABLE audio_sources (
      document_key TEXT PRIMARY KEY,
      duration_ms INTEGER NOT NULL, through_ms INTEGER NOT NULL,
      engine_id TEXT NOT NULL, engine_label TEXT NOT NULL
    )
  ''');
  db.execute('''
    CREATE TABLE audio_sections (
      document_key TEXT NOT NULL, ordinal INTEGER NOT NULL,
      start_ms INTEGER NOT NULL, end_ms INTEGER NOT NULL,
      PRIMARY KEY (document_key, ordinal)
    )
  ''');
}

OxWorkspaceAudioIndexProgress? _readAudioProgress(Database db, String key) {
  final row = db.select(
    'SELECT duration_ms, through_ms, engine_id, engine_label '
    'FROM audio_sources WHERE document_key = ?',
    [key],
  ).firstOrNull;
  if (row == null) return null;
  return OxWorkspaceAudioIndexProgress(
    durationMs: row['duration_ms'] as int,
    throughMs: row['through_ms'] as int,
    engineId: row['engine_id'] as String,
    engineLabel: row['engine_label'] as String,
  );
}

OxWorkspaceAudioIndexProgress? _cachedAudioProgress(
  ({String path, _Source source}) input,
) => OxWorkspaceDocumentIndex._database(input.path, (db) {
  if (OxWorkspaceDocumentIndex._version(db, input.source) == null) return null;
  return _readAudioProgress(db, input.source.key);
});

List<OxWorkspaceDocumentSection> _audioSections(
  List<OxWorkspaceAudioTranscript> segments,
  int decodeStart,
  int start,
  int end,
) {
  final added = <OxWorkspaceDocumentSection>[];
  for (final segment in segments) {
    final text = segment.text.trim();
    if (text.isEmpty) continue;
    if (segment.startMs < decodeStart ||
        segment.endMs > end ||
        segment.startMs >= segment.endMs ||
        text.length > 32768 ||
        text.contains('\u0000')) {
      throw const FormatException('转写返回的片段位置或正文无效。');
    }
    if (segment.endMs <= start) continue;
    added.add((
      location: '${formatWorkspaceAudioTime(segment.startMs)} · 转写',
      text: text,
      memberPath: null,
      page: null,
      ocr: null,
      audio: (startMs: segment.startMs, endMs: segment.endMs),
      subtitleTrackId: null,
    ));
  }
  return added..sort((a, b) => a.audio!.startMs.compareTo(b.audio!.startMs));
}

void _appendAudioSections(
  ({
    String path,
    _Source source,
    int start,
    OxWorkspaceAudioIndexProgress progress,
    List<OxWorkspaceDocumentSection> added,
  })
  input,
) => OxWorkspaceDocumentIndex._database(input.path, (db) {
  final source = input.source;
  final progress = input.progress;
  db.execute('BEGIN IMMEDIATE');
  try {
    final existing = _readAudioProgress(db, source.key);
    if (existing != null && input.start == 0) {
      if (source.video) {
        _deleteVideoSpeech(db, source.key);
      } else {
        _deleteAudioRows(db, source.key);
      }
    } else if ((existing?.throughMs ?? 0) != input.start ||
        (existing != null &&
            (existing.engineId != progress.engineId ||
                OxWorkspaceDocumentIndex._version(db, source) == null))) {
      throw const FormatException('转写记录已变化，请重新打开原件。');
    }
    if (source.video) {
      if (OxWorkspaceDocumentIndex._version(db, source) == null) {
        throw const FormatException('视频索引已变化，请重新打开原件。');
      }
    } else {
      db.execute(
        'INSERT OR REPLACE INTO documents VALUES (?, ?, ?, ?, ?, ?, NULL, 0)',
        [
          source.key,
          source.digest,
          source.bytes,
          source.modified,
          source.changed,
          progress.complete ? 0 : 1,
        ],
      );
    }
    db.execute('INSERT OR REPLACE INTO audio_sources VALUES (?, ?, ?, ?, ?)', [
      source.key,
      progress.durationMs,
      progress.throughMs,
      progress.engineId,
      progress.engineLabel,
    ]);
    var ordinal =
        db.select(
              'SELECT coalesce(max(ordinal), -1) AS last FROM audio_sections WHERE document_key = ?',
              [source.key],
            ).single['last']
            as int;
    for (final item in input.added) {
      final range = item.audio!;
      db.execute('INSERT INTO sections VALUES (?, ?, NULL, ?, NULL, ?)', [
        source.key,
        ++ordinal,
        item.location,
        item.text,
      ]);
      _writeTimedSection(db, source.key, ordinal, range, null);
    }
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
});

void _deleteAudioRows(Database db, String key) {
  db.execute('DELETE FROM audio_sections WHERE document_key = ?', [key]);
  db.execute('DELETE FROM audio_sources WHERE document_key = ?', [key]);
  db.execute('DELETE FROM video_sources WHERE document_key = ?', [key]);
  db.execute('DELETE FROM sections WHERE document_key = ?', [key]);
  db.execute('DELETE FROM documents WHERE key = ?', [key]);
}

void _eraseAudio(({String path, String key}) input) =>
    OxWorkspaceDocumentIndex._database(input.path, (db) {
      db.execute('BEGIN IMMEDIATE');
      try {
        _deleteAudioRows(db, input.key);
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    });

void _removeAudioByDigest(Database db, String digest) {
  for (final table in ['audio_sections', 'audio_sources', 'video_sources']) {
    db.execute(
      'DELETE FROM $table WHERE document_key IN (SELECT key FROM documents WHERE digest = ?)',
      [digest],
    );
  }
}
