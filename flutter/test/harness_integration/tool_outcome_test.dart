import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  group('终态枚举', () {
    test('工具状态的标签可以区分无回执与失败', () {
      expect(OxToolCallOutcome.pending.label, '等待结果');
      expect(OxToolCallOutcome.success.label, '成功');
      expect(OxToolCallOutcome.failed.label, '失败');
      expect(OxToolCallOutcome.rejected.label, '已拒绝');
      expect(OxToolCallOutcome.cancelled.label, '已取消');
      expect(OxToolCallOutcome.timeout.label, '超时');
      expect(OxToolCallOutcome.unconfirmed.label, '未收到结果');
      expect(OxToolCallOutcome.late.label, '晚回');
    });

    test('pending 不是终结态', () {
      expect(OxToolCallOutcome.pending.isTerminal, isFalse);
      for (final o in OxToolCallOutcome.values) {
        if (o == OxToolCallOutcome.pending) continue;
        expect(o.isTerminal, isTrue, reason: '${o.label} 应已终结');
      }
    });

    test('拒绝/取消/超时/报错算失败，晚回不算', () {
      expect(OxToolCallOutcome.failed.isFailure, isTrue);
      expect(OxToolCallOutcome.rejected.isFailure, isTrue);
      expect(OxToolCallOutcome.cancelled.isFailure, isTrue);
      expect(OxToolCallOutcome.timeout.isFailure, isTrue);
      expect(OxToolCallOutcome.late.isFailure, isFalse,
          reason: '晚回只是来晚了，不是失败');
      expect(OxToolCallOutcome.success.isFailure, isFalse);
      expect(OxToolCallOutcome.pending.isFailure, isFalse);
      expect(OxToolCallOutcome.unconfirmed.isFailure, isFalse);
    });

    test('fromKey 还原，未知回退 pending', () {
      expect(OxToolCallOutcome.fromKey('rejected'), OxToolCallOutcome.rejected);
      expect(OxToolCallOutcome.fromKey('timeout'), OxToolCallOutcome.timeout);
      expect(
        OxToolCallOutcome.fromKey('unconfirmed'),
        OxToolCallOutcome.unconfirmed,
      );
      expect(OxToolCallOutcome.fromKey('乱写'), OxToolCallOutcome.pending);
      expect(OxToolCallOutcome.fromKey(null), OxToolCallOutcome.pending);
    });
  });

  group('终态推导', () {
    test('无显式终态时按 success/isError 推导', () {
      const ok = OxToolCallTrace(
        id: 't1',
        toolName: 'x',
        argsSummary: '',
        outputSummary: 'done',
        durationMs: 1,
        success: true,
      );
      expect(ok.resolvedOutcome, OxToolCallOutcome.success);

      const err = OxToolCallTrace(
        id: 't2',
        toolName: 'x',
        argsSummary: '',
        outputSummary: 'boom',
        durationMs: 1,
        success: false,
        isError: true,
      );
      expect(err.resolvedOutcome, OxToolCallOutcome.failed);

      const waiting = OxToolCallTrace(
        id: 't3',
        toolName: 'x',
        argsSummary: '',
        outputSummary: '',
        durationMs: 0,
        success: false,
      );
      expect(waiting.resolvedOutcome, OxToolCallOutcome.pending);
    });

    test('显式终态优先于推导', () {
      const rejected = OxToolCallTrace(
        id: 't1',
        toolName: 'x',
        argsSummary: '',
        outputSummary: '用户拒绝',
        durationMs: 0,
        success: false,
        isError: true,
        outcome: OxToolCallOutcome.rejected,
      );
      expect(rejected.resolvedOutcome, OxToolCallOutcome.rejected);
    });

    test('copyWith 保留终态并可覆盖', () {
      const base = OxToolCallTrace(
        id: 't1',
        toolName: 'x',
        argsSummary: '',
        outputSummary: '',
        durationMs: 0,
        success: false,
      );
      final withOutcome = base.copyWith(
        outputSummary: '超时',
        outcome: OxToolCallOutcome.timeout,
      );
      expect(withOutcome.resolvedOutcome, OxToolCallOutcome.timeout);
      expect(withOutcome.outputSummary, '超时');
      expect(withOutcome.id, 't1', reason: '未指定字段保持不变');
    });
  });

  group('晚回语义', () {
    test('晚回不算失败，也不覆盖已结束轮次', () {
      const late = OxToolCallTrace(
        id: 't1',
        toolName: 'x',
        argsSummary: '',
        outputSummary: '迟到的结果',
        durationMs: 0,
        success: false,
        outcome: OxToolCallOutcome.late,
      );
      expect(late.resolvedOutcome.isFailure, isFalse);
      expect(late.resolvedOutcome.isTerminal, isTrue);
      expect(late.isError, isFalse, reason: '晚回不标 isError');
    });
  });
}
