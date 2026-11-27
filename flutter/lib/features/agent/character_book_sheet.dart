import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_book.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class CharacterBookTile extends StatelessWidget {
  const CharacterBookTile({
    super.key,
    required this.book,
    required this.enabled,
    required this.pausedEntries,
    this.onChanged,
    this.onEntryChanged,
    this.sourceAction,
    this.onManageSource,
  });
  final OxCharacterBook book;
  final bool enabled;
  final Set<int> pausedEntries;
  final Future<bool> Function(bool value)? onChanged;
  final Future<bool> Function(int index, bool enabled)? onEntryChanged;
  final String? sourceAction;
  final Future<void> Function()? onManageSource;

  @override
  Widget build(BuildContext context) => OxListTile(
    leading: const Icon(Icons.menu_book_outlined),
    title: '角色书',
    subtitle: [
      if (book.name != '角色书') book.name,
      '${book.entries.length} 条',
      if (enabled) '已启用' else '未启用',
    ].join(' · '),
    showChevron: true,
    onTap: () async {
      final manage = await OxSheet.show<bool>(
        context,
        title: book.name == '角色书' ? book.name : '角色书 · ${book.name}',
        bodyHandlesScroll: true,
        child: _BookEntries(
          book: book,
          enabled: enabled,
          pausedEntries: pausedEntries,
          onChanged: onChanged,
          onEntryChanged: onEntryChanged,
          sourceAction: sourceAction,
        ),
      );
      if (manage == true && context.mounted) await onManageSource?.call();
    },
  );
}

typedef _BookHit = ({int position, String? title, String? excerpt});

String _excerpt(String text, Match match) {
  final bounds = OxSearchText.window(
    text,
    match.start,
    match.end,
    before: 8,
    after: 34,
  );
  return '${bounds.start > 0 ? '…' : ''}${text.substring(bounds.start, bounds.end)}${bounds.end < text.length ? '…' : ''}';
}

List<_BookHit> _findEntries(
  ({String query, List<OxCharacterBookEntry> entries}) request,
) {
  final pattern = OxSearchText.literal(request.query);
  String? firstIn(String label, Iterable<String> words) {
    for (final word in words) {
      final match = pattern.firstMatch(word);
      if (match != null) return '$label · ${_excerpt(word, match)}';
    }
    return null;
  }

  final hits = <_BookHit>[];
  for (final (position, entry) in request.entries.indexed) {
    final title = pattern.firstMatch(entry.title);
    final excerpt =
        firstIn('关键词', entry.keys) ??
        firstIn('辅助关键词', entry.secondaryKeys) ??
        (entry.name.isNotEmpty ? firstIn('备注', [entry.comment]) : null) ??
        firstIn('正文', [entry.body]);
    if (title != null || excerpt != null) {
      hits.add((
        position: position,
        title: title == null ? null : _excerpt(entry.title, title),
        excerpt: excerpt,
      ));
    }
  }
  return hits;
}

class _BookEntries extends StatefulWidget {
  const _BookEntries({
    required this.book,
    required this.enabled,
    required this.pausedEntries,
    required this.onChanged,
    required this.onEntryChanged,
    required this.sourceAction,
  });
  final OxCharacterBook book;
  final bool enabled;
  final Set<int> pausedEntries;
  final Future<bool> Function(bool)? onChanged;
  final Future<bool> Function(int, bool)? onEntryChanged;
  final String? sourceAction;

  @override
  State<_BookEntries> createState() => _BookEntriesState();
}

class _BookEntriesState extends State<_BookEntries> {
  late bool _enabled = widget.enabled;
  late final _paused = Set<int>.of(widget.pausedEntries);
  bool _saving = false;
  bool _failed = false;

  bool _editing = false;
  bool _scanning = false;
  String _query = '';
  List<_BookHit>? _hits;
  late final bool _background = _needsBackground();

