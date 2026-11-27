import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

part 'session_history_search.dart';

typedef _SessionRow = ({
  int order,
  _HistoryLine? hit,
  String id,
  String title,
  String agentId,
  String agentName,
  String avatarSpec,
  String time,
  int count,
  String preview,
  bool isActive,
});

class SessionListPage extends StatefulWidget {
  const SessionListPage({
    super.key,
    this.onOpenSession,
    this.onOpenSearchResult,
    this.runtime,
    this.providers,
  });

  final void Function(String sessionId)? onOpenSession;
  final ValueChanged<OxSessionHistoryTarget>? onOpenSearchResult;
  final OxChatRuntimeController? runtime;
  final OxAppProviders? providers;

  @override
  State<SessionListPage> createState() => _SessionListPageState();
}

class _SessionListPageState extends State<SessionListPage> {
  String _groupBy = '时间';
  final _input = TextEditingController();
  String _shownQuery = '';
  Map<String, List<_HistoryLine>> _hits = {};
  Timer? _refresh;
  Timer? _nextSegment;
  bool _scanning = false;
  bool _pending = false;
  String get _query => _input.text.trim();
  bool _batchMode = false;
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
          final messages = runtime.messagesOf(session.id);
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
    for (final (order, session) in runtime.sessions.indexed) {
      final messages = runtime.messagesOf(session.id);
      final agent = widget.providers?.activeAgentById(session.agentId);
      final name = _historyAgentName(
        runtime,
        widget.providers,
        session.agentId,
      );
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
          title: session.title,
          agentId: session.agentId,
          agentName: name,
          avatarSpec: agent?.avatar ?? '',
          time: session.updatedAt,
          count: messages.length,
          preview: preview,
          isActive: session.id == runtime.activeSessionId,
        ));
      }

      if (pattern == null) {
        add(null);
        continue;
      }
      final metadata =
          pattern.hasMatch(session.title) || pattern.hasMatch(name);
      if (metadata) {
        add(null);
        if (_batchMode) continue;
      }
      final hits = _shownQuery == query ? _hits[session.id] : null;
      if (hits != null &&
          hits.isNotEmpty &&
          hits.first.agentId == session.agentId) {
        for (final hit in hits) {
          add(hit);
          if (_batchMode) break;
        }
      }
    }
    if (_groupBy == '智能体') {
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
    final target = (
      agentId: row.agentId,
      sessionId: row.id,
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
      (widget.onOpenSession ?? runtime.switchSession)(row.id);
      if (hit != null && runtime.activeSessionId == row.id) {
        runtime.revealMessage(hit.id);
      }
    }
  }

  void _deleteSelected() {
    final runtime = widget.runtime;
    if (runtime != null) {
      for (final id in _selected.toList()) {
        runtime.deleteSession(id);
      }
    }
    setState(() {
      _selected.clear();
      _batchMode = false;
    });
  }

  Future<void> _renameSession(String sessionId, String currentTitle) async {
    final rt = widget.runtime;
    if (rt == null) return;
    final next = await OxDialog.prompt(
      context,
      title: '重命名对话',
      label: '会话标题',
      initialValue: currentTitle,
      confirmLabel: '保存',
    );
    if (next == null || next.trim().isEmpty || !mounted) return;
    rt.renameSession(sessionId, next.trim());
    OxToast.show(context, '已更新对话标题', tone: OxToastTone.success);
  }

  Future<void> _importTranscript() async {
    final runtime = widget.runtime;
    if (runtime == null || _importing) return;
    var agentId = runtime.activeSession.agentId;
    setState(() => _importing = true);
    try {
      final documents = await OxImportedTranscript.open();
      if (!mounted || documents == null) return;
      var selected = documents.indexWhere((d) => d.unavailable.isEmpty);
      if (selected < 0) selected = 0;
      final titles = <String, String>{};
      final agents = widget.providers?.agents ?? const <OxAgentSummary>[];
      final theme = OxThemeScope.of(context);
      OxChatSessionMeta? confirmedExisting;
      final confirmed = await OxSheet.show<bool>(
        context,
        title: '导入对话',
        child: StatefulBuilder(
          builder: (context, update) {
            final doc = documents[selected];
            final firstMessage = doc.rows.where((row) => row.user).firstOrNull ?? doc.rows.firstOrNull;
            final existing = runtime.importedTranscriptSession(
              agentId,
              doc.digest,
            );
            final title =
                titles[doc.digest] ??
                (doc.title.trim().isEmpty ? '导入的对话' : doc.title);
            final owner = '归属 Agent · ${runtime.agentLabelOf(agentId)}';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (documents.length > 1)
                  OxButton(
                    label:
                        '选择会话 · ${selected + 1}/${documents.length} · ${doc.title}',
                    tone: OxButtonTone.secondary,
                    onPressed: () async {
                      final index = await _chooseTranscriptItem(
                        context,
                        title: '选择要导入的会话',
                        count: documents.length,
                        selected: selected,
                        label: (i) => documents[i].title,
                        detail: (i) => documents[i].unavailable.isEmpty
                            ? '${documents[i].rows.length} 条消息'
                            : documents[i].unavailable,
                      );
                      if (context.mounted && index != null) {
                        update(() => selected = index);
                      }
                    },
                  ),
                if (agents.length > 1)
                  OxButton(
                    label: owner,
                    tone: OxButtonTone.ghost,
                    onPressed: () async {
                      final index = await _chooseTranscriptItem(
                        context,
                        title: '选择归属 Agent',
                        count: agents.length,
                        selected: agents.indexWhere((a) => a.id == agentId),
                        label: (i) => agents[i].name,
                      );
                      if (context.mounted && index != null) {
                        update(() => agentId = agents[index].id);
                      }
                    },
                  )
                else
                  Text(owner, style: theme.typography.body),
                SizedBox(height: theme.spacing.xs),
                if (doc.unavailable.isNotEmpty)
                  Text(doc.unavailable, style: theme.typography.body)
                else ...[
                  Text(
                    doc.operit
                        ? '所选会话有 ${doc.rows.length} 条记录'
                        : '文件中有 ${doc.rows.length} 条消息',
                    style: theme.typography.bodyMuted,
                  ),
                  if (firstMessage != null && existing == null) ...[
                    SizedBox(height: theme.spacing.xs),
                    Text(
                      firstMessage.text.characters.take(120).toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body,
                    ),
                  ],
                  if (doc.previewNote.isNotEmpty)
                    Text(doc.previewNote, style: theme.typography.bodyMuted),
                  if (doc.alternatives > 0)
                    Text(
                      '仅导入当时显示的回复，另有 ${doc.alternatives} 个备选版本。',
                      style: theme.typography.bodyMuted,
                    ),
                  if (doc.emptyMessages > 0)
                    Text(
                      '已略过 ${doc.emptyMessages} 条无可见正文的消息。',
                      style: theme.typography.bodyMuted,
                    ),
                  SizedBox(height: theme.spacing.md),
                  if (existing == null)
                    OxTextField(
                      key: ValueKey(doc.digest),
                      label: '会话标题',
                      initialValue: title,
                      onChanged: (value) =>
                          update(() => titles[doc.digest] = value),
                    )
                  else
                    Text(
                      '此文件已导入到「${existing.title}」。',
                      style: theme.typography.body,
                    ),
                  SizedBox(height: theme.spacing.md),
                  OxButton(
                    label: existing == null ? '导入并打开' : '打开已有会话',
                    onPressed: existing != null || title.trim().isNotEmpty
                        ? () {
                            confirmedExisting = existing;
                            Navigator.pop(context, true);
                          }
                        : null,
                  ),
                ],
                OxButton(
                  label: '取消',
                  tone: OxButtonTone.ghost,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            );
          },
        ),
      );
      if (!mounted || confirmed != true) return;
      final doc = documents[selected];
      if (confirmedExisting != null &&
          runtime.importedTranscriptSession(agentId, doc.digest) !=
              confirmedExisting) {
        throw const FormatException('已有会话发生变化，请重新选择文件。');
      }
      final session = runtime.importTranscript(
        doc,
        agentId: agentId,
        title: titles[doc.digest] ?? doc.title,
      );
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
    final filtered = _sessions();

    return OxPageScaffold(
      title: '会话历史',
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
              onPressed: _deleteSelected,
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
          hint: '搜索会话标题、智能体或消息正文',
          prefixIcon: Icons.search_rounded,
          showClearButton: true,
          onChanged: (_) {
            setState(() {});
            _rescan();
          },
        ),
        SizedBox(height: sp.sm),
        OxChoiceChipGroup<String>(
          scrollable: false,
          compact: true,
          items: const <OxSegmentItem<String>>[
            OxSegmentItem(value: '时间', label: '按时间'),
            OxSegmentItem(value: '智能体', label: '按智能体'),
          ],
          selectedValue: _groupBy,
          onChanged: (g) => setState(() => _groupBy = g),
        ),
        SizedBox(height: sp.md),
        if (filtered.isEmpty)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  _query.isEmpty
                      ? '暂无会话记录'
                      : (_shownQuery != _query ? '正在查找会话…' : '没有匹配的会话或消息'),
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else
          // 只构建靠近可见范围的结果行，同一查询可以连续滚动查看全部命中。
          for (var start = 0; start < filtered.length; start += 16)
            Builder(
              builder: (_) => OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (
                      var i = start;
                      i < filtered.length && i < start + 16;
                      i++
                    )
                      _resultTile(
                        filtered[i],
                        i + 1 < filtered.length && i + 1 < start + 16,
                      ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _resultTile(_SessionRow row, bool divider) {
    final query = _query;
    final t = OxThemeScope.of(context);
    final hit = row.hit;
    final details = hit == null || _batchMode
        ? [row.agentName, '${row.count} 条消息', if (row.time.isNotEmpty) row.time]
        : [
            row.agentName,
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
      subtitle: [
        details.join(' · '),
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
          : row.isActive
          ? const OxBadge(label: '当前', tone: OxBadgeTone.accent)
          : null,
      showChevron: !_batchMode && (!row.isActive || query.isNotEmpty),
      onLongPress: _batchMode ? null : () => _renameSession(row.id, row.title),
      onTap: () => _openRow(row, query),
    );
  }
}

Future<int?> _chooseTranscriptItem(
  BuildContext context, {
  required String title,
  required int count,
  required int selected,
  required String Function(int) label,
  String Function(int)? detail,
}) {
  final theme = OxThemeScope.of(context);
  var shown = List<int>.generate(count, (i) => i);
  return OxSheet.show<int>(
    context,
    title: title,
    child: StatefulBuilder(
      builder: (context, update) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (count > 8)
            OxTextField(
              label: '搜索',
              onChanged: (value) => update(() {
                final query = value.trim().toLowerCase();
                shown = [
                  for (var i = 0; i < count; i++)
                    if (label(i).toLowerCase().contains(query)) i,
                ];
              }),
            ),
          if (shown.isEmpty)
            Text('没有匹配项', style: theme.typography.bodyMuted)
          else
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .44,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: shown.length,
                  itemBuilder: (context, pos) {
                    final i = shown[pos];
                    return ListTile(
                      title: Text(label(i)),
                      subtitle: detail == null ? null : Text(detail(i)),
                      selected: i == selected,
                      trailing: i == selected ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(context, i),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
