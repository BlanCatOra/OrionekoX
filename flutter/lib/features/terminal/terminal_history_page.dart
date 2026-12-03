import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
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
      final snapshots = await controller.readHistory();
      if (!mounted ||
          widget.providers != providers ||
          widget.controller != controller) {
        return;
      }
      await providers.rememberTerminalSessions(snapshots);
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

  Future<void> _remove(OxTerminalHistoryEntry entry) async {
    final providers = widget.providers;
    if (providers == null) return;
    try {
      final removed = await providers.removeTerminalHistory(entry.id);
      if (removed != null && mounted && widget.providers == providers) {
        OxToast.show(
          context,
          '已删除记录',
          actionLabel: '撤销',
          duration: const Duration(seconds: 6),
          onAction: () async {
            try {
              await providers.restoreTerminalHistory(removed);
            } on Exception {
              if (mounted) {
                OxToast.show(context, '记录未恢复', tone: OxToastTone.error);
              }
            }
          },
        );
      }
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
    final truncated = entry.outputTruncated == true;
    final hasExitCode = entry.isSession && entry.exitCode >= 0;
    final ink = OxThemes.terminalMono.colors;
    final night = t.copyWith(
      brightness: Brightness.dark,
      colors: ink,
      typography: t.typography.withAppearance(
        inkPrimary: ink.inkPrimary,
        inkSecondary: ink.inkSecondary,
        inkMuted: ink.inkMuted,
        monoColor: ink.inkPrimary,
      ),
    );
    final nightMaterial = OxThemes.toMaterialTheme(night);
    final corner = Radius.circular(t.radius.sm);
    String? excerpt;
    Widget outputReader(BuildContext sheet, StateSetter update) => Theme(
      data: nightMaterial,
      child: OxThemeScope(
        tokens: night,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: t.spacing.md,
            vertical: t.spacing.sm,
          ),
          decoration: BoxDecoration(
            color: ink.readingSurface,
            borderRadius: BorderRadius.vertical(bottom: corner),
          ),
          child: entry.output.isEmpty
              ? Text('（无输出）', style: night.typography.mono)
              : OxExcerptReader(
                  text: entry.output,
                  style: night.typography.mono,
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
    );
    Widget replayBody(
      BuildContext sheet,
      StateSetter update, {
      required bool compact,
    }) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final heading = entry.isScreen ? title : '\$ $title';
            final style = entry.isScreen
                ? t.typography.cardTitle
                : t.typography.mono.copyWith(fontWeight: FontWeight.w600);
            var canExpand = titleDetail;
            if (!canExpand) {
              final paragraph = TextPainter(
                text: TextSpan(text: heading, style: style),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 3,
              )..layout(maxWidth: constraints.maxWidth);
              canExpand = paragraph.didExceedMaxLines;
              paragraph.dispose();
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: OxSearchHighlight(
                    heading,
                    query: query,
                    maxLines: 3,
                    baseStyle: style,
                  ),
                ),
                if (canExpand)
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
            );
          },
        ),
        if (truncated) ...[
          SizedBox(height: t.spacing.xs),
          Text(
            '输出已截断，保留末尾 ${utf8.encode(entry.output).length} 字节。',
            style: t.typography.bodyMuted,
          ),
        ],
        SizedBox(height: t.spacing.sm),
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: t.spacing.md,
            vertical: t.spacing.xs,
          ),
          decoration: BoxDecoration(
            color: ink.surfaceMuted,
            borderRadius: BorderRadius.vertical(top: corner),
            border: Border(bottom: BorderSide(color: ink.railDivider)),
          ),
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: t.spacing.sm,
            overflowSpacing: t.spacing.xs,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    size: const Size(36, 24),
                    painter: _TerminalCat(ink.contentSecondary),
                  ),
                  SizedBox(width: t.spacing.sm),
                  Flexible(
                    child: Text(
                      'Ox',
                      style: night.typography.mono.copyWith(
                        fontSize: t.typography.topBarSubtitle.fontSize,
                        fontWeight: FontWeight.w500,
                        color: ink.contentSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              if (hasExitCode)
                Text(
                  '退出码 ${entry.exitCode}',
                  style: night.typography.mono.copyWith(
                    fontSize: t.typography.label.fontSize,
                    height: 1.24,
                    color: entry.ok ? ink.statusSuccess : ink.statusError,
                  ),
                ),
            ],
          ),
        ),
        if (truncated)
          SizedBox(
            height: (MediaQuery.sizeOf(sheet).height * 0.42).clamp(
              224.0,
              380.0,
            ),
            child: outputReader(sheet, update),
          )
        else
          Flexible(
            flex: compact ? 0 : 1,
            child: ConstrainedBox(
              constraints: compact
                  ? const BoxConstraints(maxHeight: 224)
                  : const BoxConstraints(),
              child: outputReader(sheet, update),
            ),
          ),
        SizedBox(height: t.spacing.sm),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.start,
          spacing: t.spacing.sm,
          children: [
            OxButton(
              label: excerpt != null
                  ? '复制选区'
                  : entry.isSession
                  ? (truncated ? '复制保留的输出' : '复制输出')
                  : entry.isScreen
                  ? '复制画面'
                  : '复制命令',
              icon: Icons.content_copy_rounded,
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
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
            if ((entry.isScreen || excerpt != null) &&
                widget.onShareScreen != null)
              OxButton(
                label: excerpt == null ? '加入聊天草稿' : '将选区加入草稿',
                icon: Icons.add_comment_outlined,
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () =>
                    Navigator.of(sheet).pop(excerpt ?? entry.output),
              ),
          ],
        ),
      ],
    );
    final share = await OxSheet.show<String>(
      context,
      title: entry.isScreen && !entry.isSession ? '终端画面' : '输出回放',
      bodyHandlesScroll: !truncated,
      child: StatefulBuilder(
        builder: (sheet, update) {
          if (truncated) return replayBody(sheet, update, compact: false);
          return LayoutBuilder(
            builder: (context, constraints) {
              final monoSize = t.typography.mono.fontSize ?? 12.5;
              final lineHeight =
                  MediaQuery.textScalerOf(context).scale(monoSize) *
                  (t.typography.mono.height ?? 1.48);
              final compact = constraints.maxHeight < 11 * lineHeight;
              return SingleChildScrollView(
                primary: false,
                child: ConstrainedBox(
                  constraints: compact
                      ? const BoxConstraints()
                      : constraints.loosen(),
                  child: replayBody(sheet, update, compact: compact),
                ),
              );
            },
          );
        },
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
    var date = entry.at;
    if (time != null) {
      final clock = MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(time),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );
      date = '${time.toIso8601String().split('T').first} $clock';
    }
    final knownExit = entry.exitCode >= 0;
    return OxListTile(
      leading: Icon(
        Icons.terminal_rounded,
        size: 19,
        color: t.colors.contentSecondary,
      ),
      title: hit?.title ?? entry.screenTitle ?? entry.command,
      matchQuery: _query,
      subtitle:
          hit?.excerpt ??
          (knownExit && !entry.isSession
              ? '$date · 退出码 ${entry.exitCode}'
              : date),
      showDivider: divider,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxBadge(
            label: switch ((entry.isScreen, entry.isSession, knownExit)) {
              (_, true, true) => '已退出',
              (_, true, false) => '会话',
              (true, _, _) => '画面',
              (_, _, false) => '未知状态',
              _ => entry.ok ? '成功' : '失败',
            },
            tone: !knownExit
                ? OxBadgeTone.neutral
                : entry.ok
                ? OxBadgeTone.success
                : OxBadgeTone.danger,
          ),
          IconButton(
            tooltip: '删除记录',
            onPressed: () => _remove(entry),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
          ),
        ],
      ),
      onTap: () => _openEntry(entry, hit),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final providers = widget.providers;
    final entries = _entries;
    final count = _query.isEmpty ? entries.length : _hits?.length ?? 0;
    final shown = count.clamp(0, _limit);

    return OxPageScaffold(
      title: '终端历史',
      onRefresh: widget.controller == null || providers == null
          ? null
          : _rememberRunning,
      children: [
        if (_openingHistory && entries.isEmpty)
          const OxLoadingTrack(label: '正在读取终端会话')
        else if (entries.isEmpty)
          OxCard(
            padding: EdgeInsets.zero,
            child: const OxListTile(
              leading: Icon(Icons.history_rounded),
              title: '暂无终端历史',
              showDivider: false,
            ),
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

class _TerminalCat extends CustomPainter {
  const _TerminalCat(this.color);
  final Color color;

  // 扣尾的静止帧，按 Braille 字格逐点绘制，避免依赖系统盲文字体。
  static const _rows = [
    ' ⢰⢶⡄ ⢀⣰⣦⣤⠤⠤⠤⡀   ',
    ' ⢸⠇⣿⣾⣿⣿⣿⣿⣤⣀⡀⠈⠱⣠ ',
    ' ⣾⣏⣹⣿⣉⣿⣿⣿⣿⣿⣿⣤⣤⣿⣧',
    ' ⠘⣻⣿⣾⣿⣿⣿⣿⣿⣿⣿⠿⢫⣿⣿',
    '  ⠙⠛⠛⠻⢿⣿⣿⣏⣽⣃⠽⠿⠻⠃',
  ];
  static const _dots = [1, 8, 2, 16, 4, 32, 64, 128];

  static final _shape = _buildShape();

  static Path _buildShape() {
    final shape = Path();
    for (final (y, row) in _rows.indexed) {
      for (var x = 0; x < row.length; x++) {
        final bits = row.codeUnitAt(x) - 0x2800;
        if (bits <= 0) continue;
        for (var i = 0; i < _dots.length; i++) {
          if (bits & _dots[i] == 0) continue;
          shape.addOval(
            Rect.fromCircle(
              center: Offset(2 * x + i % 2 + 0.5, 4 * y + i ~/ 2 + 0.5),
              radius: 0.44,
            ),
          );
        }
      }
    }
    return shape;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / 32;
    canvas.save();
    canvas.translate(0, (size.height - step * 20) / 2);
    canvas.scale(step);
    canvas.drawPath(_shape, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TerminalCat oldDelegate) => oldDelegate.color != color;
}
