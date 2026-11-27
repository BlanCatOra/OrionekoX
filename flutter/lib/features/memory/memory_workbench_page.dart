import 'memory_labels.dart';
import 'memory_library_rows.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/memory/memory_dreaming_panel.dart';
import 'package:orionekox/features/memory/memory_editor_sheet.dart';
import 'package:orionekox/features/memory/memory_recall_controller.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'bge_model_page.dart';

typedef OxMemoryLibraryView = ({String query, String layer, int limit});

enum _MemoryViewTab { library, recall, embedding, dreaming }

class MemoryWorkbenchPage extends StatefulWidget {
  const MemoryWorkbenchPage({
    super.key,
    this.onJumpToSession,
    this.providers,
    this.onOpenSource,
    this.onOpenMatch,
    this.initialQuery = '',
    this.initialLibraryView,
    this.onLibraryViewChanged,
    this.onOpenLibraryMatch,
    this.onOpenTimeline,
    this.sourceAvailable,
    this.chatTitles,
    this.dreamingChatSource,
    this.onOpenChat,
  });

  final OxMemoryChatTitles? chatTitles;
  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final void Function(OxMemoryRecord, String)? onOpenMatch;
  final OxMemoryLibraryView? initialLibraryView;
  final ValueChanged<OxMemoryLibraryView>? onLibraryViewChanged;
  final void Function(OxMemoryRecord, String)? onOpenLibraryMatch;
  final String initialQuery;
  final VoidCallback? onOpenTimeline;
  final bool Function(OxMemoryRecord)? sourceAvailable;
  final OxDreamingChatSource Function(String, {String? epoch})? dreamingChatSource;
  final void Function(String agent, String session, String turn)? onOpenChat;

  final void Function(String sessionId)? onJumpToSession;
  final OxAppProviders? providers;

  @override
  State<MemoryWorkbenchPage> createState() => _MemoryWorkbenchPageState();
}

class _MemoryWorkbenchPageState extends State<MemoryWorkbenchPage> {
  static const _embeddingModels = [
    (
      id: OxLocalLsa.model,
      name: '本地 LSA',
      spec: '随应用提供 · 至少 8 条记忆 · 最多 48 维',
      usable: true,
    ),
    (id: oxFullTextModel, name: 'SQLite 全文检索', spec: '按当前正文检索', usable: true),
    (
      id: OxBgePackage.model,
      name: 'bge-small-zh-v1.5',
      spec: '中文语义检索 · 512 维 · 管理模型',
      usable: false,
    ),
    (
      id: 'nomic-embed-text-v1.5',
      name: 'nomic-embed-text-v1.5',
      spec: '未安装模型与运行器',
      usable: false,
    ),
    (
      id: 'Qwen3-Embedding-0.6B',
      name: 'Qwen3-Embedding-0.6B',
      spec: '未安装模型与运行器',
      usable: false,
    ),
    (
      id: 'remote-api-embedding',
      name: '远端 API Embedding',
      spec: '未接入嵌入接口',
      usable: false,
    ),
  ];

