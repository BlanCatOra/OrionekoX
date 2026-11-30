import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_audio_transcription.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_document_index.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';
import 'package:sqlite3/sqlite3.dart';

import 'synthetic_keyed_vault.dart';

final class _Recorder implements OxWorkspaceAudioTranscriber {
  _Recorder(this.onRead);

  final List<OxWorkspaceAudioTranscript> Function(Uint8List, int) onRead;
  @override
  String get label => '本机转写';
  bool closed = false;

  @override
  Future<List<OxWorkspaceAudioTranscript>> transcribe(
    Uint8List pcm, {
    required int startMs,
  }) async => onRead(pcm, startMs);

  @override
  void close() => closed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('转写按原件时间续写，重开恢复，移除同摘要副本只删除本条索引', () async {
    if (!Platform.isLinux) {
      markTestSkipped('使用 Linux 音频解码器');
      return;
    }
    try {
      await Process.run('ffmpeg', ['-version']);
      await Process.run('ffprobe', ['-version']);
    } on ProcessException {
      markTestSkipped('需要 FFmpeg 和 FFprobe');
      return;
    }
    final root = await Directory.systemTemp.createTemp('ox-audio-index-');
    addTearDown(() => root.delete(recursive: true));
    final vault = SyntheticKeyedVault();
    final state = '${root.path}/state.json';
    OxAppProviders boot() => OxAppProviders(
      persistence: OxPersistenceService(filePath: state, vaultClient: vault),
    )..restoreFromDisk();

    const agent = OxAgentSummary(id: 'crew', name: 'Crew');
    final app = boot()..upsertAgent(agent);
    addTearDown(app.dispose);
    final original = File('${root.path}/review.wav');
    const duration = 48320;
    final samples = Uint8List(duration * 32);
    final audio = ByteData.sublistView(samples);
    audio.setInt16(32 * 35123, 8450, Endian.little);
    await original.writeAsBytes(OxPcmAudio(samples).toWav());
    final shared = await app.importWorkspaceOriginal(
      path: original.path,
      name: 'review.wav',
      ownerId: '',
    );
    final private = await app.importWorkspaceOriginal(
      path: original.path,
      name: 'review.wav',
      ownerId: agent.id,
    );
    final index = app.workspaceDocumentIndex!;
    final first = _Recorder((pcm, from) {
      expect(from, 0);
      expect(pcm.length, 28800 * 32);
      return [(startMs: 1446, endMs: 3220, text: 'PORT MINUTES')];
    });
    await expectLater(
      index.transcribeAudio(
        private,
        engineId: 'local',
        transcriber: first,
        checkCurrent: () {},
        onProgress: (progress, added) {
          expect(progress.throughMs, 28800);
          expect(added.single.audio!.startMs, 1446);
          index.cancelAudio(private);
        },
      ),
      throwsFormatException,
    );
    expect(first.closed, isTrue);
    expect(await index.search([shared], 'PORT MINUTES'), isEmpty);

    final legacy = sqlite3.open('$state.workspace-search-v1.sqlite3');
    try {
      legacy.execute('DROP TABLE video_sources');
      legacy.execute('ALTER TABLE audio_sections DROP COLUMN track_id');
      legacy.execute('PRAGMA user_version = 3');
    } finally {
      legacy.close();
    }
    final reopened = boot();
    addTearDown(reopened.dispose);
    final resume = reopened.workspaceDocumentIndex!;
    final file = reopened.workspaceStore.filesForOwner(agent.id).single;
    final preview = await resume.preview(file);
    expect(preview.audio!.throughMs, 28800);
    expect(preview.sections.single.audio!.startMs, 1446);
    final wrong = _Recorder((_, _) => throw StateError('应当只允许续写原引擎'));
    await expectLater(
      resume.transcribeAudio(
        file,
        engineId: 'different',
        transcriber: wrong,
        checkCurrent: () {},
        onProgress: (_, _) {},
      ),
      throwsFormatException,
    );
    expect(wrong.closed, isTrue);
    final remaining = _Recorder((pcm, from) {
      expect(from, 27600);
      expect(pcm.length, (duration - from) * 32);
      expect(
        ByteData.sublistView(pcm).getInt16((35123 - from) * 32, Endian.little),
        8450,
      );
      return [(startMs: 35123, endMs: 38100, text: 'CANAL CHECK')];
    });
    await resume.transcribeAudio(
      file,
      engineId: 'local',
      transcriber: remaining,
      checkCurrent: () {},
      onProgress: (progress, _) => expect(progress.complete, isTrue),
    );
    final hit = (await resume.search([file], 'CANAL CHECK')).single;
    expect(hit.audioStartMs, 35123);
    expect(hit.snippet, contains('CANAL CHECK'));
    final managed = await reopened.resolveImportedWorkspaceOriginal(file);
    expect(await managed!.readAsBytes(), await original.readAsBytes());
    final other = reopened.workspaceStore.files.single;
    expect(await resume.search([other], 'CANAL CHECK'), isEmpty);
    await reopened.removeWorkspaceFile(file);
    expect(await managed.exists(), isTrue);
    final importedAgain = await reopened.importWorkspaceOriginal(
      path: original.path,
      name: 'review.wav',
      ownerId: agent.id,
    );
    expect(await resume.search([importedAgain], 'CANAL CHECK'), isEmpty);
    expect((await resume.preview(importedAgain)).audio!.throughMs, 0);
  });

