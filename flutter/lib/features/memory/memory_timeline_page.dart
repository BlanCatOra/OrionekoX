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
    this.libraryAgentId,
  });

  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final OxMemoryChatTitles? chatTitles;
  final String? libraryAgentId;

  /// 共享状态；传入后读真实记忆。
  final OxAppProviders? providers;

  @override
  State<MemoryTimelinePage> createState() => _MemoryTimelinePageState();
}

class _MemoryTimelinePageState extends State<MemoryTimelinePage> {
  // 页面存储仅记住这次浏览选择的月份和各月份的滚动位置。
  String _month = '';
  OxMemoryStore? _indexedStore;
  int _indexedRevision = -1;
  String? _indexedAgent;
  List<OxMemoryRecord> _dated = const [];
  final _months = <String, List<OxMemoryRecord>>{};
  final _monthDates = <String, DateTime>{};

  String? _owner(OxAppProviders providers) {
    final scoped = widget.libraryAgentId;
    if (scoped == null) return providers.currentAgentId;
    return providers.activeAgentById(scoped)?.id;
  }

  void _index(OxMemoryStore store, String owner) {
    if (identical(store, _indexedStore) &&
        _indexedRevision == store.revision &&
        _indexedAgent == owner) {
      return;
    }
    _dated = OxMemoryRecord.newestFirst(store.recordsOf(owner));
    _months.clear();
    _monthDates.clear();
    for (final record in _dated) {
      final date = DateTime.tryParse(record.updatedAt)?.toLocal();
      final key = date == null ? 'undated' : '${date.year}/${date.month}';
      if (date != null) _monthDates[key] = date;
      (_months[key] ??= []).add(record);
    }
    final bucket = PageStorage.maybeOf(context);
    final storageKey = ('memoryTimelineMonth', widget.key, owner);
    final saved = bucket?.readState(context, identifier: storageKey);
    if (!identical(_indexedStore, store) || owner != _indexedAgent) {
      _month = saved is String ? saved : '';
    }
    if (_month.isNotEmpty && !_months.containsKey(_month)) {
      _month = '';
      bucket?.writeState(context, '', identifier: storageKey);
    }
    _indexedStore = store;
    _indexedAgent = owner;
    _indexedRevision = store.revision;
  }

  String _monthLabel(String key) {
    if (key.isEmpty) return '全部月份';
    final date = _monthDates[key];
    return date == null
        ? '日期未知'
        : MaterialLocalizations.of(context).formatMonthYear(date);
  }

  Future<void> _chooseMonth(String owner) async {
    final options = ['', ..._months.keys];
    final labels = [for (final key in options) _monthLabel(key)];
    final provider = widget.providers!;
    final revision = provider.memoryStore.revision;
    final choice = await OxSheet.show<String>(
      context,
      title: '选择月份',
      bodyHandlesScroll: true,
      child: ListenableBuilder(
        listenable: provider,
        builder: (context, _) {
          if (!mounted ||
              widget.providers != provider ||
              owner != _owner(provider) ||
              revision != provider.memoryStore.revision) {
            return const Text('时间线已更新，请重新选择月份。');
          }
          return ListView.builder(
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, i) => OxListTile(
              title: labels[i],
              selected: options[i] == _month,
              trailing: options[i] == _month
                  ? const Icon(Icons.check, size: 18)
                  : null,
              onTap: () => Navigator.pop(context, options[i]),
            ),
          );
        },
      ),
    );
    if (!mounted ||
        choice == null ||
        widget.providers != provider ||
        owner != _owner(provider) ||
        revision != provider.memoryStore.revision ||
        (choice.isNotEmpty && !_months.containsKey(choice))) {
      return;
    }
    PageStorage.maybeOf(context)?.writeState(
      context,
      choice,
      identifier: ('memoryTimelineMonth', widget.key, owner),
    );
    setState(() => _month = choice);
  }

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
    final providers = widget.providers;
    if (providers != null) {
      final owner = _owner(providers);
      if (owner == null) {
        return const OxPageScaffold(title: '记忆时间线', children: [Text('此 Agent 已不可用。')]);
      }
      _index(providers.memoryStore, owner);
      final records = _months[_month] ?? _dated;
      final titles = widget.chatTitles?.call(owner) ?? const <String, String>{};
      return OxPageScaffold(
        key: PageStorageKey((owner, _month)),
        title: '记忆时间线',
        subtitle: _month.isEmpty ? null : _monthLabel(_month),
        showSubtitle: _month.isNotEmpty,
        trailing: _months.length < 2 && _month.isEmpty
            ? null
            : IconButton(
                tooltip: '按月份查看',
                icon: Icon(
                  _month.isEmpty
                      ? Icons.calendar_month_outlined
                      : Icons.calendar_month,
                ),
                onPressed: () => _chooseMonth(owner),
              ),
        listDelegate: records.isEmpty
            ? null
            : SliverChildBuilderDelegate(
                (context, i) => _recordCard(context, records[i], titles),
                childCount: records.length,
              ),
        children: [
          if (records.isEmpty)
            OxCard(
              child: Text('当前 Agent 还没有记忆记录。', style: t.typography.bodyMuted),
            ),
        ],
      );
    }

    return OxPageScaffold(
      title: '记忆时间线',
      children: [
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
