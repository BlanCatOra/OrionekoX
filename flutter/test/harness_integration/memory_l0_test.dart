import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

void main() {
  late OxMemoryStore store;

  setUp(() {
    store = OxMemoryStore();
  });
  tearDown(() => store.dispose());

  group('L0 层级', () {
    test('四层齐全且顺序正确', () {
      expect(OxMemoryLayer.values.length, 4);
      expect(OxMemoryLayer.values[0], OxMemoryLayer.l0);
      expect(OxMemoryLayer.l0.key, 'L0');
      expect(OxMemoryLayer.l0.label, '原始对话');
    });

    test('fromKey 还原 L0', () {
      expect(OxMemoryLayer.fromKey('L0'), OxMemoryLayer.l0);
      expect(
        OxMemoryLayer.fromKey('l0'),
        OxMemoryLayer.l1,
        reason: '大小写不匹配时回退 L1',
      );
    });
  });

  group('L0 追加', () {
    test('追加后可回查', () {
      final r = store.appendL0(
        agentId: 'a1',
        turnId: 't1',
        content: '用户说：不要用 material_ui',
        sourceSession: 's1',
        updatedAt: '2026-11-16T10:00:00',
      );
      expect(r.layer, OxMemoryLayer.l0);
      expect(r.sourceTurnId, 't1');
      expect(store.findL0('a1', 't1')?.content, contains('material_ui'));
    });

    test('同 turnId 重复追加不产生重复记录', () {
      store.appendL0(agentId: 'a1', turnId: 't1', content: '第一次');
      store.appendL0(agentId: 'a1', turnId: 't1', content: '第二次');
      final all = store
          .recordsOf('a1')
          .where((r) => r.layer == OxMemoryLayer.l0)
          .toList();
      expect(all.length, 1, reason: 'L0 只追加，同 turnId 不重复');
      expect(all.first.content, '第一次', reason: '已有记录不被覆盖');
    });

    test('不同 turnId 各自保留', () {
      store.appendL0(agentId: 'a1', turnId: 't1', content: 'A');
      store.appendL0(agentId: 'a1', turnId: 't2', content: 'B');
      expect(store.findL0('a1', 't1')?.content, 'A');
      expect(store.findL0('a1', 't2')?.content, 'B');
    });

    test('跨 Agent 隔离', () {
      store.appendL0(agentId: 'a1', turnId: 't1', content: 'A 的对话');
      expect(store.findL0('a2', 't1'), isNull);
    });
  });

  group('回源查询', () {
    test('按 sourceTurnId 精确回源', () {
      store.appendL0(
        agentId: 'a1',
        turnId: 't1',
        content: '原始对话内容',
        sourceSession: 's1',
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l2,
          content: '派生记忆',
          sourceSession: 's1',
          sourceTurnId: 't1',
          agentId: 'a1',
        ),
      );
      final derived = store.recordsOf('a1').firstWhere((r) => r.id == 'm1');
      expect(store.sourceOf('a1', derived)?.content, '原始对话内容');
    });

    test('无 turnId 时按会话回退', () {
      store.appendL0(
        agentId: 'a1',
        turnId: 't1',
        content: '会话里的原始对话',
        sourceSession: 's1',
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l2,
          content: '派生记忆',
          sourceSession: 's1',
          agentId: 'a1',
        ),
      );
      final derived = store.recordsOf('a1').firstWhere((r) => r.id == 'm1');
      expect(store.sourceOf('a1', derived)?.content, contains('原始对话'));
      store.appendL0(
        agentId: 'a1',
        turnId: 't2',
        content: '同会话中的另一轮',
        sourceSession: 's1',
      );
      expect(store.sourceOf('a1', derived), isNull);
    });

    test('找不到来源时返回 null，不猜测', () {
      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l2,
          content: '无来源记忆',
          agentId: 'a1',
        ),
      );
      final derived = store.recordsOf('a1').first;
      expect(store.sourceOf('a1', derived), isNull);
    });

    test('指定轮次缺失或属于其他会话时不返回同会话的任意原文', () {
      store.appendL0(
        agentId: 'a1',
        turnId: 't1',
        sourceSession: 's1',
        content: 'session one',
      );
      store.appendL0(
        agentId: 'a1',
        turnId: 't2',
        sourceSession: 's2',
        content: 'session two',
      );
      const derived = OxMemoryRecord(
        id: 'note',
        layer: OxMemoryLayer.l2,
        content: 'derived',
        sourceSession: 's1',
        sourceTurnId: 'missing',
        agentId: 'a1',
      );
      expect(store.sourceOf('a1', derived), isNull);
      expect(
        store.sourceOf('a1', derived.copyWith(sourceTurnId: 't2')),
        isNull,
      );
      expect(store.sourceOf('a1', derived.copyWith(agentId: 'a2')), isNull);
    });
  });

  group('序列化', () {
    test('sourceTurnId 往返保留', () {
      const r = OxMemoryRecord(
        id: 'm1',
        layer: OxMemoryLayer.l2,
        content: 'x',
        sourceTurnId: 't1',
        agentId: 'a1',
      );
      final back = OxMemoryRecord.fromJson(r.toJson());
      expect(back.sourceTurnId, 't1');
    });

    test('空 sourceTurnId 不写入 JSON', () {
      const r = OxMemoryRecord(
        id: 'm1',
        layer: OxMemoryLayer.l2,
        content: 'x',
        agentId: 'a1',
      );
      expect(r.toJson().containsKey('sourceTurnId'), isFalse);
    });

    test('L0 记录往返保留层级', () {
      const r = OxMemoryRecord(
        id: 'l0_t1',
        layer: OxMemoryLayer.l0,
        content: '原始',
        sourceTurnId: 't1',
        agentId: 'a1',
      );
      final back = OxMemoryRecord.fromJson(r.toJson());
      expect(back.layer, OxMemoryLayer.l0);
      expect(back.sourceTurnId, 't1');
    });
  });
}
