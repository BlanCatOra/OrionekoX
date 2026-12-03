import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_desktop_open_files.dart';
import 'package:orionekox/core/services/attachments/ox_music_invitation.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_music_invitation_card.dart';

class OxIncomingShare {
  OxIncomingShare(Map<Object?, Object?> data)
    : id = data['id'] as String,
      text = data['text'] as String? ?? '',
      error = data['error'] as String?,
      batch = data['batch'] == true,
      isRecoveredAttachment = data['source'] == 'recoveredAttachment',
      isAssistantScreen = data['source'] == 'assistantScreen',
      isAssistantDraft = data['source'] == 'assistantDraft',
      assistantSessionId = data['sessionId'] as String?,
      _reviewDraft = data['reviewDraft'] == true,
      _createdAt = data['createdAt'] as int?,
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
  final bool isRecoveredAttachment;
  final bool isAssistantScreen;
  final bool isAssistantDraft;
  final String? assistantSessionId;
  final bool _reviewDraft;
  final int? _createdAt;

  bool get needsDraftReview {
    final created = _createdAt;
    if (_reviewDraft || created == null) return true;
    final age = DateTime.now().millisecondsSinceEpoch - created;
    return age < 0 || age >= const Duration(minutes: 2).inMilliseconds;
  }

  final List<OxChatAttachment> attachments;
  final Map<String, int> _changed;
  late final String? musicDraft = !isAssistantScreen && !isAssistantDraft && error == null
      ? OxMusicInvitation.encodeShare(text)
      : null;

