import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'memory_labels.dart';

/// 记忆时间线。
///
/// 按更新时间倒序列出当前 Agent 的真实记忆记录；没有记录时显示空态，
/// 不填演示条目。未传 providers 时保留原有演示数据。
class MemoryTimelinePage extends StatefulWidget {
  const MemoryTimelinePage({
    super.key,
    this.providers,
    this.onOpenSource,
    this.chatTitles,
  });

  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final OxMemoryChatTitles? chatTitles;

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

  static final _firstVisible = RegExp(r'\S');
  static final _whitespace = RegExp(r'\s+');

  String _excerpt(String content) {
    final start = content.indexOf(_firstVisible);
    if (start < 0) return '';
    final range = CharacterRange.at(content, start)..expandNext(80);
    final text = range.current.replaceAll(_whitespace, ' ').trimRight();
    return range.stringAfterLength == 0 ? text : '$text…';
  }

  Widget _recordCard(
    BuildContext context,
    OxMemoryRecord record,
    Map<String, String> titles,
  ) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final open = widget.onOpenSource;
    final source = record.javaSource?.file ?? titles[record.sourceSession];
    return Padding(
      padding: EdgeInsets.only(bottom: sp.sm),
      child: OxCard(
        onTap: open == null ? null : () => open(record),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.start,
              spacing: sp.sm,
              overflowSpacing: sp.xs,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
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
                    Flexible(
                      child: Text(
                        record.layer.label,
                        style: t.typography.cardTitle,
                      ),
                    ),
                  ],
                ),
                OxBadge(
                  label: record.updatedAt.isEmpty
                      ? '未知时间'
                      : memoryDateLabel(context, record.updatedAt),
                  tone: OxBadgeTone.neutral,
                ),
              ],
            ),
            SizedBox(height: sp.xs),
            Text(
              open == null ? record.content : _excerpt(record.content),
              style: t.typography.bodyMuted,
              maxLines: open == null ? null : 3,
              overflow: open == null ? null : TextOverflow.ellipsis,
            ),
            if (source != null && source.trim().isNotEmpty) ...[
              SizedBox(height: sp.xs),
              Text(
                '来源 · ${source.trim()}',
                style: t.typography.label.copyWith(
                  color: t.colors.contentSecondary,
                  fontWeight: FontWeight.normal,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final hasLive = widget.providers != null;
    final records = _records;
    final agentId = widget.providers?.currentAgentId;
    final titles = agentId == null
        ? const <String, String>{}
        : widget.chatTitles?.call(agentId) ?? const <String, String>{};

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
          for (final record in records) _recordCard(context, record, titles)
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
