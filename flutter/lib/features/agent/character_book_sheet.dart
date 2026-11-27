import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_book.dart';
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
    final t = OxThemeScope.of(context);
    final book = widget.book;
    final canChange =
        widget.onChanged != null && (_enabled || book.canUse) && !_saving;
    final VoidCallback? toggle = canChange ? () => _change(!_enabled) : null;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .62,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListView.builder(
          padding: EdgeInsets.zero,
          primary: false,
          shrinkWrap: true,
          itemCount: 1 + book.entries.length,
          itemBuilder: (_, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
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
                  Text(
                    '按最近 ${book.scanDepth} 条对话正文匹配，角色书预算约 ${book.tokenBudget} token。',
                    style: t.typography.bodyMuted,
                  ),
                  if (widget.sourceAction case final label?)
                    OxListTile(
                      title: label,
                      leading: const Icon(Icons.folder_open_outlined),
                      showChevron: true,
                      onTap: _saving
                          ? null
                          : () => Navigator.pop(context, true),
                    ),
                  if (_failed) Text('开关未保存，请重试。', style: t.typography.body),
                  if (book.entries.isEmpty)
                    Text('这本角色书没有条目。', style: t.typography.body),
                  SizedBox(height: t.spacing.sm),
                ],
              );
            }
            final e = book.entries[index - 1];
            final available = e.inactiveReason == null;
            final useEntry = !_paused.contains(e.index);
            final state = [
              if (available && !useEntry) '已为此 Agent 暂停',
              e.inactiveReason ??
                  (e.constant ? '常驻' : '关键词 · ${e.keys.join('、')}'),
            ].join(' · ');
            final details = ExpansionTile(
              key: PageStorageKey(e.index),
              tilePadding: EdgeInsets.zero,
              title: Text(
                e.title,
                style: t.typography.body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                state,
                style: t.typography.bodyMuted,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              expandedAlignment: Alignment.centerLeft,
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: t.spacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                      if (e.caseSensitive)
                        Text('区分大小写', style: t.typography.bodyMuted),
                      if (e.body.isNotEmpty)
                        Text(e.body, style: t.typography.body),
                    ],
                  ),
                ),
              ],
            );
            if (!available) return details;
            return Row(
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
          },
        ),
      ),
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