  OxChatAttachment? get _screenshot {
    if (!isAssistantScreen || error != null || attachments.length != 1) {
      return null;
    }
    final image = attachments.single;
    return image.bytes > 0 && image.mime.startsWith('image/') ? image : null;
  }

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
    this.onDraftDeferred,
  });
  static const _channel = MethodChannel('orionekox/incoming_share');
  final bool Function() canReview;
  final VoidCallback? onDraftDeferred;

  /// 助手草稿返回 null 表示暂存，其他结果沿用附件保留规则。
  final Future<bool?> Function(OxIncomingShare) review;
  final deferredAssistantDrafts = ValueNotifier<int>(0);
  bool _resumeDraft = false;

  void resumeAssistantDraft() {
    if (!_attached || _resumeDraft || deferredAssistantDrafts.value == 0) return;
    _resumeDraft = true;
    wake();
  }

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
      final resume = _resumeDraft;
      _resumeDraft = false;
      final data = await _channel.invokeMapMethod<Object?, Object?>(
        'next',
        resume ? {'resumeAssistantDraft': true} : null,
      );
      if (!_attached) return;
      deferredAssistantDrafts.value = data?['deferredAssistantDrafts'] as int? ?? 0;
      if (data == null || data['id'] == null) return;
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
      if (item.isAssistantDraft &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final keep = await review(item);
      if (!_attached) return;
      final defer = item.isAssistantDraft && keep == null;
      final updated = await _channel.invokeMethod<bool>(
        defer ? 'deferAssistantDraft' : 'finish',
        {'id': item.id, if (!defer) 'keepFile': keep},
      );
      if (updated == false || (item.isAssistantDraft && updated != true)) {
        _waiting = false;
        if (_attached) onError();
        return;
      }
      if (_attached && defer) onDraftDeferred?.call();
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
      deferredAssistantDrafts.dispose();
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

String? _imageDestinationSubtitle(
  OxChatRuntimeController runtime,
  OxChatSessionMeta session, {
  String? imageNote,
}) {
  final agent = runtime.agentLabelOf(session.agentId);
  final details = [if (agent != session.title) agent, ?imageNote];
  return details.isEmpty ? null : details.join(' · ');
}

Future<OxShareDestination?> chooseOxDraftDestination(
  BuildContext context,
  OxChatRuntimeController runtime, {
  OxShareDestination? selected,
  bool showImageSupport = false,
  bool localOnly = false,
  PageStorageBucket? listStorage,
}) => OxSheet.show<OxShareDestination>(
  context,
  title: '选择目标会话',
  bodyHandlesScroll: true,
  child: PageStorage(
    bucket: listStorage ?? PageStorageBucket(),
    child: _ShareDestinationPicker(
      runtime: runtime,
      selected: selected,
      showImageSupport: showImageSupport,
      localOnly: localOnly,
    ),
  ),
);

class _ShareDestinationPicker extends StatefulWidget {
  const _ShareDestinationPicker({
    required this.runtime,
    required this.selected,
    required this.showImageSupport,
    required this.localOnly,
  });
  final OxChatRuntimeController runtime;
  final OxShareDestination? selected;
  final bool showImageSupport;
  final bool localOnly;

  @override
  State<_ShareDestinationPicker> createState() =>
      _ShareDestinationPickerState();
}

class _ShareDestinationPickerState extends State<_ShareDestinationPicker> {
  final _matchesScroll = ScrollController(keepScrollOffset: false);
  String _query = '';

  void _search(String value) {
    final query = value.trim();
    if (query == _query) return;
    if (_matchesScroll.hasClients && _matchesScroll.offset != 0) {
      _matchesScroll.jumpTo(0);
    }
    setState(() => _query = query);
  }

  @override
  void dispose() {
    _matchesScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final t = OxThemeScope.of(context);
    final pattern = _query.isEmpty ? null : OxSearchText.literal(_query);
    return ListenableBuilder(
      listenable: Listenable.merge([runtime, runtime.appProviders]),
      builder: (context, _) {
        final agentNames = <String, String>{};
        String agentName(String id) =>
            agentNames.putIfAbsent(id, () => runtime.agentLabelOf(id));
        final matches = [
          for (final session in runtime.shareDestinations)
            if ((!widget.localOnly || !session.usesDesktopSettings) &&
                (pattern == null ||
                    pattern.hasMatch(session.title) ||
                    pattern.hasMatch(agentName(session.agentId))))
              session,
        ];
        Widget search(bool compact) => OxTextField(
          hint: compact ? '查找' : '查找会话或 Agent',
          semanticLabel: '查找会话或 Agent',
          prefixIcon: Icons.search,
          showClearButton: true,
          onChanged: _search,
        );
        final results = matches.isEmpty
            ? Align(
                alignment: AlignmentDirectional.topStart,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: t.spacing.sm),
                  child: Text(
                    pattern == null ? '没有可用的聊天会话。' : '没有匹配的会话',
                    style: t.typography.bodyMuted,
                  ),
                ),
              )
            : ListView.builder(
                key: pattern == null
                    ? const PageStorageKey('share-sessions')
                    : const ValueKey('share-matches'),
                controller: pattern == null ? null : _matchesScroll,
                padding: EdgeInsets.zero,
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final session = matches[index];
                  return OxListTile(
                    key: ValueKey(session.id),
                    title: session.title,
                    subtitle: widget.showImageSupport
                        ? _imageDestinationSubtitle(
                            runtime,
                            session,
                            imageNote: switch (runtime
                                .configuredShareImageSupport(session)) {
                              true => '支持图片',
                              false => '不支持图片',
                              null => null,
                            },
                          )
                        : agentName(session.agentId),
                    selected:
                        widget.selected?.session.id == session.id &&
                        widget.selected?.agent == session.agentId,
                    onTap: () {
                      if (runtime.canReceiveShare(session)) {
                        Navigator.of(context)
                            .pop((session: session, agent: session.agentId));
                      }
                    },
                  );
                },
              );
        return LayoutBuilder(
          builder: (context, space) {
            final minStackHeight =
                MediaQuery.textScalerOf(context).scale(48) + 96;
            final sideBySide =
                space.maxWidth >= 420 && space.maxHeight < minStackHeight;
            return Flex(
              direction: sideBySide ? Axis.horizontal : Axis.vertical,
              crossAxisAlignment: sideBySide
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  flex: sideBySide ? 4 : 0,
                  child: SingleChildScrollView(primary: false, child: search(sideBySide)),
                ),
                SizedBox(
                  width: sideBySide ? t.spacing.md : null,
                  height: sideBySide ? null : t.spacing.xs,
                ),
                Expanded(flex: sideBySide ? 5 : 1, child: results),
              ],
            );
          },
        );
      },
    );
  }
}

class OxIncomingShareSheet extends StatefulWidget {
  const OxIncomingShareSheet({
    super.key,
    required this.share,
    required this.runtime,
    required this.editorDraft,
    this.assistantTarget,
    this.onDiscardDraft,
    this.initialError,
  });
  final OxIncomingShare share;
  final OxChatRuntimeController runtime;
  final String? Function(String session) editorDraft;
  final OxShareDestination? assistantTarget;
  final VoidCallback? onDiscardDraft;
  final String? initialError;

