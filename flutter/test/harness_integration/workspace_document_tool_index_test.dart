import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_audio_transcription.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_document_index.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _owner = 'reviewer';

final class _Transcriber implements OxWorkspaceAudioTranscriber {
  _Transcriber(this.text);

  final String text;

  @override
  String get label => '固定转写';

  @override
  Future<List<OxWorkspaceAudioTranscript>> transcribe(
    Uint8List pcm, {
    required int startMs,
  }) async => [(startMs: 100, endMs: 300, text: text)];

  @override
  void close() {}
}

Future<({Directory root, OxAppProviders app})> _fixtures() async {
  final root = await Directory.systemTemp.createTemp('ox-index-review-');
  addTearDown(() => root.delete(recursive: true));
  final app =
      OxAppProviders(
          persistence: OxPersistenceService(
            filePath: '${root.path}/state.json',
            vaultClient: SyntheticKeyedVault(),
          ),
        )
        ..upsertAgent(const OxAgentSummary(id: _owner, name: '审阅者'))
        ..ensureBuiltinTools();
  addTearDown(app.dispose);
  return (root: root, app: app);
}

Future<OxWorkspaceFile> _import(
  ({Directory root, OxAppProviders app}) f,
  String name,
  List<int> bytes,
) async {
  final input = File('${f.root.path}/$name');
  await input.writeAsBytes(bytes);
  return f.app.importWorkspaceOriginal(
    path: input.path,
    name: name,
    ownerId: _owner,
  );
}

Future<OxToolExecutionResult> _call(
  OxAppProviders app,
  String tool,
  Map<String, Object?> args,
) => app.toolExecutor.execute(
  callId: tool,
  toolName: 'workspace_$tool',
  arguments: args,
  context: (agentId: _owner, sessionId: 'reading-room'),
);

List<Map> _hits(OxToolExecutionResult result) {
  expect(result.ok, isTrue, reason: result.error);
  return ((jsonDecode(result.output) as Map)['hits'] as List).cast<Map>();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('原件派生正文重新转写后拒绝上一版的续读游标', () async {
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
    final f = await _fixtures();
    final file = await _import(
      f,
      'review.wav',
      OxPcmAudio(Uint8List(32000)).toWav(),
    );
    final index = f.app.workspaceDocumentIndex!;
    Future<void> saveTranscript(String engine, String text) =>
        index.transcribeAudio(
          file,
          engineId: engine,
          transcriber: _Transcriber(text),
          checkCurrent: () {},
          onProgress: (progress, _) => expect(progress.complete, isTrue),
        );
    await saveTranscript('engine-a', 'A' * 5000);
    final first = await _call(f.app, 'read', {'path': file.path});
    expect(first.ok, isTrue, reason: first.error);
    final cursor = (jsonDecode(first.output) as Map)['next_cursor'] as String;
    final same = await _call(f.app, 'read', {
      'path': file.path,
      'cursor': cursor,
    });
    expect(same.output, contains('A' * 904));

    await index.resetAudio(file);
    await saveTranscript('engine-b', 'B' * 5000);
    final fresh = await _call(f.app, 'read', {'path': file.path});
    expect(fresh.output, contains('B' * 4096));
    final stale = await _call(f.app, 'read', {
      'path': file.path,
      'cursor': cursor,
    });
    expect(
      stale.ok,
      isFalse,
      reason:
          '游标失效前缀 ${stale.output.substring(0, stale.output.length.clamp(0, 160))}',
    );
    expect(stale.error, contains('续读位置'));
  });

  test('普通文本和原件的一字符 Unicode 字面匹配一致', () async {
    final f = await _fixtures();
    final bytes = utf8.encode('Ångström reading');
    final archive = Archive()..add(ArchiveFile.bytes('leaf.txt', bytes));
    final file = await _import(
      f,
      'archive.zip',
      ZipEncoder().encodeBytes(archive),
    );
    await f.app.saveWorkspaceFile(
      const OxWorkspaceFile(
        path: 'note.txt',
        ownerId: _owner,
        content: 'Ångström reading',
      ),
    );
    final hits = _hits(await _call(f.app, 'search', {'query': 'å'}));
    expect(
      hits.map((hit) => hit['path']),
      unorderedEquals(['note.txt', file.path]),
    );
  });

  test('只有归档成员名时标明暂无可读正文', () async {
    final f = await _fixtures();
    final archive = Archive()
      ..add(ArchiveFile.bytes('diagram.png', [0xff, 0x00, 0xff]));
    final file = await _import(
      f,
      'archive.zip',
      ZipEncoder().encodeBytes(archive),
    );
    final read = await _call(f.app, 'read', {'path': file.path});
    expect(read.ok, isFalse, reason: read.output);
    expect(read.error, contains('正文'));
  });
  test('原件续读不改读同路径共享文本', () async {
    final f = await _fixtures();
    final archive = Archive()
      ..add(ArchiveFile.bytes('leaf.txt', utf8.encode('A' * 5000)));
    final file = await _import(
      f,
      'same.zip',
      ZipEncoder().encodeBytes(archive),
    );
    final shared = await f.app.toolExecutor.execute(
      callId: 'shared-text',
      toolName: 'workspace_write',
      arguments: {'path': file.path, 'scope': 'shared', 'content': '共享范围正文'},
      confirmed: true,
      context: (agentId: _owner, sessionId: 'reading-room'),
    );
    expect(shared.ok, isTrue, reason: shared.error);
    final original = await _call(f.app, 'read', {'path': file.path});
    expect(original.ok, isTrue, reason: original.error);
    final cursor =
        (jsonDecode(original.output) as Map)['next_cursor'] as String;
    await f.app.removeWorkspaceFile(file);
    expect((await _call(f.app, 'read', {'path': file.path})).output, '共享范围正文');
    final stale = await _call(f.app, 'read', {
      'path': file.path,
      'cursor': cursor,
    });
    expect(stale.ok, isFalse, reason: stale.output);
    expect(stale.error, contains('续读位置'));
  });
}
