import 'package:material_ui/material_ui.dart';

import 'memory_background_panel.dart';
import 'memory_diff_page.dart';
import 'memory_dreaming_revision_sheet.dart';

import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class MemoryDreamingPanel extends StatefulWidget {
  const MemoryDreamingPanel({
    super.key,
    required this.providers,
    required this.agent,
    this.runtime,
    this.libraryScoped = false,
    this.chatSource,
    this.conversationRecords,
    this.onReadConversation,
    this.onOpenSource,
    this.onOpenChat,
  });
  final OxAppProviders providers;
  final String agent;
  final OxChatRuntimeController? runtime;
  final bool libraryScoped;
  final OxDreamingChatSource Function(String agent, {String? epoch})? chatSource;
  final Iterable<OxMemoryRecord> Function(String agent)? conversationRecords;
  final ValueChanged<OxMemoryRecord>? onReadConversation;
  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final void Function(String agent, String session, String turn)? onOpenChat;

  @override
  State<MemoryDreamingPanel> createState() => _MemoryDreamingPanelState();
}

class _MemoryDreamingPanelState extends State<MemoryDreamingPanel>
    with WidgetsBindingObserver {
  OxMemoryStore get _store => widget.providers.memoryStore;
  late OxDreamingReview _review;
  late bool _hadProfile;
  String? _error;
  String? _sources;
  bool _scanning = false;
  bool _revising = false;
  int _ticket = 0;
  int _loadedRevision = -1;

  bool get _active =>
      mounted &&
      (widget.libraryScoped || widget.providers.currentAgentId == widget.agent) &&
      widget.providers.canEditAgentMemory(
        widget.agent,
        requireProfile: _hadProfile || widget.libraryScoped,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _hadProfile = widget.providers.activeAgentById(widget.agent) != null;
    _review = OxDreamingReview(owner: widget.agent);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _active) setState(_load);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MemoryDreamingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.providers, widget.providers) &&
        oldWidget.agent == widget.agent) {
      if (_active && _loadedRevision != _store.revision) _load();
      return;
    }
    _ticket++;
    _scanning = false;
    _sources = null;
    _error = null;
    _hadProfile = widget.providers.activeAgentById(widget.agent) != null;
    _review = OxDreamingReview(owner: widget.agent);
    _load();
  }

  void _load() {
    try {
      _review = _store.dreamingReview(widget.agent);
      _loadedRevision = _store.revision;
    } on OxMemoryStorageException catch (error) {
      _error = error.message;
    }
  }

  void _openBackgroundSource(OxMemoryRecord record) {
    if (!_active || record.agentId != widget.agent) return;
    final jump = widget.onOpenChat;
    final runtime = widget.runtime;
    if (jump != null) {
      final source = runtime?.locateMessageForReading(
        agentId: record.agentId,
        sessionId: record.sourceSession,
        messageId: record.sourceTurnId,
      );
      if (runtime == null || source?.archived == false) {
        jump(record.agentId, record.sourceSession, record.sourceTurnId);
        return;
      }
    }
    widget.onReadConversation?.call(record);
  }

  void _openReviewedSource(
    String owner,
    OxDreamingSuggestion item,
    OxDreamingSource ref, {
    required bool confirmed,
  }) {
    if (widget.agent != owner) return;
    _write(() {
      final latest = _store.dreamingReview(owner);
      final saved = (confirmed ? latest.confirmed : latest.pending)
          .where(
            (entry) =>
                entry.digest == item.digest &&
                entry.update == item.update &&
                entry.sources.contains(ref),
          )
          .singleOrNull;
      final rows = _store.recordsOf(owner);
      final source = OxDreamingEvidence(
        rows,
        widget.chatSource?.call(owner),
      ).sourceFor(
        ref,
        owner: owner,
        reviewedDigest: confirmed ? item.digest : null,
      );
      if (saved == null ||
          source == null ||
          oxDreamingDigest(source.text) != item.digest) {
        throw const OxMemoryStorageException('此来源已变化，请重新查看。');
      }
      final record = ref.fromChat
          ? null
          : rows
                .where((row) => row.id == ref.id && row.layer == ref.layer)
                .singleOrNull;
      if (record != null) {
        widget.onOpenSource?.call(record);
      } else if (widget.onReadConversation case final read?) {
        read(ref.chatRecord(owner).copyWith(content: source.text));
      } else {
        widget.onOpenChat?.call(owner, source.session, source.turn);
      }
    });
  }

  void _write(VoidCallback task) {
    if (!_active) return;
    _error = null;
    try {
      task();
    } on OxMemoryStorageException catch (error) {
      _error = error.message;
    }
    _load();
    setState(() {});
  }

  Future<void> _scan() async {
    if (_scanning || !_active) return;
    _write(() {
      if (_review.phase == OxDreamingPhase.ready ||
          _review.phase == OxDreamingPhase.finished) {
        _review = _store.startDreaming(widget.agent, _review);
      } else if (_review.paused) {
        _store.pauseDreaming(widget.agent, _review, paused: false);
      }
    });
    if (_error != null || _review.phase != OxDreamingPhase.scanning) return;
    final token = ++_ticket;
    setState(() => _scanning = true);
    try {
      await _store.scanDreaming(
        widget.agent,
        _review,
        chatSource: widget.chatSource?.call(widget.agent),
        conversationRecords: widget.conversationRecords?.call(widget.agent) ?? const [],
        active: () => _active && token == _ticket,
      );
    } on OxMemoryStorageException catch (error) {
      if (_active && token == _ticket) _error = error.message;
    } finally {
      if (_active && token == _ticket) {
        _load();
        setState(() => _scanning = false);
      }
    }
  }

  void _halt({required bool discard}) {
    _ticket++;
    _scanning = false;
    _write(
      () => discard
          ? _store.cancelDreaming(widget.agent, _review)
          : _store.pauseDreaming(widget.agent, _review, paused: true),
    );
  }

  Future<void> _revise(OxDreamingSuggestion item) async {
    if (!_active || _revising) return;
    final opened = _review;
    final providers = widget.providers;
    bool sameOwner() =>
        mounted &&
        identical(providers, widget.providers) &&
        widget.agent == opened.owner;
    setState(() {
      _revising = true;
      _error = null;
    });
    try {
      await showDreamingRevisionSheet(
        context,
        providers: providers,
        review: opened,
        suggestion: item,
        active: () => sameOwner() && _active,
        chatSource: () => widget.chatSource?.call(opened.owner),
        onReadConversation: widget.onReadConversation,
        onOpenSource: widget.onOpenSource,
        onOpenChat: widget.onOpenChat,
      );
    } on OxMemoryStorageException catch (error) {
      if (sameOwner()) _error = error.message;
    } finally {
      if (mounted) {
        setState(() {
          _revising = false;
          if (sameOwner()) _load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final owner = widget.agent;
    final providers = widget.providers;
    final rows = _store.recordsOf(owner);
    final records = {for (final r in rows) (r.id, r.layer): r};
    final evidence = OxDreamingEvidence(rows, widget.chatSource?.call(owner));
    final phase = _review.phase;
    final open =
        phase == OxDreamingPhase.scanning || phase == OxDreamingPhase.reviewing;
    final pending = _review.pending.firstOrNull;
    final original = pending == null
        ? null
        : evidence.verifiedText(pending, owner: owner);

    Widget sources(
      OxDreamingSuggestion item, {
      bool confirmed = false,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton(
          onPressed: () => _write(
            () => _sources = _sources == item.digest ? null : item.digest,
          ),
          child: Text(
            _sources == item.digest ? '收起来源' : '查看 ${item.sources.length} 个来源',
          ),
        ),
        if (_sources == item.digest)
          for (var i = 0; i < item.sources.length; i++)
            Builder(
              builder: (context) {
                final ref = item.sources[i];
                final source = evidence.sourceFor(
                  ref,
                  owner: owner,
                  reviewedDigest: confirmed ? item.digest : null,
                );
                if (source == null ||
                    oxDreamingDigest(source.text) != item.digest) {
                  return OxListTile(
                    title: '来源 ${i + 1} 当前不可用',
                    subtitle: ref.session,
                  );
                }
                if (ref.fromChat || records[(ref.id, ref.layer)] == null) {
                  final read = widget.onReadConversation;
                  final openChat = widget.onOpenChat;
                  final title = ref.layer == OxMemoryLayer.l1 ? '会话摘要' : '对话';
                  return OxListTile(
                    title: '来源 ${i + 1} · $title',
                    subtitle: source.text,
                    showChevron: read != null || openChat != null,
                    onTap: read == null && openChat == null
                        ? null
                        : () => _openReviewedSource(
                            owner,
                            item,
                            ref,
                            confirmed: confirmed,
                          ),
                  );
                }
                return OxListTile(
                  title: '来源 ${i + 1} · ${ref.layer.key}',
                  subtitle: '${ref.session} · ${ref.turn}',
                  showChevron: widget.onOpenSource != null,
                  onTap: widget.onOpenSource == null
                      ? null
                      : () => _openReviewedSource(
                          owner,
                          item,
                          ref,
                          confirmed: confirmed,
                        ),
                );
              },
            ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('核对重复原文', style: t.typography.cardTitle),
        SizedBox(height: sp.xs),
        Text(
          '在当前 Agent 的对话原文和会话摘要中查找相同正文，至少需要三个独立来源。',
          style: t.typography.bodyMuted,
        ),
        SizedBox(height: sp.md),
        if (_error != null) ...[
          Text(_error!, style: t.typography.body),
          SizedBox(height: sp.sm),
        ],
        if (!open) ...[
          if (phase == OxDreamingPhase.finished)
            Text('本次没有待处理建议。', style: t.typography.body),
          OxButton(
            label: phase == OxDreamingPhase.finished ? '重新查找' : '开始整理',
            expanded: true,
            onPressed: _scan,
          ),
        ] else if (_review.paused ||
            (phase == OxDreamingPhase.scanning && !_scanning)) ...[
          Text(_review.paused ? '整理已暂停' : '上次查找尚未完成', style: t.typography.body),
          OxButton(
            label: '继续整理',
            expanded: true,
            onPressed: () {
              if (phase == OxDreamingPhase.scanning) {
                _scan();
              } else {
                _write(
                  () => _store.pauseDreaming(
                    widget.agent,
                    _review,
                    paused: false,
                  ),
                );
              }
            },
          ),
        ] else if (_scanning)
          Text('正在核对本机原文…', style: t.typography.body)
        else if (pending != null) ...[
          Text('待核对 ${_review.pending.length} 条', style: t.typography.label),
          SizedBox(height: sp.sm),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  original ?? '来源已更改、删除或暂停召回。请重新查找。',
                  style: t.typography.body,
                ),
                sources(pending),
                OxButton(
                  label: '确认存为 L2',
                  expanded: true,
                  onPressed: () => _write(() {
                    _store.decideDreaming(
                      widget.agent,
                      _review,
                      pending.digest,
                      accept: true,
                      chatSource: widget.chatSource?.call(widget.agent),
                    );
                    widget.providers.notifyMemoryChanged();
                  }),
                ),
                if (_store.hasDreamingUpdateTargets(widget.agent)) ...[
                  SizedBox(height: sp.xs),
                  OxButton(
                    label: '更新已有记忆',
                    tone: OxButtonTone.secondary,
                    expanded: true,
                    onPressed: _revising ? null : () => _revise(pending),
                  ),
                ],
                SizedBox(height: sp.xs),
                OxButton(
                  label: '忽略此建议',
                  tone: OxButtonTone.secondary,
                  expanded: true,
                  onPressed: () => _write(
                    () => _store.decideDreaming(
                      widget.agent,
                      _review,
                      pending.digest,
                      accept: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (open)
          Wrap(
            children: [
              if (!_review.paused)
                TextButton(
                  onPressed: () => _halt(discard: false),
                  child: const Text('暂停'),
                ),
              TextButton(
                onPressed: () => _halt(discard: true),
                child: const Text('取消本次整理'),
              ),
            ],
          ),
        if (_review.confirmed.isNotEmpty) ...[
          SizedBox(height: sp.md),
          Text('已确认', style: t.typography.cardTitle),
          for (final item in _review.confirmed.reversed) ...[
            SizedBox(height: sp.sm),
            Builder(
              builder: (context) {
                final update = item.update;
                final reviewed = OxDreamingUpdateReview.find(owner, item, rows);
                final record = update == null
                    ? records[(item.recordId, OxMemoryLayer.l2)]
                    : reviewed?.record;
                return OxCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (update != null)
                        Text(
                          '${update.layer.key} · 已保存为第 ${update.version} 版',
                          style: t.typography.label,
                        ),
                      Text(
                        reviewed?.applied.content ??
                            record?.content ??
                            (update == null ? '原记忆已移动或删除' : '原记忆或此版本当前不可用'),
                        style: t.typography.body,
                      ),
                      if (update != null &&
                          record != null &&
                          (record.version != update.version ||
                              record.layer != update.layer))
                        Text(
                          '当前 · ${record.layer.key} · 第 ${record.version} 版',
                          style: t.typography.bodyMuted,
                        ),
                      sources(item, confirmed: true),
                      if (item.canUndo(record))
                        OxButton(
                          label: '撤销此次保存',
                          tone: OxButtonTone.secondary,
                          onPressed: () => _write(() {
                            _store.undoDreaming(
                              widget.agent,
                              _review,
                              item.digest,
                            );
                            widget.providers.notifyMemoryChanged();
                          }),
                        )
                      else if (reviewed != null)
                        OxButton(
                          label: '查看版本',
                          tone: OxButtonTone.secondary,
                          onPressed: () {
                            if (!_active) return;
                            MemoryDiffPage.showRecord(
                              context,
                              providers,
                              reviewed.record,
                              runtime: widget.runtime,
                              libraryAgentId: widget.libraryScoped
                                  ? widget.agent
                                  : null,
                              onOpenMessage: widget.onOpenChat,
                              dreamingUpdate: item,
                              active: () =>
                                  _active &&
                                  widget.agent == owner &&
                                  identical(widget.providers, providers),
                              chatSource: () => widget.chatSource?.call(owner),
                            );
                          },
                        )
                      else if (record != null)
                        Text('保存后已更改', style: t.typography.bodyMuted),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
        MemoryBackgroundPanel(
          key: ValueKey((widget.providers, widget.agent)),
          providers: widget.providers,
          review: _review,
          active: () => _active,
          refresh: () {
            if (_active) setState(_load);
          },
          chatSource: () => widget.chatSource?.call(
            widget.agent,
            epoch: _review.background.epoch,
          ),
          onReadConversation:
              widget.onOpenChat != null || widget.onReadConversation != null
              ? _openBackgroundSource
              : null,
        ),
      ],
    );
  }
}
