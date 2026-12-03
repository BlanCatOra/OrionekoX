import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_audio_media.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_audio_transcription.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_document_index.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_ocr.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_search.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_video_frame_index.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/settings/ox_data_usage.dart' show formatBytes;
import 'package:orionekox/core/services/voice/ox_local_speech.dart';
import 'package:orionekox/core/services/voice/ox_voice_http.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_text_match_navigation.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/voice_profile_sheet.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:ox_chat/ox_chat.dart';

import 'phone_display_captures_sheet.dart';

part 'workspace_artifact_preview.dart';
part 'workspace_media_preview.dart';
part 'workspace_video_frame_controls.dart';
part 'workspace_csv_table.dart';
part 'workspace_document_preview.dart';

enum _VersionView { current, previous, diff }

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({super.key, this.providers, this.searchHit, this.agentId})
    : _initialArtifact = null;

  WorkspacePage._editArtifact({
    required OxAppProviders this.providers,
    required _WorkspaceArtifactTarget target,
  }) : searchHit = null,
       agentId = target.initial.ownerId.isEmpty ? null : target.initial.ownerId,
       _initialArtifact = target;

  final OxWorkspaceSearchHit? searchHit;
  final OxAppProviders? providers;

  /// 为 null 时打开共享工作区。
  final String? agentId;
  final _WorkspaceArtifactTarget? _initialArtifact;

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage> {
  static const _previewLimit = 32768;
  final _editor = TextEditingController();
  String? _selectedPath;
  OxWorkspaceSearchHit? _focus;
  _WorkspaceArtifactTarget? _focusedArtifact;
  bool _fromBeginning = false;
  OxTextMatches _matches = OxTextMatches.empty;
  RegExp? _queryPattern;
  Match? _selectedMatch;
  int _matchIndex = 0;

  _VersionView _view = _VersionView.current;
  OxWorkspaceFile? _compared;
  String? _difference;
  OxWorkspaceFile? _editBase;
  String _editSource = '';
  bool _editBom = false;
  bool _busy = false;
  bool _artifactsOnly = false;
  String? _error;
  String? _measuredText;
  int _measuredBytes = 0;

  @override
  void initState() {
    super.initState();
    _setInitialFocus();
    widget.providers?.workspaceStore.addListener(_changed);
    if (widget.agentId != null) widget.providers?.addListener(_changed);
  }

  String get _ownerId => widget.agentId ?? '';

  void _setInitialFocus() {
    final hit = widget.searchHit;
    _focus = hit;
    _focusedArtifact = widget._initialArtifact;
    _selectedPath = hit != null && hit.file.ownerId == _ownerId
        ? hit.file.path
        : _focusedArtifact?.initial.path;
    _indexMatches();
    final target = _focusedArtifact;
    if (target == null) return;
    final file = target.read(widget.providers!.workspaceStore);
    if (file != null && file.status.usable && file.displayKind.isText) {
      _startEditing(file, previous: target.previous);
    }
  }

  void _indexMatches() {
    _fromBeginning = false;
    _matches = OxTextMatches.empty;
    _selectedMatch = null;
    _matchIndex = 0;
    final hit = _focus;
    if (hit == null ||
        hit.file.ownerId != _ownerId ||
        hit.start == null ||
        hit.end == null ||
        !hit.readable) {
      return;
    }
    final text = hit.file.content;
    final query = hit.query.isNotEmpty ? hit.query : text.substring(hit.start!, hit.end!);
    if (query.isEmpty) return;
    _queryPattern = OxSearchText.literal(query);
    if (text.length <= OxTextMatches.backgroundThreshold) {
      _matches = OxTextMatches.scan(text, query);
    } else {
      OxTextMatches.scanLong(text, query).then((matches) {
        if (mounted && identical(_focus, hit) && hit.file.ownerId == _ownerId) {
          setState(() => _matches = matches);
        }
      });
    }
  }

  @override
  void didUpdateWidget(WorkspacePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final providersChanged = !identical(oldWidget.providers, widget.providers);
    final scopeChanged =
        providersChanged || oldWidget.agentId != widget.agentId;
    if (providersChanged) {
      oldWidget.providers?.workspaceStore.removeListener(_changed);
      widget.providers?.workspaceStore.addListener(_changed);
    }
    if (scopeChanged) {
      if (oldWidget.agentId != null) {
        oldWidget.providers?.removeListener(_changed);
      }
      if (widget.agentId != null) widget.providers?.addListener(_changed);
      _editBase = null;
      _view = _VersionView.current;
      _artifactsOnly = false;
      _error = null;
    }
    if (scopeChanged ||
        !identical(oldWidget.searchHit, widget.searchHit) ||
        !identical(oldWidget._initialArtifact, widget._initialArtifact)) {
      _setInitialFocus();
    }
  }

  @override
  void dispose() {
    widget.providers?.workspaceStore.removeListener(_changed);
    if (widget.agentId != null) widget.providers?.removeListener(_changed);
    _editor.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _active(OxAppProviders owner, String? agentId) =>
      mounted &&
      identical(widget.providers, owner) &&
      widget.agentId == agentId &&
      (agentId == null || owner.workspaceAgent(agentId) != null);

  bool get _canPick =>
      widget.providers != null && OxWorkspaceDocuments.supported;
  bool _canExportOriginal(OxWorkspaceOriginal original) =>
      _canPick && (original.imported || original.fromArchive || defaultTargetPlatform == TargetPlatform.android);
  bool get _dirty => _editBase != null && _editor.text != _editSource;
  bool get _hasFocus => _focus != null || _focusedArtifact != null;

  Future<bool> _discard() async =>
      !_dirty ||
      await OxDialog.confirm(
        context,
        title: '放弃未保存的编辑？',
        message: '工作区已保存的版本会保留。',
        confirmLabel: '放弃编辑',
        destructive: true,
      );

  Future<void> _select(OxWorkspaceFile file) async {
    final owner = widget.providers;
    final agentId = widget.agentId;
    if (owner == null || _busy || file.ownerId != _ownerId) return;
    final read = _artifactsOnly &&
        file.isArtifact &&
        file.status.usable &&
        file.displayKind.isText;
    if (!read && file.path == _selectedPath && _editBase == null) return;
    if (!await _discard() || !_active(owner, agentId)) return;
    setState(() => _display(file.path));
    if (read) await _readArtifact(file);
  }

  void _display(String? path) {
    _selectedPath = path;
    _focus = null;
    if (path != _focusedArtifact?.initial.path) _focusedArtifact = null;
    _view = _VersionView.current;
    _editBase = null;
    _error = null;
  }

  Future<void> _action(
    Future<void> Function(OxAppProviders, String? agentId) run,
  ) async {
    final owner = widget.providers;
    final agentId = widget.agentId;
    if (owner == null || _busy || !_active(owner, agentId)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await run(owner, agentId);
    } on OxWorkspaceConflict {
      if (_active(owner, agentId)) _error = '文件已在工作区更改。';
    } on FormatException catch (error) {
      if (_active(owner, agentId)) _error = error.message;
    } on PlatformException catch (error) {
      if (_active(owner, agentId)) _error = error.message ?? '文件操作未完成，请重试。';
    } catch (_) {
      if (_active(owner, agentId)) _error = '无法完成文件操作，请检查文件权限和存储空间后重试。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import([OxWorkspaceFile? missing]) =>
      _action((owner, agentId) async {
        if (_editBase != null && !await _discard()) return;
        if (!_active(owner, agentId)) return;
        final picked = missing == null ? await OxWorkspaceDocuments.pick() : null;
        try {
          if (picked?.path case final path?) {
            if (!mounted || !_active(owner, agentId) || ModalRoute.of(context)?.isCurrent == false) return;
            final saved = await owner.importWorkspaceOriginal(
              path: path,
              name: picked!.name,
              ownerId: _ownerId,
              checkCurrent: () {
                if (!_active(owner, agentId)) throw const OxWorkspaceConflict();
              },
            );
            if (_active(owner, agentId)) setState(() => _display(saved.path));
            return;
          }
          final doc = missing == null ? picked?.text : await OxWorkspaceDocuments.open();
          await _saveImportedText(owner, agentId, doc, missing);
        } finally {
          await picked?.release();
        }
      });

  Future<void> _createText() => _action((owner, agentId) async {
    if (!await _discard() || !mounted || !_active(owner, agentId)) return;
    String? error;
    var saving = false;
    final saved = await OxSheet.show<OxWorkspaceFile>(
      context,
      title: '新建文本文件',
      child: OxModalControllers(
        create: () => [
          TextEditingController(),
          TextEditingController(text: 'md'),
          TextEditingController(),
        ],
        builder: (_, controllers) => StatefulBuilder(
          builder: (sheet, update) {
            final t = OxThemeScope.of(sheet);
            Future<void> save() async {
              if (saving || !_active(owner, agentId)) return;
              final route = ModalRoute.of(sheet);
              update(() {
                saving = true;
                error = null;
              });
              try {
                final stem = controllers.first.text.trim();
                final suffix = controllers[1].text.trim().replaceFirst(RegExp(r'^\.'), '');
                if (stem.isEmpty || !RegExp(r'^[A-Za-z0-9]+(?:\.[A-Za-z0-9]+)*$').hasMatch(suffix)) {
                  throw const FormatException('请填写文件名和扩展名。');
                }
                final name = OxWorkspaceDocuments.filename(
                  stem.toLowerCase().endsWith('.${suffix.toLowerCase()}')
                      ? stem
                      : '$stem.$suffix',
                );
                final content = controllers.last.text;
                final kind = OxWorkspaceFileKind.fromPath(name);
                if (!kind.isText) {
                  throw const FormatException('请使用文本扩展名，例如 .md 或 .txt。');
                }
                OxWorkspaceDocuments.validateVersion(name, content, bom: false);
                final file = await owner.saveWorkspaceFile(
                  OxWorkspaceFile(
                    path: name,
                    ownerId: agentId ?? '',
                    kind: kind,
                    origin: OxWorkspaceOrigin.userModified,
                    content: content,
                  ),
                  checkCurrent: () {
                    if (!_active(owner, agentId) || route?.isCurrent == false) {
                      throw const OxWorkspaceConflict();
                    }
                  },
                );
                if (sheet.mounted && route?.isCurrent != false) {
                  Navigator.pop(sheet, file);
                }
              } on OxWorkspaceConflict {
                error = '已存在同名文件。';
              } on FormatException catch (issue) {
                error = issue.message;
              } catch (_) {
                error = '无法保存工作区文件。';
              } finally {
                if (sheet.mounted && route?.isCurrent != false) {
                  update(() => saving = false);
                }
              }
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: OxTextField(
                        label: '文件名',
                        hint: '笔记',
                        controller: controllers.first,
                        textInputAction: TextInputAction.next,
                        enabled: !saving,
                      ),
                    ),
                    SizedBox(width: t.spacing.sm),
                    SizedBox(
                      width: 106,
                      child: OxTextField(
                        label: '扩展名',
                        controller: controllers[1],
                        mono: true,
                        textInputAction: TextInputAction.next,
                        enabled: !saving,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: t.spacing.md),
                OxTextField(
                  label: '正文',
                  controller: controllers.last,
                  minLines: 8,
                  maxLines: 12,
                  mono: true,
                  enabled: !saving,
                ),
                if (error != null) ...[
                  SizedBox(height: t.spacing.sm),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: t.typography.body.copyWith(color: t.colors.danger),
                    ),
                  ),
                ],
                SizedBox(height: t.spacing.md),
                OxButton(
                  label: '保存文件',
                  tone: OxButtonTone.tintedCapsule,
                  expanded: true,
                  busy: saving,
                  onPressed: saving ? null : save,
                ),
              ],
            );
          },
        ),
      ),
    );
    if (saved != null && _active(owner, agentId)) {
      setState(() {
        _artifactsOnly = false;
        _display(saved.path);
      });
    }
  });

  Future<void> _saveImportedText(
    OxAppProviders owner,
    String? agentId,
    OxWorkspaceFile? doc,
    OxWorkspaceFile? missing,
  ) async {
    if (doc == null ||
        !mounted ||
        !_active(owner, agentId) ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (missing != null && doc.name != missing.name) {
      final confirm = await OxDialog.confirm(
        context,
        title: '使用所选文件？',
        message: '将「${doc.name}」的内容读入工作区的「${missing.path}」。',
        confirmLabel: '使用此文件',
      );
      if (!confirm || !_active(owner, agentId)) return;
    }
    final file = OxWorkspaceFile(
      ownerId: agentId ?? '',
      path: missing?.path ?? doc.path,
      kind: doc.kind,
      origin: doc.origin,
      status: doc.status,
      content: doc.content,
      sourceName: doc.sourceName,
      utf8Bom: doc.utf8Bom,
      previousVersion: missing?.previousVersion ?? '',
      previousUtf8Bom: missing?.previousUtf8Bom ?? false,
      hasSavedPrevious: missing?.hasPreviousVersion ?? false,
    );
    final saved = await owner.saveWorkspaceFile(
      file,
      expected: missing,
      newCopy: missing == null,
    );
    if (_active(owner, agentId)) setState(() => _display(saved.path));
  }

  void _startEditing(OxWorkspaceFile file, {required bool previous}) {
    _selectedPath = file.path;
    _editBase = file;
    _editSource = previous ? file.previousVersion : file.content;
    _editBom = previous ? file.previousUtf8Bom : file.utf8Bom;
    _editor.text = _editSource;
    _error = null;
  }

  Future<void> _saveEdit({bool asCopy = false}) => _action((
    owner,
    agentId,
  ) async {
    final base = _editBase!;
    final content = OxWorkspaceDocuments.fromEditor(_editSource, _editor.text);
    OxWorkspaceDocuments.encode(content, bom: _editBom);
    final edited = base.copyWith(
      content: content,
      utf8Bom: _editBom,
      origin: OxWorkspaceOrigin.userModified,
      previousVersion: base.content,
      previousUtf8Bom: base.utf8Bom,
      hasPreviousVersion: true,
      selectedExcerpt: '',
    );
    final saved = await owner.saveWorkspaceFile(
      edited,
      expected: base,
      newCopy: asCopy,
    );
    if (_active(owner, agentId)) {
      setState(() {
        if (_focusedArtifact != null && saved.path == base.path) {
          _focusedArtifact = _WorkspaceArtifactTarget(saved, previous: false);
        }
        _display(saved.path);
      });
    }
  });

  Future<void> _export(OxWorkspaceFile file) => _action((owner, agentId) async {
    final previous = _view == _VersionView.previous;
    final saved = await OxWorkspaceDocuments.save(
      file.name,
      previous ? file.previousVersion : file.content,
      bom: previous ? file.previousUtf8Bom : file.utf8Bom,
    );
    if (saved && mounted && _active(owner, agentId)) {
      OxToast.show(context, '文件已保存', tone: OxToastTone.success);
    }
  });

  Future<void> _exportOriginal(OxWorkspaceFile file) =>
      _action((owner, agentId) async {
        final saved = await owner.exportWorkspaceOriginal(file);
        if (saved && mounted && _active(owner, agentId)) {
          OxToast.show(context, '原件已保存', tone: OxToastTone.success);
        }
      });

  Future<void> _remove(OxWorkspaceFile file) => _action((owner, agentId) async {
    final confirmed = await OxDialog.confirm(
      context,
      title: '移除工作区文件？',
      message: '从当前工作区移除「${_fileTitle(file)}」。',
      confirmLabel: '移除文件',
      destructive: true,
    );
    if (!confirmed || !_active(owner, agentId)) return;
    await owner.removeWorkspaceFile(
      file,
      checkCurrent: () {
        if (!_active(owner, agentId)) throw const OxWorkspaceConflict();
      },
    );
    if (_active(owner, agentId)) setState(() => _display(null));
  });

  Future<void> _readArtifact(OxWorkspaceFile file, {bool previous = false}) =>
      showOxWorkspaceArtifact(
        context,
        providers: widget.providers!,
        path: file.path,
        ownerId: file.ownerId,
        publicationId: file.publication?.id,
        expectedSource: file.artifactSource,
        previous: previous,
      );

  Future<void> _previewMarkdown(
    OxWorkspaceFile file, {
    bool previous = false,
    bool draft = false,
  }) {
    final store = widget.providers!.workspaceStore;
    if (draft) FocusManager.instance.primaryFocus?.unfocus();
    return showOxLiveMarkdown(
      context,
      title: file.name,
      listenable: draft ? _editor : store,
      readSnapshot: () {
        final String content;
        if (draft) {
          if (!identical(_editBase, file)) return null;
          content = _editor.text;
        } else if (previous) {
          content = file.previousVersion;
        } else {
          final live = store.byPath(file.path, ownerId: file.ownerId);
          if (live == null || !live.status.usable) return null;
          content = live.content;
        }
        return OxLiveMarkdownSnapshot(
          text: content,
          status: OxLiveMarkdownStatus.done,
        );
      },
    );
  }

  bool _canRemove(OxWorkspaceFile file) =>
      widget.agentId != null ||
      file.original?.imported == true ||
      (file.original == null && !file.isArtifact &&
          (file.sourceName != null || file.origin == OxWorkspaceOrigin.userModified));

  IconData _icon(OxWorkspaceFile file) {
    if (file.isArtifact) return Icons.article_outlined;
    return switch (file.displayKind) {
      OxWorkspaceFileKind.code =>
        file.original == null
            ? Icons.code_rounded
            : Icons.insert_drive_file_outlined,
      OxWorkspaceFileKind.html => Icons.language_rounded,
      OxWorkspaceFileKind.image => Icons.image_outlined,
      OxWorkspaceFileKind.audio => Icons.graphic_eq_rounded,
      OxWorkspaceFileKind.video => Icons.video_file_outlined,
      OxWorkspaceFileKind.pdf => Icons.picture_as_pdf_outlined,
      OxWorkspaceFileKind.document => Icons.description_outlined,
      OxWorkspaceFileKind.archive => Icons.folder_zip_outlined,
    };
  }

  String _origin(OxWorkspaceFile file) =>
      file.origin == OxWorkspaceOrigin.originalReadOnly &&
          file.sourceName != null
      ? '导入副本'
      : file.origin.label;

  String _fileTitle(OxWorkspaceFile file) => file.original == null || file.original!.imported
      ? file.path
      : OxWorkspaceDocuments.displayName(file) ?? '原件';

  String _fileSubtitle(OxWorkspaceFile file) {
    if (!file.status.usable) return file.status.label;
    if (file.original case final original?) {
      return original.imported
          ? '${file.displayKind.label} · ${formatBytes(original.byteCount)}'
          : '${original.byteCount} 字节';
    }
    return file.isArtifact ? '对话作品' : _origin(file);
  }

  @override
  Widget build(BuildContext context) {
    final page = _buildPage(context);
    final desktop = !kIsWeb &&
        switch (defaultTargetPlatform) {
          TargetPlatform.linux || TargetPlatform.macOS || TargetPlatform.windows =>
            true,
          _ => false,
        };
    if (widget.searchHit == null || !desktop) return page;
    return FocusScope(
      autofocus: true,
      onKeyEvent: _handleSearchBack,
      child: page,
    );
  }

  KeyEventResult _handleSearchBack(FocusNode _, KeyEvent event) {
    if (_editBase != null || _busy || ModalRoute.isCurrentOf(context) != true) {
      return KeyEventResult.ignored;
    }
    const escape = SingleActivator(
      LogicalKeyboardKey.escape,
      includeRepeats: false,
    );
    const back = SingleActivator(
      LogicalKeyboardKey.arrowLeft,
      alt: true,
      includeRepeats: false,
    );
    final keyboard = HardwareKeyboard.instance;
    if (!escape.accepts(event, keyboard) && !back.accepts(event, keyboard)) {
      return KeyEventResult.ignored;
    }
    unawaited(OxTopBarBackAction.popContext(context));
    return KeyEventResult.handled;
  }

  Widget _buildPage(BuildContext context) {
    final t = OxThemeScope.of(context);
    final owner = widget.providers;
    final agentId = widget.agentId;
    final agent = agentId == null ? null : owner?.workspaceAgent(agentId);
    if (agentId != null && agent == null) {
      return const OxPageScaffold(
        title: '专属文件',
        children: [Text('Agent 资料已不可用。')],
      );
    }
    final store = owner?.workspaceStore;
    final captures = agentId == null ? owner?.phoneDisplayCaptures : null;
    final allFiles =
        store?.filesForOwner(_ownerId) ?? const <OxWorkspaceFile>[];
    final hasArtifacts = allFiles.any((file) => file.isArtifact);
    final files = _artifactsOnly && hasArtifacts
        ? allFiles.where((file) => file.isArtifact).toList(growable: false)
        : allFiles;
    final target = _focusedArtifact;
    final selected = target != null && store != null
        ? target.read(store)
        : store?.byPath(_selectedPath ?? '', ownerId: _ownerId);
    final file = _editBase ?? selected ?? (_hasFocus ? null : files.firstOrNull);
    final importing = OxButton(
      label: '导入文件',
      icon: Icons.file_open_outlined,
      tone: OxButtonTone.tintedCapsule,
      size: OxButtonSize.compact,
      onPressed: _busy || !_canPick ? null : _import,
    );
    final fileActions = Wrap(
      spacing: t.spacing.sm,
      runSpacing: t.spacing.sm,
      children: [
        if (owner != null)
          OxButton(
            label: '新建文本',
            icon: Icons.add_rounded,
            tone: OxButtonTone.tintedCapsule,
            size: OxButtonSize.compact,
            onPressed: _busy ? null : _createText,
          ),
        if (_canPick) importing,
      ],
    );
    final page = OxPageScaffold(
      title: agentId == null ? '文件工作区' : '专属文件',
      subtitle: agent?.name,
      showSubtitle: agent != null,
      trailing: _hasFocus && files.isNotEmpty && _canPick ? importing : null,
      children: [
        if (captures != null && !_hasFocus) ...[
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: '副屏截图',
              leading: const Icon(Icons.photo_library_outlined, size: 19),
              showChevron: true,
              showDivider: false,
              onTap: () => showPhoneDisplayCaptures(context, captures),
            ),
          ),
          SizedBox(height: t.spacing.md),
        ],
        if (_hasFocus) ...[
          if (file == null)
            Text(
              target?.removedLabel ??
                  (_focus?.file.ownerId == _ownerId
                      ? '这个工作区文件已移除。'
                      : '此文件在当前工作区不可用。'),
              style: t.typography.bodyMuted,
            )
          else
            _panel(file, t),
          SizedBox(height: t.spacing.md),
        ],
        if (files.isEmpty && _editBase == null && !_hasFocus)
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('暂无工作区文件', style: t.typography.cardTitle),
                if (owner != null) ...[
                  SizedBox(height: t.spacing.md),
                  fileActions,
                ],
              ],
            ),
          )
        else if (files.isNotEmpty) ...[
          if (!_hasFocus && owner != null) ...[
            fileActions,
            SizedBox(height: t.spacing.md),
          ],
          if (hasArtifacts) ...[
            OxNavigationTabs<bool>(
              items: const [
                OxSegmentItem(value: false, label: '全部文件'),
                OxSegmentItem(value: true, label: '作品'),
              ],
              selectedValue: _artifactsOnly,
              onChanged: (next) async {
                if (owner == null ||
                    next == _artifactsOnly ||
                    _busy ||
                    !await _discard()) {
                  return;
                }
                if (_active(owner, agentId)) {
                  setState(() {
                    _artifactsOnly = next;
                    _display(null);
                  });
                }
              },
            ),
            SizedBox(height: t.spacing.sm),
          ],
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final item in files)
                  OxListTile(
                    leading: Icon(_icon(item), size: 19),
                    title: _fileTitle(item),
                    subtitle: _fileSubtitle(item),
                    selected: file?.path == item.path,
                    trailing: _canRemove(item) && file?.path == item.path
                        ? IconButton(
                            tooltip: '移除文件',
                            icon: const Icon(Icons.delete_outline, size: 19),
                            onPressed: _busy || _editBase != null
                                ? null
                                : () => _remove(item),
                          )
                        : null,
                    showDivider: !identical(item, files.last),
                    onTap: () => _select(item),
                  ),
              ],
            ),
          ),
        ],
        if (_error != null) ...[
          SizedBox(height: t.spacing.sm),
          Text(
            _error!,
            style: t.typography.body.copyWith(color: t.colors.danger),
          ),
        ],
        if (!_hasFocus && file != null) ...[
          SizedBox(height: t.spacing.md),
          _panel(file, t),
        ],
      ],
    );
    if (agentId == null && widget._initialArtifact == null) return page;
    return ValueListenableBuilder(
      valueListenable: _editor,
      child: page,
      builder: (_, _, child) => OxUnsavedChangesGuard(
        hasUnsavedChanges: _dirty,
        child: child!,
      ),
    );
  }

  Widget _panel(OxWorkspaceFile file, OxThemeTokens t) {
    if (_editBase != null) {
      final conflict = !identical(
        widget.providers?.workspaceStore.byPath(file.path, ownerId: _ownerId),
        _editBase,
      );
      return OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('编辑工作区副本 · ${file.path}', style: t.typography.cardTitle),
            SizedBox(height: t.spacing.sm),
            OxTextField(
              controller: _editor,
              maxLines: 6,
              mono: true,
              enabled: !_busy,
            ),
            if (conflict) ...[
              SizedBox(height: t.spacing.sm),
              Text('原版本已更改或移除。可将这份草稿另存为工作区副本。', style: t.typography.bodyMuted),
            ],
            SizedBox(height: t.spacing.md),
            Wrap(
              spacing: t.spacing.sm,
              runSpacing: t.spacing.sm,
              children: [
                OxButton(
                  label: conflict ? '另存草稿副本' : '保存版本',
                  size: OxButtonSize.compact,
                  onPressed: _busy ? null : () => _saveEdit(asCopy: conflict),
                ),
                if (_workspaceLanguage(file.name) == 'markdown')
                  OxButton(
                    label: 'Markdown 预览',
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: _busy
                        ? null
                        : () => _previewMarkdown(file, draft: true),
                  ),
                OxButton(
                  label: '取消编辑',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: _busy
                      ? null
                      : () async {
                          if (await _discard() &&
                              mounted &&
                              identical(_editBase, file)) {
                            setState(() => _display(file.path));
                          }
                        },
                ),
              ],
            ),
          ],
        ),
      );
    }
    if (file.original case final original?) {
      return OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_fileTitle(file), style: t.typography.cardTitle),
            SizedBox(height: t.spacing.xs),
            Text(
              original.imported
                  ? _fileSubtitle(file)
                  : '${original.byteCount} 字节 · ${file.status.usable ? '只读原件' : file.status.label}',
              style: t.typography.bodyMuted,
            ),
            SizedBox(height: t.spacing.md),
            OxButton(
              label: '导出原件',
              icon: Icons.save_alt_rounded,
              size: OxButtonSize.compact,
              onPressed: !_busy && _canExportOriginal(original) && file.status.usable
                  ? () => _exportOriginal(file)
                  : null,
            ),
            if (original.imported && file.status.usable && widget.providers != null) ...[
              SizedBox(height: t.spacing.md),
              if (file.displayKind.isTimedMedia)
                _WorkspaceMediaPreview(
                  key: ObjectKey(file),
                  file: file,
                  providers: widget.providers!,
                  initialMs:
                      identical(_focus?.file, file) ? _focus?.audioStartMs : null,
                  initialSubtitleTrackId:
                      identical(_focus?.file, file) ? _focus?.subtitleTrackId : null,
                  query: identical(_focus?.file, file) ? _focus!.query : '',
                  frameMatch: identical(_focus?.file, file) && _focus!.videoFrame
                      ? _focus : null,
                )
              else
                _WorkspaceDocumentPreview(
                  key: ObjectKey(file),
                  file: file,
                  providers: widget.providers!,
                  initialSection:
                      identical(_focus?.file, file) ? _focus?.documentSection : null,
                  initialPage:
                      identical(_focus?.file, file) ? _focus?.documentPage : null,
                  query: identical(_focus?.file, file) ? _focus!.query : '',
                  showImageText: !identical(_focus?.file, file) ||
                      _focus?.imageSimilarity == null,
                ),
            ],
          ],
        ),
      );
    }
    if (!file.displayKind.isText) {
      return OxCard(
        child: Text(
          '这是${file.displayKind.label}文件记录。工作区目前可预览和导出 UTF-8 文本或代码。',
          style: t.typography.bodyMuted,
        ),
      );
    }
    if (!file.status.usable) {
      final selectable =
          file.status != OxWorkspaceStatus.selecting &&
          file.status != OxWorkspaceStatus.processing;
      return OxErrorState(
        whatHappened: '${file.path} · ${file.status.label}',
        howToFix: selectable ? '选择本机的 UTF-8 文本或代码文件以恢复工作区副本。' : '文件尚未就绪。',
        retryLabel: '重新定位原件',
        onRetry: selectable && _canPick && !_busy ? () => _import(file) : null,
      );
    }
    if (identical(file, _focus?.file) && _focus?.readable == false) {
      return OxCard(
        child: Text(
          '${_focus!.title} · 没有可预览的 UTF-8 正文。',
          style: t.typography.bodyMuted,
        ),
      );
    }
    final previous = file.hasPreviousVersion && _view == _VersionView.previous;
    final shortDiff =
        file.content.length <= _previewLimit &&
        file.previousVersion.length <= _previewLimit;
    final diff =
        file.hasPreviousVersion && shortDiff && _view == _VersionView.diff;
    if (diff && !identical(file, _compared)) {
      _compared = file;
      _difference = oxUnifiedTextDiff(file.previousVersion, file.content);
    }
    final content = previous ? file.previousVersion : file.content;
    final bom = previous ? file.previousUtf8Bom : file.utf8Bom;
    if (!identical(content, _measuredText)) {
      _measuredText = content;
      _measuredBytes = utf8.encode(content).length;
    }
    final focus = _focus;
    final matched =
        !previous &&
        !diff &&
        focus != null &&
        focus.start != null &&
        identical(file.content, focus.file.content);
    final region = matched
        ? OxSearchText.window(
            content,
            _selectedMatch?.start ?? focus.start!,
            _selectedMatch?.end ?? focus.end!,
            before: 55,
            after: 320,
          )
        : null;
    final partial =
        region != null && (region.start > 0 || region.end < content.length);
    final lang = _workspaceLanguage(file.name);
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(file.name, style: t.typography.cardTitle)),
              if (!diff)
                IconButton(
                  tooltip: '复制内容',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: content));
                    if (mounted) OxToast.show(context, '已复制文件内容');
                  },
                ),
            ],
          ),
          SizedBox(height: t.spacing.xs),
          Text(
            'UTF-8${bom ? ' BOM' : ''} · ${_measuredBytes + (bom ? 3 : 0)} 字节',
            style: t.typography.bodyMuted,
          ),
          if (file.hasPreviousVersion) ...[
            SizedBox(height: t.spacing.sm),
            OxNavigationTabs<_VersionView>(
              items: [
                const OxSegmentItem(value: _VersionView.current, label: '当前版本'),
                const OxSegmentItem(
                  value: _VersionView.previous,
                  label: '上一版本',
                ),
                if (shortDiff)
                  const OxSegmentItem(value: _VersionView.diff, label: '查看差异'),
              ],
              selectedValue: diff
                  ? _VersionView.diff
                  : previous
                  ? _VersionView.previous
                  : _VersionView.current,
              onChanged: (view) => setState(() => _view = view),
            ),
          ],
          SizedBox(height: t.spacing.sm),
          Wrap(
            spacing: t.spacing.sm,
            runSpacing: t.spacing.sm,
            children: [
              OxButton(
                label: file.origin == OxWorkspaceOrigin.agentModified
                    ? '编辑文件'
                    : '编辑副本',
                icon: Icons.edit_outlined,
                size: OxButtonSize.compact,
                onPressed: _busy
                    ? null
                    : () => setState(() => _startEditing(file, previous: previous)),
              ),
              if (!diff && file.isArtifact)
                OxButton(
                  label: '阅读作品',
                  icon: Icons.auto_stories_outlined,
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: _busy
                      ? null
                      : () => _readArtifact(file, previous: previous),
                ),
              if (!diff && !file.isArtifact && lang == 'markdown')
                OxButton(
                  label: 'Markdown 预览',
                  icon: Icons.auto_stories_outlined,
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: _busy
                      ? null
                      : () => _previewMarkdown(file, previous: previous),
                ),
              if (partial)
                OxButton(
                  label: _fromBeginning ? '定位匹配处' : '从头查看',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () =>
                      setState(() => _fromBeginning = !_fromBeginning),
                ),
              if (!diff && _canPick)
                OxButton(
                  label: '保存到文件',
                  tone: OxButtonTone.secondary,
                  icon: Icons.save_alt_rounded,
                  size: OxButtonSize.compact,
                  onPressed: _busy ? null : () => _export(file),
                ),
            ],
          ),
          SizedBox(height: t.spacing.md),
          if (diff && _difference == null)
            Text('变更较多，可切换两个版本阅读原文。', style: t.typography.bodyMuted)
          else if (diff && _difference!.isEmpty)
            Text(file.utf8Bom == file.previousUtf8Bom
                ? '两个版本的内容相同。'
                : '正文相同，UTF-8 BOM 已${file.utf8Bom ? '添加' : '移除'}。',
                style: t.typography.bodyMuted)
          else if (diff)
            OxCodeDiffView.fromUnified(
              _difference!,
              fileLabel: file.name,
              palette: OxCodeDiffPalette.resolve(
                themeId: t.id,
                brightness: t.brightness,
              ),
            )
          else if (region != null && !_fromBeginning)
            _matchPreview(content, focus!, region, t)
          else if (content.isEmpty)
            Text(bom ? '仅含 UTF-8 BOM' : '空文件', style: t.typography.bodyMuted)
          else ...[
            if (!previous &&
                focus?.start != null &&
                !identical(file.content, focus!.file.content))
              Text('当前版本已更新，返回搜索可查看新的匹配位置。', style: t.typography.bodyMuted),
            _WorkspaceFileText(
              key: ValueKey((file.path, previous)),
              content: content,
              language: lang,
            ),
          ],
        ],
      ),
    );
  }

  Widget _matchPreview(
    String text,
    OxWorkspaceSearchHit hit,
    ({int start, int end}) region,
    OxThemeTokens t,
  ) {
    final start = _selectedMatch?.start ?? hit.start!;
    final end = _selectedMatch?.end ?? hit.end!;
    final shownEnd = end.clamp(start, region.end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_matches.count > 1)
          OxTextMatchNavigation(
            selected: _matchIndex,
            count: _matches.count,
            onSelected: (index) => setState(() {
              _matchIndex = index;
              _selectedMatch = _matches.at(text, _queryPattern!, index);
            }),
          ),
        SelectableText.rich(
          TextSpan(
            style: t.typography.mono,
            children: [
              if (region.start < start)
                TextSpan(text: text.substring(region.start, start)),
              TextSpan(
                text: text.substring(start, shownEnd),
                style: TextStyle(
                  color: t.colors.accentInk,
                  backgroundColor: t.colors.accentSoft,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (shownEnd < region.end)
                TextSpan(text: text.substring(shownEnd, region.end)),
            ],
          ),
        ),
        if (region.start != 0 || region.end != text.length)
          Text('已显示匹配处附近。编辑和导出使用完整内容。', style: t.typography.bodyMuted),
      ],
    );
  }
}

