part of 'workspace_page.dart';

class _WorkspaceDocumentPreview extends StatefulWidget {
  const _WorkspaceDocumentPreview({
    super.key,
    required this.file,
    required this.providers,
    this.initialSection,
    this.query = '',
  });

  final OxWorkspaceFile file;
  final OxAppProviders providers;
  final int? initialSection;
  final String query;

  @override
  State<_WorkspaceDocumentPreview> createState() =>
      _WorkspaceDocumentPreviewState();
}

class _WorkspaceDocumentPreviewState extends State<_WorkspaceDocumentPreview> {
  Future<OxWorkspaceDocumentPreview>? _document;
  Future<File?>? _image;
  int _section = 0;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection ?? 0;
    _read();
  }

  @override
  void didUpdateWidget(covariant _WorkspaceDocumentPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.providers, widget.providers)) _read();
    if (oldWidget.initialSection != widget.initialSection) {
      _section = widget.initialSection ?? 0;
    }
  }

  void _read() {
    if (widget.file.displayKind == OxWorkspaceFileKind.image) {
      _image = widget.providers.resolveImportedWorkspaceOriginal(widget.file);
      return;
    }
    if (OxWorkspaceDocumentIndex.supports(widget.file)) {
      _document = widget.providers.workspaceDocumentIndex?.preview(widget.file);
    }
  }

  Future<void> _pickSection(List<OxWorkspaceDocumentSection> sections) async {
    final choice = await OxSheet.show<int>(
      context,
      title: '文档位置',
      bodyHandlesScroll: true,
      child: ListView.builder(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: sections.length,
        itemBuilder: (sheet, index) => OxListTile(
          title: OxWorkspaceDocumentIndex.sectionLocation(sections[index]),
          wrapTitle: true,
          selected: index == _section,
          showDivider: index + 1 < sections.length,
          onTap: () => Navigator.of(sheet).pop(index),
        ),
      ),
    );
    if (mounted && choice != null) setState(() => _section = choice);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    if (_image case final image?) {
      return FutureBuilder<File?>(
        future: image,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Text('正在打开图片', style: t.typography.bodyMuted);
          }
          final file = snapshot.data;
          if (file == null)
            return Text('图片原件无法读取。', style: t.typography.bodyMuted);
          return ClipRRect(
            borderRadius: BorderRadius.circular(t.radius.md),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: Image.file(
                file,
                fit: BoxFit.contain,
                cacheWidth: 1200,
                semanticLabel: widget.file.name,
                errorBuilder: (_, _, _) =>
                    Text('图片无法预览。', style: t.typography.bodyMuted),
              ),
            ),
          );
        },
      );
    }
    final reading = _document;
    if (reading == null) return const SizedBox.shrink();
    return FutureBuilder<OxWorkspaceDocumentPreview>(
      future: reading,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Text('正在读取正文', style: t.typography.bodyMuted);
        }
        final result = snapshot.data;
        final error = result?.error;
        if (result == null || error != null) {
          return Text(error ?? '无法读取本机索引。', style: t.typography.bodyMuted);
        }
        final sections = result.sections;
        if (sections.isEmpty)
          return Text('文件里没有可读正文。', style: t.typography.bodyMuted);
        final index = _section.clamp(0, sections.length - 1);
        final section = sections[index];
        final location = OxWorkspaceDocumentIndex.sectionLocation(section);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxListTile(
              title: location,
              wrapTitle: true,
              leading: const Icon(Icons.article_outlined, size: 19),
              subtitle: sections.length > 1
                  ? '${index + 1} / ${sections.length}'
                  : null,
              showDivider: false,
              showChevron: sections.length > 1,
              onTap: sections.length > 1 ? () => _pickSection(sections) : null,
            ),
            if (result.partial) Text('已读取部分内容', style: t.typography.bodyMuted),
            SizedBox(height: t.spacing.sm),
            if (section.text.isEmpty)
              Text('此位置没有可读正文。', style: t.typography.bodyMuted)
            else
              OxTextPassage(
                key: ValueKey(index),
                text: section.text,
                query: widget.query,
                style: t.typography.body,
              ),
          ],
        );
      },
    );
  }
}
