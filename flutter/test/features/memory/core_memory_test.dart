import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';

void main() {
  OxMemoryRecord note(String id, String text) => OxMemoryRecord(
    id: id,
    layer: OxMemoryLayer.l3,
    agentId: 'library',
    content: text,
  );

  test('预算保留完整条目；单条过长时后续短条仍可纳入', () {
    final selected = OxCoreMemory.select('library', [
      note('over', '书' * 2001),
      note('first', '书' * 1998),
      note('tail', 'abcd'),
      note('duplicate', 'abcd'),
      note('last', '茶'),
      note('extra', '纸'),
    ], tokenBudget: 2000);
    expect(selected.tokens, 2000);
    expect(selected.entries, ['书' * 1998, 'abcd', '茶']);
    expect(OxCoreMemory.estimateTokens('茶abcd'), 2);
  });

  test('默认纳入当前 Agent 的全部 L3 正文，排除同文重复项', () {
    final records = [
      note('foreign', '纸张').copyWith(agentId: 'other'),
      note('lower', '书柜').copyWith(layer: OxMemoryLayer.l2),
      for (var i = 0; i < 23; i++) note('note-$i', '册 $i'),
      note('duplicate', '册 0'),
    ];
    final selected = OxCoreMemory.select('library', records);
    expect(selected.entries, [for (var i = 0; i < 23; i++) '册 $i']);
    expect(records, hasLength(26));
  });

  test('缺少聊天记录时，保留手动来源并省略需要核对的会话和消息', () {
    final records = [
      note('manual', '适用 A5').copyWith(sourceSession: '读书笔记'),
      note('session', '适用 B5').copyWith(sourceSession: 's_books'),
      note('turn', '适用 A4').copyWith(sourceTurnId: 'old'),
    ];
    expect(OxCoreMemory.select('library', records).entries, ['适用 A5']);
    expect(
      OxCoreMemory.select(
        'library',
        records,
        sourceAvailable: (r) => r.id == 'turn',
      ).entries,
      ['适用 A4'],
    );
  });
}
