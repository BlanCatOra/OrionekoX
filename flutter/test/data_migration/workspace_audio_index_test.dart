import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_audio_transcription.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_document_index.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';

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
}