  bool _needsBackground() {
    var size = 0;
    for (final entry in widget.book.entries) {
      size += 32 + entry.name.length + entry.comment.length + entry.body.length;
      for (final key in entry.keys) {
        size += key.length;
      }
      for (final key in entry.secondaryKeys) {
        size += key.length;
      }
      if (size >= OxTextMatches.backgroundThreshold) return true;
    }
    return false;
  }

  void _edit(String value) {
    final query = value.trim();
    if (_query == query) return;
    setState(() {
      _query = query;
      _hits = null;
    });
    if (query.isNotEmpty && !_scanning) unawaited(_scan());
  }

  Future<void> _scan() async {
    _scanning = true;
    try {
      while (mounted && _query.isNotEmpty) {
        final request = (query: _query, entries: widget.book.entries);
        final hits = _background
            ? await compute(_findEntries, request)
            : _findEntries(request);
        if (!mounted) return;
        if (request.query == _query) {
          setState(() => _hits = hits);
          return;
        }
      }
    } finally {
      _scanning = false;
    }
  }

  void _endSearch() {
    setState(() {
      _editing = false;
      _query = '';
      _hits = null;
    });
  }

  Future<void> _change(bool value, {int? entry}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final saved = entry == null
        ? await widget.onChanged!(value)
        : await widget.onEntryChanged!(entry, value);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _failed = !saved;
      if (!saved) return;
      if (entry == null) {
        _enabled = value;
      } else if (value) {
        _paused.remove(entry);
      } else {
        _paused.add(entry);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .62,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_editing)
              Row(
                children: [
                  OxIconButton(
                    icon: Icons.arrow_back_rounded,
                    semanticLabel: '返回词条列表',
                    tooltip: '返回词条列表',
                    onPressed: _endSearch,
                  ),
                  Expanded(
                    child: OxTextField(
                      hint: '查找词条',
                      semanticLabel: '查找词条',
                      autofocus: true,
                      showClearButton: true,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => FocusScope.of(context).unfocus(),
                      onChanged: _edit,
                    ),
                  ),
                ],
              ),
            Flexible(
              fit: _editing ? FlexFit.tight : FlexFit.loose,
              child: ListView.builder(
                key: ValueKey(_query),
                padding: EdgeInsets.zero,
                primary: false,
                shrinkWrap: true,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount:
                    1 +
                    (_query.isEmpty ? book.entries.length : _hits?.length ?? 0),
                itemBuilder: (context, index) {
                  if (index == 0) return _header(context);
                  final hit = _query.isEmpty ? null : _hits![index - 1];
                  return _entry(
                    context,
                    book.entries[hit?.position ?? index - 1],
                    hit,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final t = OxThemeScope.of(context);
    if (_editing) {
      if (_query.isEmpty && !_failed) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: EdgeInsets.only(top: t.spacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_query.isNotEmpty)
              Text(switch (_hits) {
                null => '正在查找…',
                [] => '没有匹配的词条',
                final results => '${results.length} 条匹配',
              }, style: t.typography.label),
            if (_failed) Text('开关未保存，请重试。', style: t.typography.body),
          ],
        ),
      );
    }
    final book = widget.book;
    final canChange =
        widget.onChanged != null && (_enabled || book.canUse) && !_saving;
    final VoidCallback? toggle = canChange ? () => _change(!_enabled) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                excludeSemantics: true,
                label: '此 Agent 启用角色书',
                toggled: _enabled,
                enabled: canChange,
                onTap: toggle,
                child: InkWell(
                  onTap: toggle,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '用于此 Agent 的聊天',
                          style: t.typography.cardTitle,
                        ),
                      ),
                      OxSwitch(
                        value: _enabled,
                        onChanged: canChange ? _change : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (book.entries.isNotEmpty)
              OxIconButton(
                icon: Icons.search_rounded,
                semanticLabel: '查找词条',
                tooltip: '查找词条',
                onPressed: () => setState(() => _editing = true),
              ),
          ],
        ),
        Text(
          '按最近 ${book.scanDepth} 条对话正文匹配，角色书预算约 ${book.tokenBudget} token。',
          style: t.typography.bodyMuted,
        ),
        if (widget.sourceAction case final label?)
          OxListTile(
            title: label,
            leading: const Icon(Icons.folder_open_outlined),
            showChevron: true,
            onTap: _saving ? null : () => Navigator.pop(context, true),
          ),
        if (_failed) Text('开关未保存，请重试。', style: t.typography.body),
        if (book.entries.isEmpty) Text('这本角色书没有条目。', style: t.typography.body),
        SizedBox(height: t.spacing.sm),
      ],
    );
  }

  Widget _entry(BuildContext context, OxCharacterBookEntry e, _BookHit? hit) {
    final t = OxThemeScope.of(context);
    final available = e.inactiveReason == null;
    final useEntry = !_paused.contains(e.index);
    final state = [
      if (hit != null) '条目 ${e.index + 1}',
      if (available && !useEntry) '已为此 Agent 暂停',
      if (e.inactiveReason case final reason?)
        reason
      else if (e.constant)
        '常驻'
      else if (hit == null)
        '关键词 · ${e.keys.join('、')}',
    ].join(' · ');
    final details = ExpansionTile(
      key: PageStorageKey(e.index),
      tilePadding: EdgeInsets.zero,
      title: OxSearchHighlight(
        hit?.title ?? e.title,
        query: _query,
        baseStyle: t.typography.body,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state,
            style: t.typography.bodyMuted,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (hit?.excerpt case final excerpt?)
            OxSearchHighlight(
              excerpt,
              query: _query,
              baseStyle: t.typography.body,
              maxLines: 3,
            ),
        ],
      ),
      expandedAlignment: Alignment.centerLeft,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: t.spacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hit?.title != null && hit!.title != e.title)
                Text(e.title, style: t.typography.body),
              if (e.comment.isNotEmpty && e.name.isNotEmpty)
                Text(e.comment, style: t.typography.bodyMuted),
              if (e.keys.isNotEmpty &&
                  !e.constant &&
                  (e.keys.length > 1 || e.inactiveReason != null))
                Text(
                  '关键词 · ${e.keys.join('、')}',
                  style: t.typography.bodyMuted,
                ),
              if (e.selective && e.secondaryKeys.isNotEmpty)
                Text(
                  e.worldInfoFilter == null
                      ? '辅助关键词 · ${e.secondaryKeys.join('、')}'
                      : '辅助关键词 · ${e.worldInfoFilter!.code}（${e.worldInfoFilter!.description}）'
                            '\n${e.secondaryKeys.map(OxWorldInfoFilter.displayKey).join('、')}',
                  style: t.typography.bodyMuted,
                ),
              if (e.caseSensitive) Text('区分大小写', style: t.typography.bodyMuted),
              if (e.body.isNotEmpty) Text(e.body, style: t.typography.body),
            ],
          ),
        ),
      ],
    );
    if (!available) return details;
    return Row(
      key: ValueKey(e.index),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: details),
        Padding(
          padding: EdgeInsets.only(top: t.spacing.xs),
          child: Semantics(
            container: true,
            child: OxSwitch(
              value: useEntry,
              semanticLabel: [
                '此 Agent 使用条目 ${e.index + 1}',
                if (e.label.isNotEmpty) e.label,
              ].join('，'),
              onChanged: _saving || widget.onEntryChanged == null
                  ? null
                  : (value) => _change(value, entry: e.index),
            ),
          ),
        ),
      ],
    );
  }
}

class CharacterBookSourcesTile extends StatelessWidget {
  const CharacterBookSourcesTile(this.sources, {super.key});
  final List<String> sources;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxListTile(
      title: '角色书来源',
      subtitle: sources.first,
      showChevron: true,
      onTap: () => OxSheet.show<void>(
        context,
        title: '角色书来源',
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .55,
          ),
          child: ListView.separated(
            padding: EdgeInsets.zero,
            primary: false,
            shrinkWrap: true,
            itemCount: sources.length,
            separatorBuilder: (_, _) => SizedBox(height: t.spacing.sm),
            itemBuilder: (_, i) =>
                SelectableText(sources[i], style: t.typography.body),
          ),
        ),
      ),
    );
  }
}
