part of 'chat_plugin_menu.dart';

class _ChatSkillPanel extends StatefulWidget {
  const _ChatSkillPanel({
    required this.store,
    required this.changes,
    required this.current,
    required this.append,
  });

  final OxSkillStore store;
  final Listenable changes;
  final bool Function() current;
  final String? Function(String) append;

  @override
  State<_ChatSkillPanel> createState() => _ChatSkillPanelState();
}

class _ChatSkillPanelState extends State<_ChatSkillPanel> {
  OxSkillEntry? _selected;
  String? _excerpt;
  String? _error;

  bool _available(OxSkillEntry entry) {
    final live = widget.store.byName(entry.name);
    return widget.current() &&
        live != null &&
        live.enabled &&
        live.body == entry.body;
  }

  void _select(OxSkillEntry? entry) {
    setState(() {
      _selected = entry;
      _excerpt = null;
      _error = null;
    });
  }

  void _excerptChanged(String? text) {
    final next = text == null || text.isEmpty ? null : text;
    if (mounted && _excerpt != next) setState(() => _excerpt = next);
  }

  void _insert(OxSkillEntry entry) {
    if (!_available(entry) || ModalRoute.of(context)?.isCurrent != true) return;
    final error = widget.append(_excerpt ?? entry.body);
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return AnimatedBuilder(
      animation: widget.changes,
      builder: (context, _) {
        if (!widget.current()) {
          return Text('当前会话已更改', style: t.typography.bodyMuted);
        }
        final entry = _selected;
        if (entry == null) {
          final skills = widget.store.enabledDocuments;
          if (skills.isEmpty)
            return Text('没有已启用的 Skill', style: t.typography.bodyMuted);
          return ListView.builder(
            shrinkWrap: true,
            itemCount: skills.length,
            itemBuilder: (_, i) {
              final skill = skills[i];
              return OxListTile(
                title: skill.name,
                subtitle: skill.description.isEmpty ? null : skill.description,
                showChevron: true,
                onTap: () => _select(skill),
              );
            },
          );
        }
        final available = _available(entry);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(entry.name, style: t.typography.cardTitle),
            SizedBox(height: t.spacing.sm),
            Flexible(
              child: available
                  ? OxExcerptReader(
                      text: entry.body,
                      style: t.typography.body,
                      onSelection: _excerptChanged,
                      searchLabel: '查找 Skill 正文',
                    )
                  : Text('这份 Skill 已更改或停用', style: t.typography.bodyMuted),
            ),
            SizedBox(height: t.spacing.sm),
            if (_error != null) Text(_error!, style: t.typography.bodyMuted),
            OxButton(
              label: _excerpt == null ? '加入草稿' : '将选区加入草稿',
              onPressed: available ? () => _insert(entry) : null,
            ),
            OxButton(
              label: '返回列表',
              tone: OxButtonTone.ghost,
              onPressed: () => _select(null),
            ),
          ],
        );
      },
    );
  }
}
