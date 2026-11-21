import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_collection_store.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum CollectionKind { card, quote, file, project }

class _CollectionItem {
  _CollectionItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.excerpt,
    required this.sourceName,
    required this.timeBucket,
    required this.savedAt,
    required this.linkedSession,
    required this.tags,
  });

  final String id;
  final CollectionKind kind;
  final String title;
  final String excerpt;
  final String sourceName;
  final String timeBucket;
  final String savedAt;
  final String linkedSession;
  final List<String> tags;
}

class CollectionPage extends StatefulWidget {
  const CollectionPage({super.key, this.onJumpToSession, this.providers});

  final void Function(String sessionName)? onJumpToSession;

  /// 全局状态容器；传入后显示真实收藏。
  final OxAppProviders? providers;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  bool _cardView = true;
  String _typeFilter = '全部';
  String _timeFilter = '全部时间';
  String _sourceFilter = '全部来源';

  @override
  void initState() {
    super.initState();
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

  /// 真实收藏条目；没有 providers 时为空。
  List<_CollectionItem> get _liveItems {
    final store = widget.providers?.collectionStore;
    if (store == null) return const <_CollectionItem>[];
    return store.entries
        .map(
          (e) => _CollectionItem(
            id: e.id,
            kind: _kindOf(e.kind),
            title: e.title,
            excerpt: e.excerpt,
            sourceName: e.sourceName,
            timeBucket: e.timeBucket,
            savedAt: e.savedAt,
            linkedSession: e.linkedSession,
            tags: e.tags,
          ),
        )
        .toList();
  }

  /// 存储类型映射到页面类型。
  CollectionKind _kindOf(OxCollectionKind kind) {
    switch (kind) {
      case OxCollectionKind.card:
        return CollectionKind.card;
      case OxCollectionKind.quote:
        return CollectionKind.quote;
      case OxCollectionKind.file:
        return CollectionKind.file;
      case OxCollectionKind.project:
        return CollectionKind.project;
    }
  }

  OxCollectionKind _storeKindOf(CollectionKind kind) {
    switch (kind) {
      case CollectionKind.card:
        return OxCollectionKind.card;
      case CollectionKind.quote:
        return OxCollectionKind.quote;
      case CollectionKind.file:
        return OxCollectionKind.file;
      case CollectionKind.project:
        return OxCollectionKind.project;
    }
  }

  /// 当前数据源。
  List<_CollectionItem> get _source =>
      widget.providers == null ? _items : _liveItems;

  final List<_CollectionItem> _items = <_CollectionItem>[
    _CollectionItem(
      id: 'c1',
      kind: CollectionKind.card,
      title: '令牌驱动三主题规范卡',
      excerpt: '所有颜色与圆角从 OxThemeScope.of(context) 读取，禁止硬编码。',
      sourceName: '对话',
      timeBucket: '今天',
      savedAt: '2026-11-14 19:00',
      linkedSession: '示例会话 · 项目资料',
      tags: <String>['设计系统', 'Flutter'],
    ),
    _CollectionItem(
      id: 'c2',
      kind: CollectionKind.quote,
      title: '环境先于指令 · Polaris',
      excerpt: '“AI 需要更清晰的场景才能做更好的事；工具执行后成为下一轮的证据。”',
      sourceName: '对话',
      timeBucket: '本周',
      savedAt: '2026-11-13 21:15',
      linkedSession: '会话 #08 · 架构对齐',
      tags: <String>['产品哲学'],
    ),
    _CollectionItem(
      id: 'c3',
      kind: CollectionKind.file,
      title: 'ox_tokens.dart',
      excerpt: 'lib/core/design_tokens/ox_tokens.dart · 132 行令牌定义',
      sourceName: '工作区',
      timeBucket: '今天',
      savedAt: '2026-11-14 17:30',
      linkedSession: '示例会话 · 日程安排',
      tags: <String>['源码'],
    ),
    _CollectionItem(
      id: 'c4',
      kind: CollectionKind.project,
      title: 'OrionekoX 移动端重构',
      excerpt: '包含外壳、聊天、记忆、上下文治理、生活联动十大模块。',
      sourceName: '工作区',
      timeBucket: '本周',
      savedAt: '2026-11-12 14:00',
      linkedSession: '会话 #06 · 项目立项',
      tags: <String>['里程碑'],
    ),
  ];

  String _kindLabel(CollectionKind k) {
    switch (k) {
      case CollectionKind.card:
        return '卡片';
      case CollectionKind.quote:
        return '引用';
      case CollectionKind.file:
        return '文件';
      case CollectionKind.project:
        return '项目';
    }
  }

  OxBadgeTone _kindTone(CollectionKind k) {
    switch (k) {
      case CollectionKind.card:
        return OxBadgeTone.accent;
      case CollectionKind.quote:
        return OxBadgeTone.success;
      case CollectionKind.file:
        return OxBadgeTone.warning;
      case CollectionKind.project:
        return OxBadgeTone.neutral;
    }
  }

  List<_CollectionItem> get _filtered {
    return _source.where((item) {
      if (_typeFilter != '全部' && _kindLabel(item.kind) != _typeFilter) {
        return false;
      }
      if (_timeFilter != '全部时间' && item.timeBucket != _timeFilter) {
        return false;
      }
      if (_sourceFilter != '全部来源' && item.sourceName != _sourceFilter) {
        return false;
      }
      return true;
    }).toList();
  }

  void _onReorder(int oldIndex, int newIndex) {
    final visible = _filtered;
    if (oldIndex < newIndex) newIndex -= 1;
    final moved = visible[oldIndex];
    final target = visible[newIndex];
    final store = widget.providers?.collectionStore;
    if (store != null) {
      // 真实存储：按目标位置逐次移动，保持与页面一致。
      final currentIndex = store.entries.indexWhere((e) => e.id == moved.id);
      final targetIndex = store.entries.indexWhere((e) => e.id == target.id);
      if (currentIndex >= 0 && targetIndex >= 0) {
        while (store.entries.indexWhere((e) => e.id == moved.id) <
            store.entries.indexWhere((e) => e.id == target.id)) {
          if (!store.moveDown(moved.id)) break;
        }
        while (store.entries.indexWhere((e) => e.id == moved.id) >
            store.entries.indexWhere((e) => e.id == target.id)) {
          if (!store.moveUp(moved.id)) break;
        }
      }
      widget.providers!.persistNow();
      if (mounted) setState(() {});
      return;
    }
    setState(() {
      _items.remove(moved);
      final targetIdx = _items.indexOf(target);
      _items.insert(targetIdx < 0 ? _items.length : targetIdx, moved);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final list = _filtered;

    return OxPageScaffold(
      title: '收藏与资料库',
      subtitle: '产出变成可复用对象 · 支持拖拽排序',
      trailing: OxButton(
        label: '+ 从对话保存',
        tone: OxButtonTone.ghost,
        onPressed: _openSaveFromChatSheet,
      ),
      children: [
        _buildFilterControls(t),
        SizedBox(height: sp.sm),
        Row(
          children: [
            Expanded(
              child: Text(
                '共 ${list.length} 项（长按右侧手柄拖拽排序）',
                style: t.typography.topBarSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            OxButton(
              label: _cardView ? '切为列表视图' : '切为卡片视图',
              tone: OxButtonTone.secondary,
              onPressed: () => setState(() => _cardView = !_cardView),
            ),
          ],
        ),
        SizedBox(height: sp.md),
        if (list.isEmpty)
          OxEmptyState(
            icon: Icons.collections_bookmark_outlined,
            title: '没有符合筛选条件的收藏',
            actionHint: '重置筛选条件，或从当前对话保存新的卡片与引用。',
            actionLabel: '重置筛选',
            onAction: () => setState(() {
              _typeFilter = '全部';
              _timeFilter = '全部时间';
              _sourceFilter = '全部来源';
            }),
          )
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: list.length,
            onReorderItem: _onReorder,
            itemBuilder: (ctx, i) {
              final item = list[i];
              return Padding(
                key: ValueKey<String>(item.id),
                padding: EdgeInsets.only(bottom: sp.sm),
                child: _buildItemWidget(t, item, i),
              );
            },
          ),
      ],
    );
  }

  Widget _buildFilterControls(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: sp.xs + 2,
          runSpacing: sp.xs + 2,
          children: <String>['全部', '卡片', '引用', '文件', '项目'].map((f) {
            return OxButton(
              label: f,
              tone: _typeFilter == f
                  ? OxButtonTone.primary
                  : OxButtonTone.secondary,
              onPressed: () => setState(() => _typeFilter = f),
            );
          }).toList(),
        ),
        SizedBox(height: sp.xs + 2),
        Wrap(
          spacing: sp.xs + 2,
          runSpacing: sp.xs + 2,
          children: [
            ...<String>['全部时间', '今天', '本周'].map((tm) {
              return OxButton(
                label: tm,
                tone: _timeFilter == tm
                    ? OxButtonTone.primary
                    : OxButtonTone.ghost,
                onPressed: () => setState(() => _timeFilter = tm),
              );
            }),
            ...<String>['全部来源', '对话', '工作区'].map((src) {
              return OxButton(
                label: src,
                tone: _sourceFilter == src
                    ? OxButtonTone.primary
                    : OxButtonTone.ghost,
                onPressed: () => setState(() => _sourceFilter = src),
              );
            }),
          ],
        ),
      ],
    );
  }

  Widget _buildItemWidget(OxThemeTokens t, _CollectionItem item, int index) {
    final sp = t.spacing;
    final dragHandle = ReorderableDragStartListener(
      index: index,
      child: Padding(
        padding: EdgeInsets.only(left: sp.sm),
        child: Icon(Icons.drag_handle, size: 18, color: t.colors.inkMuted),
      ),
    );

    if (!_cardView) {
      return OxCard(
        padding: EdgeInsets.zero,
        child: OxListTile(
          title: item.title,
          subtitle: '${_kindLabel(item.kind)} · ${item.sourceName} · ${item.savedAt}',
          trailing: dragHandle,
          showDivider: false,
          onTap: () => _openDetailSheet(item),
        ),
      );
    }

    return OxCard(
      onTap: () => _openDetailSheet(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OxBadge(label: _kindLabel(item.kind), tone: _kindTone(item.kind)),
              SizedBox(width: sp.xs + 2),
              Expanded(
                child: Text(
                  item.title,
                  style: t.typography.cardTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              dragHandle,
            ],
          ),
          SizedBox(height: sp.xs),
          Text(
            item.excerpt,
            style: t.typography.bodyMuted,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: sp.xs),
          Text(
            '${item.sourceName} · ${item.savedAt}',
            style: t.typography.topBarSubtitle,
          ),
        ],
      ),
    );
  }