  test('视频字幕和音轨保留各自的位置，清除音轨转写后字幕仍可搜索', () async {
    if (!Platform.isLinux) {
      markTestSkipped('使用 Linux 视频解码器');
      return;
    }
    try {
      await Process.run('ffmpeg', ['-version']);
      await Process.run('ffprobe', ['-version']);
    } on ProcessException {
      markTestSkipped('需要 FFmpeg 和 FFprobe');
      return;
    }
    final root = await Directory.systemTemp.createTemp('ox-video-index-');
    addTearDown(() => root.delete(recursive: true));
    final subtitle = File('${root.path}/caption.srt');
    await subtitle.writeAsString(
      '1\n00:00:01,240 --> 00:00:01,800\nORCHID JUNCTION\n',
    );
    final video = File('${root.path}/scene.mp4');
    final result = await Process.run('ffmpeg', [
      '-hide_banner',
      '-loglevel',
      'error',
      '-f',
      'lavfi',
      '-i',
      'color=green:s=64x48:r=25:d=2',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=750:duration=1.4',
      '-i',
      subtitle.path,
      '-c:v',
      'mpeg4',
      '-c:a',
      'aac',
      '-c:s',
      'mov_text',
      video.path,
    ]);
    expect(result.exitCode, 0, reason: result.stderr as String);

    final vault = SyntheticKeyedVault();
    final state = '${root.path}/state.json';
    OxAppProviders boot() => OxAppProviders(
      persistence: OxPersistenceService(filePath: state, vaultClient: vault),
    )..restoreFromDisk();
    final app = boot();
    addTearDown(app.dispose);
    final file = await app.importWorkspaceOriginal(
      path: video.path,
      name: 'scene.mp4',
      ownerId: '',
    );
    final index = app.workspaceDocumentIndex!;
    final preview = await index.preview(file);
    expect(preview.video!.durationMs, 2000);
    expect(preview.video!.hasAudio, isTrue);
    final first = (await index.search([file], 'ORCHID JUNCTION')).single;
    expect(first.audioStartMs, 1240);
    expect(first.subtitleTrackId, preview.video!.tracks.single.id);
    await index.transcribeAudio(
      file,
      engineId: 'local',
      transcriber: _Recorder((pcm, from) {
        expect(from, 0);
        expect(pcm.length ~/ 32, inInclusiveRange(1390, 1410));
        expect(pcm.any((sample) => sample != 0), isTrue);
        return [(startMs: 100, endMs: 430, text: 'PORT REVIEW')];
      }),
      checkCurrent: () {},
      onProgress: (progress, _) => expect(progress.complete, isTrue),
    );
    final reopened = boot();
    addTearDown(reopened.dispose);
    final remote = reopened.workspaceDocumentIndex!;
    final restored = reopened.workspaceStore.files.single;
    expect(
      (await remote.search([restored], 'PORT REVIEW')).single.audioStartMs,
      100,
    );
    await remote.resetAudio(restored);
    expect(await remote.search([restored], 'PORT REVIEW'), isEmpty);
    expect(
      (await remote.search([restored], 'ORCHID JUNCTION')).single.audioStartMs,
      1240,
    );
    final managed = (await reopened.resolveImportedWorkspaceOriginal(
      restored,
    ))!;
    expect(await managed.readAsBytes(), await video.readAsBytes());
  });
}
