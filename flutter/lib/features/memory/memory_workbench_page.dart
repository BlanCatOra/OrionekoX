import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _MemoryViewTab { library, recall, embedding }

class MemoryWorkbenchPage extends StatefulWidget {
  const MemoryWorkbenchPage({
    super.key,
    this.onJumpToSession,
    this.providers,
    this.onOpenSource,
    this.onOpenTimeline,
  });

  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final VoidCallback? onOpenTimeline;

  final void Function(String sessionId)? onJumpToSession;
  final OxAppProviders? providers;

  @override
  State<MemoryWorkbenchPage> createState() => _MemoryWorkbenchPageState();
}

class _MemoryWorkbenchPageState extends State<MemoryWorkbenchPage> {
  static const List<({String id, String name, String spec})> _embeddingModels =
      <({String id, String name, String spec})>[
    (
      id: 'bge-small-zh-v1.5',
      name: 'bge-small-zh-v1.5',
      spec: '95 MB · 512 维 · 中文轻量',
    ),
    (
      id: 'nomic-embed-text-v1.5',
      name: 'nomic-embed-text-v1.5',
      spec: '274 MB · 768 维 · 中英均衡',
    ),
    (
      id: 'Qwen3-Embedding-0.6B',
      name: 'Qwen3-Embedding-0.6B',
      spec: '630 MB · 1024 维 · 高精度长文本',
    ),
    (
      id: 'remote-api-embedding',
      name: '远端 API Embedding',
      spec: '跟随当前模型服务商接口',
    ),
  ];

  _MemoryViewTab _tab = _MemoryViewTab.library;
  String _layerFilter = 'all';
  String _fallbackEmbeddingModel = 'bge-small-zh-v1.5';
  bool _rebuilding = false;
  final TextEditingController _recallCtrl = TextEditingController();
  List<OxMemoryFtsHit> _recallHits = const <OxMemoryFtsHit>[];
  late String _shownAgentId;
  String? _lastQuery;
  int? _recallRevision;

