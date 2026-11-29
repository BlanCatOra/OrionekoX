part of 'workspace_page.dart';

/// 从工作区读取与发布 ID、来源和所属 Agent 匹配的作品。
/// [sourceAction] 根据作品来源解析跳转操作，关闭预览后重新解析再执行。
Future<void> showOxWorkspaceArtifact(
  BuildContext context, {
  required OxAppProviders providers,
  required String path,
  String ownerId = '',
  String? publicationId,
  OxWorkspaceArtifactSource? expectedSource,
  String? expectedAgentId,
  Listenable? sourceChanges,
  VoidCallback? Function(OxWorkspaceArtifactSource)? sourceAction,
  bool previous = false,
}) async {
  final store = providers.workspaceStore;
  final current = store.byPath(path, ownerId: ownerId);
  final target =
      current != null &&
          current.isArtifact &&
          (current.publication == null || current.artifactSource != null) &&
          (publicationId == null || current.publication?.id == publicationId) &&
          (expectedSource == null ||
              current.artifactSource == expectedSource) &&
          (expectedAgentId == null ||
              current.artifactSource?.agentId == expectedAgentId)
      ? _WorkspaceArtifactTarget(current, previous: previous)
      : null;
  final name = OxWorkspaceDocuments.basename(path) ?? '作品预览';
  final shortName = String.fromCharCodes(name.runes.take(64));
  final title = shortName.length == name.length ? name : '$shortName…';
  final action = await OxSheet.show<_WorkspaceArtifactAction>(
    context,
    title: previous ? '$title · 上一版本' : title,
    bodyHandlesScroll: true,
    child: _WorkspaceArtifactPreview(
      store: store,
      target: target,
      name: name,
      sourceChanges: sourceChanges,
      sourceAction: sourceAction,
    ),
  );
  if (action == null || target == null || !context.mounted) return;
  if (action == _WorkspaceArtifactAction.openSource) {
    final file = target.read(store);
    final source = file?.artifactSource;
    if (file != null && file.status.usable && source != null) {
      sourceAction?.call(source)?.call();
    }
    return;
  }

  await oxPushPage<void>(
    context,
    Theme(
      data: Theme.of(context),
      child: OxThemeScope(
        tokens: OxThemeScope.of(context),
        child: OxMotionScope(
          config: OxMotionScope.of(context),
          child: WorkspacePage._editArtifact(
            providers: providers,
            target: target,
          ),
        ),
      ),
    ),
  );
}

enum _WorkspaceArtifactAction { edit, openSource }

class _WorkspaceArtifactTarget {
  const _WorkspaceArtifactTarget(this.initial, {required this.previous});

  final OxWorkspaceFile initial;
  final bool previous;
  String get removedLabel => previous ? '上一版本已移除。' : '作品已移除。';

  OxWorkspaceFile? read(OxWorkspaceStore store) {
    final file = store.byPath(initial.path, ownerId: initial.ownerId);
    if (file == null ||
        !file.isArtifact ||
        file.publication?.id != initial.publication?.id ||
        file.artifactSource != initial.artifactSource) {
      return null;
    }
    if (previous &&
        (!file.hasPreviousVersion ||
            file.previousVersion != initial.previousVersion ||
            file.previousUtf8Bom != initial.previousUtf8Bom)) {
      return null;
    }
    // 早期无来源的作品只能通过当前记录识别。
    if (initial.artifactSource == null && !identical(file, initial)) {
      return null;
    }
    return file;
  }

  String contentOf(OxWorkspaceFile file) =>
      previous ? file.previousVersion : file.content;

  bool bomOf(OxWorkspaceFile file) =>
      previous ? file.previousUtf8Bom : file.utf8Bom;
}

enum _ArtifactFormat {
  markdown,
  html,
  csv,
  text;

  static _ArtifactFormat fromPath(String path) {
    return switch (_workspaceExtension(path)) {
      'md' || 'markdown' || 'mdown' || 'mkd' => markdown,
      'html' || 'htm' => html,
      'csv' => csv,
      _ => text,
    };
  }
}

class _WorkspaceArtifactPreview extends StatefulWidget {
  const _WorkspaceArtifactPreview({
    required this.store,
    required this.target,
    required this.name,
    this.sourceChanges,
    this.sourceAction,
  });

  final OxWorkspaceStore store;
  final _WorkspaceArtifactTarget? target;
  final String name;
  final Listenable? sourceChanges;
  final VoidCallback? Function(OxWorkspaceArtifactSource)? sourceAction;

  @override
  State<_WorkspaceArtifactPreview> createState() =>
      _WorkspaceArtifactPreviewState();
}

