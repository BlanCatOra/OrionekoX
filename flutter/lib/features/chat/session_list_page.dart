import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/chat_features/ox_session_archive.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'transcript_import_sheet.dart';
import 'widgets/chat_rename_dialog.dart';
import 'widgets/session_deletion_review.dart';
import 'widgets/session_organization.dart';

part 'session_history_search.dart';

typedef _SessionRow = ({
  int order,
  _HistoryLine? hit,
  String id,
  String title,
  String agentId,
  String agentName,
  bool agentArchived,
  String avatarSpec,
  String time,
  int count,
  String preview,
  String status,
  bool isActive,
  bool voice,
});

enum OxSessionGrouping { time, agent }

class SessionListPage extends StatefulWidget {
  const SessionListPage({
    super.key,
    this.onOpenSession,
    this.onOpenSearchResult,
    this.initialGrouping = OxSessionGrouping.time,
    this.onGroupingChanged,
    this.runtime,
    this.providers,
  });

  final void Function(String sessionId)? onOpenSession;
  final ValueChanged<OxSessionHistoryTarget>? onOpenSearchResult;
  final OxSessionGrouping initialGrouping;
  final ValueChanged<OxSessionGrouping>? onGroupingChanged;
  final OxChatRuntimeController? runtime;
  final OxAppProviders? providers;

  @override
  State<SessionListPage> createState() => _SessionListPageState();
}

