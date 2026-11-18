import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agents/ox_agent_stats_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  group('消息毫秒时间戳', () {
    test('新消息自动带上当前时间', () {
      final before = DateTime.now().millisecondsSinceEpoch;
      final m = OxChatMessage(id: 'm1', isUser: true, text: 'hi');
      final after = DateTime.now().millisecondsSinceEpoch;
      expect(m.createdAtMs, greaterThanOrEqualTo(before));
      expect(m.createdAtMs, lessThanOrEqualTo(after));
    });

    test('显式时间被保留', () {
      final m = OxChatMessage(
        id: 'm1',
        isUser: true,
        text: 'hi',
        createdAtMs: 1700000000000,
      );
      expect(m.createdAtMs, 1700000000000);
    });

    test('序列化往返保留时间', () {
      final m = OxChatMessage(
        id: 'm1',
        isUser: true,
        text: 'hi',
        createdAtMs: 1700000000000,
      );
      final back = OxChatMessage.fromJson(m.toJson());
      expect(back.createdAtMs, 1700000000000);
    });

    test('旧记录没有该字段时回读为 0', () {
      final back = OxChatMessage.fromJson(<String, dynamic>{
        'id': 'old',
        'isUser': false,
        'text': '旧消息',
      });
      expect(back.createdAtMs, 0);
    });

    test('时间为 0 时不写入 JSON，避免伪造', () {
      final m = OxChatMessage(
        id: 'm1',
        isUser: true,
        text: 'hi',
        createdAtMs: 0,
      );
      expect(m.toJson().containsKey('createdAtMs'), isFalse);
    });
  });

  group('活跃时段聚合', () {
    test('按真实毫秒戳落到对应小时', () {
      // 2026-11-16 14:05、14:35 与 15:10（本地时区）：14-16 窗口共 3 条。
      final h14a = DateTime(2026, 11, 16, 14, 5).millisecondsSinceEpoch;
      final h14b = DateTime(2026, 11, 16, 14, 35).millisecondsSinceEpoch;
      final h15 = DateTime(2026, 11, 16, 15, 10).millisecondsSinceEpoch;
      final service = OxAgentStatsService(
        sessionsOf: (id) => const <String>['s1'],
        messagesOf: (id) => <({
          bool isUser,
          List<bool> toolSuccess,
          int timestampMs,
          int inputTokens,
          int outputTokens,
        })>[
          (isUser: true, toolSuccess: const <bool>[], timestampMs: h14a, inputTokens: 0, outputTokens: 0),
          (isUser: false, toolSuccess: const <bool>[], timestampMs: h14b, inputTokens: 0, outputTokens: 0),
          (isUser: true, toolSuccess: const <bool>[], timestampMs: h15, inputTokens: 0, outputTokens: 0),
        ],
      );
      final stats = service.aggregate('a1');
      expect(stats.activeHourStart, 14);
      expect(stats.activeHourEnd, 16);
      expect(stats.activeHourLabel, contains('14:00'));
      expect(stats.activeHourShare, 1.0);
    });

    test('全部为 0 时活跃时段为未知', () {
      final service = OxAgentStatsService(
        sessionsOf: (id) => const <String>['s1'],
        messagesOf: (id) => <({
          bool isUser,
          List<bool> toolSuccess,
          int timestampMs,
          int inputTokens,
          int outputTokens,
        })>[
          (isUser: true, toolSuccess: const <bool>[], timestampMs: 0, inputTokens: 0, outputTokens: 0),
        ],
      );
      expect(service.aggregate('a1').activeHourLabel, '未知');
    });
  });
}
