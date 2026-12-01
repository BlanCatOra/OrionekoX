import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'ox_terminal_controller.dart';

typedef _HistoryHit = ({int index, String title, String? excerpt});

List<_HistoryHit> _searchHistory(
  ({String query, List<OxTerminalHistoryEntry> entries}) request,
) {
  final pattern = OxSearchText.literal(request.query);
  final hits = <_HistoryHit>[];
  for (final (index, entry) in request.entries.indexed) {
    final title = entry.screenTitle ?? entry.command;
    final heading = pattern.firstMatch(title);
    final output = pattern.firstMatch(entry.output);
    if (heading == null && output == null) continue;
    hits.add((
      index: index,
      title: heading == null ? title : OxSearchText.snippet(title, heading),
      excerpt: output == null
          ? null
          : OxSearchText.snippet(entry.output, output),
    ));
  }
  return hits;
}

class TerminalHistoryPage extends StatefulWidget {
  const TerminalHistoryPage({
    super.key,
    this.providers,
    this.controller,
    this.onShareScreen,
  });

  final void Function(OxTerminalHistoryEntry entry, String text)? onShareScreen;
  final OxTerminalController? controller;

  /// 全局状态容器；传入后显示真实终端历史。
  final OxAppProviders? providers;

  @override
  State<TerminalHistoryPage> createState() => _TerminalHistoryPageState();
}

class _TerminalHistoryPageState extends State<TerminalHistoryPage> {
  static const _batch = 16;
  final _input = TextEditingController();
  late List<OxTerminalHistoryEntry> _entries;
  List<_HistoryHit>? _hits;
  String _query = '';
  int _limit = _batch;
  bool _scanning = false;
  bool _openingHistory = false;