  _MemoryViewTab _tab = _MemoryViewTab.library;
  String _layerFilter = 'all';
  static const _libraryPage = 30;
  int _libraryLimit = _libraryPage;
  final _libraryCtrl = TextEditingController();
  String _fallbackEmbeddingModel = OxLocalLsa.model;
  String get _model =>
      widget.providers?.embeddingModel ?? _fallbackEmbeddingModel;
  bool _rebuilding = false;
  OxMemoryRecallJob? _rebuildJob;
  String? _rebuildProgress;
  bool _bgeInstalled = false;
  final TextEditingController _recallCtrl = TextEditingController();
  final _recall = MemoryRecallController();
  List<OxMemoryFtsHit> get _recallHits => _recall.result?.hits ?? const [];
  late String _shownAgentId;
  ({String model, int revision, String text})? _indexStatus;
  void _displayRecall() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _recall.addListener(_displayRecall);
    _shownAgentId = _agentId;
    final saved = widget.initialLibraryView;
    if (saved != null) {
      _libraryCtrl.text = saved.query;
      _layerFilter = saved.layer;
      _libraryLimit = saved.limit;
    }
    widget.providers?.addListener(_onChanged);
    if (widget.initialQuery.isNotEmpty) {
      _tab = _MemoryViewTab.recall;
      _recallCtrl.text = widget.initialQuery;
      _runRecall(widget.initialQuery);
    }
  }

  @override
  void didUpdateWidget(covariant MemoryWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.providers, widget.providers)) return;
    oldWidget.providers?.removeListener(_onChanged);
    widget.providers?.addListener(_onChanged);
    _resetRecall();
    if (_tab == _MemoryViewTab.embedding) _refreshBgeState();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    _recall.dispose();
    _rebuildJob?.cancel();
    _recallCtrl.dispose();
    _libraryCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (_shownAgentId != _agentId) {
      setState(_resetRecall);
    } else if (_recall.needsRefresh(_store, _model)) {
      _runRecall(_recall.query);
    } else {
      setState(() {});
    }
  }

  void _resetRecall() {
    _rebuildJob?.cancel();
    _rebuildJob = null;
    _rebuilding = false;
    _rebuildProgress = null;
    _shownAgentId = _agentId;
    _recall.clear();
    _indexStatus = null;
    _recallCtrl.clear();
    _libraryCtrl.clear();
    _layerFilter = 'all';
    _libraryLimit = _libraryPage;
  }

  OxMemoryStore? get _store => widget.providers?.memoryStore;
  String get _agentId => widget.providers?.currentAgentId ?? 'ox';

  List<OxMemoryRecord> get _allRecords {
    final store = _store;
    if (store == null) return const <OxMemoryRecord>[];
    return store.recordsOf(_agentId);
  }

  List<OxMemoryRecord> _filteredRecords(List<OxMemoryRecord> all) {
    return switch (_layerFilter) {
      'l0' => all.where((r) => r.layer == OxMemoryLayer.l0).toList(),
      'l1' => all.where((r) => r.layer == OxMemoryLayer.l1).toList(),
      'l2' => all.where((r) => r.layer == OxMemoryLayer.l2).toList(),
      'l3' => all.where((r) => r.layer == OxMemoryLayer.l3).toList(),
      _ => all,
    };
  }

  void _openLibrarySource(OxMemoryRecord record, String query) {
    _rememberLibrary();
    final openMatch = widget.onOpenLibraryMatch;
    if (openMatch != null && (query.isNotEmpty || widget.onOpenSource == null)) {
      openMatch(record, query);
    } else {
      widget.onOpenSource?.call(record);
    }
  }

  void _rememberLibrary() {
    widget.onLibraryViewChanged?.call((
      query: _libraryCtrl.text,
      layer: _layerFilter,
      limit: _libraryLimit,
    ));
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
    final owner = existing?.agentId ?? _agentId;
    final hadProfile = providers?.activeAgentById(owner) != null;
    await showMemoryEditor(
      context,
      providers: providers,
      agentId: owner,
      existing: existing,
      validate: () {
        if (!mounted || !identical(widget.providers, providers)) {
          return '记忆库已切换，请重新打开记忆。';
        }
        if (providers?.canEditAgentMemory(owner, requireProfile: hadProfile) ==
            false) {
          return '此 Agent 已不可用。';
        }
        return null;
      },
    );
  }

  Future<void> _runRecall(String q) =>
      _recall.search(_store, _agentId, _model, q);

  void _openHit(OxMemoryFtsHit hit) {
    try {
      final record = _store?.resolveRecallHit(_agentId, hit);
      if (record == null) return;
      final openMatch = widget.onOpenMatch;
      if (openMatch != null) {
        openMatch(record, _recall.query);
      } else {
        widget.onOpenSource?.call(record);
      }
    } on OxMemoryStorageException catch (error) {
      OxToast.show(context, error.message);
    }
  }

  Future<void> _rebuildIndex() async {
    final store = _store;
    if (_rebuilding || store == null) return;
    final agentId = _agentId;
    final model = _model;
    late final OxMemoryRecallJob job;
    bool current() => mounted && identical(_rebuildJob, job) &&
        identical(store, _store) && agentId == _agentId && model == _model;
    job = OxMemoryRecallJob(onProgress: (done, total) {
      if (current()) {
        setState(() => _rebuildProgress = '已建立 $done / $total 条向量');
      }
    });
    _rebuildJob = job;
    setState(() {
      _rebuilding = true;
      _rebuildProgress = null;
    });
    try {
      final result = await store.recall(
        agentId,
        '',
        model: model,
        rebuild: true,
        job: job,
      );
      if (mounted && current()) {
        setState(
          () => _indexStatus = (
            model: model,
            revision: store.revision,
            text: result.description,
          ),
        );
        OxToast.show(context, '索引已同步（共 ${result.documents} 条记录）');
      }
    } on OxMemoryStorageException catch (error) {
      if (mounted && current()) OxToast.show(context, error.message);
    } finally {
      if (mounted && identical(_rebuildJob, job)) {
        setState(() {
          _rebuildJob = null;
          _rebuilding = false;
          _rebuildProgress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final storageError = _store?.storageError;

    return OxPageScaffold(
      title: '记忆系统',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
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
          ),
        ],
      ),
      children: [
        if (storageError != null) ...[
          OxCard(child: Text(storageError, style: t.typography.bodyMuted)),
          SizedBox(height: sp.md),
        ],
        OxSegmentedControl<_MemoryViewTab>(
          items: <OxSegmentItem<_MemoryViewTab>>[
            OxSegmentItem(value: _MemoryViewTab.library, label: '记忆库'),
            OxSegmentItem(value: _MemoryViewTab.recall, label: '召回测试'),
            OxSegmentItem(value: _MemoryViewTab.embedding, label: '向量模型'),
            if (widget.providers != null)
              const OxSegmentItem(value: _MemoryViewTab.dreaming, label: '整理'),
          ],
          selectedValue: _tab,
          onChanged: (next) {
            setState(() => _tab = next);
            if (next == _MemoryViewTab.library) _rememberLibrary();
            if (next == _MemoryViewTab.embedding) _refreshBgeState();
          },
        ),
        SizedBox(height: sp.md),
        OxAnimatedTabBody(
          tabKey: _tab,
          child: switch (_tab) {
            _MemoryViewTab.library => _buildLibraryTab(t),
            _MemoryViewTab.recall => _buildRecallTab(t),
            _MemoryViewTab.embedding => _buildEmbeddingTab(t),
            _MemoryViewTab.dreaming =>
              widget.providers == null
                  ? const SizedBox.shrink()
                  : MemoryDreamingPanel(
                      key: ValueKey(_agentId),
                      providers: widget.providers!,
                      agent: _agentId,
                      chatSource: widget.dreamingChatSource,
                      onOpenChat: widget.onOpenChat,
                      onOpenSource: widget.onOpenSource,
                    ),
          },
        ),
      ],
    );
  }

  Widget _buildLibraryTab(OxThemeTokens t) {
    final sp = t.spacing;
    final titles = widget.chatTitles?.call(_agentId) ?? const <String, String>{};
    final all = _allRecords;
    final records = _filteredRecords(all);
    final l0Count = all.where((r) => r.layer == OxMemoryLayer.l0).length;
    final l1Count = all.where((r) => r.layer == OxMemoryLayer.l1).length;
    final l2Count = all.where((r) => r.layer == OxMemoryLayer.l2).length;
    final l3Count = all.where((r) => r.layer == OxMemoryLayer.l3).length;
    final core = _layerFilter == 'l3'
        ? OxCoreMemory.select(
            _agentId,
            all,
            sourceAvailable: widget.sourceAvailable,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.isNotEmpty || _libraryCtrl.text.isNotEmpty) ...[
          OxTextField(
            controller: _libraryCtrl,
            hint: '查找正文或来源',
            prefixIcon: Icons.search_rounded,
            showClearButton: true,
            onChanged: (_) {
              setState(() => _libraryLimit = _libraryPage);
              _rememberLibrary();
            },
          ),
          SizedBox(height: sp.sm),
        ],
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
          onChanged: (v) {
            setState(() {
              _layerFilter = v;
              _libraryLimit = _libraryPage;
            });
            _rememberLibrary();
          },
        ),
        SizedBox(height: sp.md),
        if (core != null) ...[
          Text(
            '预算内 ${core.entries.length}/${OxCoreMemory.maxEntries} 条 · '
            '约 ${core.tokens}/${OxCoreMemory.maxTokens} token',
            style: t.typography.bodyMuted,
          ),
          SizedBox(height: sp.sm),
        ],
        MemoryLibraryRows(
          key: ValueKey(_agentId),
          records: records,
          titles: titles,
          revision: _store?.revision ?? 0,
          query: _libraryCtrl.text.trim(),
          layer: _layerFilter,
          limit: _libraryLimit,
          layerLabel: _layerLabel,
          onEdit: (record) => _openAddMemorySheet(existing: record),
          onSource: widget.onOpenSource == null && widget.onOpenLibraryMatch == null
              ? null
              : _openLibrarySource,
          onShowMore: () {
            setState(() => _libraryLimit += _libraryPage);
            _rememberLibrary();
          },
        ),
      ],
    );
  }

  Widget _buildRecallTab(OxThemeTokens t) {
    final titles = widget.chatTitles?.call(_agentId) ?? const <String, String>{};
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
        if (_recall.result != null || _recall.error != null)
          Text(
            _recall.error ?? _recall.result!.description,
            style: t.typography.bodyMuted,
          ),
        if (_recall.loading)
          const Text('正在检索记忆…')
        else if (_recallHits.isEmpty && _recall.error == null)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  _recall.query.isEmpty
                      ? '输入查询词以验证当前 Agent 的 L0–L3 记忆召回结果'
                      : '未命中相关记忆',
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else if (_recallHits.isNotEmpty)
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _recallHits.length; i++)
                  OxListTile(
                    title: _recallHits[i].snippet,
                    subtitle: [
                      _recallHits[i].layer,
                      if (_recallHits[i].similarity case final similarity?)
                        '语义命中 · 余弦相似度 ${similarity.toStringAsFixed(2)}'
                      else
                        _recallHits[i].matchLabel,
                      if (_recallHits[i].sourceSession.isNotEmpty)
                        memorySourceLabel(_recallHits[i].sourceSession, titles),
                    ].join(' · '),
                    showDivider: i < _recallHits.length - 1,
                    showChevron: widget.onOpenMatch != null || widget.onOpenSource != null,
                    onTap: widget.onOpenMatch == null && widget.onOpenSource == null
                        ? null
                        : () => _openHit(_recallHits[i]),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _refreshBgeState() async {
    final path = _store?.markdownPath;
    if (path == null) return;
    final profile = await OxBgePackage('${File(path).parent.path}/recall').inspect();
    if (mounted && path == _store?.markdownPath) {
      setState(() => _bgeInstalled = profile.installed && profile.runtimeVersion != null);
    }
  }

  Future<void> _manageBge() async {
    final path = _store?.markdownPath;
    if (path == null) { OxToast.show(context, '请在已保存的本机记忆库中安装模型。'); return; }
    final root = '${File(path).parent.path}/recall';
    final selected = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BgeModelPage(root: root)));
    if (!mounted || path != _store?.markdownPath) return;
    final device = await OxBgePackage(root).inspect(verifyFiles: true);
    if (!mounted || path != _store?.markdownPath) return;
    setState(() { _bgeInstalled = device.installed && device.runtimeVersion != null; _indexStatus = null; });
    if (selected == true && _bgeInstalled) widget.providers?.setEmbeddingModel(OxBgePackage.model);
  }

  Widget _buildEmbeddingTab(OxThemeTokens t) {
    final sp = t.spacing;
    final selectedModel = _model;
    final count = _allRecords.length;
    final last = _indexStatus;
    final indexStatus =
        last != null &&
            last.model == selectedModel &&
            last.revision == _store?.revision
        ? last.text
        : switch (selectedModel) {
            OxLocalLsa.model when count < OxLocalLsa.minDocuments =>
              '当前使用全文检索 · $count 条记忆，满 ${OxLocalLsa.minDocuments} 条后可训练本地 LSA',
            OxLocalLsa.model => '本地 LSA 可使用 $count 条当前记忆训练',
            oxFullTextModel => 'SQLite 全文检索',
            OxBgePackage.model when _bgeInstalled => 'ONNX Runtime CPU · BGE 中文神经向量',
            _ => '已保留偏好 $selectedModel · 当前使用全文检索',
          };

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
                      ? OxBadge(
                          label: (_embeddingModels[i].usable || (_embeddingModels[i].id == OxBgePackage.model && _bgeInstalled)) ? '当前' : '已存偏好',
                          tone: OxBadgeTone.accent,
                        )
                      : null,
                  onTap: _embeddingModels[i].id == OxBgePackage.model ? _manageBge : !_embeddingModels[i].usable
                      ? null
                      : () {
                          _indexStatus = null;
                          final id = _embeddingModels[i].id;
                          if (widget.providers != null) {
                            widget.providers!.setEmbeddingModel(id);
                          } else {
                            setState(() => _fallbackEmbeddingModel = id);
                          }
                          OxToast.show(
                            context,
                            '已选择${_embeddingModels[i].name}',
                          );
                        },
                ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Row(
            children: [
              Expanded(child: Text(_rebuildProgress ?? indexStatus, style: t.typography.body)),
              if (_rebuilding && selectedModel == OxBgePackage.model)
                OxButton(label: '暂停', tone: OxButtonTone.secondary, size: OxButtonSize.compact, onPressed: _rebuildJob?.cancel),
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