class _SessionListPageState extends State<SessionListPage> {
  late OxSessionGrouping _groupBy = widget.initialGrouping;
  final _input = TextEditingController();
  String _shownQuery = '';
  Map<String, List<_HistoryLine>> _hits = {};
  Timer? _refresh;
  Timer? _nextSegment;
  bool _scanning = false;
  bool _pending = false;
  String get _query => _input.text.trim();
  bool _batchMode = false;
  bool _archived = false;
  bool _confirmingDelete = false;
  bool _importing = false;
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    widget.runtime?.addListener(_onRuntimeChanged);
  }

  @override
  void didUpdateWidget(SessionListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime == widget.runtime) return;
    oldWidget.runtime?.removeListener(_onRuntimeChanged);
    widget.runtime?.addListener(_onRuntimeChanged);
    _selected.clear();
    _batchMode = false;
    _hits = {};
    _shownQuery = '';
    _rescan();
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onRuntimeChanged);
    _refresh?.cancel();
    _nextSegment?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _onRuntimeChanged() {
    if (!mounted) return;
    if (_query.isEmpty) {
      setState(() {});
    } else {
      _refresh ??= Timer(const Duration(milliseconds: 150), _rescan);
    }
  }

  void _rescan() {
    _refresh?.cancel();
    _refresh = null;
    _nextSegment?.cancel();
    if (_scanning) {
      _pending = true;
      return;
    }
    unawaited(_scan());
  }

  Future<void> _scan() async {
    _scanning = true;
    try {
      do {
        _pending = false;
        final query = _query;
        final runtime = widget.runtime;
        if (query.isEmpty || runtime == null) {
          _shownQuery = '';
          _hits = {};
          return;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final lines = <_HistoryLine>[];
        var size = 0;
        int? nextRelease;
        for (final session in runtime.sessions) {
          final messages = runtime.searchMessagesOf(session.id, query: query);
          for (var i = messages.length - 1; i >= 0; i--) {
            final row = messages[i];
            final text = row.visibleTextAt(now);
            if (text.isNotEmpty) {
              size += text.length;
              lines.add((
                agentId: session.agentId,
                sessionId: session.id,
                id: row.id,
                ordinal: i + 1,
                time: row.timestampLabel,
                author:
                    row.sourceAuthorLabel ??
                    row.cardGreeting?.name ??
                    (row.isUser ? '用户' : '助手'),
                text: text,
              ));
            }
            if (row.replySegments.isNotEmpty &&
                row.replySegments.last.availableAt > now) {
              final next = row.replySegments
                  .firstWhere((s) => s.availableAt > now)
                  .availableAt;
              if (nextRelease == null || next < nextRelease) nextRelease = next;
            }
          }
        }
        final request = (query: query, lines: lines);
        final hits = size >= OxTextMatches.backgroundThreshold
            ? await compute(_findHistory, request)
            : _findHistory(request);
        if (!mounted) return;
        if (_query == query && identical(widget.runtime, runtime)) {
          setState(() {
            _hits = hits;
            _shownQuery = query;
          });
          _nextSegment?.cancel();
          if (nextRelease != null) {
            final remaining =
                nextRelease - DateTime.now().millisecondsSinceEpoch;
            _nextSegment = Timer(Duration(milliseconds: remaining), _rescan);
          }
        }
      } while (_pending);
    } finally {
      _scanning = false;
    }
  }

  List<_SessionRow> _sessions() {
    final runtime = widget.runtime;
    if (runtime == null) return const [];
    final query = _query;
    final pattern = query.isEmpty ? null : OxSearchText.literal(query);
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = <_SessionRow>[];
    for (final (order, session) in runtime.librarySessions.indexed) {
      if (_archived ? !session.isArchived : pattern == null && session.isArchived) continue;
      final messages = runtime.messagesOf(session.id);
      final agent = widget.providers?.agentById(session.agentId);
      final name = sessionHistoryAgentName(
        runtime,
        widget.providers,
        session.agentId,
      );
      final displayTitle = runtime.sessionLibraryTitle(session);
      void add(_HistoryLine? hit) {
        final preview =
            hit?.text ??
            (messages.lastOrNull?.visibleTextAt(now) ?? '').characters
                .take(140)
                .toString()
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
        rows.add((
          order: order,
          hit: hit,
          id: session.id,
          title: displayTitle,
          agentId: session.agentId,
          agentName: name,
          agentArchived: agent?.archived == true,
          avatarSpec: agent?.avatar ?? '',
          time: runtime.sessionLibraryTimeLabel(session),
          count: messages.length,
          preview: preview,
          status: sessionOrganizationLabel(session),
          isActive: session.id == runtime.activeSessionId,
          voice: session.sessionKind == OxSessionKind.assistantEphemeral,
        ));
      }

      if (pattern == null) {
        add(null);
        continue;
      }
      final metadata =
          pattern.hasMatch(displayTitle) ||
          pattern.hasMatch(session.title) ||
          pattern.hasMatch(name);
      if (metadata) {
        add(null);
        if (_batchMode) continue;
      }
      final familyHits = <_HistoryLine>[];
      if (_shownQuery == query) {
        final family = runtime.branchFamilyOf(session.id);
        final members = family.isEmpty ? [session] : family;
        for (final member in members) {
          final hits = _hits[member.id];
          if (hits != null &&
              hits.isNotEmpty &&
              hits.first.agentId == session.agentId) {
            familyHits.addAll(hits);
          }
        }
      }
      if (familyHits.isNotEmpty) {
        for (final hit in familyHits) {
          add(hit);
          if (_batchMode) break;
        }
      }
    }
    if (_groupBy == OxSessionGrouping.agent) {
      rows.sort((a, b) {
        final owner = a.agentName.compareTo(b.agentName);
        if (owner != 0) return owner;
        final session = a.order.compareTo(b.order);
        return session != 0
            ? session
            : (b.hit?.ordinal ?? b.count + 1).compareTo(
                a.hit?.ordinal ?? a.count + 1,
              );
      });
    }
    return rows;
  }

  void _openRow(_SessionRow row, String query) {
    final runtime = widget.runtime;
    if (runtime == null) return;
    if (_batchMode) {
      setState(
        () => _selected.contains(row.id)
            ? _selected.remove(row.id)
            : _selected.add(row.id),
      );
      return;
    }
    final hit = row.hit;
    if (query.isEmpty) {
      (widget.onOpenSession ?? runtime.switchSession)(row.id);
      return;
    }
    final targetSessionId = hit?.sessionId ?? row.id;
    // 命中可能落在冷库更早的页：先把那条原文取进内存再定位。
    if (hit != null) runtime.ensureMessageLoaded(targetSessionId, hit.id);
    final target = (
      agentId: row.agentId,
      sessionId: targetSessionId,
      messageId: hit?.id ?? '',
      query: query,
    );
    if (_query != query ||
        (hit != null && _shownQuery != query) ||
        !target.matches(runtime, widget.providers)) {
      _rescan();
      OxToast.show(context, '原消息已变化，请查看更新后的搜索结果。');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final open = widget.onOpenSearchResult;
    if (open != null) {
      open(target);
    } else {
      (widget.onOpenSession ?? runtime.switchSession)(targetSessionId);
      if (hit != null && runtime.activeSessionId == targetSessionId) {
        runtime.revealMessage(hit.id);
      }
    }
  }

  Future<void> _deleteSelected(Set<String> visible) async {
    final runtime = widget.runtime;
    if (runtime == null || _selected.isEmpty || _confirmingDelete) return;
    final targets = {
      for (final session in runtime.sessions)
        if (_selected.contains(session.id)) session.id: session,
    };
    if (targets.isEmpty) return;
    _confirmingDelete = true;
    try {
      final chosen = await reviewSessionDeletion(context, [
        for (final session in targets.values)
          (
            id: session.id,
            title: session.title,
            agent: sessionHistoryAgentName(runtime, widget.providers, session.agentId),
            outsideFilter: !visible.contains(session.id),
          ),
      ]);
      if (!mounted || chosen == null || !identical(runtime, widget.runtime)) return;
      final remaining = runtime.sessions.where((session) =>
          chosen.contains(session.id) && identical(targets[session.id], session)).toList();
      final expandedIds = <String>{
        for (final session in remaining)
          ...runtime.branchFamilyOf(session.id).map((member) => member.id),
      };
      if (expandedIds.isNotEmpty && expandedIds.length == runtime.sessions.length) {
        runtime.clearAllSessions();
      } else {
        for (final session in remaining) {
          runtime.deleteSessionFamily(session.id);
        }
      }
      setState(() {
        _selected.clear();
        _batchMode = false;
      });
    } finally {
      _confirmingDelete = false;
    }
  }

  Future<void> _renameSession(String sessionId, String currentTitle) async {
    final rt = widget.runtime;
    if (rt == null) return;
    final next = await showChatRenameDialog(context, currentTitle);
    if (next == null || !mounted) return;
    rt.renameSession(sessionId, next);
    OxToast.show(context, '已更新对话标题', tone: OxToastTone.success);
  }

  Future<void> _importTranscript() async {
    final runtime = widget.runtime;
    if (runtime == null || _importing) return;
    final agentId = runtime.activeSession.agentId;
    setState(() => _importing = true);
    try {
      final documents = await OxImportedTranscript.open();
      if (!mounted || documents == null) return;
      final session = await showTranscriptImport(
        context,
        runtime: runtime,
        providers: widget.providers,
        documents: documents,
        initialAgentId: agentId,
      );
      if (!mounted || session == null) return;
      (widget.onOpenSession ?? runtime.switchSession)(session.id);
    } on FormatException catch (error) {
      if (mounted) {
        OxToast.show(context, error.message, tone: OxToastTone.error);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        OxToast.show(
          context,
          error.code == 'TRANSCRIPT_DOCUMENT'
              ? '无法读取对话文件。JSON 和 Markdown 限 16 MiB，ZIP 或 SQLite 备份限 64 MiB。'
              : '无法打开文件选择器，请重试。',
          tone: OxToastTone.error,
        );
      }
    } catch (_) {
      if (mounted) {
        OxToast.show(context, '无法导入对话，请检查文件和本机存储。', tone: OxToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final runtime = widget.runtime;
    final archivedCount = runtime?.librarySessions.where((s) => s.isArchived).length ?? 0;
    final selected = runtime?.sessions.where((s) => _selected.contains(s.id)).toList() ?? <OxChatSessionMeta>[];
    final filtered = _sessions();
    final pendingBody = _query.isNotEmpty && _shownQuery != _query;
    final visible = _batchMode ? filtered.map((row) => row.id).toSet() : const <String>{};
    final hiddenCount = _batchMode
        ? _selected.where((id) => !visible.contains(id)).length
        : 0;

    return OxPageScaffold(
      title: '会话历史',
      bottom: !_batchMode || selected.isEmpty || runtime == null
          ? null
          : SessionOrganizationBar(
              runtime: runtime, sessions: selected, visible: visible,
              onChanged: () => setState(() {
                _batchMode = false;
                _selected.clear();
                if (!runtime.sessions.any((s) => s.isArchived)) _archived = false;
              }),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_batchMode && widget.runtime != null) ...[
            Tooltip(
              message: '导入对话',
              child: OxButton(
                label: '导入',
                size: OxButtonSize.compact,
                tone: OxButtonTone.secondary,
                onPressed: _importing ? null : _importTranscript,
              ),
            ),
            SizedBox(width: sp.xs),
          ],
          if (_batchMode && _selected.isNotEmpty) ...[
            OxButton(
              label: '删除 ${_selected.length}',
              tone: OxButtonTone.danger,
              size: OxButtonSize.compact,
              onPressed: () => _deleteSelected(visible),
            ),
            SizedBox(width: sp.xs),
          ],
          OxButton(
            label: _batchMode ? '完成' : '多选',
            tone: _batchMode ? OxButtonTone.primary : OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: () => setState(() {
              _batchMode = !_batchMode;
              _selected.clear();
            }),
          ),
        ],
      ),
      children: [
        OxTextField(
          controller: _input,
          hint: _archived ? '搜索已归档对话' :
              archivedCount > 0 ? '搜索对话与正文，含归档' : '搜索会话、Agent 或正文',
          prefixIcon: Icons.search_rounded,
          showClearButton: true,
          onChanged: (_) {
            setState(() {});
            _rescan();
          },
        ),
        SizedBox(height: sp.sm),
        if (_archived || archivedCount > 0) ...[
          OxSegmentedControl<bool>(
            items: [
              OxSegmentItem(value: false, label: _query.isEmpty ? '近期对话' : '全部结果'),
              OxSegmentItem(value: true, label: '已归档 · $archivedCount'),
            ],
            selectedValue: _archived,
            onChanged: (v) => setState(() {
              _archived = v;
              _selected.clear();
            }),
          ),
          SizedBox(height: sp.sm),
        ],
        OxChoiceChipGroup<OxSessionGrouping>(
          scrollable: false,
          compact: true,
          items: const [
            OxSegmentItem(value: OxSessionGrouping.time, label: '按时间'),
            OxSegmentItem(value: OxSessionGrouping.agent, label: '按 Agent'),
          ],
          selectedValue: _groupBy,
          onChanged: (grouping) {
            setState(() => _groupBy = grouping);
            widget.onGroupingChanged?.call(grouping);
          },
        ),
        SizedBox(height: sp.md),
        if (hiddenCount > 0) Padding(
          padding: EdgeInsets.only(bottom: sp.sm),
          child: Text('已选中筛选结果外的 $hiddenCount 个对话', style: t.typography.bodyMuted),
        ),
        if (_query.isNotEmpty && (pendingBody || filtered.isNotEmpty))
          Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: Semantics(
              liveRegion: true,
              child: Text(
                pendingBody ? '正在搜索正文…' : '${filtered.length} 条结果',
                style: t.typography.bodyMuted,
              ),
            ),
          ),
        if (filtered.isEmpty && !pendingBody)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  _query.isNotEmpty ? '没有匹配的会话或消息' :
                      _archived ? '暂无已归档对话' : '暂无会话记录',
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else ...[
          // 只构建靠近可见范围的结果行，同一查询可以连续滚动查看全部命中。
          ..._rowCards(_archived ? _plainRows(filtered) : filtered),
          if (_archived && _voiceRows(filtered).isNotEmpty) ...[
            _voiceGroupHeader(_voiceRows(filtered).length),
            if (_voiceGroupOpen) ..._rowCards(_voiceRows(filtered)),
          ],
        ],
      ],
    );
  }

  bool _voiceGroupOpen = false;

  List<_SessionRow> _voiceRows(List<_SessionRow> rows) => [
    for (final row in rows)
      if (row.voice) row,
  ];

  List<_SessionRow> _plainRows(List<_SessionRow> rows) => [
    for (final row in rows)
      if (!row.voice) row,
  ];

  List<Widget> _rowCards(List<_SessionRow> rows) {
    final cards = <Widget>[];
    for (var start = 0; start < rows.length; start += 16) {
      cards.add(
        Builder(
          builder: (_) => OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (
                  var i = start;
                  i < rows.length && i < start + 16;
                  i++
                )
                  _resultTile(
                    rows[i],
                    i + 1 < rows.length && i + 1 < start + 16,
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return cards;
  }

  /// 语音会话在已归档里折叠成独立一段，默认收起。
  Widget _voiceGroupHeader(int count) {
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.only(top: t.spacing.sm, bottom: t.spacing.xs),
      child: OxCard(
        padding: EdgeInsets.symmetric(
          horizontal: t.spacing.md,
          vertical: t.spacing.sm,
        ),
        onTap: () => setState(() => _voiceGroupOpen = !_voiceGroupOpen),
        child: Row(
          children: [
            Icon(
              _voiceGroupOpen
                  ? Icons.expand_more_rounded
                  : Icons.chevron_right_rounded,
              size: 18,
              color: t.colors.inkMuted,
            ),
            SizedBox(width: t.spacing.xs),
            Expanded(
              child: Text('语音会话 · $count', style: t.typography.bodyMuted),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restoreArchivedAgent(String agentId, String agentName) async {
    final pv = widget.providers;
    if (pv == null) return;
    final saved = await pv.setAgentArchived(agentId, false);
    if (!mounted) return;
    if (saved) {
      OxToast.show(context, '已恢复 $agentName');
      setState(() {});
    } else {
      OxToast.show(context, '未能恢复 $agentName，请重试。');
    }
  }

  Widget _resultTile(_SessionRow row, bool divider) {
    final query = _query;
    final t = OxThemeScope.of(context);
    final hit = row.hit;
    final agentLabel = row.agentArchived
        ? '${row.agentName}（已归档，恢复后可继续对话）'
        : row.agentName;
    final details = hit == null || _batchMode
        ? [agentLabel, '${row.count} 条消息', if (row.time.isNotEmpty) row.time]
        : [
            agentLabel,
            '第 ${hit.ordinal} 条',
            hit.author,
            if (hit.time.isNotEmpty) hit.time,
          ];
    return OxListTile(
      key: ValueKey((row.id, hit?.id)),
      leading: OxAvatar(
        name: row.agentName,
        avatarSpec: row.avatarSpec,
        size: 34,
        isAssistant: true,
      ),
      title: row.title,
      matchQuery: _query,
      selected: _batchMode && _selected.contains(row.id),
      subtitle: [
        [if (row.status.isNotEmpty) row.status, ...details].join(' · '),
        if (row.preview.isNotEmpty) row.preview,
      ].join('\n'),
      showDivider: divider,
      trailing: _batchMode
          ? Icon(
              _selected.contains(row.id)
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 20,
              color: _selected.contains(row.id)
                  ? t.colors.brandPrimary
                  : t.colors.inkMuted,
            )
          : row.agentArchived && widget.providers != null
          ? OxButton(
              label: '恢复助手',
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: () => _restoreArchivedAgent(row.agentId, row.agentName),
            )
          : _archived && row.voice
          ? OxButton(
              label: '转为普通会话',
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: () {
                if (widget.runtime?.convertVoiceToStandard(row.id) ?? false) {
                  OxToast.show(context, '已转为普通会话');
                  setState(() {});
                }
              },
            )
          : row.isActive
          ? const OxBadge(label: '当前', tone: OxBadgeTone.accent)
          : null,
      showChevron: !_batchMode && (!row.isActive || query.isNotEmpty),
      onLongPress: _batchMode ? null : () => _renameSession(row.id, row.title),
      onTap: () => _openRow(row, query),
    );
  }
}
