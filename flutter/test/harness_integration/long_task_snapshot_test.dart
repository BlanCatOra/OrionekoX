import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_long_task_service.dart';

/// 长任务检查点快照的恢复行为。
///
/// 关键保证：快照损坏时**不能清空现有任务**。
/// 用户正在跑的长任务不能因为一次坏读而丢失。
void main() {
  OxLongTaskService buildWithTask({
    String taskId = 't1',
    String key = 'k1',
    List<String> pending = const ['步骤一', '步骤二'],
  }) {
    final s = OxLongTaskService();
    s.triggerTask(
      taskId: taskId,
      idempotencyKey: key,
      initialPending: pending,
    );
    return s;
  }

  group('正常往返', () {
    test('导出后恢复到空服务能还原任务', () {
      final src = buildWithTask();
      final snapshot = src.exportSnapshotJson();

      final dst = OxLongTaskService();
      expect(dst.restoreFromSnapshotJson(snapshot), isTrue);
      expect(dst.getCheckpoint('t1'), isNotNull);
      expect(dst.getCheckpoint('t1')!.pendingItems, ['步骤一', '步骤二']);
      expect(dst.lastRestoreError, isEmpty);
    });

    test('多任务全部还原', () {
      final src = OxLongTaskService();
      src.triggerTask(taskId: 't1', idempotencyKey: 'k1', initialPending: ['a']);
      src.triggerTask(taskId: 't2', idempotencyKey: 'k2', initialPending: ['b']);
      final snapshot = src.exportSnapshotJson();

      final dst = OxLongTaskService();
      expect(dst.restoreFromSnapshotJson(snapshot), isTrue);
      expect(dst.getCheckpoint('t1'), isNotNull);
      expect(dst.getCheckpoint('t2'), isNotNull);
    });

    test('恢复后幂等键仍然生效', () {
      final src = buildWithTask();
      final snapshot = src.exportSnapshotJson();

      final dst = OxLongTaskService();
      dst.restoreFromSnapshotJson(snapshot);
      // 用同一幂等键再触发，应返回已有任务而不是新建
      final again = dst.triggerTask(
        taskId: 't1_new',
        idempotencyKey: 'k1',
        initialPending: ['x'],
      );
      expect(again.taskId, 't1');
    });

    test('恢复会替换而非合并（快照为准）', () {
      final src = buildWithTask();
      final snapshot = src.exportSnapshotJson();

      final dst = buildWithTask(taskId: 'old', key: 'oldkey');
      expect(dst.getCheckpoint('old'), isNotNull);

      dst.restoreFromSnapshotJson(snapshot);
      expect(dst.getCheckpoint('old'), isNull);
      expect(dst.getCheckpoint('t1'), isNotNull);
    });
  });

  group('损坏快照：保留现有任务', () {
    test('非 JSON 文本返回 false 且不清空', () {
      final s = buildWithTask();
      expect(s.restoreFromSnapshotJson('not json at all'), isFalse);
      expect(s.getCheckpoint('t1'), isNotNull);
      expect(s.lastRestoreError, contains('解析失败'));
    });

    test('截断 JSON 返回 false 且不清空', () {
      final s = buildWithTask();
      expect(s.restoreFromSnapshotJson('[{"taskId":"t1"'), isFalse);
      expect(s.getCheckpoint('t1'), isNotNull);
    });

    test('空字符串返回 false 且不清空', () {
      final s = buildWithTask();
      expect(s.restoreFromSnapshotJson(''), isFalse);
      expect(s.getCheckpoint('t1'), isNotNull);
    });

    test('JSON 是对象而非数组返回 false 且不清空', () {
      final s = buildWithTask();
      expect(s.restoreFromSnapshotJson('{"taskId":"t1"}'), isFalse);
      expect(s.getCheckpoint('t1'), isNotNull);
      expect(s.lastRestoreError, '快照不是数组');
    });

    test('数组里条目缺字段时整体不替换', () {
      final s = buildWithTask();
      // 缺 idempotencyKey 等必填字段
      expect(s.restoreFromSnapshotJson('[{"taskId":"x"}]'), isFalse);
      expect(s.getCheckpoint('t1'), isNotNull);
      expect(s.lastRestoreError, contains('条目损坏'));
    });

    test('损坏后仍能用原任务继续工作', () {
      final s = buildWithTask();
      s.restoreFromSnapshotJson('broken');

      // 原任务还在，可以继续完成步骤
      s.completeStep('t1', '步骤一');
      expect(s.getCheckpoint('t1')!.completedItems, contains('步骤一'));
    });

    test('损坏后重新导出仍是有效快照', () {
      final s = buildWithTask();
      s.restoreFromSnapshotJson('broken');
      final snapshot = s.exportSnapshotJson();
      expect(() => jsonDecode(snapshot), returnsNormally);
      expect(jsonDecode(snapshot), isA<List<dynamic>>());
    });
  });

  group('边界输入', () {
    test('空数组是合法快照，清空任务', () {
      final s = buildWithTask();
      expect(s.restoreFromSnapshotJson('[]'), isTrue);
      expect(s.getCheckpoint('t1'), isNull);
    });

    test('数组里混入非对象元素时跳过它们', () {
      final src = buildWithTask();
      final snapshot = src.exportSnapshotJson();
      final list = jsonDecode(snapshot) as List<dynamic>;
      final mixed = jsonEncode([1, 'x', ...list]);

      final dst = OxLongTaskService();
      expect(dst.restoreFromSnapshotJson(mixed), isTrue);
      expect(dst.getCheckpoint('t1'), isNotNull);
    });

    test('成功后 lastRestoreError 被清空', () {
      final s = buildWithTask();
      s.restoreFromSnapshotJson('broken');
      expect(s.lastRestoreError, isNotEmpty);

      s.restoreFromSnapshotJson(s.exportSnapshotJson());
      expect(s.lastRestoreError, isEmpty);
    });
  });
}
