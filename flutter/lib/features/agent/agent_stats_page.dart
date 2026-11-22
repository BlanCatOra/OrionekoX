import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_stats_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class AgentStatsPage extends StatefulWidget {
  const AgentStatsPage({super.key, this.providers, this.runtime});

  /// 全局状态容器；传入后显示真实统计。
  final OxAppProviders? providers;

  /// 聊天运行时；统计从它的会话与消息聚合。
  final OxChatRuntimeController? runtime;

  @override
  State<AgentStatsPage> createState() => _AgentStatsPageState();
}

class _AgentStatsPageState extends State<AgentStatsPage> {
  @override
  void initState() {
    super.initState();
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 聚合当前 Agent 的真实统计；缺少来源时返回空统计。
  OxAgentStats get _stats {
    final providers = widget.providers;
    final runtime = widget.runtime;
    if (providers == null || runtime == null) {
      return const OxAgentStats();
    }
    final agentId = providers.currentAgentId;
    final service = OxAgentStatsService(
      sessionsOf: (id) => runtime.sessions
          .where((s) => s.agentId == id)
          .map((s) => s.id)
          .toList(),
      messagesOf: (sessionId) => runtime
          .messagesOf(sessionId)
          .map(
            (m) => (
              isUser: m.isUser,
              toolSuccess: m.toolChain.map((t) => t.success).toList(),
              // 旧记录没有毫秒时间戳，回读为 0，服务据此把活跃时段标为未知。
              timestampMs: m.createdAtMs,
              inputTokens: m.inputTokens,
              outputTokens: m.outputTokens,
            ),
          )
          .toList(),
    );
    return service.aggregate(agentId);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final hasLive = widget.providers != null && widget.runtime != null;
    final stats = _stats;

    return OxPageScaffold(
      title: 'Agent 使用统计',
      subtitle: hasLive
          ? (stats.hasData ? '当前 Agent 汇总' : '当前 Agent 暂无数据')
          : '近 30 天汇总',
      children: [
        Row(
          children: [
            Expanded(
              child: OxMaterialBevelFrame(
                backgroundColor: t.colors.surface,
                borderRadius: t.radius.cardBorderRadius.topLeft.x,
                isDark: t.brightness == Brightness.dark,
                padding: EdgeInsets.all(sp.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.forum_outlined,
                          size: 14,
                          color: t.colors.inkMuted,
                        ),
                        SizedBox(width: sp.xs),
                        Expanded(
                          child: Text(
                            '总对话数',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.label,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: sp.xs),
                    OxSpringCounter(
                      value: (hasLive ? stats.sessionCount : 42).toDouble(),
                      style: t.typography.display.copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: OxMaterialBevelFrame(
                backgroundColor: t.colors.surface,
                borderRadius: t.radius.cardBorderRadius.topLeft.x,
                isDark: t.brightness == Brightness.dark,
                padding: EdgeInsets.all(sp.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.handyman_outlined,
                          size: 14,
                          color: t.colors.inkMuted,
                        ),
                        SizedBox(width: sp.xs),
                        Expanded(
                          child: Text(
                            '工具调用',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.label,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: sp.xs),
                    OxSpringCounter(
                      value: (hasLive ? stats.toolCallCount : 129).toDouble(),
                      style: t.typography.display.copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (hasLive && stats.toolCallCount > 0) ...[
          SizedBox(height: sp.sm),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('工具执行健康度', style: t.typography.label),
                    ),
                    Text(
                      '${(stats.toolSuccessRate * 100).round()}%',
                      style: t.typography.mono.copyWith(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w700,
                        color: t.colors.contentPrimary,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.xs),
                OxSpringProgressBar(
                  value: stats.toolSuccessRate.clamp(0.0, 1.0),
                  segments: 5,
                  trackColor: t.colors.surfaceMuted,
                  fillColor: t.colors.statusSuccess,
                ),
              ],
            ),
          ),
        ],
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.token_outlined,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: 'Token 消耗',
                subtitle: hasLive ? stats.tokenLabel : '输入 184k · 输出 62k',
              ),
              OxListTile(
                leading: Icon(
                  Icons.schedule_rounded,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: '活跃时段',
                subtitle: hasLive
                    ? stats.activeHourLabel
                    : '19:00 – 23:00（占比 64%）',
                showDivider: hasLive,
              ),
              if (hasLive)
                OxListTile(
                  leading: Icon(
                    Icons.verified_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '工具成功率',
                  subtitle: stats.toolCallCount == 0
                      ? '暂无调用'
                      : '${(stats.toolSuccessRate * 100).round()}%'
                          '（${stats.toolCallCount - stats.failedToolCallCount}'
                          '/${stats.toolCallCount}）',
                ),
              if (hasLive)
                OxListTile(
                  leading: Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '消息总数',
                  subtitle: '${stats.messageCount}',
                  showDivider: false,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
