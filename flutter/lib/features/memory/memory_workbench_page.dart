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
import 'memory_recall_panel.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/context_governance/context_compaction_originals.dart';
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
    this.runtime,
    this.libraryAgentId,
    this.onAgentSelected,
    this.onOpenSource,
    this.onOpenMatch,
    this.initialQuery = '',
    this.initialScrollOffset = 0,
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
  final String? libraryAgentId;
  final ValueChanged<String>? onAgentSelected;
  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final MemoryRecallOpenMatch? onOpenMatch;
  final OxMemoryLibraryView? initialLibraryView;
  final ValueChanged<OxMemoryLibraryView>? onLibraryViewChanged;
  final void Function(OxMemoryRecord, String)? onOpenLibraryMatch;
  final String initialQuery;
  final double initialScrollOffset;
  final VoidCallback? onOpenTimeline;
  final bool Function(OxMemoryRecord)? sourceAvailable;
  final OxDreamingChatSource Function(String, {String? epoch})? dreamingChatSource;
  final void Function(String agent, String session, String turn)? onOpenChat;

  final void Function(String sessionId)? onJumpToSession;
  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;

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
  int _conversationRevision = 0;
  ({String agent, int revision, List<OxMemoryRecord> records})? _conversationLibrary;
  ({(String, int?, int) revision, Set<OxMemoryRecord> records})? _sourceReview;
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
    widget.runtime?.addListener(_onConversationChanged);
    if (widget.initialQuery.isNotEmpty) {
      _tab = _MemoryViewTab.recall;
      _recallCtrl.text = widget.initialQuery;
      _recall.returnOffset = widget.initialScrollOffset;
      _runRecall(widget.initialQuery);
    }
  }

  @override
  void didUpdateWidget(covariant MemoryWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime)) {
      oldWidget.runtime?.removeListener(_onConversationChanged);
      widget.runtime?.addListener(_onConversationChanged);
      _conversationRevision++;
    }
    final providersChanged = !identical(oldWidget.providers, widget.providers);
    if (providersChanged ||
        oldWidget.sourceAvailable != widget.sourceAvailable ||
        oldWidget.dreamingChatSource != widget.dreamingChatSource) {
      _sourceReview = null;
    }
    if (providersChanged) {
      oldWidget.providers?.removeListener(_onChanged);
      widget.providers?.addListener(_onChanged);
    }
    if (!providersChanged && _shownAgentId == _agentId) return;
    _resetRecall();
    if (_tab == _MemoryViewTab.embedding) _refreshBgeState();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onConversationChanged);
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

  void _onConversationChanged() {
    if (!mounted) return;
    final phase = widget.runtime?.phase;
    if (phase == OxStreamPhase.streaming || phase == OxStreamPhase.reconnecting) return;
    _conversationRevision++;
    if (_tab == _MemoryViewTab.library || _tab == _MemoryViewTab.dreaming) {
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
  String get _agentId {
    final providers = widget.providers;
    final scoped = widget.libraryAgentId;
    if (scoped != null && providers?.activeAgentById(scoped) != null) return scoped;
    return providers?.currentAgentId ?? 'ox';
  }

  Future<void> _chooseAgent(OxAppProviders providers) async {
    final choice = await OxSheet.show<String>(
      context,
      title: '选择记忆库',
      bodyHandlesScroll: true,
      child: ListenableBuilder(
        listenable: providers,
        builder: (context, _) => ListView(
          shrinkWrap: true,
          children: [
            for (final agent in providers.agents)
              OxListTile(
                title: agent.name,
                selected: agent.id == _agentId,
                trailing: agent.id == _agentId ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.of(context).pop(agent.id),
              ),
          ],
        ),
      ),
    );
    if (mounted && identical(widget.providers, providers) && choice != null &&
        providers.activeAgentById(choice) != null) {
      widget.onAgentSelected?.call(choice);
    }
  }

  List<OxMemoryRecord> get _allRecords {
    final store = _store;
    if (store == null) return const <OxMemoryRecord>[];
    return store.recordsOf(_agentId);
  }

  List<OxMemoryRecord> _filteredRecords(List<OxMemoryRecord> all) {
    return switch (_layerFilter) {
      'l0' => all.where((r) => r.layer == OxMemoryLayer.l0).toList(),
      'l1' => all.where((r) => r.layer == OxMemoryLayer.l1).toList(),
      'l2' => OxMemoryRecord.newestFirst(all.where((r) => r.layer == OxMemoryLayer.l2)),
      'l3' => OxMemoryRecord.newestFirst(all.where((r) => r.layer == OxMemoryLayer.l3)),
      _ => all,
    };
  }

  Set<OxMemoryRecord> _sourcesNeedingReview(
    List<OxMemoryRecord> saved,
    bool Function(OxMemoryRecord) available,
  ) {
    final revision = (_agentId, _store?.revision, _conversationRevision);
    final previous = _sourceReview;
    if (previous != null && previous.revision == revision) {
      return previous.records;
    }
    final records = {
      for (final record in saved)
        if (record.isLongTerm &&
            record.requiresSourceReview &&
            !record.sourceDeleted &&
            !OxCoreMemory.hasSource(record, available))
          record,
    };
    _sourceReview = (revision: revision, records: records);
    return records;
  }

  bool _readLibrarySnapshot() {
    try {
      _store?.readCurrentRecords(_agentId);
      return true;
    } on OxMemoryStorageException catch (error) {
      OxToast.show(context, error.message);
      return false;
    }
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

  String _layerLabel(OxMemoryLayer layer) => '${layer.key} · ${layer.label}';

  void _readConversationRecord(
    OxMemoryRecord record,
    String query, {
    String? expectedSourceText,
  }) {
    final runtime = widget.runtime;
    if (runtime == null) return;
    _rememberLibrary();
    OxSheet.show<void>(
      context,
      title: record.layer == OxMemoryLayer.l0 ? '对话原文' : '会话摘要',
      bodyHandlesScroll: true,
      child: ListenableBuilder(
        listenable: runtime,
        builder: (context, _) {
          final source = runtime.locateMessageForReading(
            agentId: record.agentId,
            sessionId: record.sourceSession,
            messageId: record.sourceTurnId,
          );
          final t = OxThemeScope.of(context);
          if (source == null || record.agentId != _agentId) {
            return Text('此条来源已变化。', style: t.typography.bodyMuted);
          }
          final message = source.message;
          final text = message.text.isEmpty ? message.rawMarkdown : message.text;
          if (expectedSourceText != null && text != expectedSourceText) {
            return Text('此条来源已变化。', style: t.typography.bodyMuted);
          }
          final hasOriginals = record.layer == OxMemoryLayer.l1 && message.localOriginalCount > 0;
          final canJump = !source.archived && widget.onOpenChat != null &&
              record.agentId == widget.providers?.currentAgentId;
          return OxExcerptReader(
            text: text,
            searchLabel: '查找正文',
            initialQuery: query,
            style: t.typography.body,
            footer: OxListTile(
              title: source.session.title,
              subtitle: hasOriginals
                  ? '${message.localOriginalCount} 条压缩前原文'
                  : source.archived ? '压缩前原文' : null,
              showChevron: hasOriginals || canJump,
              onTap: hasOriginals
                  ? () => showCompactionOriginals(context, runtime, source.session, message)
                  : !canJump
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        widget.onOpenChat!(record.agentId, source.session.id, message.id);
                      },
              showDivider: false,
            ),
          );
        },
      ),
    );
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

  List<OxMemoryRecord> get _sessionSummaries => widget.runtime?.memoryConversationRecords(
    _agentId, includeOriginals: false,
  ) ?? const [];

  Future<void> _runRecall(String q) => _recall.search(
    _store, _agentId, _model, q, sessionSummaries: _sessionSummaries,
  );

  bool _openConversationHit(OxMemoryFtsHit hit, String query) {
    if (hit.layer != OxMemoryLayer.l1.key) return false;
    final summary = _sessionSummaries.where((record) => record.id == hit.id).singleOrNull;
    if (summary == null) return false;
    _readConversationRecord(summary, query);
    return true;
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
        sessionSummaries: _sessionSummaries,
      );
      if (mounted && current()) {
        setState(
          () => _indexStatus = (
            model: model,
            revision: store.revision,
            text: result.description,
          ),
        );
        final problem = result.bgeProblem;
        OxToast.show(
          context,
          problem == null
              ? '索引已同步（共 ${result.documents} 条记录）'
              : 'BGE 索引未同步。$problem',
        );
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
    final providers = widget.providers;

    return OxPageScaffold(
      title: '记忆系统',
      onRefresh: _tab == _MemoryViewTab.library && _store != null
          ? () async {
              if (_readLibrarySnapshot()) {
                setState(() => _conversationRevision++);
              }
            }
          : null,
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
        if (widget.onAgentSelected != null && providers != null &&
            providers.agents.length > 1) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: OxButton(
              label: providers.activeAgentById(_agentId)?.name ?? _agentId,
              icon: Icons.unfold_more_rounded,
              size: OxButtonSize.compact,
              tone: OxButtonTone.secondary,
              onPressed: () => _chooseAgent(providers),
            ),
          ),
          SizedBox(height: sp.sm),
        ],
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
            _MemoryViewTab.recall => MemoryRecallPanel(
              store: _store, agent: _agentId, model: _model,
              recall: _recall, input: _recallCtrl, chatTitles: widget.chatTitles,
              onOpenMatch: widget.onOpenMatch, onOpenSource: widget.onOpenSource,
              onSearch: _runRecall,
              openConversationHit: widget.runtime == null ? null : _openConversationHit,
            ),
            _MemoryViewTab.embedding => _buildEmbeddingTab(t),
            _MemoryViewTab.dreaming =>
              widget.providers == null
                  ? const SizedBox.shrink()
                  : MemoryDreamingPanel(
                      key: ValueKey(_agentId),
                      providers: widget.providers!,
                      agent: _agentId,
                      runtime: widget.runtime,
                      libraryScoped: widget.libraryAgentId != null,
                      chatSource: widget.dreamingChatSource ?? widget.runtime?.dreamingChatSource,
                      conversationRecords: widget.runtime?.memoryConversationRecords,
                      onReadConversation: widget.runtime == null
                          ? null
                          : (record) => _readConversationRecord(
                              record, '', expectedSourceText: record.content,
                            ),
                      onOpenChat: _agentId == providers?.currentAgentId ? widget.onOpenChat : null,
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
    final owner = _agentId;
    var projected = _conversationLibrary;
    if (projected == null || projected.agent != owner || projected.revision != _conversationRevision) {
      projected = (
        agent: owner,
        revision: _conversationRevision,
        records: widget.runtime?.memoryConversationRecords(owner) ?? const [],
      );
      _conversationLibrary = projected;
    }
    final conversationRecords = projected.records;
    final fromConversation = Set<OxMemoryRecord>.identity()..addAll(conversationRecords);
    final saved = _allRecords;
    final all = <OxMemoryRecord>[
      ...saved,
      ...conversationRecords,
    ];
    late final sourceAvailable = widget.runtime?.memorySourceCheck(owner, saved) ??
        widget.sourceAvailable;
    late final reviewWithoutRuntime = OxDreamingEvidence.recallCheck(
      saved,
      chatSource: widget.dreamingChatSource?.call(owner),
    );
    final sourcesNeedingReview = _sourcesNeedingReview(
      saved,
      (record) => (sourceAvailable ?? reviewWithoutRuntime)(record),
    );
    final reviewing = _layerFilter == memorySourceReviewFilter;
    final records = reviewing
        ? OxMemoryRecord.newestFirst(sourcesNeedingReview)
        : _filteredRecords(all);
    final l0Count = all.where((r) => r.layer == OxMemoryLayer.l0).length;
    final l1Count = all.where((r) => r.layer == OxMemoryLayer.l1).length;
    final l2Count = all.where((r) => r.layer == OxMemoryLayer.l2).length;
    final l3Count = all.where((r) => r.layer == OxMemoryLayer.l3).length;
    final core = _layerFilter == 'l3'
        ? OxCoreMemory.select(
            _agentId,
            all,
            sourceAvailable: sourceAvailable,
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
            if (sourcesNeedingReview.isNotEmpty || reviewing)
              OxSegmentItem(
                value: memorySourceReviewFilter,
                label: '$memorySourceReviewLabel (${sourcesNeedingReview.length})',
              ),
          ],
          selectedValue: _layerFilter,
          onChanged: (v) {
            if (v == memorySourceReviewFilter && !_readLibrarySnapshot()) return;
            setState(() {
              _layerFilter = v;
              _libraryLimit = _libraryPage;
              if (v == memorySourceReviewFilter) _conversationRevision++;
            });
            _rememberLibrary();
          },
        ),
        SizedBox(height: sp.md),
        if (_layerFilter != 'all' && !reviewing) ...[
          Text(
            _layerLabel(OxMemoryLayer.fromKey(_layerFilter.toUpperCase())),
            style: t.typography.sectionTitle,
          ),
          SizedBox(height: sp.xs),
        ],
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
          sourcesNeedingReview: sourcesNeedingReview,
          titles: titles,
          revision: Object.hash(_store?.revision, _conversationRevision),
          query: _libraryCtrl.text.trim(),
          layer: _layerFilter,
          limit: _libraryLimit,
          layerLabel: _layerLabel,
          onEdit: (record) => fromConversation.contains(record)
              ? _readConversationRecord(record, _libraryCtrl.text.trim())
              : _openAddMemorySheet(existing: record),
          onSource: conversationRecords.isEmpty &&
                  widget.onOpenSource == null && widget.onOpenLibraryMatch == null
              ? null
              : (record, query) => fromConversation.contains(record)
                  ? _readConversationRecord(record, query)
                  : _openLibrarySource(record, query),
          onShowMore: () {
            setState(() => _libraryLimit += _libraryPage);
            _rememberLibrary();
          },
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
    final count = _allRecords.length + _sessionSummaries.length;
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