class _WorkspaceArtifactPreviewState extends State<_WorkspaceArtifactPreview> {
  bool _source = false;
  bool _saving = false;
  String? _feedback;

  Future<void> _save() async {
    final target = widget.target!;
    final file = target.read(widget.store);
    if (_saving ||
        file == null ||
        !file.status.usable ||
        !file.displayKind.isText) {
      return;
    }
    setState(() {
      _saving = true;
      _feedback = null;
    });
    String? feedback;
    try {
      final saved = await OxWorkspaceDocuments.save(
        widget.name,
        target.contentOf(file),
        bom: target.bomOf(file),
      );
      if (saved) feedback = '文件已保存';
    } on FormatException catch (error) {
      feedback = error.message;
    } catch (_) {
      feedback = '无法保存文件。请检查存储空间和文件权限后重试。';
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _feedback = feedback;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final target = widget.target;
        final file = target?.read(widget.store);
        final status = switch (file) {
          null => target?.removedLabel ?? '作品已移除。',
          _ when !file.status.usable => file.status.label,
          _ when !file.displayKind.isText => '无法预览此文件格式。',
          _ => null,
        };
        if (status != null || file == null) {
          return SingleChildScrollView(
            child: Text(status!, style: t.typography.bodyMuted),
          );
        }
        final content = target!.contentOf(file);
        final sourceChanges = widget.sourceChanges;
        final format = _ArtifactFormat.fromPath(widget.name);
        final canFormat =
            content.isNotEmpty &&
            content.length <= _WorkspacePageState._previewLimit &&
            format != _ArtifactFormat.text;
        return ListView(
          primary: false,
          shrinkWrap: true,
          padding: EdgeInsets.only(bottom: t.spacing.sm),
          children: [
            if (sourceChanges == null)
              _actions(file, t)
            else
              ListenableBuilder(
                listenable: sourceChanges,
                builder: (_, _) => _actions(file, t),
              ),
            if (_feedback case final message?)
              Semantics(
                liveRegion: true,
                child: Text(message, style: t.typography.bodyMuted),
              ),
            if (canFormat) ...[
              SizedBox(height: t.spacing.sm),
              OxSegmentedControl<bool>(
                items: const [
                  OxSegmentItem(value: false, label: '预览'),
                  OxSegmentItem(value: true, label: '原文'),
                ],
                selectedValue: _source,
                onChanged: (source) => setState(() => _source = source),
              ),
            ],
            Divider(height: t.spacing.lg, color: t.colors.borderSubtle),
            if (content.isEmpty)
              Text(
                target.bomOf(file) ? '仅含 UTF-8 BOM' : '空文件',
                style: t.typography.bodyMuted,
              )
            else if (!canFormat || _source)
              _WorkspaceFileText(
                content: content,
                language: _workspaceLanguage(widget.name),
              )
            else
              SelectionArea(child: _formatted(format, content, t)),
          ],
        );
      },
    );
  }

  Widget _actions(OxWorkspaceFile file, OxThemeTokens t) {
    final source = file.artifactSource;
    return Wrap(
      spacing: t.spacing.sm,
      runSpacing: t.spacing.xs,
      children: [
        if (OxWorkspaceDocuments.supported)
          OxButton(
            label: '保存到文件',
            icon: Icons.save_alt_rounded,
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            busy: _saving,
            onPressed: _saving ? null : _save,
          ),
        OxButton(
          label: '在工作区编辑',
          icon: Icons.edit_outlined,
          tone: OxButtonTone.secondary,
          size: OxButtonSize.compact,
          onPressed: _saving
              ? null
              : () => Navigator.of(context).pop(_WorkspaceArtifactAction.edit),
        ),
        if (source != null && widget.sourceAction?.call(source) != null)
          OxButton(
            label: '原会话',
            icon: Icons.chat_bubble_outline_rounded,
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: _saving
                ? null
                : () =>
                      Navigator.of(context)
                          .pop(_WorkspaceArtifactAction.openSource),
          ),
      ],
    );
  }

  Widget _formatted(_ArtifactFormat format, String content, OxThemeTokens t) {
    return switch (format) {
      _ArtifactFormat.markdown => OxEditorialMarkdown(
        text: content,
        theme: buildOxReplyMarkdownTheme(t),
      ),
      _ArtifactFormat.html => OxStaticHtmlPreview(
        source: content,
        theme: buildOxReplyMarkdownTheme(t),
        fallback: Text('没有可预览的 HTML 正文。', style: t.typography.bodyMuted),
      ),
      _ArtifactFormat.csv => _WorkspaceCsvTable(content: content),
      _ArtifactFormat.text => _WorkspaceFileText(
        content: content,
        language: 'text',
      ),
    };
  }
}
