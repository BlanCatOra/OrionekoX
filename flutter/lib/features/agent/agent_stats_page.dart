import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_stats_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';

class AgentStatsPage extends StatefulWidget {
  const AgentStatsPage({super.key, this.providers, this.runtime});

  final OxAppProviders? providers;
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

  OxAgentStats get _stats {
    final providers = widget.providers;
    final runtime = widget.runtime;
    if (providers == null || runtime == null) {
      return const OxAgentStats();
    }
    final agentId = providers.currentAgentId;
    final counted = <(String, String)>{};
    final service = OxAgentStatsService(
      sessionsOf: (id) => runtime.sessions
          .where((s) => s.agentId == id)
          .map((s) => s.id)
          .toList(),
      messagesOf: (sessionId) => runtime
          .uniqueActivityOf(sessionId, counted)
          .map(
            (m) => (
              isUser: m.isUser,
              toolSuccess: m.toolChain.map((t) => t.success).toList(),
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
    final stats = _stats;
    final pv = widget.providers;
    final agent = pv?.resolveAgent(pv.currentAgentId);

    return OxPageScaffold(
      title: '使用统计',
      children: [
        if (agent != null) ...[
          OxCard(
            child: Row(
              children: [
                OxAvatar(
                  name: agent.name,
                  avatarSpec: agent.avatar,
                  size: 38,
                  isAssistant: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        agent.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.cardTitle,
                      ),
                      Text(
                        agent.model.isEmpty ? '跟随当前默认模型' : agent.model,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(
                          color: t.colors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: sp.md),
        ],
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
                    Text('总对话数', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    OxSpringCounter(
                      value: stats.sessionCount.toDouble(),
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
                    Text('工具调用', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    OxSpringCounter(
                      value: stats.toolCallCount.toDouble(),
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
        if (stats.toolCallCount > 0) ...[
          SizedBox(height: sp.sm),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('工具执行成功率', style: t.typography.label),
                    ),
                    Text(
                      '${(stats.toolSuccessRate * 100).round()}%',
                      style: t.typography.mono.copyWith(
                        fontWeight: FontWeight.w700,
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
                subtitle: stats.tokenLabel,
              ),
              OxListTile(
                leading: Icon(
                  Icons.schedule_rounded,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: '活跃时段',
                subtitle: stats.activeHourLabel,
              ),
              OxListTile(
                leading: Icon(
                  Icons.verified_outlined,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: '工具成功率',
                subtitle: stats.toolCallCount == 0
                    ? '暂无调用'
                    : '${(stats.toolSuccessRate * 100).round()}%（${stats.toolCallCount - stats.failedToolCallCount}/${stats.toolCallCount}）',
              ),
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