  Future<void> _openDetailSheet(_CollectionItem item) async {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    await OxSheet.show<void>(
      context,
      title: '收藏详情 · ${item.title}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: sp.xs + 2,
            runSpacing: sp.xs,
            children: [
              OxBadge(label: _kindLabel(item.kind), tone: _kindTone(item.kind)),
              ...item.tags.map((tag) => OxBadge(label: '#$tag')),
            ],
          ),
          SizedBox(height: sp.sm),
          Text(item.excerpt, style: t.typography.body),
          SizedBox(height: sp.sm),
          Text('原始出处：${item.sourceName} · ${item.linkedSession}',
              style: t.typography.bodyMuted),
          Text('保存时间：${item.savedAt}', style: t.typography.topBarSubtitle),
          SizedBox(height: sp.md),
          Row(
            children: [
              OxButton(
                label: '删除',
                tone: OxButtonTone.danger,
                onPressed: () {
                  final providers = widget.providers;
                  if (providers != null) {
                    providers.collectionStore.remove(item.id);
                    providers.persistNow();
                  } else {
                    _items.removeWhere((e) => e.id == item.id);
                  }
                  if (mounted) setState(() {});
                  Navigator.of(context).pop();
                },
              ),
              const Spacer(),
              OxButton(
                label: '跳转关联会话',
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onJumpToSession?.call(item.linkedSession);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openSaveFromChatSheet() async {
    CollectionKind kind = CollectionKind.card;

    await OxSheet.show<void>(
      context,
      title: '从对话保存为对象',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: '新对话产出卡片'),
          TextEditingController(text: '从当前对话提取的可复用结论。'),
          TextEditingController(text: '对话摘录'),
        ],
        builder: (_, ctrls) {
          final titleCtrl = ctrls[0];
          final excerptCtrl = ctrls[1];
          final tagCtrl = ctrls[2];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
          final sp = OxThemeScope.of(ctx).spacing;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: sp.xs + 2,
                children: CollectionKind.values.map((k) {
                  return OxButton(
                    label: _kindLabel(k),
                    tone: kind == k
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () => setSheetState(() => kind = k),
                  );
                }).toList(),
              ),
              SizedBox(height: sp.sm),
              OxTextField(label: '标题', controller: titleCtrl),
              SizedBox(height: sp.sm),
              OxTextField(label: '内容摘要', controller: excerptCtrl, maxLines: 2),
              SizedBox(height: sp.sm),
              OxTextField(label: '标签', controller: tagCtrl),
              SizedBox(height: sp.md),
              OxButton(
                label: '保存到收藏库',
                expanded: true,
                onPressed: () {
                  final title = titleCtrl.text.trim();
                  final excerpt = excerptCtrl.text.trim();
                  final tag = tagCtrl.text.trim();
                  final id = 'col_${DateTime.now().millisecondsSinceEpoch}';
                  final providers = widget.providers;
                  if (providers != null) {
                    providers.collectionStore.upsert(
                      OxCollectionEntry(
                        id: id,
                        kind: _storeKindOf(kind),
                        title: title.isEmpty ? '新对话产出卡片' : title,
                        excerpt: excerpt,
                        sourceName: '对话',
                        timeBucket: '今天',
                        savedAt: '刚刚',
                        linkedSession: '当前对话',
                        tags: tag.isEmpty ? const <String>[] : <String>[tag],
                      ),
                    );
                    providers.persistNow();
                  } else {
                    _items.insert(
                      0,
                      _CollectionItem(
                        id: id,
                        kind: kind,
                        title: title,
                        excerpt: excerpt,
                        sourceName: '对话',
                        timeBucket: '今天',
                        savedAt: '刚刚',
                        linkedSession: '示例会话 · 当前对话',
                        tags: <String>[tag],
                      ),
                    );
                  }
                  if (mounted) setState(() {});
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          );
            },
          );
        },
      ),
    );
  }
}
