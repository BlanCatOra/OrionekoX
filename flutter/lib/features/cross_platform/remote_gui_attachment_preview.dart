import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_attachment_text.dart';
import 'package:orionekox/core/services/attachments/ox_shared_attachment_documents.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_cached_image.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxRemoteGuiAttachmentPreview extends StatefulWidget {
  const OxRemoteGuiAttachmentPreview({
    super.key,
    required this.attachment,
    required this.scope,
    required this.isAvailable,
    required this.open,
    required this.onAccessDenied,
  });

  final OxHarnessContinuationAttachment attachment;
  final ValueListenable<bool> scope;
  final bool Function() isAvailable;
  final Future<OxGuiAttachmentCopy> Function(OxHarnessCall) open;
  final ValueChanged<OxGuiShareAccessDenied> onAccessDenied;

  @override
  State<OxRemoteGuiAttachmentPreview> createState() =>
      _OxRemoteGuiAttachmentPreviewState();
}

class _OxRemoteGuiAttachmentPreviewState
    extends State<OxRemoteGuiAttachmentPreview> {
  ModalRoute<Object?>? _route;
  OxHarnessCall? _download;
  OxGuiAttachmentCopy? _copy;
  ImageProvider<Object>? _image;
  String? _text, _error, _saveStatus;
  Future<bool>? _saving;

  bool get _active => mounted && widget.scope.value && widget.isAvailable();

  @override
  void initState() {
    super.initState();
    widget.scope.addListener(_scopeChanged);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    widget.scope.removeListener(_scopeChanged);
    _discard();
    super.dispose();
  }

  void _scopeChanged() {
    if (widget.scope.value) return;
    _discard();
    final route = _route;
    if (!mounted || route?.isCurrent != true) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && route?.isCurrent == true) route?.navigator?.pop();
    });
  }

  void _discard() {
    _download?.detach();
    _download = null;
    if (_image case final image?) unawaited(image.evict());
    _image = null;
    _text = null;
    final copy = _copy;
    _copy = null;
    if (copy != null) unawaited(_release(copy, after: _saving));
  }

  Future<void> _release(OxGuiAttachmentCopy copy, {Future<bool>? after}) async {
    try {
      await after;
    } on Exception {
      // 保存结果由原发起操作处理。
    }
    try {
      await copy.release();
    } on Exception {
      // 系统存储异常不影响关闭预览。
    }
  }

  Future<void> _load() async {
    if (!_active || _download != null || _copy != null) return;
    final call = OxHarnessCall();
    bool active() => _active && identical(_download, call) && !call.isCancelled;
    setState(() {
      _download = call;
      _error = null;
    });
    OxGuiAttachmentCopy? opened;
    try {
      opened = await widget.open(call);
      if (!active()) return;
      final text = await _readText(opened, active: active);
      if (!active()) return;
      final copy = opened;
      setState(() {
        _copy = copy;
        _text = text;
        if (copy.attachment.kind == 'image') {
          _image = ResizeImage(
            oxLocalImageProvider(copy.path),
            width: 2048,
            height: 2048,
            policy: ResizeImagePolicy.fit,
          );
        }
      });
      opened = null;
    } on OxGuiShareAccessDenied catch (error) {
      if (active()) widget.onAccessDenied(error);
    } on Exception catch (error) {
      if (active()) {
        setState(
          () => _error = error is OxHarnessException
              ? error.message
              : '无法读取附件，请重试。',
        );
      }
    } finally {
      if (opened case final unused?) await _release(unused);
      if (active()) setState(() => _download = null);
    }
  }

  static final _textExtension = RegExp(
    r'\.(txt|md|csv|tsv|log|jsonl?|ya?ml|xml|toml|ini|cfg|conf|html?|css|js|ts|py|dart|sh|sql)$',
    caseSensitive: false,
  );

  Future<String?> _readText(
    OxGuiAttachmentCopy copy, {
    required bool Function() active,
  }) async {
    final attachment = copy.attachment;
    final mime = attachment.mime.toLowerCase().split(';').first.trim();
    final textCandidate =
        attachment.kind == 'file' &&
        (mime.startsWith('text/') ||
            mime == 'application/json' ||
            mime == 'application/xml' ||
            (mime == 'application/octet-stream' &&
                _textExtension.hasMatch(attachment.name)));
    if (!textCandidate) return null;
    final source = await OxAttachmentText.inspect(
      path: copy.path,
      expectedBytes: attachment.bytes,
      expectedSha: attachment.sha256,
      textCandidate: true,
      active: active,
    );
    if (source.excerpt == null) return null;
    try {
      return await source.read(active);
    } on FormatException {
      return null;
    }
  }

  Future<void> _saveCopy() async {
    final copy = _copy;
    if (!_active || copy == null || _saving != null) return;
    final attachment = copy.attachment;
    final saving = Future<bool>.sync(
      () => OxSharedAttachmentDocuments.save(
        path: copy.path,
        name: attachment.name,
        mime: attachment.mime,
        bytes: attachment.bytes,
        sha256: attachment.sha256,
      ),
    );
    setState(() {
      _saving = saving;
      _saveStatus = null;
    });
    try {
      if (await saving && _active) {
        setState(() => _saveStatus = '副本已保存。');
      }
    } on Exception catch (error) {
      if (_active) {
        setState(
          () => _saveStatus = error is FormatException
              ? error.message
              : '无法保存副本，请重试。',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    if (!_active) {
      return Text('这条共享对话已结束。', style: t.typography.body);
    }
    final attachment = _copy?.attachment ?? widget.attachment;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          attachment.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.typography.label,
        ),
        Text(
          '${attachment.bytes} 字节 · ${attachment.mime}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.typography.bodyMuted,
        ),
      ],
    );
    final save = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_saveStatus case final status?)
          Semantics(
            liveRegion: true,
            child: Text(status, style: t.typography.bodyMuted),
          ),
        if (OxSharedAttachmentDocuments.supported)
          OxButton(
            label: _saving == null ? '保存副本' : '正在保存…',
            icon: Icons.download_rounded,
            onPressed: _saving == null ? _saveCopy : null,
          ),
      ],
    );
    if (_text case final text? when text.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          details,
          SizedBox(height: t.spacing.sm),
          Flexible(
            child: OxExcerptReader(
              text: text,
              searchLabel: '查找附件正文',
              style: t.typography.resolvedBodyReading,
            ),
          ),
          save,
        ],
      );
    }
    return SingleChildScrollView(
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          details,
          SizedBox(height: t.spacing.sm),
          if (_download != null)
            const OxLoadingTrack(label: '正在读取附件')
          else if (_error case final error?) ...[
            Semantics(
              liveRegion: true,
              child: Text(error, style: t.typography.body),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OxButton(label: '重新读取', onPressed: _load),
            ),
          ] else if (_copy != null) ...[
            if (_image case final image?)
              SizedBox(
                height: 260,
                child: ClipRRect(
                  borderRadius: t.radius.controlBorderRadius,
                  child: Image(
                    key: ValueKey(image),
                    image: image,
                    semanticLabel: attachment.name,
                    fit: BoxFit.contain,
                    frameBuilder: (_, child, frame, cached) => OxImageReveal(
                      frame: frame,
                      wasSynchronouslyLoaded: cached,
                      placeholder: OxImageSkeleton(
                        outlineRadius: t.radius.controlBorderRadius,
                      ),
                      child: child,
                    ),
                    errorBuilder: (_, _, _) => Center(
                      child: Text('无法预览此图片。', style: t.typography.body),
                    ),
                  ),
                ),
              )
            else
              Text('此格式暂无预览。', style: t.typography.bodyMuted),
            SizedBox(height: t.spacing.sm),
            save,
          ],
        ],
      ),
    );
  }
}
