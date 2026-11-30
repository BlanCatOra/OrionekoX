import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

enum MemoryLayer { l0Raw, l1Summary, l2Structured, l3LongTerm }

enum MemorySortMode { relevance, recency }

class _MemoryRecord {
  _MemoryRecord({
    required this.id,
    required this.l0,
    required this.l1,
    required this.l2,
    required this.l3,
    required this.sourceSession,
    required this.ageLabel,
    required this.hitCount,
    required this.confidence,
    this.pinned = false,
    this.stale = false,
  });

  final String id;
  String l0;
  String l1;
  String l2;
  String l3;
  final String sourceSession;
  final String ageLabel;
  final int hitCount;
  final double confidence;
  bool pinned;
  bool stale;
  bool markedWrong = false;
}

class MemoryPage extends StatefulWidget {
  const MemoryPage({super.key, this.onOpenSourceSession, this.providers});

  final void Function(String sessionId)? onOpenSourceSession;

  /// 全局状态容器；传入后显示真实记忆记录。
  final OxAppProviders? providers;

  @override
  State<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<MemoryPage> {
  MemoryLayer _layer = MemoryLayer.l1Summary;
  MemorySortMode _sortMode = MemorySortMode.relevance;
  final TextEditingController _recallController = TextEditingController();
  String _recallQuery = '';

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onProvidersChanged);
  }

  void _onProvidersChanged() {
    if (mounted) setState(() {});
  }

  /// 删除一条记录：有 providers 时写回存储，否则只改本地演示数据。
  void _removeRecord(_MemoryRecord record) {
    final store = widget.providers?.memoryStore;
    if (store != null) {
      final agentId = widget.providers!.currentAgentId;
      for (final layer in OxMemoryLayer.values) {
        store.remove(agentId, record.id, layer);
      }
      widget.providers!.persistNow();
      if (mounted) setState(() {});
    } else {
      setState(() => _records.removeWhere((e) => e.id == record.id));
    }
  }

  /// 真实记忆记录；没有 providers 时用演示数据。
  ///
  /// 存储按 L1/L2/L3 三层保存，页面按 L0-L3 四层展示：L1 记录填到 l1，
  /// L2 填到 l2，L3 填到 l3，l0 留空表示没有更细的原始层。
  List<_MemoryRecord> get _liveRecords {
    final store = widget.providers?.memoryStore;
    if (store == null) return const <_MemoryRecord>[];
    final agentId = widget.providers!.currentAgentId;
    final records = store.recordsOf(agentId);
    return records
        .map(
          (r) => _MemoryRecord(
            id: r.id,
            l0: '',
            l1: r.layer == OxMemoryLayer.l1 ? r.content : '',
            l2: r.layer == OxMemoryLayer.l2 ? r.content : '',
            l3: r.layer == OxMemoryLayer.l3 ? r.content : '',
            sourceSession: r.sourceSession,
            ageLabel: r.updatedAt.isEmpty ? '未知' : r.updatedAt,
            hitCount: 0,
            confidence: 1.0,
          ),
        )
        .toList();
  }

  /// 当前展示的记录来源。
  List<_MemoryRecord> get _source =>
      widget.providers == null ? _records : _liveRecords;

  final List<_MemoryRecord> _records = <_MemoryRecord>[
    _MemoryRecord(
      id: 'm1',
      l0: '示例项目计划在下周整理阅读资料。',
      l1: '下周整理示例项目资料。',
      l2: 'topic: reading | schedule: next_week',
      l3: '示例资料整理计划。',
      sourceSession: '示例会话 · 项目资料',
      ageLabel: '2 小时前',
      hitCount: 18,
      confidence: 0.98,
      pinned: true,
    ),
    _MemoryRecord(
      id: 'm2',
      l0: '示例项目计划在下周整理阅读资料。',
      l1: '下周整理示例项目资料。',
      l2: 'topic: reading | schedule: next_week',
      l3: '示例资料整理计划。',
      sourceSession: '示例会话 · 阅读记录',
      ageLabel: '3 个月前创建 · 上周标为过时',
      hitCount: 2,
      confidence: 0.42,
      stale: true,
    ),
    _MemoryRecord(
      id: 'm3',
      l0: '示例项目计划在下周整理阅读资料。',
      l1: '下周整理示例项目资料。',
      l2: 'topic: reading | schedule: next_week',
      l3: '示例资料整理计划。',
      sourceSession: '示例会话 · 日程安排',
      ageLabel: '1 天前',
      hitCount: 11,
      confidence: 0.94,
    ),
  ];

  @override
  void dispose() {
    widget.providers?.removeListener(_onProvidersChanged);
    _recallController.dispose();
    super.dispose();
  }

  List<_MemoryRecord> get _visibleRecords {
    final q = _recallQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? List<_MemoryRecord>.from(_source)
        : _source.where((r) {
            return r.l0.toLowerCase().contains(q) ||
                r.l1.toLowerCase().contains(q) ||
                r.l2.toLowerCase().contains(q) ||
                r.l3.toLowerCase().contains(q);
          }).toList();

    filtered.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (_sortMode == MemorySortMode.relevance) {
        return b.confidence.compareTo(a.confidence);
      }
      return b.hitCount.compareTo(a.hitCount);
    });
    return filtered;
  }

  String _contentForLayer(_MemoryRecord r) {
    switch (_layer) {
      case MemoryLayer.l0Raw:
        return r.l0;
      case MemoryLayer.l1Summary:
        return r.l1;
      case MemoryLayer.l2Structured:
        return r.l2;
      case MemoryLayer.l3LongTerm:
        return r.l3;
    }
  }

  String _layerLabel(MemoryLayer l) {
    switch (l) {
      case MemoryLayer.l0Raw:
        return 'L0 原文';
      case MemoryLayer.l1Summary:
        return 'L1 摘要';
      case MemoryLayer.l2Structured:
        return 'L2 结构化';
      case MemoryLayer.l3LongTerm:
        return 'L3 长期';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final items = _visibleRecords;

    return DecoratedBox(
      decoration: BoxDecoration(color: t.colors.canvas, gradient: t.canvasGradient),
      child: Scaffold(
        backgroundColor: const Color(0x00000000),
        extendBodyBehindAppBar: true,
        body: SafeArea(
          child: Column(
            children: [
              _buildTopBar(t),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.all(sp.pageHorizontal),
                  children: [
                    _buildRecallTester(t),
                    SizedBox(height: sp.md),
                    _buildLayerAndSortBar(t),
                    SizedBox(height: sp.md),
                    if (items.isEmpty)
                      OxEmptyState(
                        title: '没有命中的记忆',
                        actionHint: '尝试缩短检索词，或清空召回测试框查看全部记忆。',
                        actionLabel: '清空测试词',
                        onAction: () {
                          _recallController.clear();
                          setState(() => _recallQuery = '');
                        },
                      )
                    else
                      ...items.map(
                        (r) => Padding(
                          padding: EdgeInsets.only(bottom: sp.sm),
                          child: _buildMemoryCard(t, r),
                        ),
                      ),
                    SizedBox(height: sp.xl),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '记忆管理',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '共 ${_source.length} 条 · 常驻 ${_source.where((e) => e.pinned).length}',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          OxBadge(
            label: _layerLabel(_layer),
            tone: OxBadgeTone.accent,
          ),
        ],
      ),
    );

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.live,
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        child: inner,
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: inner,
    );
  }

  Widget _buildRecallTester(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('召回测试', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Row(
            children: [
              Expanded(
                child: OxTextField(
                  controller: _recallController,
                  hint: '输入问题测试会召回哪些记忆…',
                  onChanged: (v) => setState(() => _recallQuery = v),
                ),
              ),
              if (_recallQuery.isNotEmpty) ...[
                SizedBox(width: sp.sm),
                OxButton(
                  label: '清空',
                  tone: OxButtonTone.ghost,
                  onPressed: () {
                    _recallController.clear();
                    setState(() => _recallQuery = '');
                  },
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLayerAndSortBar(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: MemoryLayer.values.map((layer) {
            final selected = _layer == layer;
            return OxButton(
              label: _layerLabel(layer),
              tone: selected ? OxButtonTone.primary : OxButtonTone.secondary,
              onPressed: () => setState(() => _layer = layer),
            );
          }).toList(),
        ),
        SizedBox(height: sp.sm),
        Row(
          children: [
            Expanded(
              child: Text(
                '排序：${_sortMode == MemorySortMode.relevance ? '置信度 / 置顶' : '引用频次'}',
                style: t.typography.topBarSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            OxButton(
              label: _sortMode == MemorySortMode.relevance ? '按引用排序' : '按置信度',
              tone: OxButtonTone.ghost,
              onPressed: () {
                setState(() {
                  _sortMode = _sortMode == MemorySortMode.relevance
                      ? MemorySortMode.recency
                      : MemorySortMode.relevance;
                });
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMemoryCard(OxThemeTokens t, _MemoryRecord r) {
    final sp = t.spacing;
    final confidencePct = '${(r.confidence * 100).round()}%';

    return OxCard(
      highlighted: r.pinned,
      onTap: () => _openMemoryDetail(r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (r.pinned) const OxBadge(label: '常驻', tone: OxBadgeTone.accent),
              if (r.markedWrong)
                const OxBadge(label: '已标错', tone: OxBadgeTone.danger)
              else if (r.stale)
                const OxBadge(label: '已过时', tone: OxBadgeTone.warning)
              else
                OxBadge(label: '置信 $confidencePct', tone: OxBadgeTone.success),
              OxBadge(label: '引用 ${r.hitCount} 次', tone: OxBadgeTone.neutral),
            ],
          ),
          SizedBox(height: sp.sm),
          Text(
            _contentForLayer(r),
            style: _layer == MemoryLayer.l2Structured
                ? t.typography.mono
                : t.typography.body,
          ),
          SizedBox(height: sp.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${r.ageLabel} · ${r.sourceSession}',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openMemoryDetail(_MemoryRecord r) async {
    await OxSheet.show<void>(
      context,
      title: '记忆详情与溯源',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: _contentForLayer(r)),
        ],
        builder: (_, ctrls) {
          final editController = ctrls.first;
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
          final t = OxThemeScope.of(sheetCtx);
          final sp = t.spacing;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxTextField(
                label: '编辑当前层级 (${_layerLabel(_layer)})',
                controller: editController,
                maxLines: 3,
              ),
              SizedBox(height: sp.sm),
              OxListTile(
                title: '来源追溯',
                subtitle: r.sourceSession,
                trailing: const OxBadge(label: '查看对话', tone: OxBadgeTone.accent),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  widget.onOpenSourceSession?.call(r.sourceSession);
                },
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: [
                  OxButton(
                    label: r.pinned ? '取消常驻' : '设为常驻',
                    tone: OxButtonTone.secondary,
                    onPressed: () {
                      setState(() => r.pinned = !r.pinned);
                      setSheetState(() {});
                    },
                  ),
                  OxButton(
                    label: r.stale ? '取消过时' : '标记过时',
                    tone: OxButtonTone.secondary,
                    onPressed: () {
                      setState(() => r.stale = !r.stale);
                      setSheetState(() {});
                    },
                  ),
                  OxButton(
                    label: r.markedWrong ? '取消标错' : '标错',
                    tone: OxButtonTone.danger,
                    onPressed: () {
                      setState(() => r.markedWrong = !r.markedWrong);
                      setSheetState(() {});
                    },
                  ),
                ],
              ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  OxButton(
                    label: '删除',
                    tone: OxButtonTone.ghost,
                    onPressed: () async {
                      final confirmed = await OxDialog.confirm(
                        sheetCtx,
                        title: '删除记忆',
                        message: '删除后该条目将不再参与召回。',
                        destructive: true,
                      );
                      if (!confirmed) return;
                      _removeRecord(r);
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                  ),
                  const Spacer(),
                  OxButton(
                    label: '保存修改',
                    onPressed: () {
                      setState(() {
                        final text = editController.text.trim();
                        switch (_layer) {
                          case MemoryLayer.l0Raw:
                            r.l0 = text;
                          case MemoryLayer.l1Summary:
                            r.l1 = text;
                          case MemoryLayer.l2Structured:
                            r.l2 = text;
                          case MemoryLayer.l3LongTerm:
                            r.l3 = text;
                        }
                      });
                      Navigator.of(sheetCtx).pop();
                    },
                  ),
                ],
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
