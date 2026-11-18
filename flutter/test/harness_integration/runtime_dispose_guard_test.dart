import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 会话数据层释放后不得再通知监听者。
///
/// ChangeNotifier 在 dispose 后调用 notifyListeners 会抛
/// 「A ChangeNotifier was used after being disposed」。
/// 两条路径会踩到：
/// 1. 流式定时器回调——cancel 只能阻止后续触发，已在执行队列中的回调仍会跑完
/// 2. await 之后的 notify——等待期间 controller 可能已被释放
OxChatRuntimeController build() => OxChatRuntimeController(
      persistence: null,
      seedInitialDemo: false,
    );

void main() {
  group('流式定时器：dispose 后不通知', () {
    test('流式中 dispose，定时器不再触发通知', () async {
      final c = build();
      c.createSession('会话');
      c.sendStreaming('测试提问');

      // 流式进行中
      expect(c.phase, OxStreamPhase.streaming);

      var notified = 0;
      c.addListener(() => notified++);

      // 立刻释放
      c.dispose();

      // 等待超过若干个 tick 周期（35ms）
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // 释放后不应再有任何通知
      expect(notified, 0, reason: 'dispose 后定时器回调不应 notifyListeners');
    });

    test('dispose 不抛异常', () async {
      final c = build();
      c.createSession('会话');
      c.sendStreaming('测试');

      expect(() => c.dispose(), returnsNormally);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });

    test('未开始流式时 dispose 安全', () {
      final c = build();
      c.createSession('会话');
      expect(() => c.dispose(), returnsNormally);
    });
  });

  group('await 路径：dispose 后不通知', () {
    test('refreshHarnessContext 期间 dispose 不抛异常', () async {
      final c = build();
      c.createSession('会话');

      // 未配置 Harness 时该方法提前返回，不会走到 await；
      // 这里验证即使并发 dispose 也不崩。
      final future = c.refreshHarnessContext();
      c.dispose();

      // 不应抛 ChangeNotifier disposed 异常
      await expectLater(future, completes);
    });

    test('runHarnessCompact 期间 dispose 不抛异常', () async {
      final c = build();
      c.createSession('会话');

      final future = c.runHarnessCompact();
      c.dispose();

      await expectLater(future, completes);
    });
  });

  group('正常路径不受影响', () {
    test('未 dispose 时流式正常推进并通知', () async {
      final c = build();
      addTearDown(c.dispose);
      c.createSession('会话');

      var notified = 0;
      c.addListener(() => notified++);

      c.sendStreaming('正常提问');
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(notified, greaterThan(0), reason: '未释放时应正常通知');
    });

    test('流式完成后 phase 回到 idle', () async {
      final c = build();
      addTearDown(c.dispose);
      c.createSession('会话');
      c.sendStreaming('短');

      // 流式文本 = '已收到：「短」。流式输出逐字符追加中，支持随时中断或断线重连恢复。'
      // 约 30 字符，每 tick 推进 1 字符、间隔 35ms，留足余量。
      await Future<void>.delayed(const Duration(milliseconds: 1500));

      expect(c.phase, OxStreamPhase.idle);
    });
  });
}
