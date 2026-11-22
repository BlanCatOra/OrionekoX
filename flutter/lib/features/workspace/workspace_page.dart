import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_chat/ox_chat.dart';

enum WorkspaceFileKind { code, image, pdf, html }

enum WorkspaceOriginState { originalReadOnly, agentModified, snapshotReadOnly }

enum WorkspaceAttachmentStatus {
  selecting,
  processing,
  ready,
  failed,
  overLimit,
  missingOriginal,
  noPermission,
}

class _WorkspaceFileNode {
  _WorkspaceFileNode({
    required this.path,
    required this.kind,
    required this.origin,
    required this.status,
    required this.content,
    required this.previousVersion,
    this.selectedExcerpt = '',
  });

  final String path;
  final WorkspaceFileKind kind;
  WorkspaceOriginState origin;
  WorkspaceAttachmentStatus status;
  String content;
  final String previousVersion;
  String selectedExcerpt;
  double scrollOffset = 0.0;
}

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({super.key, this.providers});

  /// 全局状态容器；传入后显示真实工作区文件。
  final OxAppProviders? providers;

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage> {
  int _selectedIndex = 0;
  bool _showDiff = false;
  bool _editing = false;
  bool _imageZoomed = false;
  late final TextEditingController _editorController;
  final ScrollController _previewScrollCtrl = ScrollController();

  final List<_WorkspaceFileNode> _files = <_WorkspaceFileNode>[
    _WorkspaceFileNode(
      path: 'lib/core/design_tokens/ox_tokens.dart',
      kind: WorkspaceFileKind.code,
      origin: WorkspaceOriginState.agentModified,
      status: WorkspaceAttachmentStatus.ready,
      content:
          'class OxColorTokens {\n  final Color canvas;\n  final Color readingSurface;\n  final Color actionSurface;\n}',
      previousVersion: 'class OxColorTokens {\n  final Color canvas;\n}',
      selectedExcerpt: 'readingSurface / actionSurface',
    ),
    _WorkspaceFileNode(
      path: 'docs/architecture_v1.pdf',
      kind: WorkspaceFileKind.pdf,
      origin: WorkspaceOriginState.originalReadOnly,
      status: WorkspaceAttachmentStatus.ready,
      content:
          'PDF 第 3 页 · 语义分层与材质规则\n阅读面采用高对比度底色，导航与输入区使用悬浮玻璃胶囊。',
      previousVersion: '',
      selectedExcerpt: '阅读面采用高对比度底色',
    ),
    _WorkspaceFileNode(
      path: 'assets/theme_cover.png',
      kind: WorkspaceFileKind.image,
      origin: WorkspaceOriginState.originalReadOnly,
      status: WorkspaceAttachmentStatus.ready,
      content: 'PNG · 1200 × 800 · 1.2 MB · sRGB',
      previousVersion: '',
    ),
    _WorkspaceFileNode(
      path: 'attachments/large_bundle.zip',
      kind: WorkspaceFileKind.code,
      origin: WorkspaceOriginState.originalReadOnly,
      status: WorkspaceAttachmentStatus.overLimit,
      content: '体积 48 MB，超出单次模型附件 16 MB 上限。',
      previousVersion: '',
    ),
    _WorkspaceFileNode(
      path: 'attachments/missing_note.md',
      kind: WorkspaceFileKind.code,
      origin: WorkspaceOriginState.snapshotReadOnly,
      status: WorkspaceAttachmentStatus.missingOriginal,
      content: '原件已在外部移动或删除，当前仅保留索引摘要。',
      previousVersion: '',
    ),
  ];

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    final initial = _source;
    _editorController = TextEditingController(
      text: initial.isEmpty ? '' : initial.first.content,
    );
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    _editorController.dispose();
    _previewScrollCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 真实工作区文件；没有 providers 时为空。
  List<_WorkspaceFileNode> get _liveFiles {
    final store = widget.providers?.workspaceStore;
    if (store == null) return const <_WorkspaceFileNode>[];
    return store.files
        .map(
          (f) => _WorkspaceFileNode(
            path: f.path,
            kind: _kindOf(f.kind),
            origin: _originOf(f.origin),
            status: _statusOf(f.status),
            content: f.content,
            previousVersion: f.previousVersion,
            selectedExcerpt: f.selectedExcerpt,
          ),
        )
        .toList();
  }

  WorkspaceFileKind _kindOf(OxWorkspaceFileKind kind) {
    switch (kind) {
      case OxWorkspaceFileKind.code:
        return WorkspaceFileKind.code;
      case OxWorkspaceFileKind.image:
        return WorkspaceFileKind.image;
      case OxWorkspaceFileKind.pdf:
        return WorkspaceFileKind.pdf;
      case OxWorkspaceFileKind.html:
        return WorkspaceFileKind.html;
    }
  }

  WorkspaceOriginState _originOf(OxWorkspaceOrigin origin) {
    switch (origin) {
      case OxWorkspaceOrigin.originalReadOnly:
        return WorkspaceOriginState.originalReadOnly;
      case OxWorkspaceOrigin.agentModified:
        return WorkspaceOriginState.agentModified;
      case OxWorkspaceOrigin.snapshotReadOnly:
        return WorkspaceOriginState.snapshotReadOnly;
    }
  }

  WorkspaceAttachmentStatus _statusOf(OxWorkspaceStatus status) {
    switch (status) {
      case OxWorkspaceStatus.selecting:
        return WorkspaceAttachmentStatus.selecting;
      case OxWorkspaceStatus.processing:
        return WorkspaceAttachmentStatus.processing;
      case OxWorkspaceStatus.ready:
        return WorkspaceAttachmentStatus.ready;
      case OxWorkspaceStatus.failed:
        return WorkspaceAttachmentStatus.failed;
      case OxWorkspaceStatus.overLimit:
        return WorkspaceAttachmentStatus.overLimit;
      case OxWorkspaceStatus.missingOriginal:
        return WorkspaceAttachmentStatus.missingOriginal;
      case OxWorkspaceStatus.noPermission:
        return WorkspaceAttachmentStatus.noPermission;
    }
  }

  /// 当前数据源。
  List<_WorkspaceFileNode> get _source =>
      widget.providers == null ? _files : _liveFiles;

  /// 当前选中文件；列表为空时返回占位对象，避免越界。
  _WorkspaceFileNode get _current {
    final list = _source;
    if (list.isEmpty) {
      return _WorkspaceFileNode(
        path: '',
        kind: WorkspaceFileKind.code,
        origin: WorkspaceOriginState.originalReadOnly,
        status: WorkspaceAttachmentStatus.missingOriginal,
        content: '',
        previousVersion: '',
      );
    }
    final idx = _selectedIndex.clamp(0, list.length - 1);
    return list[idx];
  }

  bool get _isEditable =>
      _current.origin == WorkspaceOriginState.agentModified &&
      _current.status == WorkspaceAttachmentStatus.ready;

  String _statusLabel(WorkspaceAttachmentStatus s) {
    switch (s) {
      case WorkspaceAttachmentStatus.selecting:
        return '选择中';
      case WorkspaceAttachmentStatus.processing:
        return '处理中';
      case WorkspaceAttachmentStatus.ready:
        return '就绪';
      case WorkspaceAttachmentStatus.failed:
        return '失败';
      case WorkspaceAttachmentStatus.overLimit:
        return '超限 (>16MB)';
      case WorkspaceAttachmentStatus.missingOriginal:
        return '原件缺失';
      case WorkspaceAttachmentStatus.noPermission:
        return '无权限';
    }
  }

  IconData _kindIcon(WorkspaceFileKind kind) {
    return switch (kind) {
      WorkspaceFileKind.code => Icons.code_rounded,
      WorkspaceFileKind.image => Icons.image_outlined,
      WorkspaceFileKind.pdf => Icons.picture_as_pdf_outlined,
      WorkspaceFileKind.html => Icons.language_rounded,
    };
  }

  String _detectLanguage(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.dart')) return 'dart';
    if (lower.endsWith('.py')) return 'python';
    if (lower.endsWith('.json')) return 'json';
    if (lower.endsWith('.sh') || lower.endsWith('.bash')) return 'bash';
    if (lower.endsWith('.sql')) return 'sql';
    if (lower.endsWith('.ts') || lower.endsWith('.tsx')) return 'ts';
    if (lower.endsWith('.js') || lower.endsWith('.jsx')) return 'js';
    if (lower.endsWith('.yaml') || lower.endsWith('.yml')) return 'yaml';
    if (lower.endsWith('.md')) return 'markdown';
    return 'text';
  }

  String _buildUnifiedDiff(String previous, String current) {
    final oldLines = previous.split('\n');
    final newLines = current.split('\n');
    var prefix = 0;
    while (prefix < oldLines.length &&
        prefix < newLines.length &&
        oldLines[prefix] == newLines[prefix]) {
      prefix += 1;
    }
    var suffix = 0;
    while (suffix < oldLines.length - prefix &&
        suffix < newLines.length - prefix &&
        oldLines[oldLines.length - 1 - suffix] ==
            newLines[newLines.length - 1 - suffix]) {
      suffix += 1;
    }
    final buf = StringBuffer('@@ -1,${oldLines.length} +1,${newLines.length} @@\n');
    for (var i = 0; i < prefix; i++) {
      buf.writeln(' ${oldLines[i]}');
    }
    for (var i = prefix; i < oldLines.length - suffix; i++) {
      buf.writeln('-${oldLines[i]}');
    }
    for (var i = prefix; i < newLines.length - suffix; i++) {
      buf.writeln('+${newLines[i]}');
    }
    for (var i = oldLines.length - suffix; i < oldLines.length; i++) {
      buf.writeln(' ${oldLines[i]}');
    }
    return buf.toString().trimRight();
  }

  void _saveEditedContent() {
    final nextText = _editorController.text;
    final providers = widget.providers;
    if (providers != null) {
      providers.workspaceStore.updateContent(_current.path, nextText);
      providers.persistNow();
    } else {
      _current.content = nextText;
    }
    setState(() => _editing = false);
    OxToast.show(context, '已保存文件新版本', tone: OxToastTone.success);
  }

  void _relocateOriginal() {
    final providers = widget.providers;
    if (providers != null) {
      providers.workspaceStore.setStatus(
        _current.path,
        OxWorkspaceStatus.ready,
      );
      providers.persistNow();
    } else {
      _current.status = WorkspaceAttachmentStatus.ready;
    }
    setState(() {});
  }

  OxBadgeTone _statusTone(WorkspaceAttachmentStatus s) {
    switch (s) {
      case WorkspaceAttachmentStatus.ready:
        return OxBadgeTone.success;
      case WorkspaceAttachmentStatus.selecting:
      case WorkspaceAttachmentStatus.processing:
        return OxBadgeTone.accent;
      case WorkspaceAttachmentStatus.overLimit:
      case WorkspaceAttachmentStatus.missingOriginal:
        return OxBadgeTone.warning;
      case WorkspaceAttachmentStatus.failed:
      case WorkspaceAttachmentStatus.noPermission:
        return OxBadgeTone.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    final isEmpty = _source.isEmpty;
    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: isEmpty
                    ? <Widget>[
                        OxCard(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: c.surfaceMuted,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: c.borderDefault,
                                    width: 0.85,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.folder_open_outlined,
                                  size: 21,
                                  color: c.contentPrimary,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                '当前工作区暂无附加资料',
                                style: t.typography.cardTitle.copyWith(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.contentPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '在对话中附加代码、Markdown 或 PDF 后，即可统一查阅摘录、原件状态与变更差异。',
                                style: t.typography.bodyMuted.copyWith(
                                  fontSize: 13.5,
                                  height: 1.55,
                                  color: c.contentSecondary,
                                ),
                              ),
                              const SizedBox(height: 14),
                              OxButton(
                                label: '返回对话附加文件',
                                icon: Icons.attach_file_rounded,
                                tone: OxButtonTone.primary,
                                size: OxButtonSize.compact,
                                onPressed: () => Navigator.of(context).maybePop(),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: sp.md),
                        const OxStatusBanner(
                          title: '本机工作区与引用边界',
                          message:
                              '原件隔离：附加文件仅保留在本机沙箱或显式授权目录中。\n'
                              '按需摘录：发送对话时仅携带已勾选摘要或选区内容，不整库扫描上传。',
                          tone: OxStatusTone.info,
                        ),
                        SizedBox(height: sp.xl),
                      ]
                    : <Widget>[
                        Text('文件与附件状态', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        OxCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children:
                                List<Widget>.generate(_source.length, (i) {
                              final f = _source[i];
                              return OxListTile(
                                leading: Icon(
                                  _kindIcon(f.kind),
                                  size: 19,
                                  color: i == _selectedIndex
                                      ? c.accent
                                      : c.contentSecondary,
                                ),
                                title: f.path,
                                subtitle: _statusLabel(f.status),
                                selected: i == _selectedIndex,
                                showDivider: i < _source.length - 1,
                                trailing: OxBadge(
                                  label: _statusLabel(f.status),
                                  tone: _statusTone(f.status),
                                ),
                                onTap: () {
                                  _current.scrollOffset =
                                      _previewScrollCtrl.hasClients
                                          ? _previewScrollCtrl.offset
                                          : 0.0;
                                  setState(() {
                                    _selectedIndex = i;
                                    _editing = false;
                                    _showDiff = false;
                                    _imageZoomed = false;
                                    _editorController.text = f.content;
                                  });
                                },
                              );
                            }),
                          ),
                        ),
                        SizedBox(height: sp.md),
                        _buildModelPayloadSummary(t),
                        SizedBox(height: sp.md),
                        _buildPreviewPanel(t),
                        SizedBox(height: sp.xl),
                      ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final isEmpty = _source.isEmpty;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '工作区与资料',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  isEmpty ? '本机资料目录 · 仅留存本机' : _current.path,
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (isEmpty)
            Text(
              '0 文件',
              style: t.typography.mono.copyWith(
                fontSize: 12.0,
                fontWeight: FontWeight.w500,
                color: c.contentSecondary,
              ),
            )
          else
            OxBadge(
              label: _statusLabel(_current.status),
              tone: _statusTone(_current.status),
            ),
        ],
      ),
    );

    final borderColor = c.border.withValues(alpha: 0.78);
    return RepaintBoundary(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        decoration: BoxDecoration(
          color: c.actionSurface,
          border: Border(bottom: BorderSide(color: borderColor)),
        ),
        child: inner,
      ),
    );
  }

  Widget _buildModelPayloadSummary(OxThemeTokens t) {
    final sp = t.spacing;
    final hasExcerpt = _current.selectedExcerpt.isNotEmpty;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('本轮发送给模型的内容', style: t.typography.sectionTitle),
          SizedBox(height: sp.xs),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxBadge(
                label: _current.kind == WorkspaceFileKind.image
                    ? '图片原图'
                    : (hasExcerpt ? '仅发送选区' : '提取文本摘要'),
                tone: OxBadgeTone.accent,
              ),
              OxBadge(
                label: '文件引用: ${_current.path.split('/').last}',
                tone: OxBadgeTone.neutral,
              ),
            ],
          ),
          if (hasExcerpt) ...[
            SizedBox(height: sp.xs),
            Text('选区：${_current.selectedExcerpt}', style: t.typography.mono),
          ],
        ],
      ),
    );
  }

  Widget _buildPreviewPanel(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;

    if (_current.status != WorkspaceAttachmentStatus.ready) {
      return OxErrorState(
        whatHappened: '${_current.path} · ${_statusLabel(_current.status)}',
        howToFix: _current.content,
        retryLabel: '重新定位原件',
        onRetry: _relocateOriginal,
      );
    }

    final fileName = _current.path.split('/').last;
    final lang = _detectLanguage(_current.path);

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: [
              if (_current.previousVersion.isNotEmpty)
                OxButton(
                  label: _showDiff ? '关闭差异' : '查看差异',
                  icon: Icons.compare_arrows_rounded,
                  tone: _showDiff
                      ? OxButtonTone.primary
                      : OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => setState(() => _showDiff = !_showDiff),
                ),
              if (_isEditable)
                OxButton(
                  label: _editing ? '保存版本' : '编辑文件',
                  icon: _editing ? Icons.check_rounded : Icons.edit_outlined,
                  tone: OxButtonTone.tintedCapsule,
                  size: OxButtonSize.compact,
                  onPressed: () {
                    if (_editing) {
                      _saveEditedContent();
                    } else {
                      _editorController.text = _current.content;
                      setState(() {
                        _showDiff = false;
                        _editing = true;
                      });
                    }
                  },
                ),
              if (_current.kind == WorkspaceFileKind.image)
                OxButton(
                  label: _imageZoomed ? '还原尺寸' : '放大查看',
                  icon: _imageZoomed
                      ? Icons.zoom_out_rounded
                      : Icons.zoom_in_rounded,
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => setState(() => _imageZoomed = !_imageZoomed),
                ),
            ],
          ),
          SizedBox(height: sp.md),
          if (_showDiff) ...[
            OxCodeDiffView.fromUnified(
              _buildUnifiedDiff(_current.previousVersion, _current.content),
              fileLabel: fileName,
              palette: OxCodeDiffPalette.resolve(
                themeId: t.id,
                brightness: t.brightness,
              ),
            ),
          ] else if (_editing && _isEditable) ...[
            OxTextField(
              controller: _editorController,
              maxLines: 6,
              mono: true,
            ),
          ] else if (_current.kind == WorkspaceFileKind.image) ...[
            Container(
              height: _imageZoomed ? 220 : 120,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: t.radius.controlBorderRadius,
                border: Border.all(color: c.border),
              ),
              child: Text(
                '${_current.content}${_imageZoomed ? '（2.0x 放大）' : ''}',
                style: t.typography.mono,
              ),
            ),
          ] else ...[
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: c.readingSurface,
                borderRadius: t.radius.controlBorderRadius,
                border: Border.all(color: c.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      border: Border(bottom: BorderSide(color: c.borderSubtle)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _kindIcon(_current.kind),
                          size: 14,
                          color: c.contentSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _current.kind == WorkspaceFileKind.code
                                ? '$fileName · ${lang.toUpperCase()}'
                                : fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: c.contentSecondary,
                            ),
                          ),
                        ),
                        OxCopyFeedbackButton(
                          idleIcon: Icon(
                            Icons.copy_rounded,
                            size: 15,
                            color: c.contentSecondary,
                          ),
                          copiedIcon: Icon(
                            Icons.check_rounded,
                            size: 15,
                            color: c.statusSuccess,
                          ),
                          onCopy: () {
                            Clipboard.setData(
                              ClipboardData(text: _current.content),
                            );
                            OxToast.show(context, '已复制文件内容');
                          },
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.all(sp.md),
                    child: _current.kind == WorkspaceFileKind.code
                        ? SelectableText.rich(
                            OxSyntaxHighlighter.highlight(
                              _current.content,
                              language: lang,
                              baseStyle: t.typography.mono.copyWith(
                                fontSize: 13.0,
                                height: 1.55,
                              ),
                              palette: OxSyntaxPalette.resolve(
                                brightness: t.brightness,
                                themeId: t.id,
                              ),
                            ),
                          )
                        : SelectableText(
                            _current.content,
                            style: t.typography.bodyReading,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
