import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_desktop_open_files.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class OxIncomingShare {
  OxIncomingShare(Map<Object?, Object?> data)
    : id = data['id'] as String,
      text = data['text'] as String? ?? '',
      error = data['error'] as String?,
      batch = data['batch'] == true,
      attachments = [
        for (final (i, file) in _files(data).indexed)
          OxChatAttachment.local(
            id: 'share_${data['id']}${i == 0 ? '' : '_$i'}',
            name: file['name'] as String,
            bytes: file['bytes'] as int,
            path: file['path'] as String,
            mime: file['mime'] as String? ?? '',
            sha256: file['sha256'] as String? ?? '',
          ),
      ],
      _changed = {
        for (final file in _files(data))
          if (file['changed'] case final int stamp)
            file['path'] as String: stamp,
      };

  static Iterable<Map> _files(Map data) => data['files'] is List
      ? (data['files'] as List).whereType<Map>()
      : [if (data['path'] is String) data];

  static Future<OxIncomingShare> load(Map<Object?, Object?> data) async {
    if (data['paths'] case final List raw) {
      try {
        final files = await oxReadDesktopOpenFiles(raw.cast<String>());
        return OxIncomingShare({...data, 'files': files});
      } on FormatException catch (error) {
        return OxIncomingShare({...data, 'error': error.message});
      }
    }
    return OxIncomingShare(data);
  }

  final String id;
  final String text;
  final String? error;
  final bool batch;
  final List<OxChatAttachment> attachments;
  final Map<String, int> _changed;

  bool get hasReadableFiles {
    if (attachments.isEmpty) return false;
    try {
      for (final item in attachments) {
        final stat = File(item.path).statSync();
        final changed = _changed[item.path];
        if (stat.type != FileSystemEntityType.file ||
            stat.size != item.bytes ||
            (changed != null &&
                stat.changed.microsecondsSinceEpoch != changed)) {
          return false;
        }
      }
    } on FileSystemException {
      return false;
    }
    return true;
  }
}

/// 原生通知只唤醒队首检查。初设、模态编辑和当前分享结束后再显示下一项。
class OxIncomingShareInbox with WidgetsBindingObserver {
  OxIncomingShareInbox({
    required this.canReview,
    required this.review,
    required this.onError,
  });
  static const _channel = MethodChannel('orionekox/incoming_share');
  final bool Function() canReview;
  final Future<bool> Function(OxIncomingShare) review;
  final VoidCallback onError;
  bool _attached = false;
  bool _waiting = false;
  bool _checking = false;

  void attach() {
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') wake();
    });
    wake();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) wake();
  }

  void wake() {
    _waiting = true;
    schedule();
  }

  void schedule() {
    if (!_attached || !_waiting || _checking) return;
    _checking = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) => unawaited(_check()));
    binding.ensureVisualUpdate();
  }

  Future<void> _check() async {
    try {
      if (!_attached || !canReview()) return;
      _waiting = false;
      final data = await _channel.invokeMapMethod<Object?, Object?>('next');
      if (!_attached || data == null) return;
      if (!canReview()) {
        _waiting = true;
        return;
      }
      final item = await OxIncomingShare.load(data);
      if (!_attached) return;
      if (!canReview()) {
        _waiting = true;
        return;
      }
      final keep = await review(item);
      if (!_attached) return;
      await _channel.invokeMethod<bool>('finish', {
        'id': item.id,
        'keepFile': keep,
      });
      _waiting = true;
    } on MissingPluginException {
      _waiting = false;
    } on PlatformException {
      _waiting = false;
      if (_attached) onError();
    } finally {
      _checking = false;
      if (_attached && _waiting && canReview()) schedule();
    }
  }

  void dispose() {
    if (_attached) {
      WidgetsBinding.instance.removeObserver(this);
      _channel.setMethodCallHandler(null);
    }
    _attached = false;
  }
}

typedef OxShareReview = ({
  OxShareDestination target,
  bool keepFile,
  bool openChat,
});

typedef OxShareDestination = ({OxChatSessionMeta session, String agent});

Future<OxShareDestination?> chooseOxDraftDestination(
  BuildContext context,
  OxChatRuntimeController runtime, {
  OxShareDestination? selected,
}) => OxSheet.show<OxShareDestination>(
  context,
  title: '选择目标会话',
  bodyHandlesScroll: true,
  child: AnimatedBuilder(
    animation: runtime,
    builder: (context, _) {
      final sessions = runtime.sessions.where(runtime.canReceiveShare).toList();
      if (sessions.isEmpty) return const Text('没有可用的聊天会话。');
      return ListView.builder(
        padding: EdgeInsets.zero,
        itemCount: sessions.length,
        itemBuilder: (context, index) {
          final session = sessions[index];
          return OxListTile(
            title: session.title,
            subtitle: runtime.agentLabelOf(session.agentId),
            selected: selected == (session: session, agent: session.agentId),
            onTap: () =>
                Navigator.of(context)
                    .pop((session: session, agent: session.agentId)),
          );
        },
      );
    },
  ),
);