  @override
  void initState() {
    super.initState();
    _shownAgentId = _agentId;
    widget.providers?.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant MemoryWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.providers, widget.providers)) return;
    oldWidget.providers?.removeListener(_onChanged);
    widget.providers?.addListener(_onChanged);
    _resetRecall();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    _recallCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (_shownAgentId != _agentId) {
      setState(_resetRecall);
    } else if (_lastQuery?.isNotEmpty == true && _recallRevision != _store?.revision) {
      _runRecall(_lastQuery!);
    } else {
      setState(() {});
    }
  }

  void _resetRecall() {
    _shownAgentId = _agentId;
    _recallHits = const [];
    _lastQuery = null;
    _recallRevision = null;
    _recallCtrl.clear();
  }

  OxMemoryStore? get _store => widget.providers?.memoryStore;
  String get _agentId => widget.providers?.currentAgentId ?? 'ox';

  List<OxMemoryRecord> get _allRecords {
    final store = _store;
    if (store == null) return const <OxMemoryRecord>[];
    return store.recordsOf(_agentId);
  }

  List<OxMemoryRecord> get _filteredRecords {
    final all = _allRecords;
    return switch (_layerFilter) {
      'l0' => all.where((r) => r.layer == OxMemoryLayer.l0).toList(),
      'l1' => all.where((r) => r.layer == OxMemoryLayer.l1).toList(),
      'l2' => all.where((r) => r.layer == OxMemoryLayer.l2).toList(),
      'l3' => all.where((r) => r.layer == OxMemoryLayer.l3).toList(),
      _ => all,
    };
  }

  String _layerLabel(OxMemoryLayer layer) {
    return switch (layer) {
      OxMemoryLayer.l0 => 'L0 · 即时上下文',
      OxMemoryLayer.l1 => 'L1 · 会话短期',
      OxMemoryLayer.l2 => 'L2 · 跨会话长期',
      OxMemoryLayer.l3 => 'L3 · 偏好与规则',
    };
  }

  Future<void> _openAddMemorySheet({OxMemoryRecord? existing}) async {
    final providers = widget.providers;
    final agentId = existing?.agentId ?? _agentId;
    var layer = existing?.layer ?? OxMemoryLayer.l2;
    String? writeError;
    await OxSheet.show<void>(
      context,
      title: existing == null ? '新增记忆' : '编辑记忆',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: existing?.content ?? ''),
          TextEditingController(text: existing?.sourceSession ?? '手动录入'),
        ],
        builder: (_, ctrls) {
          final contentCtrl = ctrls[0];
          final sourceCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final sp = t.spacing;
              void submit(VoidCallback write) {
                if (!mounted || !identical(widget.providers, providers)) return;
                try {
                  write();
                } on OxMemoryStorageException catch (error) {
                  setSheetState(() => writeError = error.message);
                  return;
                }
                providers?.notifyMemoryChanged();
                Navigator.of(ctx).pop();
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('记忆层级（L0–L3）', style: t.typography.label),
                  SizedBox(height: sp.xs),
                  OxSegmentedControl<OxMemoryLayer>(
                    items: const <OxSegmentItem<OxMemoryLayer>>[
                      OxSegmentItem(value: OxMemoryLayer.l0, label: 'L0'),
                      OxSegmentItem(value: OxMemoryLayer.l1, label: 'L1'),
                      OxSegmentItem(value: OxMemoryLayer.l2, label: 'L2'),
                      OxSegmentItem(value: OxMemoryLayer.l3, label: 'L3'),
                    ],
                    selectedValue: layer,
                    onChanged: (next) => setSheetState(() {
                      layer = next;
                      writeError = null;
                    }),
                  ),
                  SizedBox(height: sp.md),
                  OxTextField(
                    label: '记忆内容',
                    hint: '输入要长期保存的事实、偏好或要点',
                    controller: contentCtrl,
                    maxLines: 4,
                  ),
                  SizedBox(height: sp.sm),
                  OxTextField(label: '来源标注', controller: sourceCtrl),
                  if (writeError != null) ...[
                    SizedBox(height: sp.sm),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        writeError!,
                        style: t.typography.body.copyWith(
                          color: t.colors.statusError,
                        ),
                      ),
                    ),
                  ],
                  SizedBox(height: sp.md),
                  Row(
                    children: [
                      if (existing != null)
                        OxButton(
                          label: '删除',
                          tone: OxButtonTone.danger,
                          size: OxButtonSize.compact,
                          onPressed: () => submit(() {
                            providers?.memoryStore.remove(
                              existing.agentId,
                              existing.id,
                              existing.layer,
                            );
                          }),
                        ),
                      const Spacer(),
                      OxButton(
                        label: '保存',
                        tone: OxButtonTone.primary,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          final content = contentCtrl.text.trim();
                          if (content.isEmpty) {
                            Navigator.of(ctx).pop();
                            return;
                          }
                          final source = sourceCtrl.text.trim();
                          final sourceSession = source.isEmpty
                              ? '手动录入'
                              : source;
                          submit(() {
                            providers?.memoryStore.upsert(
                              OxMemoryRecord(
                                id:
                                    existing?.id ??
                                    'mem_${DateTime.now().microsecondsSinceEpoch}',
                                agentId: agentId,
                                layer: layer,
                                content: content,
                                sourceSession: sourceSession,
                                sourceTurnId:
                                    existing != null &&
                                        sourceSession == existing.sourceSession
                                    ? existing.sourceTurnId
                                    : '',
                                updatedAt: DateTime.now()
                                    .toIso8601String()
                                    .substring(0, 16)
                                    .replaceFirst('T', ' '),
                              ),
                              replacing: existing,
                            );
                          });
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

  void _runRecall(String q) {
    _lastQuery = q;
    final store = _store;
    if (store == null || q.isEmpty) {
      setState(() => _recallHits = const <OxMemoryFtsHit>[]);
      return;
    }
    try {
      final hits = store.search(_agentId, q);
      _recallRevision = store.revision;
      setState(() => _recallHits = hits);
    } on OxMemoryStorageException catch (error) {
      setState(() => _recallHits = const []);
      _recallRevision = store.revision;
      OxToast.show(context, error.message);
    }
  }

  void _openHit(OxMemoryFtsHit hit) {
    final record = _store?.recordsForLink(_agentId, id: hit.id, layer: hit.layer).singleOrNull;
    if (record != null) widget.onOpenSource?.call(record);
  }

  Future<void> _rebuildIndex() async {
    final store = _store;
    if (_rebuilding || store == null) return;
    final agentId = _agentId;
    setState(() => _rebuilding = true);
    try {
      store.rebuildIndex(agentId);
      await Future<void>.delayed(const Duration(milliseconds: 160));
      if (mounted && agentId == _agentId) {
        final count = store.recordsOf(agentId).length;
        OxToast.show(context, '索引已同步（共 $count 条记录）');
      }
    } on OxMemoryStorageException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } finally {
      if (mounted) setState(() => _rebuilding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final storageError = _store?.storageError;

    return OxPageScaffold(
      title: '记忆系统',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (widget.onOpenTimeline != null)
          IconButton(
            tooltip: '记忆时间线',
            onPressed: widget.onOpenTimeline,
            icon: const Icon(Icons.history_rounded),
          ),
        OxButton(
        label: '新增',
        icon: Icons.add_rounded,
        tone: OxButtonTone.primary,
        size: OxButtonSize.compact,
        onPressed: () => _openAddMemorySheet(),
      ),]),
      children: [
        if (storageError != null) ...[
          OxCard(child: Text(storageError, style: t.typography.bodyMuted)),
          SizedBox(height: sp.md),
        ],
        OxSegmentedControl<_MemoryViewTab>(
          items: const <OxSegmentItem<_MemoryViewTab>>[
            OxSegmentItem(value: _MemoryViewTab.library, label: '记忆库'),
            OxSegmentItem(value: _MemoryViewTab.recall, label: '召回测试'),
            OxSegmentItem(value: _MemoryViewTab.embedding, label: '向量模型'),
          ],
          selectedValue: _tab,
          onChanged: (next) => setState(() => _tab = next),
        ),
        SizedBox(height: sp.md),
        OxAnimatedTabBody(
          tabKey: _tab,
          child: switch (_tab) {
            _MemoryViewTab.library => _buildLibraryTab(t),
            _MemoryViewTab.recall => _buildRecallTab(t),
            _MemoryViewTab.embedding => _buildEmbeddingTab(t),
          },
        ),
      ],
    );
  }

  Widget _buildLibraryTab(OxThemeTokens t) {
    final sp = t.spacing;
    final records = _filteredRecords;
    final all = _allRecords;
    final l0Count = all.where((r) => r.layer == OxMemoryLayer.l0).length;
    final l1Count = all.where((r) => r.layer == OxMemoryLayer.l1).length;
    final l2Count = all.where((r) => r.layer == OxMemoryLayer.l2).length;
    final l3Count = all.where((r) => r.layer == OxMemoryLayer.l3).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxChoiceChipGroup<String>(
          scrollable: false,
          compact: true,
          items: <OxSegmentItem<String>>[
            OxSegmentItem(value: 'all', label: '全部 (${all.length})'),
            OxSegmentItem(value: 'l0', label: 'L0 ($l0Count)'),
            OxSegmentItem(value: 'l1', label: 'L1 ($l1Count)'),
            OxSegmentItem(value: 'l2', label: 'L2 ($l2Count)'),
            OxSegmentItem(value: 'l3', label: 'L3 ($l3Count)'),
          ],
          selectedValue: _layerFilter,
          onChanged: (v) => setState(() => _layerFilter = v),
        ),
        SizedBox(height: sp.md),
        if (records.isEmpty)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  '当前分类暂无记忆条目',
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < records.length; i++)
                  OxListTile(
                    title: records[i].content,
                    subtitle:
                        '${_layerLabel(records[i].layer)} · ${records[i].sourceSession} · ${records[i].updatedAt}',
                    showDivider: i < records.length - 1,
                    showChevron: widget.onOpenSource == null,
                    trailing: widget.onOpenSource == null ? null : IconButton(
                      tooltip: '查看来源',
                      icon: const Icon(Icons.manage_search_rounded),
                      onPressed: () => widget.onOpenSource!(records[i]),
                    ),
                    onTap: () => _openAddMemorySheet(existing: records[i]),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildRecallTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: OxTextField(
                  controller: _recallCtrl,
                  hint: '输入关键词测试本地记忆召回',
                ),
              ),
              SizedBox(width: sp.sm),
              OxButton(
                label: '检索',
                tone: OxButtonTone.primary,
                onPressed: () => _runRecall(_recallCtrl.text.trim()),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        if (_recallHits.isEmpty)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  (_lastQuery == null || _lastQuery!.isEmpty)
                      ? '输入查询词以验证当前 Agent 的 L0–L3 记忆召回结果'
                      : '未命中相关记忆',
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _recallHits.length; i++)
                  OxListTile(
                    title: _recallHits[i].snippet,
                    subtitle:
                        '${_recallHits[i].layer} · ${_recallHits[i].sourceSession}',
                    showDivider: i < _recallHits.length - 1,
                    showChevron: widget.onOpenSource != null,
                    onTap: widget.onOpenSource == null ? null : () => _openHit(_recallHits[i]),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildEmbeddingTab(OxThemeTokens t) {
    final sp = t.spacing;
    final selectedModel =
        widget.providers?.embeddingModel ?? _fallbackEmbeddingModel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _embeddingModels.length; i++)
                OxListTile(
                  title: _embeddingModels[i].name,
                  subtitle: _embeddingModels[i].spec,
                  selected: selectedModel == _embeddingModels[i].id,
                  showDivider: i < _embeddingModels.length - 1,
                  trailing: selectedModel == _embeddingModels[i].id
                      ? const OxBadge(label: '当前', tone: OxBadgeTone.accent)
                      : null,
                  onTap: () {
                    final id = _embeddingModels[i].id;
                    if (widget.providers != null) {
                      widget.providers!.setEmbeddingModel(id);
                    } else {
                      setState(() => _fallbackEmbeddingModel = id);
                    }
                    OxToast.show(context, '已选择向量模型：$id');
                  },
                ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '本地全文检索 · ${_allRecords.length} 条记录',
                  style: t.typography.body,
                ),
              ),
              OxButton(
                label: _rebuilding ? '同步中…' : '重建索引',
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                busy: _rebuilding,
                onPressed: _rebuilding || _store == null ? null : _rebuildIndex,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
