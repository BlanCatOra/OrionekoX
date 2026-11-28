import 'package:material_ui/material_ui.dart';

import 'memory_background_panel.dart';

import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MemoryDreamingPanel extends StatefulWidget {
  const MemoryDreamingPanel({
    super.key,
    required this.providers,
    required this.agent,
    this.libraryScoped = false,
    this.chatSource,
    this.onOpenSource,
    this.onOpenChat,
  });
  final OxAppProviders providers;
  final String agent;
  final bool libraryScoped;
  final OxDreamingChatSource Function(String agent, {String? epoch})? chatSource;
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
  int _ticket = 0;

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
    } on OxMemoryStorageException catch (error) {
      _error = error.message;
    }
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

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final records = {
      for (final r in _store.recordsOf(widget.agent)) (r.id, r.layer): r,
    };
    final phase = _review.phase;
    final open =
        phase == OxDreamingPhase.scanning || phase == OxDreamingPhase.reviewing;
    final pending = _review.pending.firstOrNull;
    String preview(OxDreamingSuggestion item) {
      for (final s in item.sources) {
        final row = records[(s.id, s.layer)];
        if (row != null && oxDreamingDigest(row.content) == item.digest) {
          return row.content;
        }
      }
      return '原文已更改或删除';
    }

    Widget sources(OxDreamingSuggestion item) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton(
          onPressed: () => setState(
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
                final r = ref.fromChat
                    ? ref.chatRecord(widget.agent)
                    : records[(ref.id, ref.layer)];
                final chat = ref.fromChat && r != null
                    ? widget.chatSource?.call(widget.agent)(r)
                    : null;
                if (ref.fromChat) {
                  return OxListTile(
                    title: chat == null
                        ? '来源 ${i + 1} 已移除'
                        : '来源 ${i + 1} · 对话',
                    subtitle: chat?.text ?? ref.session,
                    showChevron: chat != null && widget.onOpenChat != null,
                    onTap: chat == null || widget.onOpenChat == null
                        ? null
                        : () {
                            if (_active) {
                              widget.onOpenChat!(
                                widget.agent,
                                chat.session,
                                chat.turn,
                              );
                            }
                          },
                  );
                }
                return OxListTile(
                  title: r == null
                      ? '来源 ${i + 1} 已移除'
                      : '来源 ${i + 1} · ${ref.layer.key}',
                  subtitle: '${ref.session} · ${ref.turn}',
                  showChevron: r != null && widget.onOpenSource != null,
                  onTap: r == null || widget.onOpenSource == null
                      ? null
                      : () {
                          if (_active) widget.onOpenSource!(r);
                        },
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
          '在当前 Agent 的 L0、L1 记忆中查找至少三个不同轮次的相同原文。确认后保存为一条 L2 记忆。',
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
            onPressed: _scan,
          ),
        ] else if (_review.paused ||
            (phase == OxDreamingPhase.scanning && !_scanning)) ...[
          Text(_review.paused ? '整理已暂停' : '上次查找尚未完成', style: t.typography.body),
          OxButton(
            label: '继续整理',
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
                Text(preview(pending), style: t.typography.body),
                sources(pending),
                OxButton(
                  label: '确认存为 L2',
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
                SizedBox(height: sp.xs),
                OxButton(
                  label: '忽略此建议',
                  tone: OxButtonTone.secondary,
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
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    records[(item.recordId, OxMemoryLayer.l2)]?.content ??
                        '原记忆已移动或删除',
                    style: t.typography.body,
                  ),
                  sources(item),
                  if (item.canUndo(records[(item.recordId, OxMemoryLayer.l2)]))
                    OxButton(
                      label: '撤销此次保存',
                      tone: OxButtonTone.secondary,
                      onPressed: () => _write(() {
                        _store.undoDreaming(widget.agent, _review, item.digest);
                        widget.providers.notifyMemoryChanged();
                      }),
                    )
                  else if (records.containsKey((item.recordId, OxMemoryLayer.l2)))
                    Text('保存后已更改', style: t.typography.bodyMuted),
                ],
              ),
            ),
          ],
        ],
        MemoryBackgroundPanel(
          key: ValueKey(widget.agent),
          providers: widget.providers,
          review: _review,
          active: () => _active,
          refresh: () {
            if (_active) setState(_load);
          },
          chatSource: widget.chatSource?.call(widget.agent, epoch: _review.background.epoch),
          onOpenChat: widget.onOpenChat,
        ),
      ],
    );
  }
}