class OxIncomingShareSheet extends StatefulWidget {
  const OxIncomingShareSheet({
    super.key,
    required this.share,
    required this.runtime,
    required this.editorDraft,
  });
  final OxIncomingShare share;
  final OxChatRuntimeController runtime;
  final String? Function(String session) editorDraft;

  @override
  State<OxIncomingShareSheet> createState() => _OxIncomingShareSheetState();
}

class _OxIncomingShareSheetState extends State<OxIncomingShareSheet> {
  OxShareDestination? _target;
  String? _error;
  late bool _readable;
  bool _done = false;
  bool _openChat = true;

  bool get _canMerge {
    final share = widget.share;
    if (share.batch &&
        (share.error != null || (share.attachments.isNotEmpty && !_readable))) {
      return false;
    }
    return share.text.isNotEmpty || _readable;
  }

  @override
  void initState() {
    super.initState();
    final active = widget.runtime.activeSession;
    if (widget.runtime.canReceiveShare(active)) {
      _target = (session: active, agent: active.agentId);
    }
    _readable = widget.share.hasReadableFiles;
  }

  Future<void> _choose() async {
    final runtime = widget.runtime;
    final result = await chooseOxDraftDestination(
      context,
      runtime,
      selected: _target,
    );
    if (mounted && result != null) {
      setState(() {
        _target = result;
        _error = null;
        _openChat =
            (widget.editorDraft(runtime.activeSessionId)?.length ?? 0) <=
            OxChatRuntimeController.maxDraftChars;
      });
    }
  }

  void _merge() {
    final target = _target;
    if (_done || target == null || !_canMerge) return;
    final share = widget.share;
    if (_readable && !share.hasReadableFiles) {
      setState(() {
        _readable = false;
        _error = null;
      });
      return;
    }
    final error = widget.runtime.appendSystemShare(
      id: share.id,
      session: target.session,
      agent: target.agent,
      text: share.text,
      visibleDraft: widget.editorDraft(target.session.id),
      attachments: _readable ? share.attachments : const [],
    );
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    _done = true;
    Navigator.of(context).pop((
      target: target,
      keepFile: _readable,
      openChat:
          target.session.id == widget.runtime.activeSessionId || _openChat,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final share = widget.share;
    final target = _target;
    final content = _canMerge;
    final problem =
        share.error ??
        (share.attachments.isNotEmpty && !_readable
            ? '文件已更改或无法读取，请重新分享。'
            : null);
    final existing = target == null
        ? ''
        : widget.editorDraft(target.session.id) ??
              widget.runtime.savedDraftOf(target.session.id);
    final count = target == null
        ? 0
        : widget.runtime.draftAttachmentCount(target.session.id);
    final hasDraft = existing.isNotEmpty || count > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (share.text.isNotEmpty)
          Text(
            share.text,
            style: theme.typography.body,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
          ),
        if (_readable)
          for (final attachment in share.attachments)
            OxListTile(
              leading: Icon(
                attachment.kind == OxAttachmentKind.image
                    ? Icons.image_outlined
                    : Icons.attach_file_rounded,
              ),
              title: attachment.name,
              subtitle: attachment.sizeLabel,
              showDivider: false,
            ),
        if (problem != null)
          Semantics(
            liveRegion: true,
            child: Text(problem, style: theme.typography.bodyMuted),
          ),
        if (content) ...[
          SizedBox(height: theme.spacing.md),
          Text('目标会话', style: theme.typography.label),
          OxListTile(
            title: target?.session.title ?? '选择会话',
            subtitle: target == null
                ? null
                : widget.runtime.agentLabelOf(target.agent),
            showChevron: true,
            onTap: _choose,
          ),
          if (target != null &&
              target.session.id != widget.runtime.activeSessionId)
            OxListTile(
              title: '加入后打开目标会话',
              trailing: OxSwitch(
                value: _openChat,
                semanticLabel: '加入后打开目标会话',
                onChanged: (open) => setState(() => _openChat = open),
              ),
              showDivider: false,
            ),
          if (hasDraft) ...[
            SizedBox(height: theme.spacing.sm),
            Text(
              count == 0 ? '已有草稿' : '已有草稿 · $count 个附件',
              style: theme.typography.label,
            ),
            if (existing.isNotEmpty)
              Text(
                existing,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.bodyMuted,
              ),
          ],
        ],
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: theme.typography.body.copyWith(color: theme.colors.danger),
            ),
          ),
        SizedBox(height: theme.spacing.md),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: theme.spacing.sm,
          runSpacing: theme.spacing.sm,
          children: [
            OxButton(
              label: '取消',
              tone: OxButtonTone.secondary,
              onPressed: () => Navigator.of(context).pop(),
            ),
            if (content)
              OxButton(
                label: problem != null
                    ? '仅加入文字'
                    : hasDraft
                    ? '追加到草稿'
                    : '加入草稿',
                tone: OxButtonTone.primary,
                onPressed: target == null ? null : _merge,
              ),
          ],
        ),
      ],
    );
  }
}
