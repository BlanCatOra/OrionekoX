import 'dart:io';

import 'package:flutter/rendering.dart'
    show
        SelectedContent,
        SelectedContentRange,
        SelectionEvent,
        SelectionEventType,
        SelectionResult;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_attachment_text.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

Future<void> showChatAttachmentPreview(
  BuildContext context,
  OxChatAttachment attachment, {
  required OxChatRuntimeController runtime,
  String? messageId,
  String? Function(String)? editorDraft,
  ValueChanged<String>? onDraftChanged,
}) async {
  final revision = runtime.sessionSelectionRevision;
  final session = runtime.activeSession;
  final agent = session.agentId, providers = runtime.appProviders;
  final selectedAgent = providers?.currentAgentId;
  final current = ValueNotifier(true);
  void check() {
    if (current.value &&
        (revision != runtime.sessionSelectionRevision ||
            agent != runtime.activeSession.agentId ||
            selectedAgent != providers?.currentAgentId)) {
      current.value = false;
    }
  }

  String? usePassage(String text) {
    if (!current.value) return '已离开原会话。';
    final error = runtime.useAttachmentPassage(
      session: session,
      source: attachment,
      messageId: messageId,
      text: text,
      visibleDraft: editorDraft?.call(session.id),
    );
    if (error == null) onDraftChanged?.call(session.id);
    return error;
  }

  runtime.addListener(check);
  providers?.addListener(check);
  ModalRoute<dynamic>? previewRoute;
  try {
    await OxSheet.show<void>(
      context,
      title: '附件预览 · ${attachment.name}',
      child: Builder(
        builder: (context) {
          previewRoute ??= ModalRoute.of(context);
          return _owned(
            current,
            _AttachmentPreview(
              attachment,
              current,
              usePassage,
              messageId == null ? '用选区替换待发附件' : '将选区加入草稿',
            ),
          );
        },
      ),
    );
    await previewRoute?.completed;
  } finally {
    runtime.removeListener(check);
    providers?.removeListener(check);
    current.dispose();
  }
}

Widget _owned(ValueNotifier<bool> current, Widget child) =>
    ValueListenableBuilder<bool>(
      valueListenable: current,
      child: child,
      builder: (_, live, content) => live ? content! : const Text('已离开原会话。'),
    );

class _AttachmentPreview extends StatefulWidget {
  const _AttachmentPreview(
    this.attachment,
    this.current,
    this.usePassage,
    this.label,
  );
  final String? Function(String) usePassage;
  final String label;
  final OxChatAttachment attachment;
  final ValueNotifier<bool> current;
  @override
  State<_AttachmentPreview> createState() => _AttachmentPreviewState();
}

String _readError(Object? error) => switch (error) {
  FormatException(:final message) => message,
  FileSystemException() => '无法打开本机文件，请检查读取权限。',
  _ => '读取附件失败，请重试。',
};

class _AttachmentPreviewState extends State<_AttachmentPreview> {
  Future<OxAttachmentText>? _preview;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final attachment = widget.attachment;
    final route = ModalRoute.of(context);
    _preview ??= OxAttachmentText.inspect(
      path: attachment.path,
      expectedBytes: attachment.bytes,
      // Image previews verify the same buffer that is passed to the decoder.
      expectedSha: attachment.kind == OxAttachmentKind.image
          ? ''
          : attachment.sha256,
      textCandidate:
          attachment.kind == OxAttachmentKind.file &&
          (attachment.mime.toLowerCase().startsWith('text/') ||
              (!_binaryType.hasMatch(attachment.mime) &&
                  !_binaryExtension.hasMatch(attachment.name))),
      active: () => mounted && widget.current.value && route?.isActive != false,
    );
  }

  static final _binaryType = RegExp(
    r'^(?:audio/|image/|video/|application/(?:pdf|zip|gzip|x-7z-compressed|x-rar-compressed|vnd\.openxmlformats))',
    caseSensitive: false,
  );
  static final _binaryExtension = RegExp(
    r'\.(?:pdf|zip|gz|7z|rar|png|jpe?g|gif|webp|wav|mp[34]|docx?|xlsx?|pptx?)$',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context), attachment = widget.attachment;
    return FutureBuilder<OxAttachmentText>(
      future: _preview,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const OxLoadingTrack(label: '读取附件信息');
        }
        if (snapshot.hasError) {
          return Text(_readError(snapshot.error), style: t.typography.body);
        }
        final preview = snapshot.requireData;
        final text = preview.excerpt;
        final detail = [
          '${preview.bytes} 字节',
          if (attachment.mime.isNotEmpty) attachment.mime,
          if (attachment.durationLabel?.isNotEmpty == true)
            attachment.durationLabel!,
        ].join(' · ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(detail, style: t.typography.bodyMuted),
            SizedBox(height: t.spacing.sm),
            if (preview.bytes == 0)
              const Text('空文件')
            else if (attachment.kind == OxAttachmentKind.image &&
                preview.bytes > OxAttachmentText.limit)
              const Text('图片预览上限为 16 MiB。')
            else if (attachment.kind == OxAttachmentKind.image)
              Align(
                alignment: Alignment.centerLeft,
                child: OxExpandableImage(
                  title: attachment.name,
                  imagePath: attachment.path,
                  expectedSha256: attachment.sha256,
                  expectedBytes: attachment.bytes,
                  width: 180,
                  height: 128,
                ),
              )
            else if (attachment.kind == OxAttachmentKind.file) ...[
              if (text != null || preview.bytes > OxAttachmentText.limit) ...[
                if (preview.bytes > OxAttachmentText.limit)
                  const Text('全文阅读上限为 16 MiB。')
                else
                  OxButton(
                    label: '阅读全文',
                    icon: Icons.menu_book_outlined,
                    onPressed: () async {
                      final used = await OxSheet.show<bool>(
                        context,
                        title: attachment.name,
                        bodyHandlesScroll: true,
                        child: _owned(
                          widget.current,
                          _AttachmentReader(
                            preview,
                            widget.current,
                            widget.usePassage,
                            widget.label,
                          ),
                        ),
                      );
                      if (used == true &&
                          context.mounted &&
                          ModalRoute.of(context)?.isCurrent == true) {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                if (text != null && text.isNotEmpty) ...[
                  SizedBox(height: t.spacing.sm),
                  if (preview.truncated)
                    Text('前 8 KiB 摘录', style: t.typography.label),
                  SelectableText(
                    text,
                    maxLines: preview.truncated ? 6 : null,
                    style: t.typography.body,
                  ),
                ],
              ] else
                const Text('此附件无法按 UTF-8 文本预览。'),
            ],
          ],
        );
      },
    );
  }
}