  @override
  State<OxIncomingShareSheet> createState() => _OxIncomingShareSheetState();
}

class _OxIncomingShareSheetState extends State<OxIncomingShareSheet> {
  final _listStorage = PageStorageBucket();
  OxShareDestination? _target;
  String? _error;
  late bool _readable;
  ResizeImage? _screenPreview;
  ResizeImage? _screenZoom;
  bool? _screenReady;
  bool _done = false;
  bool _openChat = true;

  OxShareDestination? get _reviewTarget {
    final target = _target;
    if ((widget.share.isAssistantScreen || widget.share.isAssistantDraft) &&
        target != null &&
        ((widget.share.isAssistantDraft && target.session.usesDesktopSettings) ||
            target.session.agentId != target.agent ||
            !widget.runtime.canReceiveShare(target.session))) {
      return null;
    }
    return target;
  }

  bool get _canLeaveCurrentDraft =>
      (widget.editorDraft(widget.runtime.activeSessionId)?.length ?? 0) <=
      OxChatRuntimeController.maxDraftChars;

  bool get _canOpenTarget =>
      (!widget.share.isAssistantScreen && !widget.share.isAssistantDraft) ||
      _canLeaveCurrentDraft;

  bool get _previewReady =>
      !widget.share.isAssistantScreen || _screenReady == true;

  bool get _showImageSupport =>
      widget.share.isAssistantScreen ||
      (_readable &&
          widget.share.attachments.any(
            (file) => file.kind == OxAttachmentKind.image,
          ));

  bool get _hasContent {
    final share = widget.share;
    if (share.isAssistantScreen) {
      return _readable && _screenPreview != null && _screenReady != false;
    }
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
    _error = widget.initialError;
    if (widget.share.isAssistantScreen || widget.share.isAssistantDraft) {
      _target = widget.assistantTarget;
    } else if (widget.runtime.canReceiveShare(active)) {
      _target = (session: active, agent: active.agentId);
    }
    _readable = widget.share.hasReadableFiles;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screenshot = widget.share._screenshot;
    if (_screenPreview != null || screenshot == null || !_readable) return;
    final file = FileImage(File(screenshot.path));
    final preview = ResizeImage(
      file,
      width: 1024,
      height: 1024,
      policy: ResizeImagePolicy.fit,
    );
    _screenZoom = ResizeImage(
      file,
      width: 1920,
      height: 1920,
      policy: ResizeImagePolicy.fit,
    );
    _screenPreview = preview;
    unawaited(_loadScreenPreview(preview));
  }

  Future<void> _loadScreenPreview(ResizeImage preview) async {
    var decoded = true;
    await precacheImage(preview, context, onError: (_, _) => decoded = false);
    if (!mounted) {
      unawaited(preview.evict());
      return;
    }
    setState(() => _screenReady = decoded);
  }

  @override
  void dispose() {
    unawaited(_screenPreview?.evict());
    unawaited(_screenZoom?.evict());
    super.dispose();
  }

  Future<void> _choose() async {
    final runtime = widget.runtime;
    final result = await chooseOxDraftDestination(
      context,
      runtime,
      selected: _reviewTarget,
      listStorage: _listStorage,
      showImageSupport: _showImageSupport,
      localOnly: widget.share.isAssistantDraft,
    );
    if (mounted && result != null) {
      setState(() {
        _target = result;
        _error = null;
        _openChat = _canLeaveCurrentDraft;
      });
    }
  }

