import 'memory_labels.dart';
import 'memory_library_rows.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_training_export.dart';
import 'memory_recall_panel.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_dreaming_panel.dart';
import 'package:orionekox/features/memory/memory_editor_sheet.dart';
import 'package:orionekox/features/memory/memory_recall_controller.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'bge_model_page.dart';
import 'memory_message_source.dart';
import 'memory_training_export_page.dart';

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
    (id: oxFullTextModel, name: 'SQLite 全文检索', spec: '关键词检索'),
    (
      id: OxLocalLsa.model,
      name: '本地 LSA',
      spec: '用当前记忆库训练',
    ),
    (
      id: OxBgePackage.model,
      name: 'bge-small-zh-v1.5',
      spec: '中文语义检索 · 512 维',
    ),
    (
      id: OxBgePackage.graniteModel,
      name: 'IBM Granite 97M',
      spec: '多语言手动检索 · 384 维 · 123.5 MB',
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
  String? _rebuildModel;
  bool get _rebuilding => _rebuildModel != null;
  OxMemoryRecallJob? _rebuildJob;
  ({int done, int total})? _rebuildProgress;
  int _embeddingInspection = 0;
  bool _checkingEmbedding = false;
  Map<String, String> _readyEmbeddingModels = const {};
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
    final runtimeChanged = !identical(oldWidget.runtime, widget.runtime);
    if (runtimeChanged) {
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
    if (!providersChanged && _shownAgentId == _agentId) {
      if (runtimeChanged && _tab == _MemoryViewTab.recall) {
        _refreshRecallSummaries();
      }
      return;
    }
    _resetRecall();
    if (_tab == _MemoryViewTab.embedding) _refreshEmbeddingState();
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
    if (_tab == _MemoryViewTab.recall) _refreshRecallSummaries();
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
    _rebuildModel = null;
    _rebuildProgress = null;
    _shownAgentId = _agentId;
    _recall.clear();
    _indexStatus = null;
    _recallCtrl.clear();
    _libraryCtrl.clear();
    _layerFilter = 'all';
    _libraryLimit = _libraryPage;
  }

  Future<void> _chooseLibrary(
    BuildContext trigger,
    OxAppProviders providers,
  ) async {
    final origin = _agentId;
    FocusManager.instance.primaryFocus?.unfocus();
    final selected = await showOxSearchPicker(
      trigger,
      title: '选择记忆库',
      choices: {
        for (final agent in providers.agents)
          if (!agent.archived) agent.id: agent.name,
      },
      selectedId: origin,
      searchHint: providers.agents.where((agent) => !agent.archived).length > 6
          ? '搜索 Agent'
          : null,
      emptyLabel: '没有匹配的记忆库',
      showIdentifiers: false,
      trigger: trigger,
    );
    if (mounted &&
        identical(providers, widget.providers) &&
        origin == _agentId &&
        selected != null &&
        selected != origin &&
        providers.activeAgentById(selected) != null) {
      widget.onAgentSelected?.call(selected);
    }
  }

  OxMemoryStore? get _store => widget.providers?.memoryStore;
  String get _agentId {
    final providers = widget.providers;
    final scoped = widget.libraryAgentId;
    if (scoped != null && providers?.activeAgentById(scoped) != null) return scoped;
    return providers?.currentAgentId ?? 'ox';
  }

  Future<void> _editCoreBudget(OxAppProviders providers, String agentId) async {
    final budget = providers.coreMemoryBudget(agentId);
    var saving = false;
    String? error;
    await OxSheet.show<void>(
      context,
      title: '常驻预算',
      child: OxModalControllers(
        create: () => [TextEditingController(text: budget?.toString() ?? '')],
        builder: (sheet, controllers) => StatefulBuilder(
          builder: (sheet, setDraft) {
            final controller = controllers.single;
            final sp = OxThemeScope.of(sheet).spacing;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxTextField(
                  label: 'Token',
                  hint: '留空表示不限',
                  controller: controller,
                  keyboardType: TextInputType.number,
                  enabled: !saving,
                  errorText: error,
                  onChanged: (_) => setDraft(() => error = null),
                ),
                SizedBox(height: sp.md),
                OxButton(
                  label: '保存',
                  expanded: true,
                  busy: saving,
                  onPressed: saving ? null : () async {
                    final text = controller.text.trim();
                    final tokens = int.tryParse(text);
                    if (text.isNotEmpty && (tokens == null || tokens <= 0)) {
                      setDraft(() => error = '请输入正整数');
                      return;
                    }
                    setDraft(() => saving = true);
                    final saved = await providers.saveCoreMemoryBudget(agentId, tokens);
                    if (!sheet.mounted) return;
                    if (saved) {
                      Navigator.of(sheet).pop();
                    } else {
                      setDraft(() {
                        saving = false;
                        error = '无法保存预算';
                      });
                    }
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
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
        if (OxCoreMemory.sourceNeedsReview(record, available)) record,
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
    final providers = widget.providers;
    _rememberLibrary();
    showMemoryConversationSource(
      context,
      providers: providers,
      runtime: runtime,
      record: record,
      query: query,
      expectedSourceText: expectedSourceText,
      canRead: () =>
          mounted &&
          identical(widget.runtime, runtime) &&
          identical(widget.providers, providers) &&
          _agentId == record.agentId,
      onOpenChat: widget.onOpenChat,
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
    _store, _agentId, _model, q, runtime: widget.runtime,
  );

  void _refreshRecallSummaries() {
    _recall.refreshSummaries(_store, _agentId, _model, widget.runtime);
  }

  Future<void> _rebuildIndex({String? switchTo}) async {
    final store = _store;
    if (_rebuilding || store == null) return;
    final agentId = _agentId;
    final previousModel = _model;
    final model = switchTo ?? previousModel;
    late final OxMemoryRecallJob job;
    bool current() => mounted && identical(_rebuildJob, job) &&
        identical(store, _store) && agentId == _agentId && previousModel == _model;
    job = OxMemoryRecallJob(onProgress: (done, total) {
      if (current()) {
        setState(() => _rebuildProgress = (done: done, total: total));
      }
    });
    _rebuildJob = job;
    setState(() {
      _rebuildModel = model;
      _rebuildProgress = null;
    });
    try {
      final result = await store.recall(
        agentId,
        '',
        model: model,
        rebuild: switchTo == null,
        job: job,
        sessionSummaries: _sessionSummaries,
      );
      if (mounted && current()) {
        final problem = result.bgeProblem;
        if (switchTo != null && problem != null) {
          OxToast.show(context, problem);
          return;
        }
        setState(
          () => _indexStatus = (
            model: model,
            revision: store.revision,
            text: result.description,
          ),
        );
        if (switchTo != null) {
          final providers = widget.providers;
          if (providers != null) {
            providers.setEmbeddingModel(switchTo);
          } else {
            setState(() => _fallbackEmbeddingModel = switchTo);
          }
        }
        if (!mounted) return;
        OxToast.show(
          context,
          problem == null
              ? '索引已同步（共 ${result.documents} 条记录）'
              : model == OxBgePackage.model
              ? 'BGE 索引未同步。$problem'
              : '索引未同步。$problem',
        );
      }
    } on OxMemoryStorageException catch (error) {
      if (mounted && current()) OxToast.show(context, error.message);
    } finally {
      if (mounted && identical(_rebuildJob, job)) {
        setState(() {
          _rebuildJob = null;
          _rebuildModel = null;
          _rebuildProgress = null;
        });
      }
    }
  }

  void _pauseRebuild() {
    _rebuildJob?.cancel();
    setState(() {
      _rebuildJob = null;
      _rebuildModel = null;
      _rebuildProgress = null;
    });
    OxToast.show(context, '已暂停索引计算');
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final storageError = _store?.storageError;
    final providers = widget.providers;
    final library = providers?.activeAgentById(_agentId);
    final canChooseLibrary = widget.onAgentSelected != null &&
        (providers?.agents.where((agent) => !agent.archived).take(2).length ?? 0) > 1;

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
          if (_tab == _MemoryViewTab.library && widget.onOpenTimeline != null)
            OxIconButton(
              tooltip: '记忆时间线',
              semanticLabel: '记忆时间线',
              onPressed: widget.onOpenTimeline,
              icon: Icons.history_rounded,
            ),
          if (_tab == _MemoryViewTab.library)
            OxButton(
              label: '新增',
              icon: Icons.add_rounded,
              tone: OxButtonTone.tintedCapsule,
              size: OxButtonSize.compact,
              onPressed: () => _openAddMemorySheet(),
            ),
        ],
      ),
      children: [
        if (library != null && widget.onAgentSelected != null) ...[
          OxCard(
            padding: EdgeInsets.zero,
            child: Builder(
              builder: (trigger) => OxListTile(
                leading: OxAvatar(
                  name: library.name,
                  avatarSpec: library.avatar,
                  size: 22,
                  isAssistant: true,
                ),
                title: library.name,
                wrapTitle: true,
                showChevron: canChooseLibrary,
                showDivider: false,
                onTap: canChooseLibrary
                    ? () => _chooseLibrary(trigger, providers!)
                    : null,
              ),
            ),
          ),
          SizedBox(height: sp.md),
        ],
        if (storageError != null) ...[
          OxCard(child: Text(storageError, style: t.typography.bodyMuted)),
          SizedBox(height: sp.md),
        ],
        OxNavigationTabs<_MemoryViewTab>(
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
            if (next == _MemoryViewTab.embedding) _refreshEmbeddingState();
            if (next == _MemoryViewTab.recall) _refreshRecallSummaries();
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
              onOpenConversation: widget.runtime == null
                  ? null
                  : (record, query) => _readConversationRecord(
                      record,
                      query,
                      expectedSourceText: record.content,
                    ),
              runtime: widget.runtime,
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
    final providers = widget.providers;
    final coreBudget = providers?.coreMemoryBudget(owner);
    final core = _layerFilter == 'l3'
        ? OxCoreMemory.select(
            _agentId,
            all,
            sourceAvailable: sourceAvailable,
            tokenBudget: coreBudget,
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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: sp.sm,
            children: [
              Text(
                '${core.entries.length} 条 · 约 ${core.tokens} token',
                style: t.typography.bodyMuted,
              ),
              if (providers?.activeAgentById(owner) != null)
                OxButton(
                  label: coreBudget == null ? '常驻预算' : '$coreBudget token 上限',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: () => _editCoreBudget(providers!, owner),
                ),
            ],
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

  Future<void> _refreshEmbeddingState() async {
    final inspection = ++_embeddingInspection;
    final path = _store?.markdownPath;
    if (path == null) {
      setState(() {
        _readyEmbeddingModels = const {};
        _checkingEmbedding = false;
      });
      return;
    }
    setState(() => _checkingEmbedding = true);
    final package = OxBgePackage('${File(path).parent.path}/recall');
    final selected = _model;
    final granite = OxBgePackage(package.root, modelId: OxBgePackage.graniteModel);
    var readyModels = const <String, String>{};
    try {
      final [profile, graniteProfile] = await Future.wait([
        package.inspect(verifyFiles: selected == package.modelId),
        granite.inspect(verifyFiles: selected == granite.modelId),
      ]);
      final models = profile.runtimeVersion == null
          ? const <OxBgeCustomModel>[]
          : await package.listCustomModels();
      final selectedCustom = models.any((model) => model.id == selected)
          ? await OxBgePackage(package.root, modelId: selected).inspect(verifyFiles: true)
          : null;
      readyModels = {
        if (profile.installed && profile.runtimeVersion != null)
          OxBgePackage.model: OxBgePackage.model,
        if (graniteProfile.installed && graniteProfile.runtimeVersion != null)
          granite.modelId: 'IBM Granite 97M',
        for (final model in models)
          if (model.id != selected || selectedCustom?.installed == true)
            model.id: model.name,
      };
    } on FileSystemException {
      // 模型目录不可读取时继续提供全文检索。
    }
    if (mounted && inspection == _embeddingInspection && path == _store?.markdownPath) {
      setState(() {
        _readyEmbeddingModels = readyModels;
        _checkingEmbedding = false;
      });
    }
  }

  Future<void> _manageEmbedding(String modelId) async {
    if (_rebuilding) return;
    final store = _store;
    final path = store?.markdownPath;
    if (path == null) {
      OxToast.show(context, '请在已保存的本机记忆库中安装模型。');
      return;
    }
    final root = '${File(path).parent.path}/recall';
    final owner = _agentId;
    final previousModel = _model;
    bool current() =>
        mounted &&
        identical(store, _store) &&
        owner == _agentId &&
        path == _store?.markdownPath &&
        previousModel == _model;
    final selected = await Navigator.of(context).push<String>(
      OxPageRoute<String>(
        builder: (_) => BgeModelPage(
          root: root,
          modelId: modelId,
          selectedModel: previousModel,
        ),
      ),
    );
    if (!current()) return;
    await _refreshEmbeddingState();
    if (current() &&
        selected != null &&
        selected != previousModel &&
        _readyEmbeddingModels.containsKey(selected)) {
      await _rebuildIndex(switchTo: selected);
    }
  }

  void _openTrainingExport() {
    final providers = widget.providers;
    if (providers == null) return;
    final owner = _agentId;
    final profile = providers.activeAgentById(owner);
    final runtime = widget.runtime;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MemoryTrainingExportPage(
          agentName: profile?.name ?? owner,
          scopeChanges: providers,
          canRead: () =>
              mounted &&
              identical(widget.providers, providers) &&
              identical(widget.runtime, runtime) &&
              _agentId == owner &&
              providers.canEditAgentMemory(owner, requireProfile: profile != null),
          readRecords: () => OxMemoryTrainingExport.readRecords(
            store: providers.memoryStore,
            agentId: owner,
            conversationRecords: runtime == null
                ? null
                : () => runtime.memoryConversationRecords(owner),
            sourceCheck: (saved) =>
                runtime?.memorySourceCheck(owner, saved) ?? widget.sourceAvailable,
            chatSource: () => widget.dreamingChatSource?.call(owner),
          ),
          readTitles: () => widget.chatTitles?.call(owner) ?? const {},
        ),
      ),
    );
  }

  Widget _buildEmbeddingTab(OxThemeTokens t) {
    final sp = t.spacing;
    final selectedModel = _model;
    final isCustom = OxBgePackage.isCustomModel(selectedModel);
    final selectedRow = isCustom ? OxBgePackage.model : selectedModel;
    final selectedTitle = _readyEmbeddingModels[selectedModel];
    final count = selectedModel == OxLocalLsa.model
        ? _allRecords.length + _sessionSummaries.length
        : 0;
    final last = _indexStatus;
    final progress = _rebuildProgress;
    final neuralBuild = OxBgePackage.isNeuralModel(_rebuildModel ?? '');
    final indexStatus =
        last != null &&
            last.model == selectedModel &&
            last.revision == _store?.revision
        ? last.text
        : switch (selectedModel) {
            OxLocalLsa.model when count < OxLocalLsa.minDocuments =>
              '全文检索 · 本库 $count 条，LSA 需 ${OxLocalLsa.minDocuments} 条',
            OxLocalLsa.model => '本地 LSA · 用当前 $count 条记忆按需训练',
            oxFullTextModel => 'SQLite 全文检索',
            _ when _checkingEmbedding => '正在检查所选模型',
            _ when selectedTitle != null => '$selectedTitle · 按需更新索引',
            _ when isCustom => '自训 BGE 未就绪 · 使用全文检索',
            _ => '$selectedModel 未就绪 · 使用全文检索',
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const OxSectionHeader(title: '当前记忆库的索引'),
        OxCard(
          child: Column(
            spacing: sp.sm,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                switch (progress) {
                  final progress? => '已建立 ${progress.done} / ${progress.total} 条向量',
                  null when _rebuilding => '正在重建索引',
                  null => indexStatus,
                },
                style: t.typography.body,
              ),
              if (_rebuilding)
                LinearProgressIndicator(
                  value: progress == null || progress.total == 0
                      ? null
                      : progress.done / progress.total,
                  minHeight: 3,
                  borderRadius: BorderRadius.circular(3),
                  color: t.colors.brandPrimary,
                  backgroundColor: t.colors.borderSubtle,
                  semanticsLabel: '索引重建进度',
                ),
              if (!_rebuilding || neuralBuild)
                OxButton(
                  label: neuralBuild ? '暂停' : '重建索引',
                  tone: OxButtonTone.secondary,
                  expanded: true,
                  onPressed: _store == null
                      ? null
                      : neuralBuild ? _pauseRebuild : _rebuildIndex,
                ),
            ],
          ),
        ),
        OxSectionHeader(title: '全局检索方式', topPadding: sp.lg),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ..._embeddingModels.indexed.map((item) {
                final (index, model) = item;
                final managed = OxBgePackage.isOfficialModel(model.id);
                final customTile = isCustom && model.id == OxBgePackage.model;
                final selected = selectedRow == model.id;
                return OxListTile(
                  title: customTile
                      ? selectedTitle ?? '自训 BGE 模型'
                      : model.name,
                  subtitle: customTile
                      ? '自训模型 · 512 维'
                      : model.spec,
                  wrapTitle: true,
                  selected: selected,
                  showDivider: index < _embeddingModels.length - 1,
                  showChevron: managed,
                  trailing: selected
                      ? Icon(Icons.check_rounded, size: 18, color: t.colors.brandPrimary)
                      : null,
                  onTap: _rebuilding
                      ? null
                      : managed
                      ? () => _manageEmbedding(model.id)
                      : () {
                          _indexStatus = null;
                          final providers = widget.providers;
                          if (providers != null) {
                            providers.setEmbeddingModel(model.id);
                          } else {
                            setState(() => _fallbackEmbeddingModel = model.id);
                          }
                          OxToast.show(context, '已选择${model.name}');
                        },
                );
              }),
            ],
          ),
        ),
        if (_store != null) ...[
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: '导出训练样本',
              subtitle: '选择记忆片段，预览并保存 JSONL',
              leading: const Icon(Icons.file_download_outlined),
              showChevron: true,
              showDivider: false,
              onTap: _openTrainingExport,
            ),
          ),
        ],
      ],
    );
  }
}
