part of 'chat_plugin_menu.dart';

class _ResourcePanel extends _McpPanel {
  const _ResourcePanel({
    required super.server,
    required super.changes,
    required super.available,
    required super.append,
  });

  @override
  State<_ResourcePanel> createState() => _ResourcePanelState();
}

class _ResourcePanelState
    extends
        _McpPanelState<
          _ResourcePanel,
          OxMcpResource,
          List<OxMcpResourceContent>
        > {
  final _checked = <int>{};
  (int, String)? _highlight;

  @override
  String get _label => '资源';
  @override
  int get _catalogRevision => widget.server.process.resourceRevision;
  @override
  Future<List<OxMcpResource>> _list(bool Function() current) =>
      widget.server.process.listResources(current: current);
  @override
  Future<List<OxMcpResourceContent>> _read(
    OxMcpResource resource,
    bool Function() current,
  ) => widget.server.process.readResource(resource, current: current);
  @override
  void _clearSelection() {
    _checked.clear();
    _highlight = null;
  }

  void _selectionChanged(
    int index,
    OxMcpResourceContent part,
    TextSelection selection,
  ) {
    if (!mounted || _preview?.elementAtOrNull(index) != part) return;
    if (!selection.isValid ||
        selection.isCollapsed ||
        selection.end > part.text!.length) {
      if (_highlight?.$1 == index) setState(() => _highlight = null);
      return;
    }
    final next = (index, selection.textInside(part.text!));
    if (_highlight != next) setState(() => _highlight = next);
  }

  void _open(OxMcpResource resource) {
    _select(resource);
    if (!resource.exceedsPreviewLimit) _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context), resource = _selected, parts = _preview;
    final texts = {
      for (final (index, part)
          in (parts ?? const <OxMcpResourceContent>[]).indexed)
        if (part.text?.trim().isNotEmpty == true) index: part.text!,
    };
    final chosen = [
      for (final entry in texts.entries)
        if (texts.length == 1 || _checked.contains(entry.key)) entry.value,
    ];
    final excerpt = _highlight?.$2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.server.config.name, style: t.typography.label),
        if (_error case final message?)
          Semantics(
            liveRegion: true,
            child: Text(message, style: t.typography.bodyMuted),
          ),
        if (!_invalid && resource == null) ...[
          for (final item in _entries)
            OxListTile(
              title: item.title,
              subtitle: item.uri,
              showChevron: true,
              onTap: () => _open(item),
            ),
          if (!_busy && _error == null && _entries.isEmpty)
            Text('此服务器没有可用资源', style: t.typography.bodyMuted),
          OxButton(
            label: '重新读取',
            tone: OxButtonTone.ghost,
            onPressed: _busy ? null : _load,
          ),
        ] else if (!_invalid && resource != null) ...[
          Text(resource.title, style: t.typography.cardTitle),
          SelectableText(resource.uri, style: t.typography.bodyMuted),
          if (resource.description.isNotEmpty)
            Text(resource.description, style: t.typography.bodyMuted),
          if (resource.exceedsPreviewLimit) ...[
            Text(
              [?resource.mimeType, '${resource.size} 字节'].join(' · '),
              style: t.typography.label,
            ),
            Text('超过 64 KiB 预览上限', style: t.typography.bodyMuted),
          ],
          if (parts != null) ...[
            if (parts.isEmpty) Text('此资源没有内容', style: t.typography.bodyMuted),
            for (final (index, part) in parts.indexed)
              Padding(
                padding: EdgeInsets.only(top: t.spacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (part.uri != resource.uri)
                      SelectableText(part.uri, style: t.typography.label),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            [
                              part.text == null ? '二进制文件' : '文本',
                              ?(part.mimeType ??
                                  (part.uri == resource.uri
                                      ? resource.mimeType
                                      : null)),
                              '${part.bytes} 字节',
                            ].join(' · '),
                            style: t.typography.label,
                          ),
                        ),
                        if (texts.length > 1 && texts.containsKey(index))
                          OxSwitch(
                            value: _checked.contains(index),
                            semanticLabel: '选择文本片段 ${index + 1}',
                            onChanged: (enabled) => setState(() {
                              _highlight = null;
                              if (enabled) {
                                _checked.add(index);
                              } else {
                                _checked.remove(index);
                              }
                            }),
                          ),
                      ],
                    ),
                    if (part.text case final value?)
                      SelectableText(
                        value,
                        onSelectionChanged: (selection, _) =>
                            _selectionChanged(index, part, selection),
                      ),
                  ],
                ),
              ),
            if (texts.isNotEmpty)
              OxButton(
                label: excerpt == null ? '将所选文本加入草稿' : '将选区加入草稿',
                onPressed: excerpt != null
                    ? () => _appendText(excerpt)
                    : chosen.isEmpty
                    ? null
                    : () => _appendText(chosen.join('\n\n')),
              ),
          ],
          OxButton(
            label: '返回资源列表',
            tone: OxButtonTone.ghost,
            onPressed: () => _select(null),
          ),
        ],
        if (_busy)
          const Center(
            child: CircularProgressIndicator(semanticsLabel: '正在读取资源'),
          ),
      ],
    );
  }
}
