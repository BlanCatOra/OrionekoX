import 'memory_labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 记忆时间线。
///
/// 按更新时间倒序列出当前 Agent 的真实记忆记录；没有记录时显示空态，
/// 不填演示条目。未传 providers 时保留原有演示数据。
class MemoryTimelinePage extends StatefulWidget {
  const MemoryTimelinePage({super.key, this.providers, this.onOpenSource});

  final ValueChanged<OxMemoryRecord>? onOpenSource;

  /// 共享状态；传入后读真实记忆。
  final OxAppProviders? providers;

  @override
  State<MemoryTimelinePage> createState() => _MemoryTimelinePageState();
}

class _MemoryTimelinePageState extends State<MemoryTimelinePage> {
  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(MemoryTimelinePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.providers == oldWidget.providers) return;
    oldWidget.providers?.removeListener(_onChanged);
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 演示数据：仅在没有 providers 时使用。
  static const List<(String, String, String)> _demo =
      <(String, String, String)>[
    ('今天 19:00', '新增长期记忆', 'material_ui 导入规范（置信 98%）'),
    ('昨天 21:15', '引用 4 次', '360dp 窄屏防溢出规则'),
    ('上周', '标记过时', '旧版 OxGlassBlurTier 整数参数'),
  ];

  /// 当前 Agent 的真实记忆，按更新时间倒序。
  List<OxMemoryRecord> get _records {
    final providers = widget.providers;
    if (providers == null) return const <OxMemoryRecord>[];
    final records = providers.memoryStore.recordsOf(providers.currentAgentId);
    final dated = [
      for (final (index, record) in records.indexed)
        (record: record, time: DateTime.tryParse(record.updatedAt), index: index),
    ];
    dated.sort((a, b) {
      final first = a.time;
      final second = b.time;
      if (first == null && second != null) return 1;
      if (first != null && second == null) return -1;
      final order = second?.compareTo(first!) ?? 0;
      return order == 0 ? a.index.compareTo(b.index) : order;
    });
    return [for (final row in dated) row.record];
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final hasLive = widget.providers != null;
    final records = _records;

    return OxPageScaffold(
      title: '记忆时间线',
      subtitle: hasLive
          ? (records.isEmpty ? '当前 Agent 暂无记忆' : '共 ${records.length} 条')
          : '形成、引用与过时轨迹',
      children: [
        if (hasLive && records.isEmpty)
          OxCard(
            child: Text(
              '当前 Agent 还没有记忆记录。对话中产生的偏好与事实会出现在这里。',
              style: t.typography.bodyMuted,
            ),
          )
        else if (hasLive)
          ...records.map(
            (r) => Padding(
              padding: EdgeInsets.only(bottom: sp.sm),
              child: OxCard(
                onTap: widget.onOpenSource == null ? null : () => widget.onOpenSource!(r),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: t.colors.brandPrimary,
                          ),
                        ),
                        SizedBox(width: sp.xs + 2),
                        Expanded(
                          child: Text(
                            r.layer.label,
                            style: t.typography.cardTitle,
                          ),
                        ),
                        OxBadge(
                          label: r.updatedAt.isEmpty ? '未知时间' : memoryDateLabel(context, r.updatedAt),
                          tone: OxBadgeTone.neutral,
                        ),
                      ],
                    ),
                    SizedBox(height: sp.xs),
                    Text(r.content, style: t.typography.bodyMuted),
                  ],
                ),
              ),
            ),
          )
        else
          ..._demo.map(
            (e) => Padding(
              padding: EdgeInsets.only(bottom: sp.sm),
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: e.$2.contains('过时')
                                ? t.colors.statusWarning
                                : t.colors.brandPrimary,
                          ),
                        ),
                        SizedBox(width: sp.xs + 2),
                        Expanded(
                          child: Text(e.$2, style: t.typography.cardTitle),
                        ),
                        OxBadge(label: e.$1, tone: OxBadgeTone.neutral),
                      ],
                    ),
                    SizedBox(height: sp.xs),
                    Text(e.$3, style: t.typography.bodyMuted),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
