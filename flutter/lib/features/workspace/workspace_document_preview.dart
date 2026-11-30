part of 'workspace_page.dart';

class _WorkspaceDocumentPreview extends StatefulWidget {
  const _WorkspaceDocumentPreview({
    super.key,
    required this.file,
    required this.providers,
    this.initialSection,
    this.initialPage,
    this.query = '',
    this.showImageText = true,
  });

  final OxWorkspaceFile file;
  final OxAppProviders providers;
  final int? initialSection, initialPage;
  final String query;
  final bool showImageText;

  @override
  State<_WorkspaceDocumentPreview> createState() =>
      _WorkspaceDocumentPreviewState();
}

class _WorkspaceDocumentPreviewState extends State<_WorkspaceDocumentPreview> {
  Future<OxWorkspaceDocumentPreview>? _document;
  Future<File?>? _image;
  (int, Future<Uint8List>)? _raster;
  int _section = 0;
  int? _page;
  bool _recognizing = false;

  OxWorkspaceDocumentIndex? get _index =>
      widget.providers.workspaceDocumentIndex;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection ?? 0;
    _page = widget.initialPage;
    _read();
  }

  @override
  void didUpdateWidget(covariant _WorkspaceDocumentPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.providers, widget.providers) ||
        oldWidget.showImageText != widget.showImageText) {
      _read();
    }
    if (oldWidget.initialSection != widget.initialSection ||
        oldWidget.initialPage != widget.initialPage) {
      _section = widget.initialSection ?? 0;
      _page = widget.initialPage;
    }
  }

  void _read() {
    _raster = null;
    if (widget.file.displayKind == OxWorkspaceFileKind.image) {
      _image = widget.providers.resolveImportedWorkspaceOriginal(widget.file);
      if (!widget.showImageText) {
        _document = null;
        return;
      }
    }
    if (OxWorkspaceDocumentIndex.supports(widget.file)) {
      _document = _index?.preview(widget.file);
    }
  }

  Future<void> _pickSection(
    List<OxWorkspaceDocumentSection> sections,
    int current,
  ) async {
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
          selected: index == current,
          showDivider: index + 1 < sections.length,
          onTap: () => Navigator.of(sheet).pop(index),
        ),
      ),
    );
    if (mounted && choice != null) {
      setState(() {
        _section = choice;
        if (widget.file.displayKind == OxWorkspaceFileKind.pdf) {
          _page = sections[choice].page;
        }
      });
    }
  }

  Future<void> _continueOcr() async {
    final index = _index;
    if (_recognizing || index == null) return;
    setState(() => _recognizing = true);
    try {
      final result = await index.continueOcr(widget.file);
      if (mounted && identical(index, _index)) {
        setState(() => _document = Future.value(result));
      }
    } on FormatException catch (error) {
      if (mounted)
        OxToast.show(context, error.message, tone: OxToastTone.error);
    } catch (_) {
      if (mounted) OxToast.show(context, '识别未完成，请重试。', tone: OxToastTone.error);
    } finally {
      if (mounted) setState(() => _recognizing = false);
    }
  }

  Widget _pdfImage(OxWorkspaceOcrPage page, OxThemeTokens t) {
    if (_raster?.$1 != page.number) {
      _raster = (page.number, _index!.renderPdfPage(widget.file, page.number));
    }
    return FutureBuilder<Uint8List>(
      key: ValueKey(page.number),
      future: _raster!.$2,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return Text(
            snapshot.hasError ? '页面图像无法预览。' : '正在打开页面',
            style: t.typography.bodyMuted,
          );
        }
        return _WorkspaceOcrImage(
          image: MemoryImage(bytes),
          label: '第 ${page.number} 页',
          page: page,
          query: widget.query,
        );
      },
    );
  }

  Widget _imagePreview(File file, OxThemeTokens t) {
    return FutureBuilder<OxWorkspaceDocumentPreview>(
      future: _document,
      builder: (context, snapshot) {
        final result = snapshot.data;
        final section = result?.sections.firstOrNull;
        final page = section?.ocr;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (page != null)
              _WorkspaceOcrImage(
                image: ResizeImage.resizeIfNeeded(1200, null, FileImage(file)),
                label: widget.file.name,
                page: page,
                query: widget.query,
              )
            else
              ClipRRect(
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
              ),
            if (result?.error case final error?) ...[
              SizedBox(height: t.spacing.sm),
              Text(error, style: t.typography.bodyMuted),
            ] else if (result?.partial == true) ...[
              SizedBox(height: t.spacing.sm),
              Text('已识别部分文字', style: t.typography.bodyMuted),
            ],
            if (section != null && section.text.isNotEmpty) ...[
              SizedBox(height: t.spacing.sm),
              OxTextPassage(
                text: section.text,
                query: widget.query,
                style: t.typography.body,
              ),
            ],
          ],
        );
      },
    );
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
          return _imagePreview(file, t);
        },
      );
    }
    final reading = _document;
    if (reading == null) return const SizedBox.shrink();
    return FutureBuilder<OxWorkspaceDocumentPreview>(
      future: reading,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            !snapshot.hasData) {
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
        final atPage = _page == null
            ? -1
            : sections.indexWhere((section) => section.page == _page);
        final index = atPage >= 0
            ? atPage
            : _section.clamp(0, sections.length - 1);
        final section = sections[index];
        final location = OxWorkspaceDocumentIndex.sectionLocation(section);
        final remaining = OxWorkspaceDocumentIndex.pendingOcrPages(result);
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
              onTap: sections.length > 1
                  ? () => _pickSection(sections, index)
                  : null,
            ),
            if (remaining > 0)
              Wrap(
                spacing: t.spacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OxButton(
                    label: '继续识别',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    busy: _recognizing,
                    onPressed: _recognizing ? null : _continueOcr,
                  ),
                  Text('还有 $remaining 页', style: t.typography.bodyMuted),
                ],
              )
            else if (result.partial)
              Text('已读取部分内容', style: t.typography.bodyMuted),
            if (section.ocr case final ocr? when section.page != null) ...[
              SizedBox(height: t.spacing.sm),
              _pdfImage(ocr, t),
            ],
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

class _WorkspaceOcrImage extends StatelessWidget {
  const _WorkspaceOcrImage({
    required this.image,
    required this.label,
    required this.page,
    required this.query,
  });

  final ImageProvider<Object> image;
  final String label, query;
  final OxWorkspaceOcrPage page;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final aspect = page.width / page.height;
    final pattern = query.isEmpty ? null : OxSearchText.literal(query);
    final matches = [
      if (pattern != null)
        for (final line in page.lines)
          if (pattern.hasMatch(line.text)) line,
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth, 360 * aspect);
        final height = width / aspect;
        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius.md),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image(
                    image: image,
                    semanticLabel: label,
                    fit: BoxFit.fill,
                    errorBuilder: (_, _, _) =>
                        Text('图片无法预览。', style: t.typography.bodyMuted),
                  ),
                  for (final line in matches)
                    Positioned(
                      left: line.left * width,
                      top: line.top * height,
                      right: (1 - line.right) * width,
                      bottom: (1 - line.bottom) * height,
                      child: IgnorePointer(
                        child: Semantics(
                          label: '命中的文字区域',
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: t.colors.accent.withValues(alpha: 0.20),
                              border: Border.all(
                                color: t.colors.accent,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
