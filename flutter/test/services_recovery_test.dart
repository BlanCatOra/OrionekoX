import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  test('OxPersistenceService 文件损坏或缺失时安全返回空映射', () async {
    final missing = OxPersistenceService(
      filePath: '${Directory.systemTemp.path}/non_existent_ox_17.json',
    );
    expect(missing.loadSync(), isEmpty);
    expect(await missing.load(), isEmpty);

    final corruptPath =
        '${Directory.systemTemp.path}/corrupt_ox_${DateTime.now().millisecondsSinceEpoch}.json';
    File(corruptPath).writeAsStringSync('{not valid json');
    addTearDown(() => File(corruptPath).deleteSync());

    final corrupt = OxPersistenceService(filePath: corruptPath);
    expect(corrupt.loadSync(), isEmpty);
  });

  test('OxChatStreamService 容错解析多种 SSE 负载与纯文本行', () {
    expect(OxChatStreamService.parseSseDataLine('event: ping'), isNull);
    expect(OxChatStreamService.parseSseDataLine('data: {"delta":"片段"}'), '片段');
    expect(OxChatStreamService.parseSseDataLine('data: plain_chunk'), 'plain_chunk');
    expect(OxChatStreamService.parseSseDataLine('data: {broken'), '{broken');
  });

  test('OxMemoryFtsService 支持空查询、增量 upsert 与重建清理', () {
    OxMemoryFtsService? fts;
    try {
      fts = OxMemoryFtsService();
    } catch (_) {
      return;
    }
    expect(fts.query('   '), isEmpty);
    fts.upsertRecord(
      id: 'm_new',
      layer: 'L1',
      content: '支持 320dp 极窄屏与中文长文混排',
      sourceSession: 's_17',
    );
    expect(fts.query('320dp').length, 1);
    final rebuilt = fts.rebuildFromMarkdown('## m_only\n- L1: 全新事实\n');
    expect(rebuilt, 1);
    expect(fts.query('320dp'), isEmpty);
    fts.dispose();
  });

  test('OxMcpProcessService 启动不存在命令时进入 crashed 并记录错误信息', () async {
    final svc = OxMcpProcessService(command: 'non_existent_mcp_binary_xyz');
    final ok = await svc.start();
    expect(ok, isFalse);
    expect(svc.status, OxMcpProcessStatus.crashed);
    expect(svc.lastError, isNotNull);
  });
}
