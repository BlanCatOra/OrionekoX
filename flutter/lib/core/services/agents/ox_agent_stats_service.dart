/// 一个 Agent 的使用统计。
///
/// 全部字段都从实际会话与消息聚合得出；没有数据时为零，不填演示值。
class OxAgentStats {
  const OxAgentStats({
    this.sessionCount = 0,
    this.messageCount = 0,
    this.toolCallCount = 0,
    this.failedToolCallCount = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.activeHourStart = -1,
    this.activeHourEnd = -1,
    this.activeHourShare = 0.0,
  });

  /// 会话数。
  final int sessionCount;

  /// 消息总数。
  final int messageCount;

  /// 工具调用总数。
  final int toolCallCount;

  /// 失败的工具调用数。
  final int failedToolCallCount;

  /// 输入 token 累计；未知时为 0。
  final int inputTokens;

  /// 输出 token 累计；未知时为 0。
  final int outputTokens;

  /// 最活跃时段的起始小时；-1 表示无数据。
  final int activeHourStart;

  /// 最活跃时段的结束小时。
  final int activeHourEnd;

  /// 最活跃时段占全部消息的比例 0..1。
  final double activeHourShare;

  /// 是否有任何数据。
  bool get hasData => sessionCount > 0 || messageCount > 0;

  /// 工具成功率 0..1；无调用时为 0。
  double get toolSuccessRate {
    if (toolCallCount == 0) return 0.0;
    return (toolCallCount - failedToolCallCount) / toolCallCount;
  }

  /// 可读 token 文本；都为 0 时返回「未知」。
  String get tokenLabel {
    if (inputTokens == 0 && outputTokens == 0) return '未知';
    return '输入 ${_short(inputTokens)} · 输出 ${_short(outputTokens)}';
  }

  /// 可读活跃时段文本；无数据时返回「未知」。
  String get activeHourLabel {
    if (activeHourStart < 0) return '未知';
    final share = (activeHourShare * 100).round();
    return '${activeHourStart.toString().padLeft(2, '0')}:00 – '
        '${activeHourEnd.toString().padLeft(2, '0')}:00（占比 $share%）';
  }

  String _short(int value) {
    if (value < 1000) return '$value';
    if (value < 1000000) return '${(value / 1000).toStringAsFixed(0)}k';
    return '${(value / 1000000).toStringAsFixed(1)}M';
  }
}

/// 统计聚合：从会话与消息计算 Agent 使用情况。
///
/// 只读聚合，不修改任何数据。时间分布按消息的毫秒时间戳小时位统计。
class OxAgentStatsService {
  OxAgentStatsService({
    required this.sessionsOf,
    required this.messagesOf,
  });

  /// 指定 Agent 的会话标识列表。
  final List<String> Function(String agentId) sessionsOf;

  /// 指定会话的消息：是否用户、工具链成功标记、时间戳、token 用量。
  final List<
      ({
        bool isUser,
        List<bool> toolSuccess,
        int timestampMs,
        int inputTokens,
        int outputTokens,
      })> Function(String sessionId) messagesOf;

  /// 聚合指定 Agent 的统计。
  OxAgentStats aggregate(String agentId) {
    final sessionIds = sessionsOf(agentId);
    var messageCount = 0;
    var toolCallCount = 0;
    var failedToolCalls = 0;
    var inputTokens = 0;
    var outputTokens = 0;
    final hourBuckets = <int, int>{};

    for (final sessionId in sessionIds) {
      for (final message in messagesOf(sessionId)) {
        messageCount++;
        toolCallCount += message.toolSuccess.length;
        failedToolCalls += message.toolSuccess.where((ok) => !ok).length;
        inputTokens += message.inputTokens;
        outputTokens += message.outputTokens;
        if (message.timestampMs > 0) {
          final hour = DateTime.fromMillisecondsSinceEpoch(
            message.timestampMs,
          ).hour;
          hourBuckets[hour] = (hourBuckets[hour] ?? 0) + 1;
        }
      }
    }

    // 找最活跃的连续两小时窗口。
    var bestStart = -1;
    var bestCount = 0;
    for (var hour = 0; hour < 24; hour++) {
      final count = (hourBuckets[hour] ?? 0) +
          (hourBuckets[(hour + 1) % 24] ?? 0);
      if (count > bestCount) {
        bestCount = count;
        bestStart = hour;
      }
    }

    return OxAgentStats(
      sessionCount: sessionIds.length,
      messageCount: messageCount,
      toolCallCount: toolCallCount,
      failedToolCallCount: failedToolCalls,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      activeHourStart: bestCount > 0 ? bestStart : -1,
      activeHourEnd: bestCount > 0 ? (bestStart + 2) % 24 : -1,
      activeHourShare: messageCount > 0 ? bestCount / messageCount : 0.0,
    );
  }
}
