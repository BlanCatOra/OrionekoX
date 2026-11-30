part of 'ox_workspace_document_index.dart';

Future<OxWorkspaceDocumentPreview> _readVideo(_Source source) async {
  final media = _audioMedia(source);
  final video = await media.videoInfo();
  final sections = <OxWorkspaceDocumentSection>[];
  var partial = false;
  var remaining = 2 * 1024 * 1024;
  for (final track in video.tracks) {
    if (remaining == 0 || sections.length >= 18000) {
      partial = true;
      break;
    }
    try {
      final cues = await media.subtitles(track.id);
      final label = track.label.startsWith('字幕')
          ? track.label
          : '字幕 · ${track.label}';
      for (final cue in cues) {
        if (cue.startMs >= video.durationMs) continue;
        if (cue.text.length > remaining || sections.length >= 18000) {
          partial = true;
          remaining = 0;
          break;
        }
        remaining -= cue.text.length;
        sections.add((
          location: '${formatWorkspaceAudioTime(cue.startMs)} · $label',
          text: cue.text,
          memberPath: null,
          page: null,
          ocr: null,
          audio: (
            startMs: cue.startMs,
            endMs: cue.endMs.clamp(0, video.durationMs),
          ),
          subtitleTrackId: track.id,
        ));
      }
    } on FormatException {
      partial = true;
    }
  }
  return OxWorkspaceDocumentPreview(
    video: video,
    audio: _unstartedVideoSpeech(video),
    partial: partial,
    sections: sections,
  );
}

OxWorkspaceAudioIndexProgress? _unstartedVideoSpeech(
  OxWorkspaceVideoInfo? source,
) => source?.hasAudio == true
    ? OxWorkspaceAudioIndexProgress(
        durationMs: source!.audioDurationMs ?? source.durationMs,
      )
    : null;

void _createVideoTables(Database db) {
  db.execute('ALTER TABLE audio_sections ADD COLUMN track_id INTEGER');
  db.execute('''
    CREATE TABLE video_sources (
      document_key TEXT PRIMARY KEY,
      info TEXT NOT NULL
    )
  ''');
}

OxWorkspaceVideoInfo? _readVideoInfo(Database db, String key) {
  final row = db.select(
    'SELECT info FROM video_sources WHERE document_key = ?',
    [key],
  ).firstOrNull;
  return row == null
      ? null
      : OxWorkspaceVideoInfo.read(jsonDecode(row['info'] as String));
}

void _writeTimedSection(
  Database db,
  String key,
  int ordinal,
  OxWorkspaceAudioRange range,
  int? trackId,
) => db.execute('INSERT INTO audio_sections VALUES (?, ?, ?, ?, ?)', [
  key,
  ordinal,
  range.startMs,
  range.endMs,
  trackId,
]);

void _clearVideoSpeech(({String path, String key}) input) =>
    OxWorkspaceDocumentIndex._database(input.path, (db) {
      db.execute('BEGIN IMMEDIATE');
      try {
        _deleteVideoSpeech(db, input.key);
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    });

void _deleteVideoSpeech(Database db, String key) {
  db.execute(
    'DELETE FROM sections WHERE document_key = ? AND ordinal IN ('
    'SELECT ordinal FROM audio_sections WHERE document_key = ? AND track_id IS NULL)',
    [key, key],
  );
  db.execute(
    'DELETE FROM audio_sections WHERE document_key = ? AND track_id IS NULL',
    [key],
  );
  db.execute('DELETE FROM audio_sources WHERE document_key = ?', [key]);
}