String _workspaceExtension(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

String _workspaceLanguage(String name) {
  return switch (_workspaceExtension(name)) {
    'dart' => 'dart',
    'py' => 'python',
    'json' => 'json',
    'sh' || 'bash' => 'bash',
    'sql' => 'sql',
    'ts' || 'tsx' => 'ts',
    'js' || 'jsx' => 'js',
    'yaml' || 'yml' => 'yaml',
    'md' || 'markdown' || 'mdown' || 'mkd' => 'markdown',
    'html' || 'htm' => 'html',
    _ => 'text',
  };
}

class _WorkspaceFileText extends StatefulWidget {
  const _WorkspaceFileText({super.key, required this.content, required this.language});
  final String content, language;

  @override
  State<_WorkspaceFileText> createState() => _WorkspaceFileTextState();
}

class _WorkspaceFileTextState extends State<_WorkspaceFileText> {
  static const _pageSize = 4096;
  int _page = 0;

  @override
  void didUpdateWidget(_WorkspaceFileText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content) _page = 0;
  }

  int _edge(int page) {
    final text = widget.content;
    final offset = page * _pageSize;
    if (offset >= text.length) return text.length;
    if (offset == 0) return 0;
    // 在分界线附近优先保留完整的代码行和 CRLF。
    final start = offset - 160;
    final endOfLine = text.substring(start, offset).lastIndexOf('\n');
    if (endOfLine >= 0) return start + endOfLine + 1;
    if (text.codeUnitAt(offset - 1) == 13 && text.codeUnitAt(offset) == 10) return offset - 1;
    return OxSearchText.codePointBoundary(text, offset);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final text = widget.content;
    final pages = text.length <= _WorkspacePageState._previewLimit
        ? 1 : (text.length + _pageSize - 1) ~/ _pageSize;
    final shown = pages == 1 ? text : text.substring(_edge(_page), _edge(_page + 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pages > 1)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(tooltip: '文件首页', icon: const Icon(Icons.first_page_rounded),
                onPressed: _page == 0 ? null : () => setState(() => _page = 0)),
              IconButton(tooltip: '文件上一页', icon: const Icon(Icons.chevron_left),
                onPressed: _page == 0 ? null : () => setState(() => _page--)),
              Semantics(label: '第 ${_page + 1} 页，共 $pages 页', excludeSemantics: true,
                child: Text('${_page + 1} / $pages', style: t.typography.label)),
              IconButton(tooltip: '文件下一页', icon: const Icon(Icons.chevron_right),
                onPressed: _page + 1 == pages ? null : () => setState(() => _page++)),
              IconButton(tooltip: '文件末页', icon: const Icon(Icons.last_page_rounded),
                onPressed: _page + 1 == pages ? null : () => setState(() => _page = pages - 1)),
            ],
          ),
        SelectableText.rich(
          OxSyntaxHighlighter.highlight(
            shown, language: widget.language, baseStyle: t.typography.mono,
            palette: OxSyntaxPalette.resolve(brightness: t.brightness, themeId: t.id),
          ),
          key: ValueKey(_page),
        ),
      ],
    );
  }
}