  @override
  void initState() {
    super.initState();
    _entries = widget.providers?.terminalHistory.entries ?? const [];
    widget.providers?.addListener(_onChanged);
    _openingHistory = widget.controller != null && widget.providers != null;
    if (_openingHistory) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _rememberRunning());
    }
  }

  Future<void> _rememberRunning() async {
    if (!mounted) return;
    final controller = widget.controller;
    final providers = widget.providers;
    if (controller == null || providers == null) return;
    try {
      await controller.restoreRunning();
      if (!mounted || widget.providers != providers) return;
      await providers.rememberTerminalSessions(
        controller.sessions.map((session) => session.historySnapshot()).nonNulls,
      );
    } on Exception {
      if (mounted) OxToast.show(context, '无法读取当前终端。');
    } finally {
      if (mounted) setState(() => _openingHistory = false);
    }
  }

  @override
  void didUpdateWidget(covariant TerminalHistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers != widget.providers) {
      oldWidget.providers?.removeListener(_onChanged);
      widget.providers?.addListener(_onChanged);
      _onChanged();
    }
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    _input.dispose();
    super.dispose();
  }

  void _onChanged() {
    final entries =
        widget.providers?.terminalHistory.entries ??
        const <OxTerminalHistoryEntry>[];
    if (listEquals(_entries, entries)) return;
    setState(() {
      _entries = entries;
      _hits = null;
    });
    unawaited(_search());
  }

  void _filter(String value) {
    final query = value.trim();
    if (query == _query) return;
    setState(() {
      _query = query;
      _hits = null;
      _limit = _batch;
    });
    unawaited(_search());
  }

  Future<void> _search() async {
    if (_scanning) return;
    _scanning = true;
    try {
      while (mounted && _query.isNotEmpty) {
        final request = (query: _query, entries: _entries);
        final size = _entries.fold(
          0,
          (n, e) => n + e.output.length + (e.screenTitle ?? e.command).length,
        );
        final hits = size >= OxTextMatches.backgroundThreshold
            ? await compute(_searchHistory, request)
            : _searchHistory(request);
        if (!mounted) return;
        if (_query != request.query || !identical(_entries, request.entries)) {
          continue;
        }
        setState(() => _hits = hits);
        break;
      }
    } finally {
      _scanning = false;
    }
  }

  Future<void> _remove(String id) async {
    try {
      await widget.providers?.removeTerminalHistory(id);
    } on Exception {
      if (mounted) OxToast.show(context, '删除失败，请重试', tone: OxToastTone.error);
    }
  }

  Future<void> _openEntry(
    OxTerminalHistoryEntry entry,
    _HistoryHit? hit,
  ) async {
    final query = _query;
    final fullTitle = entry.screenTitle ?? entry.command;
    final title = hit?.title ?? fullTitle;
    final titleDetail =
        title != fullTitle || fullTitle.length > 90 || fullTitle.contains('\n');
    final titleLabel = entry.isScreen ? '会话标题' : '命令';
    final t = OxThemeScope.of(context);
    String? excerpt;
    final share = await OxSheet.show<String>(
      context,
      title: entry.isScreen ? '终端画面' : '输出回放',
      bodyHandlesScroll: true,
      child: StatefulBuilder(
        builder: (sheet, update) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: OxSearchHighlight(
                    entry.isScreen ? title : '\$ $title',
                    query: query,
                    maxLines: 3,
                    baseStyle: t.typography.cardTitle,
                  ),
                ),
                if (titleDetail)
                  IconButton(
                    tooltip: '查看完整$titleLabel',
                    icon: const Icon(Icons.open_in_full_rounded),
                    onPressed: () => OxSheet.show<void>(
                      sheet,
                      title: titleLabel,
                      bodyHandlesScroll: true,
                      child: OxExcerptReader(
                        text: fullTitle,
                        initialQuery:
                            query.isNotEmpty &&
                                OxSearchText.literal(query).hasMatch(fullTitle)
                            ? query
                            : '',
                        searchLabel: '查找$titleLabel',
                        style: t.typography.mono,
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: t.spacing.sm),
            Flexible(
              child: Container(
                padding: EdgeInsets.all(t.spacing.sm),
                decoration: BoxDecoration(
                  color: t.colors.surfaceMuted.withValues(alpha: 0.72),
                  borderRadius: t.radius.controlBorderRadius,
                ),
                child: entry.output.isEmpty
                    ? Text('（无输出）', style: t.typography.mono)
                    : OxExcerptReader(
                        text: entry.output,
                        style: t.typography.mono,
                        searchLabel: '查找终端输出',
                        initialQuery: hit?.excerpt != null ? query : '',
                        onSelection: (text) {
                          final selected = text != null && text.isNotEmpty
                              ? text
                              : null;
                          if (sheet.mounted && excerpt != selected) {
                            update(() => excerpt = selected);
                          }
                        },
                      ),
              ),
            ),
            SizedBox(height: t.spacing.md),
            if ((entry.isScreen || excerpt != null) &&
                widget.onShareScreen != null) ...[
              OxButton(
                label: excerpt == null ? '加入聊天草稿' : '将选区加入草稿',
                icon: Icons.chat_bubble_outline_rounded,
                expanded: true,
                onPressed: () =>
                    Navigator.of(sheet).pop(excerpt ?? entry.output),
              ),
              SizedBox(height: t.spacing.xs),
            ],
            OxButton(
              label: excerpt != null
                  ? '复制选区'
                  : entry.isScreen
                  ? '复制画面'
                  : '复制命令',
              icon: Icons.copy_rounded,
              tone: OxButtonTone.secondary,
              expanded: true,
              onPressed: () async {
                try {
                  await Clipboard.setData(
                    ClipboardData(
                      text:
                          excerpt ??
                          (entry.isScreen ? entry.output : entry.command),
                    ),
                  );
                } on PlatformException {
                  if (sheet.mounted) {
                    OxToast.show(sheet, '复制失败，请重试', tone: OxToastTone.error);
                  }
                  return;
                }
                if (sheet.mounted && ModalRoute.of(sheet)?.isCurrent == true) {
                  Navigator.of(sheet).pop();
                }
              },
            ),
          ],
        ),
      ),
    );
    if (mounted && share != null) widget.onShareScreen?.call(entry, share);
  }

  Widget _entryRow(
    OxTerminalHistoryEntry entry,
    bool divider,
    _HistoryHit? hit,
  ) {
    final t = OxThemeScope.of(context);
    final time = entry.isScreen ? DateTime.tryParse(entry.at)?.toLocal() : null;
    final labels = MaterialLocalizations.of(context);
    final date = time == null
        ? entry.at
        : '${labels.formatCompactDate(time)} ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
    final knownExit = !entry.isScreen && entry.exitCode >= 0;
    return OxListTile(
      leading: Icon(
        Icons.terminal_rounded,
        size: 19,
        color: t.colors.contentSecondary,
      ),
      title: hit?.title ?? entry.screenTitle ?? entry.command,
      matchQuery: _query,
      subtitle:
          hit?.excerpt ?? (knownExit ? '$date · 退出码 ${entry.exitCode}' : date),
      showDivider: divider,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxBadge(
            label: entry.isScreen
                ? entry.id == 'session_${entry.sessionId}' ? '会话' : '画面'
                : !knownExit
                ? '未知状态'
                : entry.ok
                ? '成功'
                : '失败',
            tone: !knownExit
                ? OxBadgeTone.neutral
                : entry.ok
                ? OxBadgeTone.success
                : OxBadgeTone.danger,
          ),
          IconButton(
            tooltip: '删除记录',
            onPressed: () => _remove(entry.id),
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
      onTap: () => _openEntry(entry, hit),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = widget.providers;
    final entries = _entries;
    final count = _query.isEmpty ? entries.length : _hits?.length ?? 0;
    final shown = count.clamp(0, _limit);

    return OxPageScaffold(
      title: '终端会话历史',
      subtitle: providers == null ? '已关闭会话的输出归档' : '共 ${entries.length} 条记录',
      children: [
        if (providers == null) ...[
          Text(
            '历史执行归档',
            style: t.typography.label.copyWith(
              fontSize: t.typography.sp(12.5, max: 17.2),
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
            ),
          ),
          SizedBox(height: sp.xs),
          // 演示数据：仅在没有 providers 时使用。
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  leading: Icon(
                    Icons.terminal_rounded,
                    size: 19,
                    color: c.contentSecondary,
                  ),
                  title: 'flutter analyze && flutter test',
                  subtitle: '今天 19:01 · 退出码 0',
                  trailing: const OxBadge(
                    label: '成功',
                    tone: OxBadgeTone.success,
                  ),
                  onTap: () => OxSheet.show<void>(
                    context,
                    title: '输出回放',
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.surfaceMuted.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'No issues found! All 33 nodes verified.',
                        style: t.typography.mono,
                      ),
                    ),
                  ),
                ),
                OxListTile(
                  leading: Icon(
                    Icons.terminal_rounded,
                    size: 19,
                    color: c.contentSecondary,
                  ),
                  title: 'docker ps -a',
                  subtitle: '昨天 22:14 · 退出码 0',
                  showDivider: false,
                  trailing: const OxBadge(
                    label: '成功',
                    tone: OxBadgeTone.success,
                  ),
                  onTap: () {},
                ),
              ],
            ),
          ),
        ] else if (_openingHistory && entries.isEmpty)
          const OxLoadingTrack(label: '正在读取终端会话')
        else if (entries.isEmpty)
          OxEmptyState(
            icon: Icons.history_rounded,
            title: '暂无终端历史',
            actionHint: '有输出的终端会话将在这里显示。',
            actionLabel: '返回',
            actionTone: OxButtonTone.secondary,
            onAction: () => OxTopBarBackAction.popContext(context),
          )
        else ...[
          OxTextField(
            controller: _input,
            prefixIcon: Icons.search,
            hint: '搜索会话、命令或输出',
            showClearButton: true,
            onChanged: _filter,
          ),
          SizedBox(height: sp.sm),
          if (_query.isNotEmpty && _hits == null)
            const OxLoadingTrack(label: '正在搜索终端记录')
          else if (count == 0)
            Text('没有匹配的终端记录', style: t.typography.bodyMuted)
          else
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < shown; i++)
                    _entryRow(
                      entries[_hits?[i].index ?? i],
                      i + 1 < shown,
                      _hits?[i],
                    ),
                ],
              ),
            ),
          if (shown < count)
            OxButton(
              label: '显示更多',
              tone: OxButtonTone.ghost,
              onPressed: () => setState(() => _limit += _batch),
            ),
        ],
      ],
    );
  }
}