  void _merge() {
    final target = _reviewTarget;
    if (_done || target == null || !_hasContent || !_previewReady) return;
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
      text: share.isAssistantScreen ? '' : share.musicDraft ?? share.text,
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
          target.session.id == widget.runtime.activeSessionId ||
          (_openChat && _canOpenTarget),
    ));
  }

  @override
  Widget build(BuildContext context) => _showImageSupport || widget.share.isAssistantDraft
      ? ListenableBuilder(
          listenable: Listenable.merge([
            widget.runtime,
            widget.runtime.appProviders,
          ]),
          builder: (context, _) => _buildReview(context),
        )
      : _buildReview(context);

  Widget _screenThumbnail(BuildContext context) {
    final theme = OxThemeScope.of(context);
    return ClipRRect(
      borderRadius: theme.radius.controlBorderRadius,
      child: ColoredBox(
        color: theme.colors.surfaceSubtle,
        child: Image(
          image: _screenPreview!,
          width: double.infinity,
          height: (MediaQuery.sizeOf(context).height * 0.32).clamp(80.0, 256.0),
          fit: BoxFit.contain,
          semanticLabel: '屏幕截图',
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }

  Widget _textPreview(String text, TextStyle style) {
    const lines = 5;
    final preview = Text(
      text,
      style: style,
      softWrap: true,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final defaults = DefaultTextStyle.of(context);
        final effectiveStyle = style.inherit
            ? defaults.style.merge(style)
            : style;
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: effectiveStyle.copyWith(
              fontWeight: MediaQuery.boldTextOf(context)
                  ? FontWeight.bold
                  : null,
              letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
              wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
            ),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: lines,
          ellipsis: '…',
        )..layout(maxWidth: constraints.maxWidth);
        final hasMore = painter.didExceedMaxLines;
        painter.dispose();
        if (!hasMore) return preview;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            preview,
            OxButton(
              label: '阅读全文',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => OxSheet.show<void>(
                context,
                title: widget.share.isAssistantDraft ? '助手草稿' : '分享正文',
                bodyHandlesScroll: true,
                child: OxExcerptReader(
                  text: text,
                  style: style,
                  searchLabel: widget.share.isAssistantDraft ? '查找草稿正文' : '查找分享正文',
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _discardDraft() async {
    final discard = await OxDialog.confirm(
      context,
      title: '放弃助手草稿？',
      message: '只移除这份助手草稿，已有会话和附件保留。',
      confirmLabel: '放弃',
      destructive: true,
    );
    if (!mounted || !discard) return;
    widget.onDiscardDraft?.call();
    Navigator.of(context).pop();
  }

  Widget _buildReview(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final share = widget.share;
    final target = _reviewTarget;
    final imageSupport = _showImageSupport && target != null
        ? widget.runtime.configuredShareImageSupport(target.session)
        : null;
    final content = _hasContent;
    final problem =
        share.error ??
        switch (share.isAssistantScreen) {
          true when !content => '截图不可用，请重新问屏。',
          false when share.attachments.isNotEmpty && !_readable =>
            share.isRecoveredAttachment
                ? '所选文件已更改或无法读取，请重新选择。'
                : '文件已更改或无法读取，请重新分享。',
          _ => null,
        };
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
        if (share.musicDraft != null)
          const OxMusicInvitationCard()
        else if (!share.isAssistantScreen && share.text.isNotEmpty)
          _textPreview(share.text, theme.typography.body),
        if (share.isAssistantDraft)
          Wrap(
            spacing: theme.spacing.sm,
            children: [
              OxButton(
                label: '复制原文',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: share.text));
                  if (context.mounted) OxToast.show(context, '已复制助手草稿');
                },
              ),
              OxButton(
                label: '放弃助手草稿',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: _discardDraft,
              ),
            ],
          ),
        if (share.isAssistantScreen && content)
          if (_screenReady == true)
            OxExpandableImage(
              title: '屏幕截图',
              imageProvider: _screenPreview,
              fullscreenImageProvider: _screenZoom,
              thumbnailBuilder: _screenThumbnail,
            )
          else
            _screenThumbnail(context),
        if (!share.isAssistantScreen && _readable)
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
                : _showImageSupport
                ? _imageDestinationSubtitle(
                    widget.runtime,
                    target.session,
                    imageNote: switch (imageSupport) {
                      true => '当前模型支持图片',
                      false => '当前模型不支持图片',
                      null => null,
                    },
                  )
                : widget.runtime.agentLabelOf(target.agent),
            leading: imageSupport == false
                ? Icon(
                    Icons.hide_image_outlined,
                    color: theme.colors.statusWarning,
                    size: theme.components.iconMd,
                  )
                : null,
            showChevron: true,
            onTap: _choose,
          ),
          if (target != null &&
              target.session.id != widget.runtime.activeSessionId)
            OxListTile(
              title: '加入后打开目标会话',
              trailing: OxSwitch(
                value: _openChat && _canOpenTarget,
                semanticLabel: '加入后打开目标会话',
                onChanged: _canOpenTarget
                    ? (open) => setState(() => _openChat = open)
                    : null,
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
              label: share.isAssistantDraft ? '稍后处理' : '取消',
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
                onPressed: target == null || !_previewReady ? null : _merge,
              ),
          ],
        ),
      ],
    );
  }
}