class _AttachmentReader extends StatefulWidget {
  const _AttachmentReader(
    this.source,
    this.current,
    this.usePassage,
    this.label,
  );
  final String? Function(String) usePassage;
  final String label;
  final ValueNotifier<bool> current;
  final OxAttachmentText source;
  @override
  State<_AttachmentReader> createState() => _AttachmentReaderState();
}

class _AttachmentReaderState extends State<_AttachmentReader> {
  Future<String>? _text;
  final _selection = ValueNotifier<String?>(null);
  String? _error;

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _text ??= widget.source.read(
      () => mounted && widget.current.value && route?.isActive != false,
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _text,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const OxLoadingTrack(label: '正在读取全文');
      }
      if (snapshot.hasError) return Text(_readError(snapshot.error));
      final text = snapshot.requireData;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: OxExcerptReader(
              text: text,
              pageSelectionBuilder: (body, start) => _AttachmentPageSelection(
                document: text,
                start: start,
                child: body,
              ),
              style: OxThemeScope.of(context).typography.body,
              searchLabel: '查找附件正文',
              searchShortText: true,
              onSelection: (value) {
                _selection.value = value;
                if (_error != null) setState(() => _error = null);
              },
            ),
          ),
          ValueListenableBuilder<String?>(
            valueListenable: _selection,
            builder: (context, value, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value != null && value.isNotEmpty)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      value == text ? '已选全文' : '已选片段',
                      style: OxThemeScope.of(context).typography.label,
                    ),
                  ),
                OxButton(
                  label: widget.label,
                  icon: Icons.edit_note_rounded,
                  expanded: true,
                  onPressed: value == null || value.trim().isEmpty
                      ? null
                      : () {
                          final error = widget.usePassage(value);
                          if (error == null) {
                            Navigator.of(context).pop(true);
                          } else {
                            setState(() => _error = error);
                          }
                        },
                ),
              ],
            ),
          ),
          if (_error case final message?) Text(message),
        ],
      );
    },
  );
}

class _AttachmentPageSelection extends StatefulWidget {
  const _AttachmentPageSelection({
    required this.document,
    required this.start,
    required this.child,
  });

  final String document;
  final int start;
  final Widget child;

  @override
  State<_AttachmentPageSelection> createState() =>
      _AttachmentPageSelectionState();
}

class _AttachmentPageSelectionState extends State<_AttachmentPageSelection> {
  late final _AttachmentSelectionDelegate _delegate =
      _AttachmentSelectionDelegate(widget.document, widget.start);

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SelectionContainer(delegate: _delegate, child: widget.child);
}

/// 手柄选择使用可见段内的实际范围。全选操作使用附件正文的完整范围。
class _AttachmentSelectionDelegate extends StaticSelectionContainerDelegate {
  _AttachmentSelectionDelegate(this.document, this.start);

  final String document;
  final int start;
  bool _entireDocument = false;

  @override
  SelectionResult dispatchSelectionEvent(SelectionEvent event) {
    _entireDocument = event.type == SelectionEventType.selectAll;
    return super.dispatchSelectionEvent(event);
  }

  @override
  int get contentLength => document.length;

  @override
  SelectedContentRange? getSelection() {
    final page = super.getSelection();
    if (page == null) return null;
    return _entireDocument
        ? SelectedContentRange(startOffset: 0, endOffset: document.length)
        : SelectedContentRange(
            startOffset: start + page.startOffset,
            endOffset: start + page.endOffset,
          );
  }

  @override
  SelectedContent? getSelectedContent() => _entireDocument
      ? SelectedContent(plainText: document)
      : super.getSelectedContent();
}
